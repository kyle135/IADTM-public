//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_alu_tb.sv
//  Module:      ricoh_5a22_alu_tb
//  Description:
//      Self-checking ALU testbench. 8-bit operation is checked exhaustively for
//      every operand pair, carry-in, and decimal setting; 16-bit operation is
//      checked on random vectors. ADC/SBC are checked against a nibble-ripple
//      reference written independently of the DUT's digit loop.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_alu_tb;

`include "ricoh_5a22_defs.svh"

    logic [3:0]  op;
    logic [15:0] a, b;
    logic        cin, dec, wide;
    logic [15:0] y;
    logic        n, v, z, c;

    int          fails;
    int          checks;

    ricoh_5a22_alu dut (
        .i_op(op), .i_a(a), .i_b(b), .i_c(cin), .i_d(dec), .i_wide(wide),
        .o_y(y), .o_n(n), .o_v(v), .o_z(z), .o_c(c)
    );

    // Reference ADC/SBC. Returns {c, v, y[15:0]}.
    function automatic logic [17:0] ref_addsub(input int ra, input int rb, input bit rc,
                                               input bit rd, input bit rsub, input bit rwide);
        int  r, data, nd, mask, sgn, thr, top;
        bit  cf, vf;
        data = rsub ? ((~rb) & (rwide ? 32'hFFFF : 32'h00FF)) : rb;
        mask = rwide ? 32'hFFFF : 32'h00FF;
        sgn  = rwide ? 32'h8000 : 32'h0080;
        nd   = rwide ? 4 : 2;
        if (!rd) begin
            r  = ra + data + int'(rc);
            vf = ((~(ra ^ data)) & (ra ^ r) & sgn) != 0;
            cf = r > mask;
        end
        else begin
            r  = (ra & 15) + (data & 15) + int'(rc);
            if (rsub) begin if (r <= 15) r = r - 6; end
            else      begin if (r > 9)   r = r + 6; end
            cf = r > 15;
            vf = 1'b0;
            for (int k = 1; k < nd; k++) begin
                top = k * 4;
                r = (ra & (15 << top)) + (data & (15 << top)) + (int'(cf) << top) + (r & ((1 << top) - 1));
                if (k == nd - 1) vf = ((~(ra ^ data)) & (ra ^ r) & sgn) != 0;
                thr = (1 << (top + 4)) - 1;
                if (rsub) begin if (r <= thr) r = r - (6 << top); end
                else begin
                    if (r > ((9 << top) | ((1 << top) - 1))) r = r + (6 << top);
                end
                cf = r > thr;
            end
        end
        return {cf, vf, 16'(r & mask)};
    endfunction

    task automatic fail(input string what);
        fails = fails + 1;
        if (fails <= 20)
            $display("FAIL %s: op=%0d a=%04h b=%04h c=%0d d=%0d w=%0d -> y=%04h n=%0d v=%0d z=%0d c=%0d",
                     what, op, a, b, cin, dec, wide, y, n, v, z, c);
    endtask

    task automatic check_addsub(input bit rsub);
        logic [17:0] r;
        r = ref_addsub(int'(a), int'(b), cin, dec, rsub, wide);
        checks = checks + 1;
        #1;
        if (y !== r[15:0] || c !== r[17] || v !== r[16]) fail(rsub ? "SBC" : "ADC");
        if (z !== (r[15:0] == 16'h0000)) fail("ADC/SBC Z");
        if (n !== (wide ? r[15] : r[7])) fail("ADC/SBC N");
    endtask

    // Non-add/sub operations, expected values from plain expressions.
    task automatic check_other(input logic [3:0] o);
        logic [15:0] m, s, am, bm, ey;
        bit          ec, ev, en, ez;
        bit          chk_c, chk_v, chk_n;
        m  = wide ? 16'hFFFF : 16'h00FF;
        s  = wide ? 16'h8000 : 16'h0080;
        am = a & m;
        bm = b & m;
        ec = 1'b0; ev = 1'b0;
        chk_c = 1'b0; chk_v = 1'b0; chk_n = 1'b1;
        case (o)
            ALU_AND: ey = am & bm;
            ALU_ORA: ey = am | bm;
            ALU_EOR: ey = am ^ bm;
            ALU_ASL: begin ey = (bm << 1) & m;                       ec = |(bm & s); chk_c = 1'b1; end
            ALU_LSR: begin ey = bm >> 1;                             ec = bm[0];     chk_c = 1'b1; end
            ALU_ROL: begin ey = ((bm << 1) | 16'(cin)) & m;          ec = |(bm & s); chk_c = 1'b1; end
            ALU_ROR: begin ey = (bm >> 1) | (cin ? s : 16'h0000);    ec = bm[0];     chk_c = 1'b1; end
            ALU_INC: ey = (bm + 16'd1) & m;
            ALU_DEC: ey = (bm - 16'd1) & m;
            ALU_CMP: begin ey = (am - bm) & m; ec = (am >= bm); chk_c = 1'b1; end
            ALU_BIT: begin ey = am & bm; ev = |(bm & (s >> 1)); chk_v = 1'b1; end
            ALU_TSB: begin ey = am | bm; chk_n = 1'b0; end
            ALU_TRB: begin ey = ~am & bm; chk_n = 1'b0; end
            default: ey = bm;
        endcase
        en = (o == ALU_BIT) ? |(bm & s) : |(ey & s);
        ez = (o == ALU_BIT) ? ((am & bm) == 16'h0000) :
             (o == ALU_TSB || o == ALU_TRB) ? ((am & bm) == 16'h0000) : (ey == 16'h0000);
        op = o;
        #1;
        checks = checks + 1;
        if (y !== ey) fail("other Y");
        if (z !== ez) fail("other Z");
        if (chk_n && n !== en) fail("other N");
        if (chk_c && c !== ec) fail("other C");
        if (chk_v && v !== ev) fail("other V");
    endtask

    initial begin
        fails  = 0;
        checks = 0;
        op = ALU_ADC; a = '0; b = '0; cin = 1'b0; dec = 1'b0; wide = 1'b0;

        // 8-bit exhaustive ADC/SBC (binary and decimal)
        wide = 1'b0;
        for (int ia = 0; ia < 256; ia++) begin
            for (int ib = 0; ib < 256; ib++) begin
                a = 16'(ia);
                b = 16'(ib);
                for (int ic = 0; ic < 2; ic++) begin
                    cin = ic[0];
                    for (int id = 0; id < 2; id++) begin
                        dec = id[0];
                        op = ALU_ADC; check_addsub(1'b0);
                        op = ALU_SBC; check_addsub(1'b1);
                    end
                end
            end
        end

        // 16-bit random ADC/SBC
        wide = 1'b1;
        for (int i = 0; i < 100000; i++) begin
            a   = 16'($urandom);
            b   = 16'($urandom);
            cin = 1'($urandom);
            dec = 1'($urandom);
            op = ALU_ADC; check_addsub(1'b0);
            op = ALU_SBC; check_addsub(1'b1);
        end
        // 16-bit BCD-valid operands exercise every digit carry path
        for (int i = 0; i < 20000; i++) begin
            a   = {4'($urandom_range(9)), 4'($urandom_range(9)), 4'($urandom_range(9)), 4'($urandom_range(9))};
            b   = {4'($urandom_range(9)), 4'($urandom_range(9)), 4'($urandom_range(9)), 4'($urandom_range(9))};
            cin = 1'($urandom);
            dec = 1'b1;
            op = ALU_ADC; check_addsub(1'b0);
            op = ALU_SBC; check_addsub(1'b1);
        end

        // Other operations: 8-bit exhaustive, 16-bit random
        dec  = 1'b0;
        wide = 1'b0;
        for (int ia = 0; ia < 256; ia++) begin
            for (int ib = 0; ib < 256; ib++) begin
                a = 16'(ia);
                b = 16'(ib);
                for (int ic = 0; ic < 2; ic++) begin
                    cin = ic[0];
                    for (int o = int'(ALU_AND); o <= int'(ALU_PASS); o++) check_other(4'(o));
                end
            end
        end
        wide = 1'b1;
        for (int i = 0; i < 20000; i++) begin
            a   = 16'($urandom);
            b   = 16'($urandom);
            cin = 1'($urandom);
            for (int o = int'(ALU_AND); o <= int'(ALU_PASS); o++) check_other(4'(o));
        end

        // Directed decimal spot checks (hand-computed)
        wide = 1'b0; dec = 1'b1; cin = 1'b0; op = ALU_ADC;
        a = 16'h0045; b = 16'h0055; #1;
        if (y !== 16'h0000 || c !== 1'b1) fail("BCD 45+55");
        a = 16'h0099; b = 16'h0001; #1;
        if (y !== 16'h0000 || c !== 1'b1) fail("BCD 99+01");
        op = ALU_SBC; cin = 1'b1; a = 16'h0050; b = 16'h0025; #1;
        if (y !== 16'h0025 || c !== 1'b1) fail("BCD 50-25");
        wide = 1'b1; op = ALU_ADC; cin = 1'b0; a = 16'h1234; b = 16'h4321; #1;
        if (y !== 16'h5555 || c !== 1'b0) fail("BCD16 1234+4321");

        if (fails == 0)
            $display("[PASS] ricoh_5a22_alu_tb (%0d checks)", checks);
        else
            $display("[FAIL] ricoh_5a22_alu_tb: %0d failures in %0d checks", fails, checks);

        $finish(fails == 0 ? 0 : 1);
    end

endmodule

`default_nettype wire
