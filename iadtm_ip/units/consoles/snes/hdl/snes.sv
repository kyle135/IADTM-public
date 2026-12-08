//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
//                               $2180-$2183 WRAM port (data, 17-bit address; CPU and DMA)
//                               $2140-$217F APU ports, $2137/$213C/$213D/$213F counter latch
//                               (snes_bbus); the rest of $21xx goes to the external PPU
//                               $6000-$FFFF cartridge
//        banks $7E/$7F          WRAM          banks $40-$7D and $C0-$FF  cartridge
//      i_clk is the 21.477 MHz master clock. The PPU, APU and cartridge devices live outside
//      this module (o_bbus_rd_stb/o_bbus_wr_stb pulse once per external B-bus access, for
//      devices with access side effects such as snes_ppu); DMA/HDMA steals the buses from
//      the CPU (RDY held low); o_h/o_v/o_vblank/o_hblank give them the 5A22 timing.
//      i_cart_rdy: i_cart_dat is the data for o_cart_adr in this clock. Tie it high for a
//      cartridge that always answers within CART_LAT. When it is low a clock before the
//      CPU or DMA would take a cartridge byte, the CPU cycle's last clock (or the DMA slot's
//      latch) is stretched until it has been high for a clock: a cache can miss.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        CART_LAT = 0           // Clocks the cartridge takes to answer a new
)                                               // address (0: combinational; 1: block RAM)
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] 21.477 MHz master clock
    // WRAM_PORT is synchronous (CODING_STANDARDS section 11); the sub-blocks are not migrated yet.
    /* verilator lint_off SYNCASYNCNET */
    input  wire          i_rst_n,               // [/RST] Active-low reset
    /* verilator lint_on SYNCASYNCNET */
    input  wire  [1:0]   i_port1,               // Joypad port 1 {D1, D0}
    input  wire  [1:0]   i_port2,               // Joypad port 2 {D1, D0}
    input  wire          i_overscan,            // PPU overscan
    input  wire          i_interlace,           // SETINI interlace, from the PPU
    input  wire  [7:0]   i_cart_dat,            // Cartridge read data
    input  wire          i_cart_rdy,            // i_cart_dat is valid for o_cart_adr (tie 1 if always)
    input  wire  [7:0]   i_bbus_dat,            // B-bus (PPU/APU) read data
    input  wire          i_abort_n,             // [/ABORT] from the system (normally 1)
    input  wire  [31:0]  i_apu_from,            // APU port outputs {port3..port0}
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [23:0]  o_cart_adr,            // Cartridge address
    output logic         o_cart_rd,             // Cartridge read cycle
    output logic         o_cart_wr,             // Cartridge write cycle
    output logic [7:0]   o_bbus_adr,            // B-bus address ($21xx)
    output logic         o_bbus_rd,             // B-bus read cycle
    output logic         o_bbus_wr,             // B-bus write cycle
    output logic         o_bbus_rd_stb,         // B-bus read strobe (once per access)
    output logic         o_bbus_wr_stb,         // B-bus write strobe (once per access)
    output logic [7:0]   o_wdat,                // CPU write data
    output logic         o_joy_latch,           // Controller latch
    output logic         o_joy_clk1,            // Port 1 clock
    output logic         o_joy_clk2,            // Port 2 clock
    output logic         o_dot_tick,            // Dot boundary
    output logic [8:0]   o_h,                   // H counter
    output logic [8:0]   o_v,                   // V counter
    output logic         o_field,               // Interlace field
    output logic         o_vblank,              // In V-blank
    output logic         o_hblank,              // In H-blank
    output logic [31:0]  o_apu_to,              // Bytes the CPU wrote to the APU ports {port3..port0}
    output logic [3:0]   o_apu_wr               // Pulses after a CPU write to that APU port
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
    logic [CART_LAT:0] r_dma_busy_q;              // DMA busy, the last CART_LAT + 1 clocks
    logic        r_cart_rdy_q, w_cart_wait;       // Cartridge data valid a clock ago; wait
    logic [7:0]  w_dma_dat, w_dma_wdat, w_cpu_wdat, w_dma_b_adr;
    logic [23:0] w_dma_a_adr, w_bus_adr;
    logic        w_dma_a_rd, w_dma_a_wr, w_dma_b_rd, w_dma_b_wr;
    logic        w_bus_rd, w_bus_wr, w_cpu_cycle, w_cpu_wr_strobe, w_dma_re, w_dma_we;
    logic [16:0] w_wram_adr, w_wram_rd_adr, w_wram_wr_adr, r_wmadd;
    logic        w_wram_wr;
    logic [7:0]  w_b_adr, w_b_din;
    logic [7:0]  w_bb_dat;
    logic        w_bb_rd_own, w_bb_wr_own, w_b_rd_stb, r_brd_q;
    logic        w_b_rd, w_b_wr_stb, w_wm, w_wm_data, w_wm_rd, w_wm_rd_stb, w_wm_wr_stb;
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

    // B-bus access of whichever master owns the buses. $2180-$2183 is the WRAM port and
    // stays inside this module; data reads use the WRAM read port at the port address.
    assign w_b_adr     = w_dma_busy ? w_dma_b_adr : w_adr[7:0];
    assign w_b_rd      = w_dma_busy ? w_dma_b_rd : (w_bbus_sel && w_bus_rd);
    assign w_b_wr_stb  = w_dma_busy ? w_dma_b_wr : (w_bbus_sel && w_cpu_wr_strobe);
    assign w_wm        = (w_b_adr[7:2] == 6'b100000);
    assign w_wm_data   = w_wm && (w_b_adr[1:0] == 2'b00);
    assign w_wm_rd     = w_b_rd && w_wm_data;
    assign w_wm_wr_stb = w_b_wr_stb && w_wm;
    // One strobe per B-bus read: at the CPU cycle end, or when the DMA read slot ends.
    assign w_b_rd_stb  = w_dma_busy ? (r_brd_q && !w_b_rd) : (w_b_rd && w_rdy && w_cpu_cycle);
    assign w_wm_rd_stb = w_b_rd_stb && w_wm_data;
    assign w_b_din     = w_wm_rd ? r_wram_q : w_bb_rd_own ? w_bb_dat : i_bbus_dat;
    assign w_wram_rd_adr = w_wm_rd ? r_wmadd : w_wram_adr;

    // One write port: the $2180 port takes priority over a CPU or DMA write. Written as a
    // single write so that tools infer one block RAM (Vivado made two write statements
    // with different addresses into LUT RAM).
    assign w_wram_wr     = (w_wm_wr_stb && w_wm_data) ||
                           (w_wram_sel && (w_dma_busy ? w_dma_a_wr : w_cpu_wr_strobe));
    assign w_wram_wr_adr = (w_wm_wr_stb && w_wm_data) ? r_wmadd : w_wram_adr;

    always_ff @(posedge i_clk) begin : WRAM
        r_wram_q <= r_wram[w_wram_rd_adr];
        if (w_wram_wr) r_wram[w_wram_wr_adr] <= o_wdat;
    end : WRAM

    // The CPU's read data is registered, so it needs one clock with the CPU's address back on
    // the bus before RDY can rise, plus one for each clock the cartridge takes to answer;
    // otherwise a read ending as DMA lets go gets the last DMA byte.
    // r_cpu_din holds last clock's data, so a cartridge byte may be taken only when the
    // cartridge said it was valid a clock ago.
    assign w_cart_wait = o_cart_rd && !r_cart_rdy_q;

    always_ff @(posedge i_clk) begin : B_EDGE
        r_brd_q     <= w_dma_busy && w_b_rd;
        r_cart_rdy_q <= i_cart_rdy;
        r_dma_busy_q <= (CART_LAT + 1)'({r_dma_busy_q, w_dma_busy});
    end : B_EDGE

    always_ff @(posedge i_clk) begin : WRAM_PORT
        if (!i_rst_n) begin
            r_wmadd  <= 17'd0;
        end
        else begin
            if (w_wm_wr_stb) begin
                case (w_b_adr[1:0])
                    2'd0:    r_wmadd <= r_wmadd + 17'd1;
                    2'd1:    r_wmadd[7:0]  <= o_wdat;
                    2'd2:    r_wmadd[15:8] <= o_wdat;
                    default: r_wmadd[16]   <= o_wdat[0];
                endcase
            end
            else if (w_wm_rd_stb) r_wmadd <= r_wmadd + 17'd1;
        end
    end : WRAM_PORT

    always_comb begin : READ_MUX
        if (w_dma_hit)       w_cpu_din = w_dma_dat;
        else if (w_io_hit && !w_dma_busy) w_cpu_din = w_io_dat;
        else if (w_wram_sel) w_cpu_din = r_wram_q;
        else if (w_bbus_sel) w_cpu_din = w_b_din;
        else if (w_cart_sel) w_cpu_din = i_cart_dat;
        else                 w_cpu_din = 8'h00;
    end : READ_MUX

    // Bus cycles last >= 6 clocks with a stable address, so the data sampled one clock
    // before RDY is already valid; this keeps memory output off the core's decode path.
    always_ff @(posedge i_clk) r_cpu_din <= w_cpu_din;

    assign o_cart_adr = w_bus_adr;
    assign o_cart_rd  = w_cart_sel && w_bus_rd;
    assign o_cart_wr  = w_cart_sel && w_bus_wr;
    assign o_bbus_adr = w_b_adr;
    assign o_bbus_rd  = w_b_rd && !w_wm && !w_bb_rd_own;
    assign o_bbus_wr  = (w_dma_busy ? w_dma_b_wr : (w_bbus_sel && w_bus_wr)) && !w_wm && !w_bb_wr_own;
    assign o_bbus_rd_stb = w_b_rd_stb && !w_wm && !w_bb_rd_own;
    assign o_bbus_wr_stb = w_b_wr_stb && !w_wm && !w_bb_wr_own;
    assign o_wdat     = w_dma_busy ? w_dma_wdat : w_cpu_wdat;

    rico_5a22 u_cpu (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_be(1'b1), .i_rdy(w_rdy),
        .i_irq_n(w_irq_n), .i_nmi_n(w_nmi_n), .i_abort_n(i_abort_n),
        .i_dat(r_cpu_din), .o_dat(w_cpu_wdat), .o_adr(w_adr), .o_rd_wr_n(w_rd_wr_n),
        .o_vda(w_vda), .o_vpa(w_vpa), .o_vp_n(w_vp_n), .o_ml_n(w_ml_n), .o_mx(w_mx),
        .o_e(w_e)
    );

    snes_bbus u_bb (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_adr(w_b_adr), .i_dat(o_wdat),
        .i_wr_stb(w_b_wr_stb), .i_rd_stb(w_b_rd_stb), .i_h(o_h), .i_v(o_v), .i_field(o_field),
        .i_apu_from(i_apu_from), .o_apu_to(o_apu_to), .o_apu_wr(o_apu_wr), .o_dat(w_bb_dat),
        .o_rd_own(w_bb_rd_own), .o_wr_own(w_bb_wr_own)
    );

    snes_dma u_dma (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_we(w_dma_we), .i_re(w_dma_re),
        .i_adr(w_adr[15:0]), .i_dat(w_cpu_wdat), .i_v(o_v), .i_hblank(o_hblank),
        .i_vblank(o_vblank), .i_a_dat(r_cpu_din), .i_b_dat(w_b_din), .i_wait(w_cart_wait),
        .o_dat(w_dma_dat), .o_hit(w_dma_hit), .o_busy(w_dma_busy),
        .o_a_adr(w_dma_a_adr), .o_a_rd(w_dma_a_rd), .o_a_wr(w_dma_a_wr),
        .o_b_adr(w_dma_b_adr), .o_b_rd(w_dma_b_rd), .o_b_wr(w_dma_b_wr),
        .o_wdat(w_dma_wdat)
    );

    snes_cpu_io u_io (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_adr(w_adr), .i_rd_wr_n(w_rd_wr_n),
        .i_vda(w_vda), .i_vpa(w_vpa), .i_dat(w_cpu_wdat), .i_port1(i_port1),
        .i_port2(i_port2), .i_overscan(i_overscan), .i_interlace(i_interlace), .o_field(o_field), .i_hold(w_dma_busy || (|r_dma_busy_q)),
        .i_wait(w_cart_wait), .o_dat(w_io_dat), .o_hit(w_io_hit),
        .o_rdy(w_rdy), .o_nmi_n(w_nmi_n), .o_irq_n(w_irq_n), .o_dot_tick(o_dot_tick),
        .o_h(o_h), .o_v(o_v), .o_vblank(o_vblank), .o_hblank(o_hblank),
        .o_joy_latch(o_joy_latch), .o_joy_clk1(o_joy_clk1), .o_joy_clk2(o_joy_clk2),
        .o_fastrom(w_fastrom)
    );

endmodule : snes
`default_nettype wire
