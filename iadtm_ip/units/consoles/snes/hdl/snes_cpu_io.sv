//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_cpu_io.sv
//  Module:      snes_cpu_io
//  Description:
//      5A22 on-chip I/O register block. Instantiates the master-clock cycle generator,
//      multiply/divide, H/V timing with NMI/IRQ, and joypad auto-read, and decodes their
//      registers from the CPU bus in banks $00-$3F/$80-$BF:
//        $4016/$4017 joypad ports   $4200-$4212 NMI/IRQ/timing/math   $4214-$421F results
//        $420D MEMSEL (bit 0 = fast ROM)   $420B/$420C belong to snes_dma
//      Connect o_rdy to the CPU RDY. Reads and writes strobe once, on the last master
//      clock of the CPU cycle. o_hit tells the system bus to take o_dat for this cycle.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_cpu_io
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] 21.477 MHz master clock
    input  wire          i_rst_n,               // Active-low synchronous reset
    input  wire  [23:0]  i_adr,                 // CPU address
    input  wire          i_rd_wr_n,             // CPU RWB
    input  wire          i_vda,                 // CPU VDA
    input  wire          i_vpa,                 // CPU VPA
    input  wire  [7:0]   i_dat,                 // CPU write data
    input  wire  [1:0]   i_port1,               // Joypad port 1 {D1, D0}
    input  wire  [1:0]   i_port2,               // Joypad port 2 {D1, D0}
    input  wire          i_overscan,            // PPU overscan (V-blank at line 240)
    input  wire          i_interlace,           // SETINI interlace
    input  wire          i_hold,                // DMA owns the bus: CPU RDY held low
    input  wire          i_wait,                // Cartridge data not valid: stretch the cycle end
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_dat,                 // Register read data
    output logic         o_hit,                 // Read of an on-chip register
    output logic         o_rdy,                 // To the CPU RDY (low = wait state)
    output logic         o_nmi_n,               // To the CPU /NMI
    output logic         o_irq_n,               // To the CPU /IRQ
    output logic         o_dot_tick,            // Dot boundary (PPU timing)
    output logic [8:0]   o_h,                   // H counter (dot)
    output logic         o_field,               // Interlace field
    output logic [8:0]   o_v,                   // V counter (line)
    output logic         o_vblank,              // In V-blank
    output logic         o_hblank,              // In H-blank
    output logic         o_joy_latch,           // Controller latch
    output logic         o_joy_clk1,            // Port 1 clock
    output logic         o_joy_clk2,            // Port 2 clock
    output logic         o_fastrom              // $420D bit 0
);

    logic        r_fastrom;
    logic        w_cyc_end;
    logic        w_reg_sel;
    logic        w_we;
    logic        w_re;
    logic [7:0]  w_md_dat, w_tm_dat, w_jp_dat;
    logic        w_md_hit, w_tm_hit, w_jp_hit;
    logic        w_joy_busy, w_joy_start;
    /* verilator lint_off UNUSEDSIGNAL */
    logic        w_md_busy;
    logic [7:0]  w_nmitimen;
    logic [8:0]  w_dot;
    /* verilator lint_on UNUSEDSIGNAL */

    // Banks $00-$3F/$80-$BF only; $4016/$4017 and $4200-$421F.
    assign w_reg_sel = !i_adr[22] && (i_adr[15:1] == 15'h200B
                                     || i_adr[15:5] == 11'h210);
    assign w_cyc_end = o_rdy;
    assign w_we      = w_reg_sel && i_vda && !i_rd_wr_n && w_cyc_end;
    assign w_re      = w_reg_sel && i_vda &&  i_rd_wr_n && w_cyc_end;
    assign o_fastrom = r_fastrom;
    assign o_hit     = w_reg_sel && i_rd_wr_n && (w_md_hit || w_tm_hit || w_jp_hit);
    assign o_dat     = w_md_hit ? w_md_dat : w_tm_hit ? w_tm_dat : w_jp_hit ? w_jp_dat : 8'h00;

    snes_clkdiv u_clk (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_adr(i_adr),
        .i_internal(!i_vda && !i_vpa), .i_fastrom(r_fastrom), .i_hold(i_hold), .i_wait(i_wait),
        .o_rdy(o_rdy), .o_dot_tick(o_dot_tick), .o_dot(w_dot)
    );

    snes_muldiv u_md (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_tick(w_cyc_end), .i_we(w_we),
        .i_adr(i_adr[15:0]), .i_dat(i_dat), .o_dat(w_md_dat), .o_hit(w_md_hit),
        .o_busy(w_md_busy)
    );

    snes_timing u_tm (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_dot_tick(o_dot_tick), .i_overscan(i_overscan),
        .i_interlace(i_interlace), .o_field(o_field), .i_joy_busy(w_joy_busy), .i_we(w_we), .i_re(w_re), .i_adr(i_adr[15:0]),
        .i_dat(i_dat), .o_dat(w_tm_dat), .o_hit(w_tm_hit), .o_nmi_n(o_nmi_n),
        .o_irq_n(o_irq_n), .o_h(o_h), .o_v(o_v), .o_vblank(o_vblank),
        .o_joy_start(w_joy_start), .o_hblank(o_hblank), .o_nmitimen(w_nmitimen)
    );

    snes_joypad u_jp (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_dot_tick(o_dot_tick), .i_start(w_joy_start),
        .i_we(w_we), .i_re(w_re), .i_adr(i_adr[15:0]), .i_dat(i_dat),
        .i_port1(i_port1), .i_port2(i_port2), .o_dat(w_jp_dat), .o_hit(w_jp_hit),
        .o_busy(w_joy_busy), .o_latch(o_joy_latch), .o_clk1(o_joy_clk1),
        .o_clk2(o_joy_clk2)
    );

    always_ff @(posedge i_clk) begin : MEMSEL
        if (!i_rst_n) r_fastrom <= 1'b0;
        else if (w_we && i_adr[15:0] == 16'h420D) r_fastrom <= i_dat[0];
    end : MEMSEL

endmodule
`default_nettype wire
