//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_ppu.sv
//  Module:      snes_ppu
//  Description:
//      PPU on the B-bus ($2100-$213F): registers, memories and snes_ppu_render, which draws
//      from them and outputs a picture (see that block for what it models).
//        $2100-$2133  every written byte is kept and exported on o_regs ($00 at bit 0)
//        $2102-$2104, $2138  OAM (256 words + 32 bytes)
//        $2115-$2119, $2139/$213A  VRAM (32 K words): step, remap, prefetch latch
//        $2121/$2122, $213B  CGRAM (256 x 15 bits)
//        $211B/$211C, $2134-$2136  signed M7A x M7B high byte multiply
//        $213E  STAT77: time and range over flags, version 1
//      VRAM and OAM writes land only in V-blank or forced blank, CGRAM writes also in
//      H-blank; a blocked write still moves the address. A VRAM read outside those windows
//      leaves the prefetch latch unchanged. Reads of write-only registers return the PPU1
//      open-bus latch. $2137, $213C, $213D and $213F are not decoded here (snes_bbus).
//      The caller must hold i_adr for at least two clocks before sampling o_dat.
//
//  Date:        2026-11-05
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_ppu
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_adr,                // B-bus address ($21xx low byte)
    input  wire  [7:0]    i_dat,                // Write data
    input  wire           i_wr_stb,             // Write strobe (once per access)
    input  wire           i_rd_stb,             // Read strobe (once per access)
    output logic [7:0]    o_dat,                // Read data for i_adr
    output logic          o_hit,                // i_adr reads from this device
    //------------------------------------------//---------------------------------------
    // Timing and register export               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank,             // In V-blank
    input  wire           i_hblank,             // In H-blank
    input  wire  [8:0]    i_h,                  // Dot counter
    input  wire  [8:0]    i_v,                  // Line counter
    input  wire           i_dot_tick,           // One dot elapsed
    input  wire           i_field,              // Interlace field
    output logic [415:0]  o_regs,               // Last bytes written to $2100-$2133
    //------------------------------------------//---------------------------------------
    // Video                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_pix_valid,          // One pulse per visible dot
    output wire  [7:0]    o_x,                  // Column
    output wire  [7:0]    o_y,                  // Display line (1 is the first)
    output wire  [14:0]   o_main,               // Pixel {B,G,R}, after brightness
    output wire  [14:0]   o_sub,                // Earlier half-pixel in 512-wide modes, else o_main
    output wire           o_overrun             // A line did not finish in time (sticky)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0] ADR_OAMADDL  = 8'h02;
    localparam logic [7:0] ADR_OAMADDH  = 8'h03;
    localparam logic [7:0] ADR_OAMDATA  = 8'h04;
    localparam logic [7:0] ADR_M7HOFS   = 8'h0D;
    localparam logic [7:0] ADR_M7VOFS   = 8'h0E;
    localparam logic [7:0] ADR_BG4VOFS  = 8'h14;
    localparam logic [7:0] ADR_COLDATA  = 8'h32;
    localparam logic [7:0] ADR_M7C      = 8'h1D;
    localparam logic [7:0] ADR_M7D      = 8'h1E;
    localparam logic [7:0] ADR_M7X      = 8'h1F;
    localparam logic [7:0] ADR_VMADDL   = 8'h16;
    localparam logic [7:0] ADR_VMADDH   = 8'h17;
    localparam logic [7:0] ADR_VMDATAL  = 8'h18;
    localparam logic [7:0] ADR_VMDATAH  = 8'h19;
    localparam logic [7:0] ADR_M7A      = 8'h1B;
    localparam logic [7:0] ADR_M7B      = 8'h1C;
    localparam logic [7:0] ADR_M7Y      = 8'h20;
    localparam logic [7:0] ADR_CGADD    = 8'h21;
    localparam logic [7:0] ADR_CGDATA   = 8'h22;
    localparam logic [7:0] ADR_LAST_WR  = 8'h33;
    localparam logic [7:0] ADR_MPYL     = 8'h34;
    localparam logic [7:0] ADR_MPYM     = 8'h35;
    localparam logic [7:0] ADR_MPYH     = 8'h36;
    localparam logic [7:0] ADR_SLHV     = 8'h37;
    localparam logic [7:0] ADR_RDOAM    = 8'h38;
    localparam logic [7:0] ADR_RDVRAML  = 8'h39;
    localparam logic [7:0] ADR_RDVRAMH  = 8'h3A;
    localparam logic [7:0] ADR_RDCGRAM  = 8'h3B;
    localparam logic [7:0] ADR_OPHCT    = 8'h3C;
    localparam logic [7:0] ADR_OPVCT    = 8'h3D;
    localparam logic [7:0] ADR_STAT77   = 8'h3E;
    localparam logic [7:0] ADR_STAT78   = 8'h3F;
    localparam logic [3:0] PPU1_VERSION = 4'd1;
    localparam logic [8:0] H_PICTURE    = 9'd22;   // First dot of the picture
    localparam int         INIDISP_BIT  = 0;    // o_regs bit of byte $00
    localparam int         VMAIN_BIT    = 168;  // o_regs bit of byte $15
    localparam logic [415:0] REGS_RESET = 416'h80;  // Forced blank set out of reset

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check" *) logic [7:0]  r_vram_lo [0:32767];
    (* ramstyle = "M9K, no_rw_check" *) logic [7:0]  r_vram_hi [0:32767];
    (* ramstyle = "M9K, no_rw_check" *) logic [14:0] r_cgram   [0:255];
    (* ramstyle = "M9K, no_rw_check" *) logic [15:0] r_oam_lo  [0:255];
    (* ramstyle = "M9K, no_rw_check" *) logic [7:0]  r_oam_hi  [0:31];
    logic [7:0]          r_vram_lo_q;           // VRAM low byte at the remapped address
    logic [7:0]          r_vram_hi_q;           // VRAM high byte at the remapped address
    logic [14:0]         r_cgram_q;             // CGRAM word at r_cgadd
    logic [15:0]         r_oam_lo_q;            // OAM low-table word at r_oam_adr
    logic [7:0]          r_oam_hi_q;            // OAM high-table byte at r_oam_adr
    logic [14:0]         r_vmadd;               // VRAM word address
    logic [15:0]         r_vram_latch;          // VRAM read prefetch latch
    logic [1:0]          r_prefetch;            // Latch reload after a VMADD write
    logic [7:0]          r_cgadd;               // CGRAM word address
    logic                r_cg_byte;             // CGRAM byte toggle (reads and writes)
    logic [7:0]          r_cg_latch;            // CGRAM low byte held for the second write
    logic [8:0]          r_oamadd;              // OAM reload word address
    logic [9:0]          r_oam_adr;             // OAM internal byte address
    logic [7:0]          r_oam_latch;           // OAM even byte held for the odd write
    logic                r_vblank_q;            // i_vblank delayed, for the OAM reload
    logic [15:0]         r_m7a;                 // Mode 7 multiplicand
    logic [7:0]          r_m7b_hi;              // Last byte written to M7B
    logic [7:0]          r_m7_latch;            // Mode 7 shared write-twice latch
    logic [23:0]         r_mpy;                 // Signed M7A x M7B product
    logic [7:0]          r_mdr1;                // PPU1 open-bus latch
    logic [415:0]        r_regs;                // Written register bytes
    logic [39:0]         r_bg_hofs;             // BG1-4 horizontal scroll
    logic [39:0]         r_bg_vofs;             // BG1-4 vertical scroll
    logic [7:0]          r_bgofs_latch;         // Shared scroll write-twice latch
    logic [2:0]          r_bghofs_latch;        // Low bits of the horizontal scrolls
    logic [15:0]         r_m7b;                 // Mode 7 matrix B
    logic [15:0]         r_m7c;                 // Mode 7 matrix C
    logic [15:0]         r_m7d;                 // Mode 7 matrix D
    logic [12:0]         r_m7x;                 // Mode 7 center X
    logic [12:0]         r_m7y;                 // Mode 7 center Y
    logic [12:0]         r_m7hofs;              // Mode 7 horizontal scroll
    logic [12:0]         r_m7vofs;              // Mode 7 vertical scroll
    logic [14:0]         r_fixed;               // COLDATA fixed color

    // Combinational signals
    logic [14:0]         c_vram_adr;            // Remapped VRAM word address
    logic [14:0]         c_vram_step;           // VRAM address step
    logic [7:0]          c_oam_rd;              // OAM byte at r_oam_adr
    logic [7:0]          c_rd_dat;              // Read data for readable PPU1 registers
    logic                c_rd_ppu1;             // i_adr is a readable PPU1 register

    // Wire / connectivity signals
    wire                 w_sel;                 // i_adr is in $2100-$213F
    wire                 w_wr;                  // Write strobe in range
    wire                 w_rd;                  // Read strobe in range
    wire                 w_force_blank;         // INIDISP forced blank
    wire                 w_vmain_hi;            // VMAIN: step on the high-byte access
    wire [1:0]           w_vmain_remap;         // VMAIN: address remap
    wire [1:0]           w_vmain_step;          // VMAIN: address step select
    wire                 w_vram_open;           // VRAM and OAM accessible
    wire                 w_cgram_open;          // CGRAM accessible
    wire                 w_vram_rd_step;        // VRAM data read that reloads the latch
    wire                 w_vram_wr_step;        // VRAM data write that moves the address
    wire                 w_oam_wr_adr;          // Write to OAMADD
    wire [8:0]           w_oamadd_next;         // OAMADD after this write
    wire                 w_cg_wr;               // Write to CGDATA
    wire                 w_cg_rd;               // Read of RDCGRAM
    wire                 w_oam_wr;              // Write to OAMDATA
    wire                 w_ren_busy;            // The renderer owns the read ports
    wire [14:0]          w_ren_vram_lo;         // Its VRAM addresses
    wire [14:0]          w_ren_vram_hi;
    wire [7:0]           w_ren_oam_lo;          // Its OAM addresses
    wire [4:0]           w_ren_oam_hi;
    wire [14:0]          w_vram_lo_adr;         // VRAM ports
    wire [14:0]          w_vram_hi_adr;
    wire [7:0]           w_oam_lo_radr;         // OAM read ports
    wire [4:0]           w_oam_hi_radr;
    wire                 w_time_over;           // Sprite flags
    wire                 w_range_over;
    wire                 w_cg_store;            // A CGRAM word is written
    wire [14:0]          w_cg_wdat;
    wire [6:0]           w_first_sprite;        // Priority rotation

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_sel          = (i_adr[7:6] == 2'b00);
    assign w_wr           = i_wr_stb && w_sel;
    assign w_rd           = i_rd_stb && w_sel;
    assign w_force_blank  = r_regs[INIDISP_BIT + 7];
    assign w_vmain_hi     = r_regs[VMAIN_BIT + 7];
    assign w_vmain_remap  = r_regs[VMAIN_BIT + 2 +: 2];
    assign w_vmain_step   = r_regs[VMAIN_BIT +: 2];
    assign w_vram_open    = i_vblank || w_force_blank;
    // CGRAM stays open from the H-blank until the picture starts.
    assign w_cgram_open   = w_vram_open || i_hblank || (i_h < H_PICTURE);
    assign w_vram_rd_step = w_rd && (i_adr == (w_vmain_hi ? ADR_RDVRAMH : ADR_RDVRAML));
    assign w_vram_wr_step = w_wr && (i_adr == (w_vmain_hi ? ADR_VMDATAH : ADR_VMDATAL));
    assign w_oam_wr_adr   = w_wr && ((i_adr == ADR_OAMADDL) || (i_adr == ADR_OAMADDH));
    assign w_oamadd_next  = (i_adr == ADR_OAMADDL) ? {r_oamadd[8], i_dat}
                                                   : {i_dat[0], r_oamadd[7:0]};
    assign w_cg_wr        = w_wr && (i_adr == ADR_CGDATA);
    assign w_cg_rd        = w_rd && (i_adr == ADR_RDCGRAM);
    assign w_oam_wr       = w_wr && (i_adr == ADR_OAMDATA);
    assign o_regs         = r_regs;
    assign w_vram_lo_adr  = w_ren_busy ? w_ren_vram_lo : c_vram_adr;
    assign w_vram_hi_adr  = w_ren_busy ? w_ren_vram_hi : c_vram_adr;
    assign w_oam_lo_radr  = w_ren_busy ? w_ren_oam_lo : r_oam_adr[8:1];
    assign w_oam_hi_radr  = w_ren_busy ? w_ren_oam_hi : r_oam_adr[4:0];
    assign w_cg_store     = w_cg_wr && r_cg_byte && w_cgram_open;
    assign w_cg_wdat      = {i_dat[6:0], r_cg_latch};
    assign w_first_sprite = r_regs[8*3 + 7] ? r_oamadd[7:1] : 7'd0;
    assign o_hit          = w_sel && (i_adr != ADR_SLHV) && (i_adr != ADR_OPHCT)
                            && (i_adr != ADR_OPVCT) && (i_adr != ADR_STAT78);

    always_comb begin : VRAM_ADDRESS
        case (w_vmain_remap)
            2'd0:    c_vram_adr = r_vmadd;
            2'd1:    c_vram_adr = {r_vmadd[14:8],  r_vmadd[4:0], r_vmadd[7:5]};
            2'd2:    c_vram_adr = {r_vmadd[14:9],  r_vmadd[5:0], r_vmadd[8:6]};
            default: c_vram_adr = {r_vmadd[14:10], r_vmadd[6:0], r_vmadd[9:7]};
        endcase
        case (w_vmain_step)
            2'd0:    c_vram_step = 15'd1;
            2'd1:    c_vram_step = 15'd32;
            default: c_vram_step = 15'd128;
        endcase
    end : VRAM_ADDRESS

    always_comb begin : READ_DATA
        if (r_oam_adr[9])    c_oam_rd = r_oam_hi_q;
        else if (r_oam_adr[0]) c_oam_rd = r_oam_lo_q[15:8];
        else                 c_oam_rd = r_oam_lo_q[7:0];

        c_rd_ppu1 = 1'b1;
        c_rd_dat  = r_mdr1;
        case (i_adr)
            ADR_MPYL:    c_rd_dat = r_mpy[7:0];
            ADR_MPYM:    c_rd_dat = r_mpy[15:8];
            ADR_MPYH:    c_rd_dat = r_mpy[23:16];
            ADR_RDOAM:   c_rd_dat = c_oam_rd;
            ADR_RDVRAML: c_rd_dat = r_vram_latch[7:0];
            ADR_RDVRAMH: c_rd_dat = r_vram_latch[15:8];
            ADR_STAT77:  c_rd_dat = {w_time_over, w_range_over, 1'b0, r_mdr1[4], PPU1_VERSION};
            default:     c_rd_ppu1 = 1'b0;
        endcase

        // CGRAM belongs to PPU2: its high-byte bit 7 is PPU2 open bus, not modelled (0).
        if (i_adr == ADR_RDCGRAM)
            o_dat = r_cg_byte ? {1'b0, r_cgram_q[14:8]} : r_cgram_q[7:0];
        else
            o_dat = c_rd_dat;
    end : READ_DATA

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MEMORIES
        r_vram_lo_q <= r_vram_lo[w_vram_lo_adr];
        r_vram_hi_q <= r_vram_hi[w_vram_hi_adr];
        r_cgram_q   <= r_cgram[r_cgadd];
        r_oam_lo_q  <= r_oam_lo[w_oam_lo_radr];
        r_oam_hi_q  <= r_oam_hi[w_oam_hi_radr];
        if (w_wr && (i_adr == ADR_VMDATAL) && w_vram_open) r_vram_lo[w_vram_lo_adr] <= i_dat;
        if (w_wr && (i_adr == ADR_VMDATAH) && w_vram_open) r_vram_hi[w_vram_hi_adr] <= i_dat;
        if (w_cg_store) r_cgram[r_cgadd] <= w_cg_wdat;
        if (w_oam_wr && w_vram_open) begin
            if (r_oam_adr[9]) r_oam_hi[r_oam_adr[4:0]] <= i_dat;
            else if (r_oam_adr[0]) r_oam_lo[r_oam_adr[8:1]] <= {i_dat, r_oam_latch};
        end
    end : MEMORIES

    always_ff @(posedge i_clk) begin : MULTIPLY
        r_mpy <= 24'($signed(r_m7a) * $signed(r_m7b_hi));
    end : MULTIPLY

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_regs       <= REGS_RESET;
            r_vmadd      <= '0;
            r_vram_latch <= '0;
            r_prefetch   <= '0;
            r_cgadd      <= '0;
            r_cg_byte    <= 1'b0;
            r_cg_latch   <= '0;
            r_oamadd     <= '0;
            r_oam_adr    <= '0;
            r_oam_latch  <= '0;
            r_vblank_q   <= 1'b0;
            r_m7a        <= '0;
            r_m7b_hi     <= '0;
            r_m7_latch   <= '0;
            r_mdr1       <= '0;
            r_bg_hofs    <= '0;
            r_bg_vofs    <= '0;
            r_bgofs_latch  <= '0;
            r_bghofs_latch <= '0;
            r_m7b        <= '0;
            r_m7c        <= '0;
            r_m7d        <= '0;
            r_m7x        <= '0;
            r_m7y        <= '0;
            r_m7hofs     <= '0;
            r_m7vofs     <= '0;
            r_fixed      <= '0;
        end
        else begin
            r_vblank_q <= i_vblank;
            if (w_wr && (i_adr <= ADR_LAST_WR)) r_regs[{i_adr[5:0], 3'b000} +: 8] <= i_dat;
            if (w_rd && c_rd_ppu1) r_mdr1 <= c_rd_dat;

            // VRAM: a VMADD write reloads the latch once the new address has been read.
            r_prefetch <= {r_prefetch[0], w_wr && ((i_adr == ADR_VMADDL) || (i_adr == ADR_VMADDH))};
            if (w_wr && (i_adr == ADR_VMADDL)) r_vmadd[7:0] <= i_dat;
            else if (w_wr && (i_adr == ADR_VMADDH)) r_vmadd[14:8] <= i_dat[6:0];
            else if (w_vram_rd_step || w_vram_wr_step) r_vmadd <= r_vmadd + c_vram_step;
            if ((r_prefetch[1] || w_vram_rd_step) && w_vram_open)
                r_vram_latch <= {r_vram_hi_q, r_vram_lo_q};

            // CGRAM: one byte toggle for reads and writes, the second byte moves the address.
            if (w_wr && (i_adr == ADR_CGADD)) begin
                r_cgadd   <= i_dat;
                r_cg_byte <= 1'b0;
            end
            else if (w_cg_wr || w_cg_rd) begin
                r_cg_byte <= !r_cg_byte;
                if (r_cg_byte) r_cgadd <= r_cgadd + 8'd1;
            end
            if (w_cg_wr && !r_cg_byte) r_cg_latch <= i_dat;

            // OAM: an OAMADD write, or V-blank outside forced blank, reloads the address.
            if (w_oam_wr_adr) begin
                r_oamadd  <= w_oamadd_next;
                r_oam_adr <= {w_oamadd_next, 1'b0};
            end
            else if (w_oam_wr || (w_rd && (i_adr == ADR_RDOAM))) begin
                r_oam_adr <= r_oam_adr + 10'd1;
            end
            else if (i_vblank && !r_vblank_q && !w_force_blank) begin
                r_oam_adr <= {r_oamadd, 1'b0};
            end
            if (w_oam_wr && !r_oam_adr[0]) r_oam_latch <= i_dat;

            // Mode 7: M7A and M7B load {data, latch}; the latch is shared with the offsets.
            if (w_wr && ((i_adr == ADR_M7HOFS) || (i_adr == ADR_M7VOFS)
                         || ((i_adr >= ADR_M7A) && (i_adr <= ADR_M7Y))))
                r_m7_latch <= i_dat;
            if (w_wr && (i_adr == ADR_M7A)) r_m7a <= {i_dat, r_m7_latch};
            if (w_wr && (i_adr == ADR_M7B)) r_m7b_hi <= i_dat;
            if (w_wr && (i_adr == ADR_M7HOFS)) r_m7hofs <= 13'({i_dat, r_m7_latch});
            if (w_wr && (i_adr == ADR_M7VOFS)) r_m7vofs <= 13'({i_dat, r_m7_latch});
            if (w_wr && (i_adr == ADR_M7B)) r_m7b <= {i_dat, r_m7_latch};
            if (w_wr && (i_adr == ADR_M7C)) r_m7c <= {i_dat, r_m7_latch};
            if (w_wr && (i_adr == ADR_M7D)) r_m7d <= {i_dat, r_m7_latch};
            if (w_wr && (i_adr == ADR_M7X)) r_m7x <= 13'({i_dat, r_m7_latch});
            if (w_wr && (i_adr == ADR_M7Y)) r_m7y <= 13'({i_dat, r_m7_latch});

            // Background scroll: $210D-$2114, odd addresses horizontal, sharing their latches.
            if (w_wr && (i_adr >= ADR_M7HOFS) && (i_adr <= ADR_BG4VOFS)) begin
                r_bgofs_latch <= i_dat;
                if (i_adr[0]) begin
                    r_bg_hofs[10*int'(3'(i_adr[3:1] - 3'd6)) +: 10]
                        <= {i_dat[1:0], r_bgofs_latch[7:3], r_bghofs_latch};
                    r_bghofs_latch <= i_dat[2:0];
                end
                else begin
                    r_bg_vofs[10*int'(3'(i_adr[3:1] - 3'd7)) +: 10] <= {i_dat[1:0], r_bgofs_latch};
                end
            end

            // Fixed color: each write sets the channels it selects.
            if (w_wr && (i_adr == ADR_COLDATA)) begin
                if (i_dat[5]) r_fixed[4:0]   <= i_dat[4:0];
                if (i_dat[6]) r_fixed[9:5]   <= i_dat[4:0];
                if (i_dat[7]) r_fixed[14:10] <= i_dat[4:0];
            end
        end
    end : REGISTERS

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    snes_ppu_render
    u_render
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        //-----------------------------------------//------------------------------------
        // Timing                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_h                ( i_h               ), // [I][9]   Dot counter
        .i_v                ( i_v               ), // [I][9]   Line counter
        .i_dot_tick         ( i_dot_tick        ), // [I][1]   One dot elapsed
        .i_field            ( i_field           ), // [I][1]   Interlace field
        //-----------------------------------------//------------------------------------
        // Registers                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_regs             ( r_regs            ), // [I][416] Register bytes
        .i_bg_hofs          ( r_bg_hofs         ), // [I][40]  BG horizontal scroll
        .i_bg_vofs          ( r_bg_vofs         ), // [I][40]  BG vertical scroll
        .i_m7a              ( r_m7a             ), // [I][16]  Matrix A
        .i_m7b              ( r_m7b             ), // [I][16]  Matrix B
        .i_m7c              ( r_m7c             ), // [I][16]  Matrix C
        .i_m7d              ( r_m7d             ), // [I][16]  Matrix D
        .i_m7x              ( r_m7x             ), // [I][13]  Center X
        .i_m7y              ( r_m7y             ), // [I][13]  Center Y
        .i_m7hofs           ( r_m7hofs          ), // [I][13]  Mode 7 scroll X
        .i_m7vofs           ( r_m7vofs          ), // [I][13]  Mode 7 scroll Y
        .i_fixed            ( r_fixed           ), // [I][15]  Fixed color
        .i_first_sprite     ( w_first_sprite    ), // [I][7]   Priority rotation
        //-----------------------------------------//------------------------------------
        // CGRAM writes                            // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_cg_wr            ( w_cg_store        ), // [I][1]   CGRAM write
        .i_cg_adr           ( r_cgadd           ), // [I][8]   CGRAM address
        .i_cg_wdat          ( w_cg_wdat         ), // [I][15]  CGRAM data
        //-----------------------------------------//------------------------------------
        // VRAM and OAM                            // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_mem_busy         ( w_ren_busy        ), // [O][1]   Owns the read ports
        .o_vram_lo_adr      ( w_ren_vram_lo     ), // [O][15]  VRAM low address
        .o_vram_hi_adr      ( w_ren_vram_hi     ), // [O][15]  VRAM high address
        .i_vram_lo          ( r_vram_lo_q       ), // [I][8]   VRAM low byte
        .i_vram_hi          ( r_vram_hi_q       ), // [I][8]   VRAM high byte
        .o_oam_lo_adr       ( w_ren_oam_lo      ), // [O][8]   OAM word address
        .o_oam_hi_adr       ( w_ren_oam_hi      ), // [O][5]   OAM high address
        .i_oam_lo           ( r_oam_lo_q        ), // [I][16]  OAM word
        .i_oam_hi           ( r_oam_hi_q        ), // [I][8]   OAM high byte
        //-----------------------------------------//------------------------------------
        // Status                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_time_over        ( w_time_over       ), // [O][1]   Time over
        .o_range_over       ( w_range_over      ), // [O][1]   Range over
        .o_overrun          ( o_overrun         ), // [O][1]   Line overrun
        //-----------------------------------------//------------------------------------
        // Video                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_pix_valid        ( o_pix_valid       ), // [O][1]   Pixel strobe
        .o_x                ( o_x               ), // [O][8]   Column
        .o_y                ( o_y               ), // [O][8]   Line
        .o_main             ( o_main            ), // [O][15]  Pixel
        .o_sub              ( o_sub             )); // [O][15]  Half-pixel

endmodule : snes_ppu
`default_nettype wire
