//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zbt_pipelined_sram_model.sv
//  Module:      zbt_pipelined_sram_model (simulation only)
//
//  Description:
//      Pin-level pipelined ZBT (NoBL) SRAM, 2^AW x 32, for the ML505 board bench
//      (VER-068): the board's 1 MB part, which the bench wires up with the board's
//      address-pin order (fpga_top's o_sram_a). Unlike zbt_sram_controller_tb's
//      zbt_sram_model, which works at the controller's ports, this one runs on the
//      SRAM clock pin with the part's output timing.
//
//      At each rising clock edge with CE# low and ADV/LD# low the part takes a
//      command (WE#, BW#, address). A write's data is taken from DQ at the second
//      rising edge after it, masked by its BW#. A read's data leaves T_CO after the
//      first rising edge after it and holds until T_OH after the next one, while OE#
//      is low (OE# is asynchronous). A read of an address written by either of the
//      two commands before it gets the new data, as in the part.
//
//      Checks ("[FAIL] zbt: ..."; counted in `errors`): control and address setup
//      and hold at the clock (T_AS, T_AH; only while the part is selected), write
//      data setup and hold, and ADV/LD# high (bursts are not used by fpga_top and
//      not modelled). Bus contention is not checked.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module zbt_pipelined_sram_model
#(  parameter int  AW   = 18,               // Word-address bits
    parameter real T_CO = 3.0,              // ns: clock to data out
    parameter real T_OH = 1.5,              // ns: data held after the next clock
    parameter real T_AS = 1.4,              // ns: address/control setup
    parameter real T_AH = 0.4,              // ns: address/control hold
    parameter real T_DS = 1.4,              // ns: write data setup
    parameter real T_DH = 0.4)              // ns: write data hold
(   input  wire          clk,
    input  wire          ce_n,
    input  wire          we_n,
    input  wire          adv_ld_n,
    input  wire          oe_n,
    input  wire [3:0]    bw_n,              // bw_n[L] gates dq[8L +: 8]
    input  wire [AW-1:0] a,
    inout  wire [31:0]   dq
);
    int          errors = 0;
    int          n_rd = 0, n_wr = 0;
    logic [31:0] mem [0:(1 << AW) - 1];
    // Commands in flight: [0] taken at the last edge, [1] the one before
    bit          c_v [2], c_wr [2];
    logic [AW-1:0] c_a [2];
    logic [3:0]  c_bw [2];
    logic [31:0] r_q = '0;
    logic        r_drive = 1'b0;
    realtime     t_clk = -100.0, t_ctl = 0.0, t_dq = 0.0;

    assign dq = (r_drive && !oe_n) ? r_q : {32{1'bz}};

    function automatic void fail(input string msg);
        errors++;
        $display("[FAIL] zbt: %s (t=%0t)", msg, $time);
    endfunction

    initial begin
        for (int i = 0; i < (1 << AW); i++) mem[i] = 32'(i * 32'h9E37_79B9);
        c_v[0] = 0; c_v[1] = 0;
    end

    always @(ce_n or we_n or adv_ld_n or bw_n or a) begin
        if (!ce_n && $realtime - t_clk < T_AH && $realtime != t_clk)
            fail($sformatf("control/address hold %0.3f ns", $realtime - t_clk));
        t_ctl = $realtime;
    end
    always @(dq) t_dq = $realtime;

    realtime     now;
    bit          rd;
    logic [31:0] v;
    always @(posedge clk) begin
        now   = $realtime;
        t_clk = now;
        if (!ce_n && now - t_ctl < T_AS && t_ctl != now)
            fail($sformatf("control/address setup %0.3f ns", now - t_ctl));
        // Write data for the command two edges ago
        if (c_v[1] && c_wr[1]) begin
            if (now - t_dq < T_DS && t_dq != now) fail("write data setup");
            for (int l = 0; l < 4; l++)
                if (!c_bw[1][l]) mem[c_a[1]][8*l +: 8] = dq[8*l +: 8];
            fork begin
                automatic realtime t0 = now;
                #(T_DH);
                if (t_dq > t0 && t_dq < t0 + T_DH) fail("write data hold");
            end join_none
        end
        // Read data for the command at the last edge: out T_CO from now
        begin
            rd = c_v[0] && !c_wr[0];
            v  = rd ? mem[c_a[0]] : 32'd0;
            if (rd) begin
                fork begin
                    automatic logic [31:0] q = v;
                    #(T_OH);
                    r_drive = 1'b0;
                    #(T_CO - T_OH);
                    r_q = q; r_drive = 1'b1;
                end join_none
            end
            else fork begin #(T_OH); r_drive = 1'b0; end join_none
        end
        c_v[1] = c_v[0]; c_wr[1] = c_wr[0]; c_a[1] = c_a[0]; c_bw[1] = c_bw[0];
        c_v[0] = !ce_n;
        if (!ce_n && adv_ld_n) fail("ADV/LD# high (burst) is not modelled");
        c_wr[0] = !we_n; c_a[0] = a; c_bw[0] = bw_n;
        if (!ce_n) begin if (!we_n) n_wr++; else n_rd++; end
    end
endmodule : zbt_pipelined_sram_model
`default_nettype wire
