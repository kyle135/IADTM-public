//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes.sv
//  Module:      snes
//  Description:
//      SNES system top level: Ricoh 5A22 core, 5A22 on-chip I/O (snes_cpu_io), 128 KB
//      work RAM, and external buses for the cartridge and the PPU/APU B-bus.
//        banks $00-$3F/$80-$BF  $0000-$1FFF WRAM mirror   $2100-$21FF B-bus
//                               $4016/$4017, $4200-$421F on-chip I/O
//                               $4300-$437F, $420B/$420C DMA/HDMA (snes_dma)
//                               $6000-$FFFF cartridge
//        banks $7E/$7F          WRAM          banks $40-$7D and $C0-$FF  cartridge
//      i_clk is the 21.477 MHz master clock. The PPU, APU, DMA and cartridge devices live
//      outside this module; DMA/HDMA steals the buses from the CPU (RDY held low); o_h/o_v/o_vblank/o_hblank give them the 5A22 timing.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] 21.477 MHz master clock
    input  wire          i_rst_n,               // [/RST] Active-low reset
    input  wire  [1:0]   i_port1,               // Joypad port 1 {D1, D0}
    input  wire  [1:0]   i_port2,               // Joypad port 2 {D1, D0}
    input  wire          i_overscan,            // PPU overscan
    input  wire  [7:0]   i_cart_dat,            // Cartridge read data
    input  wire  [7:0]   i_bbus_dat,            // B-bus (PPU/APU) read data
    input  wire          i_abort_n,             // [/ABORT] from the system (normally 1)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [23:0]  o_cart_adr,            // Cartridge address
    output logic         o_cart_rd,             // Cartridge read cycle
    output logic         o_cart_wr,             // Cartridge write cycle
    output logic [7:0]   o_bbus_adr,            // B-bus address ($21xx)
    output logic         o_bbus_rd,             // B-bus read cycle
    output logic         o_bbus_wr,             // B-bus write cycle
    output logic [7:0]   o_wdat,                // CPU write data
    output logic         o_joy_latch,           // Controller latch
    output logic         o_joy_clk1,            // Port 1 clock
    output logic         o_joy_clk2,            // Port 2 clock
    output logic         o_dot_tick,            // Dot boundary
    output logic [8:0]   o_h,                   // H counter
    output logic [8:0]   o_v,                   // V counter
    output logic         o_vblank,              // In V-blank
    output logic         o_hblank               // In H-blank
);

    (* ramstyle = "M9K, no_rw_check" *) logic [7:0]  r_wram [0:131071];
    logic [7:0]  r_wram_q;
    logic [7:0]  w_cpu_din;
    logic [7:0]  r_cpu_din;
    logic [7:0]  w_io_dat;
    logic [23:0] w_adr;
    logic        w_rd_wr_n;
    logic        w_vda, w_vpa;
    logic        w_rdy, w_nmi_n, w_irq_n, w_io_hit, w_io_hit_any;
    logic        w_bank_lo;
    logic        w_wram_sel, w_wram_mirror, w_bbus_sel, w_cart_sel;
    logic        w_dma_busy, w_dma_hit;
    logic [7:0]  w_dma_dat, w_dma_wdat, w_cpu_wdat, w_dma_b_adr;
    logic [23:0] w_dma_a_adr, w_bus_adr;
    logic        w_dma_a_rd, w_dma_a_wr, w_dma_b_rd, w_dma_b_wr;
    logic        w_bus_rd, w_bus_wr, w_cpu_cycle, w_cpu_wr_strobe, w_dma_re, w_dma_we;
    logic [16:0] w_wram_adr;
    /* verilator lint_off UNUSEDSIGNAL */
    logic        w_vp_n, w_ml_n, w_mx, w_e, w_fastrom;
    /* verilator lint_on UNUSEDSIGNAL */

    assign w_bus_adr     = w_dma_busy ? w_dma_a_adr : w_adr;
    assign w_bank_lo     = (w_bus_adr[22:16] <= 7'h3F);          // $00-$3F and $80-$BF
    assign w_wram_mirror = w_bank_lo && (w_bus_adr[15:13] == 3'b000);
    assign w_wram_sel    = w_wram_mirror || (w_bus_adr[23:17] == 7'b0111111);   // $7E/$7F
    assign w_bbus_sel    = w_bank_lo && (w_bus_adr[15:8] == 8'h21);
    assign w_cart_sel    = !w_wram_sel && !w_bbus_sel && !w_io_hit_any
                           && (w_bank_lo ? (w_bus_adr[15:13] >= 3'b011) : 1'b1);
    assign w_wram_adr    = w_wram_mirror ? {4'b0000, w_bus_adr[12:0]} : w_bus_adr[16:0];
    assign w_cpu_cycle   = (w_vda || w_vpa) && !w_dma_busy;
    assign w_bus_rd      = w_dma_busy ? w_dma_a_rd : (w_cpu_cycle &&  w_rd_wr_n);
    assign w_bus_wr      = w_dma_busy ? w_dma_a_wr : (w_cpu_cycle && !w_rd_wr_n);
    assign w_cpu_wr_strobe = w_rdy && w_cpu_cycle && !w_rd_wr_n;
    assign w_dma_re      = w_bank_lo && w_vda && w_rd_wr_n && !w_dma_busy;
    assign w_dma_we      = w_bank_lo && w_vda && w_rdy && !w_rd_wr_n;

    // Registers in $4000-$43FF are claimed by the on-chip I/O (or read as 0), not the cart.
    assign w_io_hit_any  = w_bank_lo && (w_bus_adr[15:10] == 6'b010000);

    always_ff @(posedge i_clk) begin : WRAM
        r_wram_q <= r_wram[w_wram_adr];
        if (w_wram_sel && (w_dma_busy ? w_dma_a_wr : w_cpu_wr_strobe)) r_wram[w_wram_adr] <= o_wdat;
    end : WRAM

    always_comb begin : READ_MUX
        if (w_dma_hit)       w_cpu_din = w_dma_dat;
        else if (w_io_hit && !w_dma_busy) w_cpu_din = w_io_dat;
        else if (w_wram_sel) w_cpu_din = r_wram_q;
        else if (w_bbus_sel) w_cpu_din = i_bbus_dat;
        else if (w_cart_sel) w_cpu_din = i_cart_dat;
        else                 w_cpu_din = 8'h00;
    end : READ_MUX

    // Bus cycles last >= 6 clocks with a stable address, so the data sampled one clock
    // before RDY is already valid; this keeps memory output off the core's decode path.
    always_ff @(posedge i_clk) r_cpu_din <= w_cpu_din;

    assign o_cart_adr = w_bus_adr;
    assign o_cart_rd  = w_cart_sel && w_bus_rd;
    assign o_cart_wr  = w_cart_sel && w_bus_wr;
    assign o_bbus_adr = w_dma_busy ? w_dma_b_adr : w_adr[7:0];
    assign o_bbus_rd  = w_dma_busy ? w_dma_b_rd : (w_bbus_sel && w_bus_rd);
    assign o_bbus_wr  = w_dma_busy ? w_dma_b_wr : (w_bbus_sel && w_bus_wr);
    assign o_wdat     = w_dma_busy ? w_dma_wdat : w_cpu_wdat;

    rico_5a22 u_cpu (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_be(1'b1), .i_rdy(w_rdy),
        .i_irq_n(w_irq_n), .i_nmi_n(w_nmi_n), .i_abort_n(i_abort_n),
        .i_dat(r_cpu_din), .o_dat(w_cpu_wdat), .o_adr(w_adr), .o_rd_wr_n(w_rd_wr_n),
        .o_vda(w_vda), .o_vpa(w_vpa), .o_vp_n(w_vp_n), .o_ml_n(w_ml_n), .o_mx(w_mx),
        .o_e(w_e)
    );

    snes_dma u_dma (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_we(w_dma_we), .i_re(w_dma_re),
        .i_adr(w_adr[15:0]), .i_dat(w_cpu_wdat), .i_v(o_v), .i_hblank(o_hblank),
        .i_vblank(o_vblank), .i_a_dat(r_cpu_din), .i_b_dat(i_bbus_dat),
        .o_dat(w_dma_dat), .o_hit(w_dma_hit), .o_busy(w_dma_busy),
        .o_a_adr(w_dma_a_adr), .o_a_rd(w_dma_a_rd), .o_a_wr(w_dma_a_wr),
        .o_b_adr(w_dma_b_adr), .o_b_rd(w_dma_b_rd), .o_b_wr(w_dma_b_wr),
        .o_wdat(w_dma_wdat)
    );

    snes_cpu_io u_io (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_adr(w_adr), .i_rd_wr_n(w_rd_wr_n),
        .i_vda(w_vda), .i_vpa(w_vpa), .i_dat(w_cpu_wdat), .i_port1(i_port1),
        .i_port2(i_port2), .i_overscan(i_overscan), .i_hold(w_dma_busy), .o_dat(w_io_dat), .o_hit(w_io_hit),
        .o_rdy(w_rdy), .o_nmi_n(w_nmi_n), .o_irq_n(w_irq_n), .o_dot_tick(o_dot_tick),
        .o_h(o_h), .o_v(o_v), .o_vblank(o_vblank), .o_hblank(o_hblank),
        .o_joy_latch(o_joy_latch), .o_joy_clk1(o_joy_clk1), .o_joy_clk2(o_joy_clk2),
        .o_fastrom(w_fastrom)
    );

endmodule
`default_nettype wire
