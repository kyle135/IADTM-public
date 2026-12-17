// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Exhaustive regression for mot_68000_bcd: every destination/source byte pair and X
// value for ABCD and SBCD, and every byte and X value for NBCD (262,656 cases),
// against the 68000's BCD datapath (binary add/subtract plus per-digit correction),
// invalid (non-BCD) inputs included. Checks the result, C (= X), and the "undefined"
// N and V. Until 2026-12-10 the reference was Musashi's algorithm, which differs from
// the chip on invalid digits and in V; the SingleStepTests vectors (step_check) are
// the independent check of this model.
module mot_68000_bcd_tb;
    logic [1:0] op;
    logic [7:0] dst, src;
    logic       x;
    logic [7:0] res;
    logic       c, v, n;
    int         errors, checks;

    mot_68000_bcd dut (.i_op(op), .i_dst(dst), .i_src(src), .i_x(x),
                       .o_res(res), .o_c(c), .o_v(v), .o_n(n));

    task automatic check(input logic [1:0] o, input logic [7:0] d, input logic [7:0] s,
                         input logic xi);
        int unsigned r, vv;
        logic [7:0] er;
        logic       ec, ev, en;
        // The 68000's datapath (as MAME's microcoded core has it, and the
        // SingleStepTests/m68000 vectors confirm: make step_check): a binary add or
        // subtract, corrected by 6 per digit that carried (borrowed) in binary or
        // overflowed in decimal. V = the correction turned bit 7 on (add) / off
        // (subtract); N = bit 7. NBCD is SBCD from 0.
        begin
            int unsigned dd, ss, bin, cr, fin, bc, dc;
            dd = (o == 2'b10) ? 0 : d;
            ss = (o == 2'b10) ? d : s;
            if (o == 2'b00) begin
                bin = dd + ss + xi;                                   // 9-bit sum
                bc  = ((dd & ss) | (~bin & (dd | ss))) & 32'h88;      // binary carries out of bits 3, 7
                dc  = (((bin + 32'h66) ^ bin) & 32'h110) >> 1;        // decimal carries
                cr  = (bc | dc) - ((bc | dc) >> 2);                   // 6 per carrying digit
                fin = (bin + cr) & 32'hff;
                ec  = bc[7] | (bin[7] & ~fin[7]) | dc[7];
                ev  = ~bin[7] & fin[7];
            end else begin
                bin = (dd - ss - xi) & 32'hff;
                bc  = ((~dd & ss) | (bin & ~(dd ^ ss))) & 32'h88;     // binary borrows out of bits 3, 7
                cr  = bc - (bc >> 2);
                fin = (bin - cr) & 32'hff;
                ec  = bc[7] | (~bin[7] & fin[7]);
                ev  = bin[7] & ~fin[7];
            end
            er = fin[7:0];
            en = fin[7];
        end
        op = o; dst = d; src = s; x = xi;
        #1;
        checks++;
        if (res !== er || c !== ec || v !== ev || n !== en) begin
            errors++;
            if (errors <= 10)
                $display("MISMATCH op %0d dst %h src %h x %b: got %h c%b v%b n%b, expected %h c%b v%b n%b",
                         o, d, s, xi, res, c, v, n, er, ec, ev, en);
        end
    endtask

    initial begin
        errors = 0; checks = 0;
        for (int o = 0; o < 2; o++)
            for (int d = 0; d < 256; d++)
                for (int s = 0; s < 256; s++)
                    for (int xi = 0; xi < 2; xi++)
                        check(2'(o), 8'(d), 8'(s), 1'(xi));
        for (int d = 0; d < 256; d++)
            for (int xi = 0; xi < 2; xi++)
                check(2'b10, 8'(d), 8'h00, 1'(xi));
        if (errors != 0) $fatal(1, "[mot_68000_bcd_tb] %0d of %0d cases failed", errors, checks);
        $display("[mot_68000_bcd_tb] PASS: ABCD/SBCD/NBCD match the 68000 datapath model in all %0d cases (result, C/X, N, V)", checks);
        $finish;
    end
endmodule : mot_68000_bcd_tb
`default_nettype wire
