//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_sd_save.sv
//  Module:      zedboard_sd_save
//  Description:
//      A console's save memory (a cartridge's battery RAM or EEPROM) kept on the SD card,
//      between zedboard_sd_loader and the board's DDR writer.
//
//      Load: the card image's save file is the one whose address is SAVE_ADR (made by
//      zedboard_sd_image.py, see the board's Makefile). Its bytes do not go on to the DDR
//      (o_we is the loader's o_we less them); they are written into the save memory, word w
//      = bytes 2w and 2w + 1, the even one in bits 15:8. Its first card block and its length
//      in blocks are kept: the save region. Only a card that loaded whole (i_ld_loaded) with
//      a save file has one; with none (a cartridge loaded over JTAG, another card) nothing
//      is ever written to the card.
//
//      Save: i_dirty (the memory was written by the console) is answered by o_clean at once,
//      and the save is pending. Once no write has come for 2^QUIET clocks, or when the
//      board asks for a new load (i_ld_req_n low: BTNC, which reads the card again),
//      zedboard_sd_saver writes the region's blocks back where they were read. A new load
//      waits for that: o_ld_rst_n, the loader's reset, stays low until the save is on the
//      card, or the card would give the older save back. A write during the save makes it
//      pending again.
//
//      Sharing the card with a third reader (the Saturn's disc, FEAT-082): o_want rises when a
//      save is due, and it starts once i_free says that the reader has left the card, which
//      it must do until o_want and o_busy are low. Alone on the card, tie i_free to 1.
//
//      SD pins: the saver's while it writes, otherwise the loader's.
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_sd_save
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] SAVE_ADR = 32'h0070_0000, // The save file's address (512-aligned)
    parameter int          AW       = 15,       // Save memory word address width (2^(AW+1) bytes, <= 128 blocks)
    parameter int          HALF     = 4,        // The saver's SPI clock: i_clk / (2 x HALF)
    parameter int          QUIET    = 25        // log2 clocks without a write before saving
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK]
    input  wire           i_rst_n,              // Power-on reset only (not BTNC)
    // zedboard_sd_loader
    input  wire           i_ld_req_n,           // Low: the board resets the loader (BTNC)
    output logic          o_ld_rst_n,           // The loader's reset: i_ld_req_n, held for a save
    input  wire           i_ld_we,
    input  wire  [31:0]   i_ld_wadr,
    input  wire  [7:0]    i_ld_wdat,
    input  wire  [31:0]   i_ld_blk,
    input  wire           i_ld_hc,
    input  wire           i_ld_busy,
    input  wire           i_ld_loaded,
    input  wire           i_ld_cs,
    input  wire           i_ld_sclk,
    input  wire           i_ld_mosi,
    output logic          o_we,                 // The loader's bytes less the save's: to the DDR
    // The card
    output logic          o_cs,
    output logic          o_sclk,
    output logic          o_mosi,
    input  wire           i_miso,
    // The save memory (port B of md_cart's RAM)
    output logic [AW-1:0] o_madr,               // Word address
    output logic          o_mwr,                // Write
    output logic [15:0]   o_mdat,               // Write data, {even, odd}
    input  wire  [15:0]   i_mrdat,              // Read data, one clock after o_madr
    input  wire           i_dirty,              // The console wrote the memory
    output logic          o_clean,              // Clear i_dirty
    // Another reader of the card
    output logic          o_want,               // A save is due: leave the card
    input  wire           i_free,               // It is left (or there is no other reader)
    // Status
    output logic [7:0]    o_nblk,               // The save region's blocks (0: none)
    output logic          o_pend,               // A save waits
    output logic          o_busy,               // Writing the card
    output logic          o_err,                // The last write failed (o_err_code)
    output logic [2:0]    o_err_code,
    output logic [7:0]    o_count               // Saves written (wraps)
);

    localparam logic [31:0] SAVE_LEN = 32'd1 << (AW + 1);

    //-----------------------------------------------------------------------------------
    // Load: the save file into the memory, its blocks remembered
    //-----------------------------------------------------------------------------------
    wire          w_in    = (i_ld_wadr >= SAVE_ADR) && (i_ld_wadr < SAVE_ADR + SAVE_LEN);
    wire  [AW:0]  w_off   = (AW+1)'(i_ld_wadr - SAVE_ADR);
    wire          w_saver_busy;
    wire  [AW-1:0] w_saver_adr;
    logic [7:0]   r_even;
    logic [AW-1:0] r_wadr;
    logic [31:0]  r_blk0;
    logic         r_hc;                         // The card's addressing, kept: a new load resets the loader's
    logic         r_run_d, r_valid, r_flush;
    wire          w_run = i_ld_busy && o_ld_rst_n;  // The loader is reading the card

    assign o_we = i_ld_we && !w_in;

    always_ff @(posedge i_clk) begin : LOAD
        o_mwr   <= 1'b0;
        r_run_d <= w_run;
        if (!i_rst_n) begin
            o_nblk <= '0; r_valid <= 1'b0;
        end else begin
            if (w_run && !r_run_d) begin            // A load begins: forget the region
                o_nblk <= '0; r_valid <= 1'b0;
            end
            if (!w_run && r_run_d)                  // It ended: a region only if it loaded
                r_valid <= i_ld_loaded && (o_nblk != 8'd0);
            if (i_ld_we && w_in) begin
                if (w_off == '0) begin r_blk0 <= i_ld_blk; r_hc <= i_ld_hc; end
                if (w_off[8:0] == 9'd0) o_nblk <= 8'(w_off >> 9) + 8'd1;
                if (!w_off[0]) r_even <= i_ld_wdat;
                else begin
                    o_mwr  <= 1'b1;
                    r_wadr <= w_off[AW:1];
                    o_mdat <= {r_even, i_ld_wdat};
                end
            end
        end
    end : LOAD

    assign o_madr = w_saver_busy ? w_saver_adr : r_wadr;

    //-----------------------------------------------------------------------------------
    // Save: pending after a write, written once quiet or before the loader reads again
    //-----------------------------------------------------------------------------------
    logic [QUIET:0] r_quiet;
    logic           r_start;
    wire            w_ld_idle = !i_ld_busy || !o_ld_rst_n;  // The loader leaves the pins

    always_ff @(posedge i_clk) begin : SAVE
        o_clean <= 1'b0;
        r_start <= 1'b0;
        if (!i_rst_n) begin
            o_pend <= 1'b0; r_quiet <= '0; r_flush <= 1'b0;
        end else begin
            // A new load asked for with a save to write: the loader waits for it
            if (!i_ld_req_n && r_valid && (o_pend || w_saver_busy || r_start)) r_flush <= 1'b1;
            else if (!o_pend && !w_saver_busy && !r_start) r_flush <= 1'b0;
            if (i_dirty && r_valid) begin
                o_clean <= 1'b1; o_pend <= 1'b1; r_quiet <= '0;
            end else if (o_pend && !r_quiet[QUIET])
                r_quiet <= r_quiet + 1'b1;
            if (o_want && i_free && !i_dirty) begin
                r_start <= 1'b1; o_pend <= 1'b0;
            end
        end
    end : SAVE

    assign o_want = o_pend && !w_saver_busy && !r_start && w_ld_idle && r_valid &&
                    (r_quiet[QUIET] || !o_ld_rst_n);
    assign o_ld_rst_n = i_ld_req_n && !r_flush;
    assign o_busy = w_saver_busy || r_start;

    wire w_s_cs, w_s_sclk, w_s_mosi;
    zedboard_sd_saver #( .HALF ( HALF ), .AW ( AW ) ) u_saver (
        .i_clk ( i_clk ), .i_rst_n ( i_rst_n ),
        .i_start ( r_start ), .i_hc ( r_hc ), .i_blk0 ( r_blk0 ), .i_nblk ( o_nblk ),
        .o_cs ( w_s_cs ), .o_sclk ( w_s_sclk ), .o_mosi ( w_s_mosi ), .i_miso ( i_miso ),
        .o_radr ( w_saver_adr ), .i_rdat ( i_mrdat ),
        .o_busy ( w_saver_busy ), .o_err ( o_err ), .o_err_code ( o_err_code ),
        .o_count ( o_count ));

    assign o_cs   = w_saver_busy ? w_s_cs   : i_ld_cs;
    assign o_sclk = w_saver_busy ? w_s_sclk : i_ld_sclk;
    assign o_mosi = w_saver_busy ? w_s_mosi : i_ld_mosi;

endmodule : zedboard_sd_save
`default_nettype wire
