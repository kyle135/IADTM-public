//---------------------------------------------------------------------------------------
// File Name: ps1_cpu_cycles.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Where the CPU's clocks go (simulation only; FEAT-091, step 1 of
//      cpu/mips32_1/doc/MIPS32_1_LOAD_STORE_PLAN.md)
//      Gives every clock to one cause, read from the execute stage of the mips32_1 under
//      ps1_cpu, so the causes add up to the clocks run (checked at the end):
//        * an instruction leaves EX, or an exception takes it;
//        * an instruction is held in EX: a load or store by what it addresses (the two
//          clocks every access takes besides its own, and the clocks beyond them), a
//          divide, the GTE, or anything else;
//        * EX is empty: the bubble's cause, noted where the bubble starts (the fetch
//          stage, or a squash at RD) and carried down the pipeline with it.
//      It also counts what a change to loads and stores would meet: whether the instruction
//      in a load's delay slot is a memory access, which instruction first reads the value, and
//      how many clocks pass between a store and the next memory access.
//      It starts at the first instruction fetched from main RAM after +CYC_START=<hex
//      address> runs (0: at once) and reports after +CYC_FRAMES=n writes to the word at
//      +CYC_FRAME_ADR=<hex> or +CYC_MAX=n clocks, whichever comes first, then ends the run.
//      At each frame it prints the GPU's counts so far: clocks it draws, clocks its VRAM
//      request waits (and of those, writes), reads, line fills, writes, late scan-out lines
//      and vblanks.
//      +CYC_PCS=<file> writes the clocks spent at each main RAM address.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cpu_cycles
(
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_ex_valid,
    input  wire         i_ex_stall,
    input  wire         i_exception,        // an exception takes the instruction in EX
    input  wire         i_flush,            // the pipeline is flushed at this edge
    input  wire         i_rd_kill,          // the instruction entering RD is squashed
    input  wire  [31:0] i_pc,
    input  wire  [31:0] i_instr,
    input  wire         i_mem_stall,
    input  wire         i_div_hold,
    input  wire         i_cop2_hold,
    input  wire  [31:0] i_mem_adr,          // physical
    // Fetch unit
    input  wire         i_if_stall,
    input  wire         i_if_valid,         // the fetch register holds an instruction
    input  wire         i_if_redirect,
    input  wire         i_if_defer,
    input  wire         i_if_deliver,       // a word is delivered at this edge
    input  wire  [ 1:0] i_if_state,         // 0 idle, 1 address, 2 data, 3 lookup
    input  wire         i_if_look,          // a line lookup starts
    input  wire         i_id_valid,
    // The CPU's bus, for the frame counter
    input  wire         i_bus_we,
    input  wire         i_bus_ack,
    input  wire  [31:0] i_bus_adr,
    // The GPU and ps1_vram_ddr
    input  wire         i_gpu_busy,
    input  wire         i_vram_hit,
    input  wire         i_vram_fill,        // a line the GPU waits for
    input  wire         i_vram_we,          // a write taken
    input  wire         i_vram_wait,
    input  wire         i_vram_wait_w,
    input  wire         i_late_tgl,
    input  wire         i_vblank
);
    longint n_gbusy, n_vhit, n_vfill, n_vwr, n_vwait, n_vwaitw, n_vlate, n_vbl;
    logic [2:0] r_late = '0;
    logic       r_vbl = 1'b0;
    typedef enum int { B_FETCH, B_LOOK, B_BRANCH, B_EXC, B_N } bubble_t;
    typedef enum int { K_LSPAD, K_LRAM, K_LIO, K_SSPAD, K_SRAM, K_SIO, K_N } kind_t;

    logic [31:0] start_pc = 0, frame_adr = 0;
    int          frames_max = 0;
    longint      max = 64'd2_000_000;
    string       pcs_path;
    initial begin
        void'($value$plusargs("CYC_START=%h", start_pc));
        void'($value$plusargs("CYC_FRAME_ADR=%h", frame_adr));
        void'($value$plusargs("CYC_FRAMES=%d", frames_max));
        void'($value$plusargs("CYC_MAX=%d", max));
    end

    function automatic logic is_load (input logic [5:0] o); return (o[5:3] == 3'b100) || (o == 6'h32); endfunction
    function automatic logic is_store(input logic [5:0] o); return (o[5:3] == 3'b101) || (o == 6'h3A); endfunction
    function automatic logic reads(input logic [31:0] x, input logic [4:0] r);
        logic rs, rt;
        rs = (x[25:21] == r);  rt = (x[20:16] == r);
        if (r == 5'd0) return 1'b0;
        case (x[31:26])
            6'h00:               return (x[5:2] == 4'd0) ? rt : (x[5:0] == 6'h10 || x[5:0] == 6'h12) ? 1'b0 : (rs || rt);
            6'h02, 6'h03, 6'h0F: return 1'b0;
            6'h04, 6'h05:        return rs || rt;
            6'h10, 6'h12:        return !x[25] && x[23] && rt;
            6'h22, 6'h26, 6'h28, 6'h29, 6'h2A, 6'h2B, 6'h2E: return rs || rt;
            default:             return rs;
        endcase
    endfunction

    // The bubble's cause, stage by stage (the registers behind if_, id_, rd_ and ex_)
    bubble_t t_if = B_FETCH, t_id = B_FETCH, t_rd = B_FETCH, t_ex = B_FETCH;
    always_ff @(posedge i_clk) begin
        if (!i_if_stall || i_flush) begin
            if (i_flush)                                       t_if <= B_EXC;
            else if (!i_if_deliver)
                t_if <= (i_if_state == 2'd1 || i_if_state == 2'd2) ? B_FETCH :
                        (i_if_redirect || i_if_defer)              ? B_BRANCH :
                        (i_if_state == 2'd3 || i_if_look)          ? B_LOOK : B_FETCH;
        end
        if (i_flush)           begin t_id <= B_EXC; t_rd <= B_EXC; t_ex <= B_EXC; end
        else if (!i_ex_stall)  begin
            t_id <= t_if;
            t_rd <= (i_rd_kill && i_id_valid) ? B_BRANCH : t_id;
            t_ex <= t_rd;
        end
    end

    longint n_clk, n_inst, n_exc, n_div, n_cop2, n_other, n_frame;
    longint bub [B_N], acc [K_N], fixed [K_N], extra [K_N], quick [K_N];
    longint n_lslot_mem, n_lslot_wr, n_use [4], n_loads;
    longint st_next [3][6];             // store, then load / store / nothing in 5 clocks: gap
    longint n_run [9], n_runs_ld;       // runs of stores at most a clock apart, by length (8: more)
    int     run;
    int     pcs [0:524287];
    int     held, gap, since_load, i_kind;
    logic   on = 1'b0, st_open;
    logic [4:0] ld_reg;

    kind_t kind;
    always_comb begin
        logic spad, ram, st;
        spad = (i_mem_adr[31:10] == 22'(32'h1F80_0000 >> 10));
        ram  = (i_mem_adr[31:23] == 9'd0);
        st   = is_store(i_instr[31:26]);
        kind = spad ? (st ? K_SSPAD : K_LSPAD) : ram ? (st ? K_SRAM : K_LRAM) : (st ? K_SIO : K_LIO);
    end
    wire w_mem = is_load(i_instr[31:26]) || is_store(i_instr[31:26]);
    wire w_out = i_ex_valid && !i_ex_stall && !i_exception;

    always_ff @(posedge i_clk) begin
        if (i_rst_n && !on && i_ex_valid && (start_pc == 0 || i_pc == start_pc)) begin
            on <= 1'b1;
            held <= 0; st_open <= 1'b0; since_load <= 9; run <= 1;
        end
        if (on) begin
            n_clk <= n_clk + 1;
            r_late <= {r_late[1:0], i_late_tgl};  r_vbl <= i_vblank;
            if (i_gpu_busy)             n_gbusy  <= n_gbusy + 1;
            if (i_vram_hit)             n_vhit   <= n_vhit + 1;
            if (i_vram_fill)            n_vfill  <= n_vfill + 1;
            if (i_vram_we)              n_vwr    <= n_vwr + 1;
            if (i_vram_wait)            n_vwait  <= n_vwait + 1;
            if (i_vram_wait_w)          n_vwaitw <= n_vwaitw + 1;
            if (r_late[2] != r_late[1]) n_vlate  <= n_vlate + 1;
            if (i_vblank && !r_vbl)     n_vbl    <= n_vbl + 1;
            if (i_ex_valid && i_pc[28:23] == 6'd0) pcs[i_pc[20:2]] <= pcs[i_pc[20:2]] + 1;
            if (!i_ex_valid)      bub[t_ex] <= bub[t_ex] + 1;
            else if (i_exception) n_exc  <= n_exc + 1;
            else if (!i_ex_stall) n_inst <= n_inst + 1;
            else if (i_cop2_hold) n_cop2 <= n_cop2 + 1;
            else if (i_mem_stall) begin
                held <= held + 1;
                if (held < 2) fixed[kind] <= fixed[kind] + 1;
                else          extra[kind] <= extra[kind] + 1;
            end
            else if (i_div_hold)  n_div   <= n_div + 1;
            else                  n_other <= n_other + 1;
            if (!i_ex_valid || !i_ex_stall || i_exception) held <= 0;

            if (w_out && w_mem) begin
                acc[kind] <= acc[kind] + 1;
                if (held <= 2) quick[kind] <= quick[kind] + 1;
            end
            // After a load: the delay slot, and the first reader among the next three
            if (w_out) begin
                if (since_load == 0) begin
                    if (w_mem) n_lslot_mem <= n_lslot_mem + 1;
                end
                if (since_load >= 1 && since_load <= 3 && reads(i_instr, ld_reg)) begin
                    n_use[since_load] <= n_use[since_load] + 1;
                    since_load <= 9;
                end else if (since_load < 9) since_load <= since_load + 1;
                if (is_load(i_instr[31:26]) && i_instr[31:26] != 6'h32) begin
                    n_loads <= n_loads + 1;  since_load <= 0;  ld_reg <= i_instr[20:16];
                end
            end
            // After a store leaves EX: the clocks until another access is in EX
            if (st_open && i_ex_valid && w_mem && held == 0) begin
                st_next[2'(is_store(i_instr[31:26]))][gap] <= st_next[2'(is_store(i_instr[31:26]))][gap] + 1;
                if (is_store(i_instr[31:26]) && gap <= 1) run <= run + 1;
                else begin
                    n_run[(run > 8) ? 8 : run] <= n_run[(run > 8) ? 8 : run] + 1;
                    if (is_load(i_instr[31:26]) && gap <= 1) n_runs_ld <= n_runs_ld + 1;
                    run <= 1;
                end
                st_open <= 1'b0;
            end else if (st_open) begin
                if (gap == 5) begin
                    st_next[2][5] <= st_next[2][5] + 1; st_open <= 1'b0;
                    n_run[(run > 8) ? 8 : run] <= n_run[(run > 8) ? 8 : run] + 1; run <= 1;
                end
                else gap <= gap + 1;
            end
            if (w_out && is_store(i_instr[31:26])) begin st_open <= 1'b1; gap <= 0; end

            if (i_bus_we && i_bus_ack && frame_adr != 0 && i_bus_adr == frame_adr) begin
                n_frame <= n_frame + 1;
                $display("CYC frame %0d at clock %0d, %0d instructions", n_frame + 1, n_clk, n_inst);
                $display("CYC gpu %0d: draws %0d waits %0d writes-wait %0d reads %0d fills %0d writes %0d late %0d vblanks %0d",
                         n_frame + 1, n_gbusy, n_vwait, n_vwaitw, n_vhit, n_vfill, n_vwr, n_vlate, n_vbl);
            end
            if (n_clk >= max || (frames_max != 0 && n_frame >= longint'(frames_max))) report();
        end
    end

    function automatic real pc(input longint n); return 100.0 * real'(n) / real'(n_clk); endfunction

    task automatic report();
        longint sum;
        string kn [K_N];
        string bn [B_N];
        int fd;
        kn = '{"load scratchpad", "load main RAM", "load other", "store scratchpad", "store main RAM", "store other"};
        bn = '{"fetch past the I-cache", "fetch from the I-cache", "taken branch or jump", "exception or interrupt"};
        sum = n_inst + n_exc + n_div + n_cop2 + n_other;
        $display("CYC clocks %0d instructions %0d  %.2f clocks each", n_clk, n_inst, real'(n_clk) / real'(n_inst));
        $display("CYC  %-28s %9d  %5.1f%%", "instructions, one clock each", n_inst, pc(n_inst));
        for (int k = 0; k < K_N; k++) begin
            sum += fixed[k] + extra[k];
            $display("CYC  hold: %-22s %9d  %5.1f%% fixed, %9d %5.1f%% more; %0d accesses, %0d with no more",
                     kn[k], fixed[k], pc(fixed[k]), extra[k], pc(extra[k]), acc[k], quick[k]);
        end
        $display("CYC  hold: %-22s %9d  %5.1f%%", "divide", n_div, pc(n_div));
        $display("CYC  hold: %-22s %9d  %5.1f%%", "GTE busy", n_cop2, pc(n_cop2));
        $display("CYC  hold: %-22s %9d  %5.1f%%", "other", n_other, pc(n_other));
        for (int k = 0; k < B_N; k++) begin
            sum += bub[k];
            $display("CYC  empty: %-21s %9d  %5.1f%%", bn[k], bub[k], pc(bub[k]));
        end
        $display("CYC  killed by an exception  %9d  %5.1f%%", n_exc, pc(n_exc));
        $display("CYC %s: the causes add up to %0d of %0d clocks", sum == n_clk ? "PASS" : "FAIL", sum, n_clk);
        $display("CYC loads (not LWC2) %0d: delay slot a memory access %0d; value first read by instruction 2 after %0d, 3 after %0d, 4 after %0d",
                 n_loads, n_lslot_mem, n_use[1], n_use[2], n_use[3]);
        $display("CYC store, then a load after 0..5 clocks:  %0d %0d %0d %0d %0d %0d", st_next[0][0], st_next[0][1], st_next[0][2], st_next[0][3], st_next[0][4], st_next[0][5]);
        $display("CYC store, then a store after 0..5 clocks: %0d %0d %0d %0d %0d %0d; no access in 5: %0d", st_next[1][0], st_next[1][1], st_next[1][2], st_next[1][3], st_next[1][4], st_next[1][5], st_next[2][5]);
        $display("CYC runs of stores at most a clock apart, of 1..7 and more: %0d %0d %0d %0d %0d %0d %0d %0d; a load follows within a clock: %0d",
                 n_run[1], n_run[2], n_run[3], n_run[4], n_run[5], n_run[6], n_run[7], n_run[8], n_runs_ld);
        if ($value$plusargs("CYC_PCS=%s", pcs_path)) begin
            fd = $fopen(pcs_path, "w");
            for (int i = 0; i < 524288; i++) if (pcs[i] != 0) $fdisplay(fd, "%08x %0d", 32'h8000_0000 + 4 * i, pcs[i]);
            $fclose(fd);
        end
        $finish;
    endtask
endmodule : ps1_cpu_cycles
`default_nettype wire
