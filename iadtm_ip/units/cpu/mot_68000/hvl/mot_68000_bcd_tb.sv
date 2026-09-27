`timescale 1ns/1ps
`default_nettype none
// Exhaustive regression for mot_68000_bcd: every destination/source byte pair and X
// value for ABCD and SBCD, and every byte and X value for NBCD (262,656 cases),
// against a transcription of the Musashi 68000 core's algorithms in 32-bit unsigned
// arithmetic -- the same arithmetic Musashi uses, so invalid (non-BCD) inputs are
// compared too. Checks the result, C (= X), and the "undefined" N and V.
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
        case (o)
            2'b00: begin                                  // ABCD (Musashi m68k_op_abcd_8_rr)
                r  = (s & 32'h0f) + (d & 32'h0f) + xi;
                vv = ~r;
                if (r > 9) r += 6;
                r += (s & 32'hf0) + (d & 32'hf0);
                ec = (r > 32'h99);
                if (ec) r -= 32'ha0;
                vv &= r;
                ev = vv[7]; en = r[7]; er = r[7:0];
            end
            2'b01: begin                                  // SBCD (Musashi m68k_op_sbcd_8_rr)
                r  = (d & 32'h0f) - (s & 32'h0f) - xi;
                vv = r;
                if (r > 9) r -= 6;
                r += (d & 32'hf0) - (s & 32'hf0);
                ec = (r > 32'h99);
                if (ec) r += 32'ha0;
                vv &= ~r;
                ev = vv[7]; en = r[7]; er = r[7:0];
            end
            default: begin                                // NBCD (Musashi m68k_op_nbcd_8_d)
                r = (32'h9a - d - xi) & 32'hff;
                if (r != 32'h9a) begin
                    vv = ~r;
                    if ((r & 32'h0f) == 32'ha) r = (r & 32'hf0) + 32'h10;
                    r &= 32'hff;
                    vv &= r;
                    ec = 1'b1; ev = vv[7]; er = r[7:0];
                end else begin
                    ec = 1'b0; ev = 1'b0; er = 8'h00;
                end
                en = r[7];
            end
        endcase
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
        $display("[mot_68000_bcd_tb] PASS: ABCD/SBCD/NBCD match the Musashi reference in all %0d cases (result, C/X, N, V)", checks);
        $finish;
    end
endmodule : mot_68000_bcd_tb
`default_nettype wire
