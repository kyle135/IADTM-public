//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_bus.sv
//  Module:      s32x_bus
//  Description:
//      The bus the two SH-2s share (0 the master, 1 the slave). It is the Saturn's
//      ss_cbus with two changes for the 32X: a line fill is one request, whose four
//      longwords go to the SH-2 on four enabled clocks in a row, and a write that the
//      device takes at once ends two SH-2 clocks after it was asked for.
//
//      Master side: hit_sh2's port. The SH-2s run on i_ce and hold a cycle until they
//      see o_m_ready on an i_ce clock. o_m_ready and o_m_rdat change only on i_ce clocks,
//      so paths into an SH-2 have two fabric clocks (decision D4, S32X_SCOPE.md).
//
//      Arbitration: when the bus is free, the one that asks; when both do, the one that
//      did not have it last. The manual gives the bus to the master, and to the slave
//      with the master's permission; it does not say who wins under load.
//
//      Device side: o_req with the cycle's address, data and enables, until i_ready. A
//      write may be answered in the first clock of o_req. A line fill (o_burst) takes
//      four i_ready clocks, the longwords in the order in which hit_sh2 wants them: from
//      o_adr up, wrapping in the 16-byte line. The address stays that of the first
//      longword until the first i_ready only, so a device keeps its own copy.
//
//      o_req comes one clock after the enabled clock on which the SH-2 set its outputs,
//      so a device that registers them has two clocks for the path.
//
//      An SH-2 that is reset drops its request (the caller holds i_m_req low); o_req then
//      goes away without an i_ready, and the device must forget the cycle.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_bus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SH-2s (0 master, 1 slave)                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_m_req,              // Cycle requests
    input  wire  [26:0]   i_m_adr  [2],         // Byte addresses
    input  wire  [ 1:0]   i_m_we,               // Write
    input  wire  [ 3:0]   i_m_be   [2],         // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_m_wdat [2],         // Write data
    input  wire  [ 1:0]   i_m_burst,            // Part of a line fill
    output logic [ 1:0]   o_m_ready,            // Cycle done, until an i_ce clock
    output logic [31:0]   o_m_rdat,             // Read data, with o_m_ready
    //------------------------------------------//---------------------------------------
    // Devices                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Cycle request
    output logic          o_owner,              // Whose: 0 master, 1 slave
    output logic [26:0]   o_adr,                // Byte address
    output logic          o_we,                 // Write
    output logic [ 3:0]   o_be,                 // Byte enables
    output logic [31:0]   o_wdat,               // Write data
    output logic          o_burst,              // Line fill: four longwords
    input  wire           i_ready,              // A longword read, or the write taken
    input  wire  [31:0]   i_rdat                // Read data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_busy;                       // A cycle is granted
    logic         r_dev;                        // The device has not finished it
    logic         r_owner;                      // Whose it is
    logic         r_last;                       // Who had the bus last
    logic [ 2:0]  r_got;                        // Longwords the device gave
    logic [ 1:0]  r_idx;                        // Longword the SH-2 waits for or sees
    logic         r_ready;                      // Shown to the SH-2
    logic [31:0]  r_buf [4];                    // Longwords read

    // Combinational signals
    logic         c_req;                        // The owner still asks
    logic         c_last;                       // i_ready would be the last
    logic         c_have;                       // Longword r_idx is there
    logic         c_have_next;                  // The one after it is there

    assign c_req       = i_m_req[r_owner];
    assign c_last      = !o_burst || (r_got[1:0] == 2'd3);
    assign c_have      = (r_got > {1'b0, r_idx}) || (i_ready && o_we);
    assign c_have_next = (r_got > ({1'b0, r_idx} + 3'd1));

    assign o_req   = r_dev && c_req;
    assign o_owner = r_owner;
    assign o_adr   = i_m_adr  [r_owner];
    assign o_we    = i_m_we   [r_owner];
    assign o_be    = i_m_be   [r_owner];
    assign o_wdat  = i_m_wdat [r_owner];
    assign o_burst = i_m_burst[r_owner];

    assign o_m_ready = {r_ready && r_owner, r_ready && !r_owner};

    //-----------------------------------------------------------------------------------
    // Grant and device side
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BUS
        if (!i_rst_n) begin
            r_busy   <= 1'b0;
            r_dev    <= 1'b0;
            r_owner  <= 1'b0;
            r_last   <= 1'b1;
            r_got    <= 3'd0;
            r_idx    <= 2'd0;
            r_ready  <= 1'b0;
            o_m_rdat <= 32'd0;
        end
        else if (!r_busy) begin
            r_got <= 3'd0;
            r_idx <= 2'd0;
            if (i_m_req != 2'b00) begin
                r_busy  <= 1'b1;
                r_dev   <= 1'b1;
                r_owner <= (i_m_req == 2'b11) ? !r_last : i_m_req[1];
                r_last  <= (i_m_req == 2'b11) ? !r_last : i_m_req[1];
            end
        end
        else if (!c_req) begin                  // The SH-2 was reset
            r_busy  <= 1'b0;
            r_dev   <= 1'b0;
            r_ready <= 1'b0;
        end
        else begin
            if (r_dev && i_ready) begin
                r_got <= r_got + 3'd1;
                if (c_last) r_dev <= 1'b0;
            end
            if (i_ce) begin
                if (!r_ready) begin             // Show the longword
                    r_ready  <= c_have;
                    o_m_rdat <= r_buf[r_idx];
                end
                else if (!o_burst || (r_idx == 2'd3)) begin
                    r_ready <= 1'b0;            // The last one was taken
                    r_busy  <= 1'b0;
                end
                else begin                      // One was taken: show the next
                    r_idx    <= r_idx + 2'd1;
                    r_ready  <= c_have_next;
                    o_m_rdat <= r_buf[r_idx + 2'd1];
                end
            end
        end
    end : BUS

    always_ff @(posedge i_clk) begin : LONGWORDS
        if (r_dev && i_ready) r_buf[r_got[1:0]] <= i_rdat;
    end : LONGWORDS

`ifndef SYNTHESIS
    // The SH-2s' side of the contract: while a cycle waits the owner's outputs hold, and a
    // line fill asks for its longwords in the order the device gives them.
    logic [65:0] w_out, r_out;
    logic        r_chk, r_first;
    logic [ 1:0] r_word;
    assign w_out = {i_m_req[r_owner], o_we, o_burst, o_be, o_adr, o_wdat & {32{o_we}}};
    always_ff @(posedge i_clk) begin : CONTRACT
        r_out <= w_out;
        r_chk <= i_rst_n && r_busy && !(i_ce && r_ready);
        if (i_rst_n && r_busy && r_chk && c_req && (w_out != r_out))
            $fatal(1, "s32x_bus: SH-2 %0d changed its outputs during a cycle: %h, was %h", r_owner, w_out, r_out);
        r_first <= !r_busy;
        if (r_first) r_word <= o_adr[3:2];
        if (i_rst_n && r_busy && !r_first && c_req && o_burst && (o_adr[3:2] != r_word + r_idx))
            $fatal(1, "s32x_bus: SH-2 %0d asks for longword %0d of a line out of order", r_owner, o_adr[3:2]);
    end : CONTRACT
`endif

endmodule : s32x_bus
`default_nettype wire
