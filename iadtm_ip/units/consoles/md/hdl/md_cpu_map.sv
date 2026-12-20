//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md_cpu_map.sv
//  Module:      md_cpu_map
//  Description:
//      Mega Drive 68000 address decode, /DTACK and read-data mux (the bus arbiter's
//      decode role). It decodes each mot_68000 bus cycle into one region, gives each
//      device its offset with the mirroring applied, answers /DTACK, and answers an
//      interrupt acknowledge (FC = 111) with /VPA (the VDP's levels are autovectored).
//
//        Region  Range              Device                          Ready input
//        CART    $000000-$3FFFFF    cartridge, word address A21-A1  i_cart_ready (reads)
//        Z80     $A00000-$A0FFFF    Z80 space, A15-A1               i_dev_ready
//        IO      $A10000-$A1001F    version and controller ports,   i_dev_ready
//                                   A4-A1
//        CTRL    $A11000-$A112FF    memory mode, Z80 BUSREQ, Z80    i_dev_ready
//                                   RESET: A9-A8 (A7-A1 mirrored)
//        TIME    $A13000-$A130FF    cartridge /TIME registers,      i_dev_ready
//                                   A7-A1
//        VDP     $C00000-$C0001F    VDP and PSG, A4-A1              i_dev_ready
//        WRAM    $E00000-$FFFFFF    64 KiB work RAM, A15-A1         (none)
//        EXP     $800000-$9FFFFF    expansion port, A23-A1, while   i_exp_ready
//                                   i_exp_mem_en is high
//                $A15100-$A153FF    the same, while i_exp_reg_en is high
//        NONE    everything else    reads $FFFF, writes ignored     (none)
//
//      No region has fixed wait states. A cartridge read holds /DTACK until
//      i_cart_ready, and a device cycle until i_dev_ready, so a slow cartridge (DDR), a
//      Z80 bus access or a full VDP FIFO stretches the cycle by whole CPU clocks, as
//      /DTACK does on the console.
//
//      Timing: i_ce is the 68000's clock enable (md_clkgen's o_ce_68k), and one
//      enabled clock is one bus state. /DTACK asserts once the cycle has had /AS low
//      for 2 bus states and its ready input is high, so the CPU samples it at the end
//      of S4 with no wait. The strobes o_cart_wr, o_wram_wr, o_dev_rd and o_dev_wr are
//      high for one MCLK, the last MCLK of the first bus state with a data strobe
//      asserted (S2 for a read, S4 for a write, when the write data has been on the bus
//      for a state), so a device clocked by MCLK takes exactly one. Read data must be
//      valid by the end of S6; a registered memory read from the address meets this.
//
//      TAS is one cycle with two halves: /AS stays asserted from its read to its write. The
//      console doesn't perform that write in work RAM (nor does MAME, and some games rely
//      on it), so o_wram_wr stays low for it; the cycle still ends normally. Other regions
//      take the write.
//
//      The expansion port is for an adapter in the cartridge slot (the 32X). With both
//      enables low, EXP decodes as NONE. Its reads work as the cartridge's: o_exp_rd is
//      high from the address until the cycle ends. A write waits too: o_exp_wr is high
//      for one MCLK, at the first enabled clock with a data strobe and i_exp_ready high,
//      so i_exp_ready means "the write can be taken now", and /DTACK answers with it.
//
//      VDP DMA reads (Gate 7) don't run 68000 cycles: while i_dma_rd is high (the 68000
//      is off the bus and /AS is high) the word at i_adr is on o_dma_dat: CART from the
//      cartridge, with o_cart_rd high and o_dma_ready following i_cart_ready, EXP from the
//      expansion port in the same way, and all the rest of
//      $800000-$FFFFFF from work RAM at A15-A1, as Genesis Plus GX models it but for the
//      Z80 and I/O ranges; $400000-$7FFFFF reads $FFFF.
//
//      o_region codes: 0 idle, 1 CART, 2 Z80, 3 IO, 4 CTRL, 5 TIME, 6 VDP, 7 WRAM,
//      8 NONE (unmapped), 9 IACK, 10 EXP.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_cpu_map
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // 68000 bus-state enable
    //------------------------------------------//---------------------------------------
    // 68000 bus                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_as_n,               // /AS
    input  wire           i_rd_wr_n,            // R/W: read (1) / write (0)
    input  wire           i_uds_n,              // /UDS (D15-D8, even byte)
    input  wire           i_lds_n,              // /LDS (D7-D0, odd byte)
    input  wire  [23:1]   i_adr,                // A23-A1
    input  wire  [ 2:0]   i_fc,                 // FC2-FC0
    output logic          o_dtack_n,            // /DTACK
    output logic          o_vpa_n,              // /VPA, interrupt acknowledge only
    output logic [15:0]   o_dat,                // Read data
    output logic          o_dat_oe,             // Drive o_dat onto the data bus
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 3:0]   o_region,             // Region of the current cycle (above)
    //------------------------------------------//---------------------------------------
    // VDP DMA reads                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_dma_rd,             // A DMA read of i_adr (level)
    output logic          o_dma_ready,          // Its word is ready
    output logic [15:0]   o_dma_dat,            // Its word
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cart_rd,            // A read cycle in CART
    output logic          o_cart_wr,            // Write pulse to CART (lanes on o_be)
    output logic [21:1]   o_cart_adr,           // Cartridge word address
    input  wire  [15:0]   i_cart_dat,           // Cartridge read data
    input  wire           i_cart_ready,         // The cartridge read's word is ready
    //------------------------------------------//---------------------------------------
    // Work RAM                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:1]   o_wram_adr,           // Work RAM word address
    output logic          o_wram_wr,            // Write pulse (lanes on o_be)
    input  wire  [15:0]   i_wram_dat,           // Work RAM read data
    //------------------------------------------//---------------------------------------
    // Devices                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 4:0]   o_dev_sel,            // One-hot {VDP, TIME, CTRL, IO, Z80}
    output logic          o_dev_rd,             // Read pulse to the selected device
    output logic          o_dev_wr,             // Write pulse to the selected device
    output logic [15:1]   o_dev_adr,            // Word offset within the device
    output logic [ 1:0]   o_be,                 // Byte enables {even, odd} = {~UDS, ~LDS}
    input  wire           i_dev_ready,          // The selected device can finish
    input  wire  [15:0]   i_z80_dat,            // Z80 space read data
    input  wire  [15:0]   i_io_dat,             // I/O read data
    input  wire  [15:0]   i_ctrl_dat,           // BUSREQ/RESET read data
    input  wire  [15:0]   i_time_dat,           // /TIME read data
    input  wire  [15:0]   i_vdp_dat,            // VDP read data
    //------------------------------------------//---------------------------------------
    // Expansion port                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_exp_mem_en,         // EXP takes $800000-$9FFFFF
    input  wire           i_exp_reg_en,         // EXP takes $A15100-$A153FF
    output logic          o_exp_rd,             // A read in EXP (level)
    output logic          o_exp_wr,             // Write pulse to EXP (lanes on o_be)
    input  wire  [15:0]   i_exp_dat,            // EXP read data
    input  wire           i_exp_ready           // The read's word is ready, or the write
                                                // can be taken
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] R_IDLE  = 4'd0;      // No cycle
    localparam logic [3:0] R_CART  = 4'd1;      // Cartridge
    localparam logic [3:0] R_Z80   = 4'd2;      // Z80 space
    localparam logic [3:0] R_IO    = 4'd3;      // Version and controller ports
    localparam logic [3:0] R_CTRL  = 4'd4;      // Memory mode, BUSREQ, RESET
    localparam logic [3:0] R_TIME  = 4'd5;      // Cartridge /TIME registers
    localparam logic [3:0] R_VDP   = 4'd6;      // VDP and PSG
    localparam logic [3:0] R_WRAM  = 4'd7;      // Work RAM and mirror
    localparam logic [3:0] R_NONE  = 4'd8;      // Unmapped
    localparam logic [3:0] R_IACK  = 4'd9;      // Interrupt acknowledge
    localparam logic [3:0] R_EXP   = 4'd10;     // Expansion port

    localparam logic [3:0] AS_CNT_MAX = 4'hF;   // Saturation of the /AS state count
    localparam logic [3:0] DTACK_AT   = 4'd2;   // /AS states before /DTACK with no wait
    localparam logic [15:0] OPEN_BUS  = 16'hFFFF;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 3:0]  r_as_cnt;                     // Bus states with /AS low this cycle
    logic         r_strb_q;                     // A data strobe was asserted last state
    logic         r_exp_done;                   // EXP has taken this cycle's write
    logic         r_rmw;                        // This /AS has had a read: a write now is TAS's

    // Combinational signals
    logic         c_iack;                       // Interrupt acknowledge cycle
    logic         c_cyc;                        // A memory cycle (not IACK)
    logic         c_strb;                       // A data strobe is asserted
    logic         c_strb_first;                 // First state with a data strobe
    logic [ 3:0]  c_map;                        // Region from the address alone
    logic         c_ready;                      // The region's ready input
    logic [15:0]  c_rdat;                       // Read data mux

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_iack       = !i_as_n && (i_fc == 3'b111);
    assign c_cyc        = !i_as_n && (i_fc != 3'b111);
    assign c_strb       = !i_uds_n || !i_lds_n;
    assign c_strb_first = c_cyc && c_strb && !r_strb_q;

    // The region of the address: the memory map contract.
    always_comb begin : ADDRESS_DECODE
        if (i_adr[23:22] == 2'b00)
            c_map = R_CART;
        else if (i_adr[23:16] == 8'hA0)
            c_map = R_Z80;
        else if ((i_adr[23:16] == 8'hA1) && (i_adr[15:5] == 11'h000))
            c_map = R_IO;
        else if ((i_adr[23:12] == 12'hA11) && (i_adr[11:8] <= 4'h2))
            c_map = R_CTRL;
        else if (i_adr[23:8] == 16'hA130)
            c_map = R_TIME;
        else if ((i_adr[23:16] == 8'hC0) && (i_adr[15:5] == 11'h000))
            c_map = R_VDP;
        else if (i_adr[23:21] == 3'b111)
            c_map = R_WRAM;
        else if (i_exp_mem_en && (i_adr[23:21] == 3'b100))
            c_map = R_EXP;
        else if (i_exp_reg_en && (i_adr[23:10] == 14'h2854) && (i_adr[9:8] != 2'b00))
            c_map = R_EXP;
        else
            c_map = R_NONE;
    end : ADDRESS_DECODE

    always_comb begin : READY_SELECT
        case (c_map)
            R_CART:                             c_ready = !i_rd_wr_n || i_cart_ready;
            R_Z80, R_IO, R_CTRL, R_TIME, R_VDP: c_ready = i_dev_ready;
            R_EXP:                              c_ready = i_exp_ready || r_exp_done;
            default:                            c_ready = 1'b1;
        endcase
    end : READY_SELECT

    always_comb begin : READ_MUX
        case (c_map)
            R_CART:  c_rdat = i_cart_dat;
            R_Z80:   c_rdat = i_z80_dat;
            R_IO:    c_rdat = i_io_dat;
            R_CTRL:  c_rdat = i_ctrl_dat;
            R_TIME:  c_rdat = i_time_dat;
            R_VDP:   c_rdat = i_vdp_dat;
            R_WRAM:  c_rdat = i_wram_dat;
            R_EXP:   c_rdat = i_exp_dat;
            default: c_rdat = OPEN_BUS;
        endcase
    end : READ_MUX

    // Device offsets, with each region's mirroring applied.
    always_comb begin : DEVICE_OFFSET
        case (c_map)
            R_Z80:   o_dev_adr = i_adr[15:1];
            R_IO:    o_dev_adr = {11'd0, i_adr[4:1]};
            R_CTRL:  o_dev_adr = {13'd0, i_adr[9:8]};
            R_TIME:  o_dev_adr = {8'd0, i_adr[7:1]};
            R_VDP:   o_dev_adr = {11'd0, i_adr[4:1]};
            default: o_dev_adr = 15'd0;
        endcase
    end : DEVICE_OFFSET

    assign o_dtack_n  = !(c_cyc && (r_as_cnt >= DTACK_AT) && c_ready);
    assign o_vpa_n    = !c_iack;
    assign o_dat      = c_rdat;
    // A read ends with its data strobes: TAS holds /AS on between its read and write.
    assign o_dat_oe   = c_cyc && c_strb && i_rd_wr_n;
    assign o_region   = c_iack ? R_IACK : (c_cyc ? c_map : R_IDLE);

    always_comb begin : DMA_MUX
        case (c_map)
            R_CART:  begin o_dma_ready = i_cart_ready; o_dma_dat = i_cart_dat; end
            R_EXP:   begin o_dma_ready = i_exp_ready;  o_dma_dat = i_exp_dat;  end
            default: begin o_dma_ready = 1'b1; o_dma_dat = i_adr[23] ? i_wram_dat : OPEN_BUS; end
        endcase
    end : DMA_MUX

    assign o_cart_rd  = (o_dat_oe || i_dma_rd) && (c_map == R_CART);
    assign o_cart_wr  = i_ce && c_strb_first && !i_rd_wr_n && (c_map == R_CART);
    assign o_cart_adr = i_adr[21:1];
    assign o_wram_adr = i_adr[15:1];
    assign o_wram_wr  = i_ce && c_strb_first && !i_rd_wr_n && (c_map == R_WRAM) && !r_rmw;

    assign o_dev_sel  = c_cyc ? {(c_map == R_VDP), (c_map == R_TIME), (c_map == R_CTRL),
                                 (c_map == R_IO), (c_map == R_Z80)} : 5'd0;
    assign o_dev_rd   = i_ce && c_strb_first &&  i_rd_wr_n && (o_dev_sel != 5'd0);
    assign o_dev_wr   = i_ce && c_strb_first && !i_rd_wr_n && (o_dev_sel != 5'd0);
    assign o_be       = {!i_uds_n, !i_lds_n};

    assign o_exp_rd   = (o_dat_oe || i_dma_rd) && (c_map == R_EXP);
    assign o_exp_wr   = i_ce && c_cyc && c_strb && !i_rd_wr_n && (c_map == R_EXP) &&
                        i_exp_ready && !r_exp_done;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BUS_STATE
        if (!i_rst_n) begin
            r_as_cnt   <= 4'd0;
            r_strb_q   <= 1'b0;
            r_exp_done <= 1'b0;
            r_rmw      <= 1'b0;
        end
        else if (i_ce) begin
            r_strb_q   <= c_cyc && c_strb;
            r_exp_done <= c_cyc && (r_exp_done || o_exp_wr);
            r_rmw      <= c_cyc && (r_rmw || o_dat_oe);
            if (i_as_n || (i_rd_wr_n && !c_strb))       // ...or between TAS's read and write
                r_as_cnt <= 4'd0;
            else if (r_as_cnt != AS_CNT_MAX)
                r_as_cnt <= r_as_cnt + 4'd1;
        end
    end : BUS_STATE

endmodule : md_cpu_map
`default_nettype wire
