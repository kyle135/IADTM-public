// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_fp_compare_tb.sv
// Module:  mips32_1_fp_compare_tb
// Random programs of FP compares on the core with FP_CMP_STAGE = 0 and 1: both must make the
// same stores in the same order. C.cond.S, ABS.S and NEG.S meet NaNs of both kinds, zeros and
// infinities, with the Invalid trap on and off; BC1F/BC1T, MOVF/MOVT, CFC1, moves and
// arithmetic use what they leave, some in the next clock, and CP1 is unusable at times.
// Each program starts with branches 0 to 2 instructions behind the C.cond.S or CTC1 that sets
// their condition, whose outcome the bench knows: both cores must take the new condition.
// With FP_CMP_STAGE = 1 the core also reads the FPR of an MFC1, MFHC1 or SWC1 before the
// instruction ahead of it has written it, and reads it again when that wrote the same pair: one
// program step in seven is such a couple, with every kind of FPR write and Status.FR both ways.
// ROUND, TRUNC, CEIL and FLOOR.W.S take their rounding mode from a register then.
// Interrupts come at random, most of them on one of the three, which finishes first, or on
// an MFC1.
//   +SEED=n picks the first program (PROGRAMS of them run)
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_fp_compare_env #(parameter bit PIPE = 1'b0) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         irq_en,
    input  wire [31:0]  rom [0:16383]
);
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic        irq = 1'b0;
    logic [63:0] stores [$];                    // {address, data} in program order
    int          irqs = 0, checks = 0, on_compare = 0, in_a_row = 0, again = 0;
    // One of the three in EX
    wire compare = u_dut.ex_valid && u_dut.u_coprocessor_1.fp_cls_op;
    logic compare_left = 1'b0;
    // An interrupt at random, most often with one of them in EX; lowered once taken
    always @(posedge clk) begin
        compare_left <= rst_n && compare && !u_dut.ex_hold && !u_dut.exception_req;
        if (rst_n && compare_left && compare) in_a_row <= in_a_row + 1;
        if (rst_n && compare && !u_dut.ex_hold && u_dut.cp0_interrupt_pending) on_compare <= on_compare + 1;
        if (rst_n && u_dut.cp1_rd_wait) again <= again + 1;
        if (!rst_n) irq <= 1'b0;
        else if (u_dut.exception_req) begin
            if (u_dut.exc_int) begin irq <= 1'b0; irqs <= irqs + 1; end
            if ((u_dut.exc_code == 5'd15) && compare) checks <= checks + 1;
        end
        else if (irq_en && ($urandom_range((compare || u_dut.ex_cp1_mfc) ? 15 : 199) == 0)) irq <= 1'b1;
    end

    // Instruction ROM: 64 KB, at every 64 KB of the address space. Seven lines of eight answer
    // the line port, as an I-cache does, so that a compare can follow another
    // in the next clock.
    logic         line_req, line_cacheable, line_hit = 1'b0;
    logic [31:0]  line_addr;
    logic [127:0] line_data = '0;
    always @(posedge clk) begin
        line_hit <= line_req && line_cacheable && ($urandom_range(7) != 0);
        for (int k = 0; k < 4; k++) line_data[32*k +: 32] <= rom[{line_addr[15:4], 2'(k)}];
    end
    logic        iph = 1'b0;
    logic [31:0] iadr = '0;
    always @(posedge clk) begin iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR; end

    // Data memory: 64 words, at every 256 bytes, one wait state on every other access
    logic        dph = 1'b0, dwr = 1'b0, dwait = 1'b0;
    logic [31:0] dadr = '0;
    logic [31:0] dmem [0:63];
    wire         d_HREADY = !(dph && dwait);
    always @(posedge clk) begin
        if (!rst_n) begin
            dph <= 1'b0; dwait <= 1'b0;
            for (int i = 0; i < 64; i++) dmem[i] <= 32'(i) * 32'h9E37_79B9;
        end
        else if (d_HREADY) begin
            if (dph && dwr) begin
                dmem[dadr[7:2]] <= d_HWDATA;
                stores.push_back({dadr, d_HWDATA});
            end
            dph <= d_HSEL && d_HTRANS[1]; dwr <= d_HWRITE; dadr <= d_HADDR;
            dwait <= d_HADDR[2];
        end
        else dwait <= 1'b0;
    end
    // The end mark: 0x600D600D to 0xA000_00FC
    wire ended = dph && dwr && d_HREADY && (dadr == 32'h0000_00FC) && (d_HWDATA == 32'h600D_600D);

    mips32_1 #(.A(32), .D(32), .O(5), .FPU_ENABLE(1'b1), .LINE_PORT(1'b1), .MULTIPLY_PIPE(1'b1), .ADDRESS_PIPE(1'b1), .TLB_WRITE_PIPE(1'b1), .FAST_ADD(1'b1), .FP_CMP_STAGE(PIPE)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA),
        .i_HRDATA(iph ? rom[iadr[15:2]] : 32'h0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(),
        .d_HRDATA((dph && d_HREADY) ? dmem[dadr[7:2]] : 32'hDEAD_BEEF), .d_HREADY(d_HREADY), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(),
        .perf_ext(4'h0), .hw_irq({5'b0, irq}), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(line_req), .o_iline_addr(line_addr), .o_iline_cacheable(line_cacheable), .i_iline_hit(line_hit), .i_iline_data(line_data),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());
endmodule

module mips32_1_fp_compare_tb;
    localparam int PROGRAMS = 40;               // programs per run
    localparam int LENGTH   = 2000;             // random instructions in each

    logic         clk = 1'b0, rst_n = 1'b0, irq_en = 1'b0;
    logic [31:0]  rom [0:16383];
    logic [63:0]  known [$];                    // the first stores of a program: {address, data}
    always #5 clk = ~clk;

    mips32_1_fp_compare_env #(.PIPE(1'b0)) u_one (.clk, .rst_n, .irq_en, .rom);
    mips32_1_fp_compare_env #(.PIPE(1'b1)) u_two (.clk, .rst_n, .irq_en, .rom);

    int pc;                                     // next ROM word
    function automatic logic [31:0] r_type(input logic [5:0] op, input int rs, rt, rd, input logic [5:0] fn);
        return {op, 5'(rs), 5'(rt), 5'(rd), 5'd0, fn};
    endfunction
    function automatic logic [31:0] i_type(input logic [5:0] op, input int rs, rt, input logic [15:0] im);
        return {op, 5'(rs), 5'(rt), im};
    endfunction
    function automatic logic [31:0] cp0(input bit write, input int rt, rd, sel);
        return {6'h10, write ? 5'h04 : 5'h00, 5'(rt), 5'(rd), 8'd0, 3'(sel)};
    endfunction
    task automatic put(input logic [31:0] w); rom[pc] = w; pc++; endtask
    task automatic li(input int rt, input logic [31:0] v);
        put(i_type(6'h0F, 0, rt, v[31:16])); put(i_type(6'h0D, rt, rt, v[15:0]));
    endtask

    task automatic note(input int rt); put(i_type(6'h2B, 16, rt, 16'(4 * $urandom_range(15)))); endtask
    function automatic logic [31:0] fp(input int ft, fs, fd, input logic [5:0] fn);
        return {6'h11, 5'h10, 5'(ft), 5'(fs), 5'(fd), fn};
    endfunction
    function automatic logic [31:0] cp1(input int rs, rt, fs); return {6'h11, 5'(rs), 5'(rt), 5'(fs), 11'd0}; endfunction
    function automatic logic [31:0] value();
        logic [31:0] v [12] = '{32'h0, 32'h8000_0000, 32'h3F80_0000, 32'hBF80_0000, 32'h7F80_0000, 32'hFF80_0000,
                                32'h7FBF_FFFF, 32'hFFBF_0001, 32'h7FC0_0000, 32'hFFFF_FFFF, 32'h0000_0001, 32'h7F7F_FFFF};
        return $urandom_range(3) ? v[$urandom_range(11)] : $urandom();
    endfunction

    // An FPR write and, right behind it, a read of the same pair (or, now and then, of another)
    task automatic read_behind(input int g);
        int s = $urandom_range(7), d = $urandom_range(7);
        int r = ($urandom_range(3) == 0) ? $urandom_range(7) : (d ^ $urandom_range(1));
        int m = 4 * $urandom_range(15);
        logic [31:0] status = 32'h2000_0401 | (32'($urandom_range(1)) << 26);
        li(g, value()); li(25, status);
        case ($urandom_range(8))
            0:       put(cp1(4, g, d));                                                   // MTC1
            1:       put(cp1(7, g, d));                                                   // MTHC1
            2:       put(i_type(6'h31, 16, d, 16'(m)));                                   // LWC1
            3:       put(fp($urandom_range(7), s, d, 6'($urandom_range(2))));             // ADD, SUB, MUL.S
            4:       put(fp(0, s, d, 6'(12 + $urandom_range(3))));                        // ROUND ... FLOOR.W.S
            5:       put(fp(0, s, d, 6'(5 + $urandom_range(2))));                         // ABS, MOV, NEG.S
            6:       put(fp(4 * $urandom_range(7) + $urandom_range(1), s, d, 6'h11));     // MOVF.S, MOVT.S
            7:       put(fp(g, s, d, 6'(6'h12 + $urandom_range(1))));                     // MOVZ.S, MOVN.S
            default: put(cp0(1'b1, 25, 12, 0));                                           // MTC0 Status: FR
        endcase
        case ($urandom_range(3))
            0, 1:    begin put(cp1($urandom_range(1) ? 3 : 0, g, r)); note(g); end        // MFHC1, MFC1
            2:       put(i_type(6'h39, 16, r, 16'(4 * $urandom_range(15))));              // SWC1
            default: begin                                                                // two reads
                         put(cp1(0, g, r)); put(cp1(0, 24, d)); note(g); note(24);
                     end
        endcase
    endtask

    task automatic one();
        int s = $urandom_range(7), t = $urandom_range(7), d = $urandom_range(7), g = $urandom_range(7) + 8;
        case ($urandom_range(23))
            0, 1, 2, 3, 4, 5: put(fp(t, s, 4 * $urandom_range(7), 6'(48 + $urandom_range(15))));  // C.cond.S
            6:       put(fp(0, s, d, 6'h05));                                             // ABS.S
            7:       put(fp(0, s, d, 6'h07));                                             // NEG.S
            8, 9:    begin                                                                // BC1F, BC1T over n words
                         int n = $urandom_range(3);
                         put({6'h11, 5'h08, 3'($urandom_range(7)), 1'b0, 1'($urandom_range(1)), 16'(n + 1)});
                         put($urandom_range(1) ? i_type(6'h09, g, g, 16'd1) : fp(t, s, 0, 6'h32));
                         for (int i = 0; i < n; i++) put(i_type(6'h0E, g, g, 16'(i + 5)));
                     end
            20, 21, 22: read_behind(g);
            23:      put(fp(0, s, d, 6'(12 + $urandom_range(3))));                        // ROUND, TRUNC, CEIL, FLOOR.W.S
            10:      put(fp(4 * $urandom_range(7) + $urandom_range(1), s, d, 6'h11));     // MOVF.S, MOVT.S
            11, 12:  begin put(cp1(2, g, 31)); note(g); end                               // CFC1 FCSR
            13:      begin li(g, 32'($urandom_range(31)) << 7); put(cp1(6, g, 31)); end   // CTC1 FCSR: Enables
            14, 15:  begin li(g, value()); put(cp1(4, g, d)); end                         // MTC1
            16:      begin put(cp1(0, g, s)); note(g); end                                // MFC1
            17:      put(i_type($urandom_range(2) ? 6'h39 : 6'h31, 16, s, 16'(4 * $urandom_range(15))));  // SWC1, LWC1
            18:      put(fp(t, s, d, $urandom_range(1) ? 6'h00 : 6'h24));                 // ADD.S, CVT.W.S
            default: if ($urandom_range(7) == 0) begin                                    // CP1 off, for a few of them
                         li(25, 32'h0000_0401); put(cp0(1'b1, 25, 12, 0)); put(32'h0); put(32'h0); put(32'h0);
                         put(fp(t, s, 0, 6'h38)); put(fp(0, s, d, 6'h07));
                         li(25, 32'h2000_0401); put(cp0(1'b1, 25, 12, 0)); put(32'h0); put(32'h0); put(32'h0);
                     end else put(fp(0, s, d, 6'h06));                                    // MOV.S
        endcase
    endtask

    task automatic branches();                  // FCC[cc] becomes v, and a branch tests it
        for (int gap = 0; gap < 3; gap++) for (int v = 0; v < 2; v++) for (int tf = 0; tf < 2; tf++) for (int c = 0; c < 2; c++) begin
            int cc = $urandom_range(7);
            logic [31:0] fcc = (cc == 0) ? 32'h0080_0000 : 32'h0100_0000 << cc;
            li(8, 32'h3F80_0000); put(cp1(4, 8, 1)); li(8, 32'h4000_0000); put(cp1(4, 8, 2));
            li(8, v ? 32'h0 : 32'hFE80_0000); put(cp1(6, 8, 31));                         // all FCC = !v
            li(9, v ? fcc : 32'h0); put(i_type(6'h09, 0, 10, 16'd0)); put(32'h0); put(32'h0);
            put(c ? cp1(6, 9, 31) : fp(v ? 1 : 2, 1, 4 * cc, 6'h32));                     // CTC1, C.EQ.S
            for (int i = 0; i < gap; i++) put(i_type(6'h09, 11, 11, 16'd1));
            put({6'h11, 5'h08, 3'(cc), 1'b0, 1'(tf), 16'd2}); put(32'h0);                 // BC1F, BC1T
            put(i_type(6'h09, 0, 10, 16'd1));                                             // not taken
            put(i_type(6'h2B, 16, 10, 16'd80));
            known.push_back({32'h50, 32'(v != tf)});
        end
    endtask

    task automatic handler(input int at);       // Notes Cause and EPC and skips the instruction, unless interrupted
        pc = at;
        put(cp0(1'b0, 27, 13, 0)); put(i_type(6'h0C, 27, 27, 16'h007C));   // ExcCode
        put(i_type(6'h04, 27, 0, 16'd13)); put(cp0(1'b0, 26, 14, 0));
        put(i_type(6'h2B, 16, 27, 16'd68)); put(i_type(6'h2B, 16, 26, 16'd72));
        put(i_type(6'h09, 26, 26, 16'd4)); put(i_type(6'h0E, 27, 27, 16'd44));
        put(i_type(6'h04, 27, 0, 16'd5)); put(32'h0);           // CpU: CP1 is off
        put(cp1(2, 27, 31)); put(i_type(6'h2B, 16, 27, 16'd76));
        put(i_type(6'h0C, 27, 27, 16'h0F80)); put(cp1(6, 27, 31));          // FCSR, less Cause
        put(cp0(1'b1, 26, 14, 0)); put(32'h0); put(32'h0); put(32'h0);
        put(32'h4200_0018);                     // ERET
    endtask

    task automatic build();
        logic [31:0] ebase = 32'h8000_F000;
        for (int i = 0; i < 16384; i++) rom[i] = 32'h0;
        handler(int'(ebase[15:2]));                             // TLB refill
        handler(int'(ebase[15:2]) + 'h60);                      // general
        pc = 0;
        li(8, 32'h9FC0_0010); put(32'h0100_0008); put(32'h0);  // JR to kseg0, which is cacheable
        put(32'h0);
        li(16, 32'hA000_0000);                                  // data memory, kseg1
        li(26, ebase); put(cp0(1'b1, 26, 15, 1));
        for (int i = 8; i < 16; i++) li(i, 32'h0);
        li(26, 32'h2000_0401); put(cp0(1'b1, 26, 12, 0));       // Status: CU1, BEV = 0, IM2, IE
        put(32'h0); put(32'h0); put(32'h0);
        branches();
        for (int i = 0; i < 8; i++) begin li(8, value()); put(cp1(4, 8, i)); end
        for (int i = 0; i < LENGTH; i++) one();
        li(8, 32'h600D_600D); put(i_type(6'h2B, 16, 8, 16'd252));
        put(32'h1000_FFFF); put(32'h0);
        assert (pc < 'h3C00) else $fatal(1, "the program runs into the handlers");
    endtask

    int  errors = 0, seed = 1, total = 0;
    bit  end_one, end_two;
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        process::self().srandom(seed);
        for (int p = 0; (p < PROGRAMS) && (errors == 0); p++) begin
            known.delete(); build();
            rst_n = 1'b0; irq_en = 1'b0; end_one = 1'b0; end_two = 1'b0;
            repeat (5) @(negedge clk);
            u_one.stores.delete(); u_two.stores.delete();
            rst_n = 1'b1;
            for (int i = 0; !(end_one && end_two) && (errors == 0); i++) begin
                @(negedge clk);
                irq_en = (i > 200);
                end_one |= u_one.ended; end_two |= u_two.ended;
                if (i == 200_000) begin errors++; $display("[FAIL] program %0d does not end", p); end
            end
            repeat (3) @(negedge clk);
            foreach (known[i]) if ((errors == 0) && ((u_one.stores[i] != known[i]) || (u_two.stores[i] != known[i]))) begin
                errors++;
                $display("[FAIL] program %0d: branch %0d (gap %0d, FCC to %0d, BC1%s after %s): %0d and %0d, not taken is %0d", p, i, i / 8,
                         (i / 4) % 2, ((i / 2) % 2) ? "T" : "F", (i % 2) ? "CTC1" : "C.EQ.S", u_one.stores[i][31:0], u_two.stores[i][31:0], known[i][31:0]);
            end
            total += u_one.stores.size();
            if (u_one.stores.size() != u_two.stores.size()) begin
                errors++; $display("[FAIL] program %0d: %0d and %0d stores", p, u_one.stores.size(), u_two.stores.size());
            end
            foreach (u_one.stores[i]) if ((i < u_two.stores.size()) && (u_one.stores[i] != u_two.stores[i])) begin
                errors++;
                $display("[FAIL] program %0d: store %0d is %h to %h, and %h to %h", p, i, u_one.stores[i][31:0],
                         u_one.stores[i][63:32], u_two.stores[i][31:0], u_two.stores[i][63:32]);
                break;                                          // the rest follow from it
            end
        end
        $display("%0d stores alike; FP exceptions on a compare %0d and %0d; interrupts %0d and %0d, pending on a compare %0d and %0d; compares in a row %0d and %0d; FPRs read again %0d and %0d", total,
                 u_one.checks, u_two.checks, u_one.irqs, u_two.irqs, u_one.on_compare, u_two.on_compare, u_one.in_a_row, u_two.in_a_row, u_one.again, u_two.again);
        if ((errors == 0) && ((u_two.checks < 100) || (u_two.on_compare < 100) || (u_two.in_a_row < 100) || (u_two.again < 100))) begin
            errors++; $display("[FAIL] too few exceptions, interrupts pending on a compare, compares in a row or FPRs read again");
        end
        if (errors == 0) $display("SIMULATION PASS");
        else $fatal(1, "SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
