//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_cbus.sv
//  Module:      ss_cbus
//  Description:
//      C-bus arbiter: three masters (0 the SCU's DMA, 1 the master SH-2, 2 the slave
//      SH-2) share one device port. Every port in the Saturn core uses the same cycle:
//      the master raises req with adr/we/be/wdat and holds them until ready; read data
//      is valid with ready.
//
//      The masters run on the system clock (i_ce, D7) and sample ready only on an
//      i_ce clock, while the devices (the DDR port above all) may answer on any fabric
//      clock. So the device's ready and read data are registered here (r_done, r_rdat)
//      and passed to the masters on the next i_ce clock (r_m_ready, r_m_rdat), which
//      the master takes on the i_ce clock after that; the next grant follows it.
//      What the masters see thus changes only on i_ce clocks, so the paths from it
//      into an SH-2 have two fabric clocks, like the SH-2's own (D7; the ZedBoard's
//      ss_zedboard.xdc). This costs one system clock per cycle.
//
//      Arbitration (SS_GATE3.md, decision A): when the bus is free, the SCU's DMA
//      first, then the two SH-2s in turn (the one not granted last wins a tie). A
//      line fill (i_m_burst, four longword reads) keeps the bus: after one of its
//      reads only the same master is granted until the fourth is done.
//
//      While the SCU's DMA has a transfer running or waiting (i_dma_busy), an SH-2's access to
//      the A- or B-bus and its write to the DMA's registers are held: Sega has the first on
//      standby and forbids the second then (ST-210, No. 12 and 23; ss_scu). Such a cycle is
//      granted, since only then may its address be looked at, and given back at once without
//      o_req; the master is asked again after the DMA. A line fill's later reads are not held.
//
//      A master about to be reset (SYSRES, or SSHOFF, which the SMPC manual forbids while
//      the slave uses the bus) is announced by i_m_off, which must come at least one clock
//      before its outputs change (ss.sv gives it one system clock) and stay up while it
//      is in reset. The grant is given up on the next clock, a line fill's lock after it,
//      and the master is not granted again. So no device ever has o_req while an SH-2's
//      reset changes its outputs. A reset lasts several system clocks, so an answer
//      still being shown to the master is gone before it runs again.
//
//      o_req comes from this module's registers only, never from i_m_req directly.
//      With the grant registered, a device then sees a master's address, data and
//      enables two fabric clocks after the i_ce_sys clock that set them, so those
//      paths may have two clocks (D7; the ZedBoard's ss_zedboard.xdc).
//
//      The same holds for r_done, r_lock and r_beats, which take the device's ready:
//      they read a master's outputs only while r_busy is up. And it holds for the SH-2s'
//      resets, which reach the devices through those outputs only, as i_m_off has taken
//      the bus away first. The check at the end of this module holds the SH-2s to this
//      in simulation.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_cbus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable (the masters' clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Masters (index 0 SCU DMA, 1 master, 2 slave)
    //------------------------------------------//---------------------------------------
    input  wire  [2:0]    i_m_req,              // Cycle requests
    input  wire  [26:0]   i_m_adr [3],          // Byte addresses
    input  wire  [2:0]    i_m_we,               // Write (1) or read (0)
    input  wire  [3:0]    i_m_be  [3],          // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_m_wdat[3],          // Write data
    input  wire  [2:0]    i_m_burst,            // Part of a four-read line fill
    input  wire  [2:0]    i_m_off,              // Master in reset, or about to be
    input  wire           i_dma_busy,           // The SCU's DMA has a transfer to make
    output logic [2:0]    o_m_ready,            // Cycle done, held until an i_ce clock
    output logic [31:0]   o_m_rdat,             // Read data, valid with o_m_ready
    //------------------------------------------//---------------------------------------
    // Device side
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Cycle request
    output logic [26:0]   o_adr,                // Byte address
    output logic          o_we,                 // Write
    output logic [3:0]    o_be,                 // Byte enables
    output logic [31:0]   o_wdat,               // Write data
    output logic [1:0]    o_owner,              // Master holding the bus
    input  wire           i_ready,              // Cycle done (any fabric clock)
    input  wire  [31:0]   i_rdat                // Read data
);
    logic        r_busy;                        // a cycle is granted
    logic        r_done;                        // the device answered; waiting for i_ce
    logic [2:0]  r_m_ready;                     // shown to the masters (i_ce clocks only)
    logic [31:0] r_m_rdat;
    logic [1:0]  r_owner;
    logic [31:0] r_rdat;
    logic        r_lock;                        // the owner's line fill is not finished
    logic [1:0]  r_beats;                       // line fill reads done
    logic        r_last_slave;                  // the slave had the last CPU grant

    // The next owner, when the bus is free.
    logic       w_go;
    logic [1:0] w_pick;
    logic [2:0] r_held;                         // waits for the DMA's end
    logic       r_new;                          // the cycle's first clock: no device has seen it
    wire  [2:0] w_req = i_m_req & ~i_m_off & ~r_held;
    wire [26:0] w_adr = i_m_adr[r_owner];
    wire        w_hold = r_new && i_dma_busy && r_owner != 2'd0 && !r_lock &&
                         ((w_adr >= 27'h200_0000 && w_adr < 27'h5FE_0000) ||         // A- and B-bus
                          (w_adr[26:7] == 20'hBFC00 && w_adr[6:5] != 2'd3 && i_m_we[r_owner]));
    always_comb begin
        w_go   = 1'b0;
        w_pick = r_owner;
        if (r_lock) begin
            w_go = w_req[r_owner];
        end else if (w_req[0]) begin
            w_go = 1'b1; w_pick = 2'd0;
        end else if (w_req[1] && w_req[2]) begin
            w_go = 1'b1; w_pick = r_last_slave ? 2'd1 : 2'd2;
        end else if (w_req[1]) begin
            w_go = 1'b1; w_pick = 2'd1;
        end else if (w_req[2]) begin
            w_go = 1'b1; w_pick = 2'd2;
        end
    end

    always_ff @(posedge i_clk)
        for (int m = 0; m < 3; m++)
            if (!i_rst_n || !i_dma_busy || i_m_off[m])                     r_held[m] <= 1'b0;
            else if (r_busy && !r_done && w_hold && r_owner == 2'(m))      r_held[m] <= 1'b1;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_busy <= 1'b0; r_done <= 1'b0; r_owner <= 2'd1; r_rdat <= '0;
            r_m_ready <= '0; r_m_rdat <= '0;
            r_lock <= 1'b0; r_beats <= '0; r_last_slave <= 1'b1;
            r_new <= 1'b0;
        end else if (!r_busy) begin
            r_done <= 1'b0;                         // already clear; kept as a safeguard
            if (!r_lock) r_beats <= '0;
            if (r_lock && i_m_off[r_owner]) begin
                r_lock  <= 1'b0;
                r_beats <= '0;
            end else if (w_go) begin
                r_busy  <= 1'b1;
                r_new   <= 1'b1;
                r_owner <= w_pick;
            end
        end else if (!r_done) begin
            r_new <= 1'b0;
            if (r_new && !w_hold && r_owner != 2'd0) r_last_slave <= (r_owner == 2'd2);
            if (w_hold) begin
                r_busy <= 1'b0;
            end else if (!w_req[r_owner]) begin
                r_busy <= 1'b0;
                r_lock <= 1'b0;
                r_beats <= '0;
            end else if (i_ready) begin
                r_done <= 1'b1;
                r_rdat <= i_rdat;
                if (i_m_burst[r_owner]) begin
                    r_beats <= r_beats + 2'd1;
                    r_lock  <= (r_beats != 2'd3);
                end else begin
                    r_beats <= '0;
                    r_lock  <= 1'b0;
                end
            end
        end else if (i_ce) begin
            if (r_m_ready != 3'd0) begin            // the master has taken it
                r_busy    <= 1'b0;
                r_done    <= 1'b0;
                r_m_ready <= '0;
            end else begin                          // show it to the master
                r_m_ready[r_owner] <= 1'b1;
                r_m_rdat           <= r_rdat;
            end
        end
    end

    assign o_req    = r_busy && !r_done && !w_hold;
    assign o_adr    = i_m_adr [r_owner];
    assign o_we     = i_m_we  [r_owner];
    assign o_be     = i_m_be  [r_owner];
    assign o_wdat   = i_m_wdat[r_owner];
    assign o_owner  = r_owner;
    assign o_m_rdat  = r_m_rdat;
    assign o_m_ready = r_m_ready;

`ifndef SYNTHESIS
    // The two-clock paths from the SH-2s (see the header): while a granted cycle waits,
    // the owner's outputs are what they were a clock earlier, in a reset too.
    logic [65:0] w_m_out [3], r_m_out [3];  // write data counts for writes only
    always_comb for (int m = 0; m < 3; m++)
        w_m_out[m] = {i_m_req[m], i_m_we[m], i_m_burst[m], i_m_be[m],
                      i_m_adr[m], i_m_wdat[m]} & {{34{1'b1}}, {32{i_m_we[m]}}};
    always_ff @(posedge i_clk) begin
        for (int m = 0; m < 3; m++) r_m_out[m] <= w_m_out[m];
        if (i_rst_n && r_busy && !r_done && r_owner != 2'd0 &&
            w_m_out[r_owner] != r_m_out[r_owner])
            $fatal(1, "ss_cbus: master %0d changed its outputs during a cycle: %h, was %h",
                   r_owner, w_m_out[r_owner], r_m_out[r_owner]);
    end
`endif
endmodule
`default_nettype wire
