// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 10 program bench: runs a 68000 program image (built by sw/, see sw/README.md)
// to its pass or fail point. The program signals the result with TRAP #0 (pass) or
// TRAP #1 (fail); the bench ends the run when it sees the CPU fetch vector 32 or 33
// from the vector table, so it never needs to look inside the core to decide.
//
// Memory: 128 KB of zero-wait RAM at $000000-$01FFFF (optionally with wait states);
// anything above is unmapped and answers /BERR (+RAM_TOP moves the limit; the bench
// holds 1 MB, mirrored above that). $000000-$006FFF (vectors, harness and
// test code) is read-only by default (+ROM_TOP): a write there answers /BERR too, so a
// stray write -- or a write cycle an instruction shouldn't make at all -- fails the run.
// The image is loaded with $readmemh
// as 16-bit words, and every word it doesn't cover holds ILLEGAL ($4AFC), so a
// runaway program traps instead of wandering.
//
// Bench I/O at $F00000-$F0000F (word registers, see sw/README.md):
//   $F00000 W  request 0 delay: bus states from arming until it is raised
//   $F00002 W  request 0 level (1-7, 0 cancels); writing it arms the request
//   $F00004 W  request 1 delay      $F00006 W  request 1 level
//   $F00008 R  bus states /RESET was low during the last RESET instruction
//   $F0000A R  number of RESET instruction pulses so far
//   $F00010 W  timing mark: +MARKS=<file> logs the bus-state count at the start of the
//              write cycle (sw/timing_regression.py)
//   $F00012 W  interrupt vector: 0 (the reset value) answers the acknowledge cycle with
//              /VPA (autovector); anything else with /DTACK and this vector number
// /IPL carries the higher raised level, and acknowledging a level withdraws the requests
// at it. A bus
// cycle while the CPU drives /RESET low fails the run.
//
// Plusargs:
//   +HEX=<file>          program image (required)
//   +TEST_NAME=<name>    name used in the result line
//   +MAX_CYCLES=<n>      bus-state budget (default 4000000)
//   +WAITS=<n>           /DTACK wait clocks on every RAM cycle (default 0)
//   +ARB=<n>             every n bus states, another master takes the bus for 40
//   +TRACE               print each instruction as it retires
//   +RST_MID             release reset at i_clk's falling edge, for a netlist with delays
//   +CLK_HALF=<ns>       half-period of i_clk (default 5, i.e. 10 ns)
//   +CE_PERIOD=<n>       i_clk periods per CPU clock (default 2: i_ce always high). The
//                        core's i_ce rises twice per CPU clock, n/2 and n - n/2 apart
//                        (7 gives the Mega Drive's MCLK/7 pattern, 3 and 4). The bench's
//                        own counters advance only with i_ce, so every count it reports
//                        is in bus states and matches the default run.
//   +ROM_TOP=<hex>       end of the read-only window (default 7000; 0 = all RAM writable)
//   +RAM_TOP=<hex>       end of RAM (default 20000; 1000000 maps all 16 MB, 1 MB mirrored)
//   +PASS_PC=<hex>       also pass when the CPU fetches from this address (a program,
//                        such as the third-party MCL68 test, that ends in a loop)
// A taken branch to itself (Bcc.S * or Bcc.W *) can never leave, so it fails the run
// at once with its address: that is how MCL68 reports a failed check.
//   +STUCK_CONTINUE      triage: log each such branch, turn it into NOPs in memory and
//                        carry on, then fail at the end with the count
// Define PROGRAM_TB_NO_PEEK to run a design without the RTL hierarchy (a converted or
// synthesized netlist): the failure line then omits D7/D6/PC and +TRACE is ignored.
// Result line: "[PASS] <name> ..." or "[FAIL] <name> ..." (the latter also exits
// through $fatal, so vvp returns non-zero).
module mot_68000_program_tb;
    logic        clk;
    logic        rst_n;
    logic        dtack_n;
    logic [ 2:0] ipl_n;
    logic        berr_n;
    logic        br_n;
    logic        bgack_n;
    logic        vpa_n;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    tri   [15:0] dat;
    logic [ 2:0] fc;
    logic        bg_n;
    logic        e;
    logic        vma_n;
    wire         halt_n;                        // /HALT, with its pull-up. Not tri1: Questa loses
    pullup (halt_n);                            // that where it joins a netlist's plain inout
    logic        cpu_clk;
    logic        bus_oe_n;
    logic        rst_out_n;                     // The core's /RESET output

    localparam int MEM_WORDS = 524288;          // 1 MB (RAM is 128 KB unless +RAM_TOP)
    logic [15:0] mem [0:MEM_WORDS-1];

    string       hex_file;
    string       marks_file;
    string       test_name;
    int          max_cycles;
    int          waits;
    int          arb_period;
    logic        trace;
    int          cycles;
    int          as_states;
    logic        r_as_prev;
    logic        w_mapped;
    logic        w_rom;                         // Read-only window (writes fault)
    logic [23:0] w_badr;
    logic [23:0] rom_top;
    logic [24:0] ram_top;
    logic [23:0] pass_pc;
    logic        pass_pc_en;
    logic [23:0] prog_last, prog_prev;          // The last two program-read addresses
    logic [15:0] prog_last_word;                // ...and the word read at the last one
    logic        stuck_continue;
    int          stuck_hits;
    logic        w_iack;                        // Interrupt acknowledge (CPU space)
    logic        w_io;                          // Bench I/O window
    logic [15:0] w_io_rdat;
    logic [15:0] irq0_delay, irq1_delay;
    logic [ 2:0] irq0_level, irq1_level;
    logic        irq0_armed, irq1_armed;
    logic [15:0] irq0_cnt, irq1_cnt;
    logic [ 2:0] w_lvl0, w_lvl1;
    logic [ 7:0] irq_vector;                    // 0: autovector
    logic [15:0] rst_len, rst_len_cur, rst_count;
    logic        r_rst_prev;
    int          ce_period;                     // +CE_PERIOD
    int          ce_cnt;
    logic        ce;                            // The core's clock enable

    assign w_badr   = {adr, 1'b0};
    assign w_mapped = ({1'b0, w_badr} < ram_top);
    assign w_rom    = (w_badr < rom_top);
    assign w_iack   = !as_n && (fc == 3'b111);
    assign w_io     = (w_badr[23:5] == 19'h78000) && (fc != 3'b111);
    assign berr_n   = !(!as_n && !w_iack && !w_io && (!w_mapped || (w_rom && !rd_wr_n)));
    assign dtack_n  = !(!as_n && (!w_iack || irq_vector != 8'd0) && berr_n && (as_states >= 2 + 2*waits));
    assign vpa_n    = !(w_iack && irq_vector == 8'd0);
    assign w_io_rdat = (adr[4:1] == 4'd4) ? rst_len : (adr[4:1] == 4'd5) ? rst_count : 16'h0000;
    assign dat = (!as_n && rd_wr_n && w_iack && irq_vector != 8'd0) ? {8'h00, irq_vector}
               : (!as_n && rd_wr_n && !w_iack && (w_mapped || w_io))
               ? (w_io ? w_io_rdat : mem[adr[19:1]]) : 16'hzzzz;

    // Clock enable: high at phases 0 and ce_period/2 of every ce_period clocks.
    assign ce = (ce_cnt == 0) || (ce_cnt == ce_period / 2);
    always @(posedge clk) ce_cnt <= (ce_cnt >= ce_period - 1) ? 0 : ce_cnt + 1;

    // Timed interrupt requests; /IPL carries the higher raised level.
    assign w_lvl0 = (irq0_armed && irq0_cnt == 16'd0) ? irq0_level : 3'd0;
    assign w_lvl1 = (irq1_armed && irq1_cnt == 16'd0) ? irq1_level : 3'd0;
    assign ipl_n  = ~((w_lvl0 > w_lvl1) ? w_lvl0 : w_lvl1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            irq0_delay <= 16'd0; irq0_level <= 3'd0; irq0_armed <= 1'b0; irq0_cnt <= 16'd0;
            irq1_delay <= 16'd0; irq1_level <= 3'd0; irq1_armed <= 1'b0; irq1_cnt <= 16'd0;
            irq_vector <= 8'd0;
        end else if (ce) begin
            if (!as_n && !rd_wr_n && w_io && adr[4:1] == 4'd9 && !lds_n) irq_vector <= dat[7:0];
            if (irq0_armed && irq0_cnt != 16'd0) irq0_cnt <= irq0_cnt - 16'd1;
            if (irq1_armed && irq1_cnt != 16'd0) irq1_cnt <= irq1_cnt - 16'd1;
            if (w_iack && (w_lvl0 == adr[3:1])) irq0_armed <= 1'b0;
            if (w_iack && (w_lvl1 == adr[3:1])) irq1_armed <= 1'b0;
            if (!as_n && !rd_wr_n && w_io && !adr[4] && (!uds_n || !lds_n)) begin
                case (adr[3:1])
                    3'd0: irq0_delay <= dat;
                    3'd1: begin
                        irq0_level <= dat[2:0];
                        irq0_armed <= (dat[2:0] != 3'd0);
                        irq0_cnt   <= irq0_delay;
                    end
                    3'd2: irq1_delay <= dat;
                    3'd3: begin
                        irq1_level <= dat[2:0];
                        irq1_armed <= (dat[2:0] != 3'd0);
                        irq1_cnt   <= irq1_delay;
                    end
                    default: ;
                endcase
            end
        end
    end

    mot_68000 dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ), .i_ce ( ce ),
        .o_as_n     ( as_n     ), .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ), .o_lds_n    ( lds_n    ),
        .i_dtack_n  ( dtack_n  ), .o_adr      ( adr      ), .t_dat ( dat ),
        .o_fc       ( fc       ), .i_ipl_n    ( ipl_n    ),
        .i_berr_n   ( berr_n   ), .t_halt_n   ( halt_n   ),
        .i_br_n     ( br_n     ), .o_bg_n     ( bg_n     ), .i_bgack_n ( bgack_n ),
        .o_e        ( e        ), .o_vma_n    ( vma_n    ), .i_vpa_n   ( vpa_n   ),
        .o_clk      ( cpu_clk  ), .o_bus_oe_n ( bus_oe_n ), .o_rst_n   ( rst_out_n )
    );

    always_ff @(posedge clk) begin
        if (ce && !as_n && !rd_wr_n && w_mapped && !w_rom) begin
            if (!uds_n) mem[adr[19:1]][15:8] <= dat[15:8];
            if (!lds_n) mem[adr[19:1]][ 7:0] <= dat[ 7:0];
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)    as_states <= 0;
        else if (!ce)  as_states <= as_states;
        else if (as_n || (rd_wr_n && uds_n && lds_n)) as_states <= 0;   // or between TAS's halves
        else           as_states <= as_states + 1;
    end

    int          clk_half;
    initial begin
        if (!$value$plusargs("CLK_HALF=%d", clk_half)) clk_half = 5;
        clk = 1'b0;
        forever #(clk_half) clk = ~clk;
    end

    task automatic finish_fail(input string why);
`ifdef PROGRAM_TB_NO_PEEK
        $display("[FAIL] %s: %s (after %0d bus states)", test_name, why, cycles);
`else
        $display("[FAIL] %s: %s (after %0d bus states; test id D7=%h, D6=%h, PC=%h)",
                 test_name, why, cycles, dut.u_register_file.o_d[7],
                 dut.u_register_file.o_d[6], dut.u_program_counter.o_pc);
`endif
        $fatal(1, "[FAIL] %s", test_name);
    endtask

    // Result detection: the CPU reading vector 32 (TRAP #0) or 33 (TRAP #1) from the
    // table, i.e. a supervisor-data read at byte address $80 or $84.
    always @(posedge clk) if (ce) begin
        r_as_prev <= !as_n;
        if (rst_n && !as_n && !r_as_prev && rd_wr_n && fc == 3'b101) begin
            if (w_badr == 24'h000080) begin
                $display("[PASS] %s (%0d bus states = %0d CPU clocks)", test_name, cycles, cycles / 2);
                $finish;
            end
            if (w_badr == 24'h000084) finish_fail("TRAP #1 (a check failed)");
        end
    end

    // Pass at +PASS_PC, and fail on a taken branch to itself: Bcc.S * or Bcc.W *
    // (displacement word $FFFE) fetched again right after the word that follows it, which the
    // 68000 has always read by then. (Twice in a row is no branch: MOVE to SR or CCR reads the
    // next word again.)
    always @(posedge clk) if (ce) begin
        if (rst_n && !as_n && !r_as_prev && rd_wr_n && fc[1:0] == 2'b10) begin
            if (pass_pc_en && w_badr == pass_pc) begin
                if (stuck_hits != 0) finish_fail($sformatf("%0d checks branched to themselves", stuck_hits));
                $display("[PASS] %s (%0d bus states = %0d CPU clocks)", test_name, cycles, cycles / 2);
                $finish;
            end
            if (w_mapped && mem[adr[19:1]][15:12] == 4'h6 &&
                w_badr == prog_prev && prog_last == w_badr + 24'd2 &&
                (mem[adr[19:1]][7:0] == 8'hFE ||
                 (mem[adr[19:1]][7:0] == 8'h00 && prog_last_word == 16'hFFFE))) begin
                if (!stuck_continue)
                    finish_fail($sformatf("stuck: branch to itself at $%h", w_badr));
                $display("[STUCK] $%h", w_badr);
                stuck_hits = stuck_hits + 1;
                if (mem[adr[19:1]][7:0] == 8'h00) mem[adr[19:1] + 19'd1] = 16'h4E71;
                mem[adr[19:1]] = 16'h4E71;                                  // NOP
            end
            prog_prev      <= prog_last;
            prog_last      <= w_badr;
            prog_last_word <= w_mapped ? mem[adr[19:1]] : 16'h0000;
        end
    end

    always @(posedge clk) if (ce) begin
        if (rst_n) begin
            cycles <= cycles + 1;
            if (cycles >= max_cycles) finish_fail("cycle budget exhausted");
            if (halt_n === 1'b0) finish_fail("CPU halted (double bus fault)");
        end
    end

    // /RESET monitor: length (bus states) of the last pulse and the pulse count. The
    // RESET instruction makes no bus cycles while it drives /RESET.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rst_len     <= 16'd0;
            rst_len_cur <= 16'd0;
            rst_count   <= 16'd0;
            r_rst_prev  <= 1'b1;
        end else if (ce) begin
            r_rst_prev <= rst_out_n;
            if (!rst_out_n && r_rst_prev) begin
                rst_len_cur <= 16'd1;
                rst_count   <= rst_count + 16'd1;
            end else if (!rst_out_n) begin
                rst_len_cur <= rst_len_cur + 16'd1;
            end
            if (rst_out_n && !r_rst_prev) rst_len <= rst_len_cur;
            if (!rst_out_n && !as_n) finish_fail("bus cycle while /RESET is asserted");
        end
    end

`ifndef PROGRAM_TB_NO_PEEK
    always @(posedge clk) if (ce) begin
        if (trace && rst_n && dut.r_retire)
            $display("  %0d: PC %h  IR %h", cycles, dut.u_program_counter.o_pc, dut.w_ir_opcode);
    end
`endif

    // +BUSTRACE: every bus cycle as it starts (the state count, FC, R/W, address).
    logic bus_trace;
    always @(posedge clk) if (ce) begin
        if (bus_trace && rst_n && !as_n && !r_as_prev)
            $display("  %0d: bus FC=%b %s $%h", cycles, fc, rd_wr_n ? "R" : "W", w_badr);
    end

    // +MARKS=<file>: a write to the mark register ($F00010) logs the state count at the
    // start of its bus cycle, one per line (sw/timing_regression.py measures with these).
    integer marks_fd;
    always @(posedge clk) if (ce) begin
        if (marks_fd != 0 && rst_n && !as_n && !r_as_prev && !rd_wr_n && w_io && adr[4:1] == 4'd8) begin
            $fwrite(marks_fd, "%0d\n", cycles);
            $fflush(marks_fd);
        end
    end

    // +COMMITS=<file>: each instruction as it starts (the state count at its retire, and
    // the address of its opcode). An instruction's time is the gap to the next one's.
    // It peeks into the RTL, so like the other peeks it is compiled out for a netlist.
    integer commits_fd;
`ifndef PROGRAM_TB_NO_PEEK
    always @(posedge clk) if (ce) begin
        if (commits_fd != 0 && rst_n && dut.r_retire)
            $fwrite(commits_fd, "%0d %0d\n", cycles, dut.w_fc_next_pc - 32'd2 * {29'd0, dut.w_fc_instruction_words});
    end
`endif

    // +BERRS=<file>: the state count at S7 of each bus cycle that ended in /BERR.
    integer berrs_fd;
    logic   r_berr_seen;
    always @(posedge clk) if (ce) begin
        r_berr_seen <= !as_n && (r_berr_seen || !berr_n);
        if (berrs_fd != 0 && rst_n && as_n && r_berr_seen) $fwrite(berrs_fd, "%0d\n", cycles);
    end

    // One enabled clock edge (one bus state).
    task automatic tick();
        do @(posedge clk); while (!ce);
    endtask

    // Optional bus-arbitration noise: another master takes the bus for 40 bus states.
    initial begin
        br_n = 1'b1;
        bgack_n = 1'b1;
        @(posedge rst_n);
        if (arb_period > 0) forever begin
            repeat (arb_period) tick();
            br_n <= 1'b0;
            do tick(); while (!(!bg_n && as_n && bus_oe_n));
            bgack_n <= 1'b0;
            br_n    <= 1'b1;
            repeat (40) tick();
            bgack_n <= 1'b1;
        end
    end

    initial begin
        if (!$value$plusargs("HEX=%s", hex_file)) $fatal(1, "no +HEX=<file> given");
        if (!$value$plusargs("TEST_NAME=%s", test_name)) test_name = hex_file;
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 4000000;
        if (!$value$plusargs("WAITS=%d", waits)) waits = 0;
        if (!$value$plusargs("ARB=%d", arb_period)) arb_period = 0;
        if (!$value$plusargs("CE_PERIOD=%d", ce_period)) ce_period = 2;
        if (ce_period < 2) $fatal(1, "+CE_PERIOD must be at least 2");
        ce_cnt = 0;
        trace = $test$plusargs("TRACE");
        bus_trace = $test$plusargs("BUSTRACE");
        marks_fd = 0;
        if ($value$plusargs("MARKS=%s", marks_file)) marks_fd = $fopen(marks_file, "w");
        commits_fd = 0;
        if ($value$plusargs("COMMITS=%s", marks_file)) commits_fd = $fopen(marks_file, "w");
        berrs_fd = 0;
        if ($value$plusargs("BERRS=%s", marks_file)) berrs_fd = $fopen(marks_file, "w");
        if (!$value$plusargs("ROM_TOP=%h", rom_top)) rom_top = 24'h007000;
        if (!$value$plusargs("RAM_TOP=%h", ram_top)) ram_top = 25'h0020000;
        pass_pc_en = $value$plusargs("PASS_PC=%h", pass_pc);
        prog_last = 24'hFFFFFF;
        prog_prev = 24'hFFFFFF;
        prog_last_word = 16'h0000;
        stuck_continue = $test$plusargs("STUCK_CONTINUE");
        stuck_hits = 0;
        cycles = 0;
        r_as_prev = 1'b0;
        rst_n = 1'b0;
        for (int i = 0; i < MEM_WORDS; i++) mem[i] = 16'h4AFC;   // ILLEGAL
        $readmemh(hex_file, mem);
        repeat (4) @(posedge clk);
        if ($test$plusargs("RST_MID")) @(negedge clk);
        rst_n = 1'b1;
    end
endmodule : mot_68000_program_tb
`default_nettype wire
