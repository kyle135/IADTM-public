//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_ddr_cart.sv
//  Module:      snes_ddr_cart
//  Description:
//      An SNES cartridge ROM of up to 4 MB in the Zynq PS DDR, reached over an AXI3 HP
//      port (64 bits) on the master clock, with a direct-mapped read cache in block RAM.
//
//      Loading (the SNES held in reset): i_we writes ROM byte i_wadr; bytes must arrive in
//      increasing order from a multiple of 8, and every eighth (i_wadr[2:0] = 7) sends the
//      eight as one single-beat write to BASE + i_wadr. o_busy is high while a write is
//      outstanding or the cache tags are being cleared (after reset): keep the SNES in
//      reset until it falls.
//
//      Reading: i_rd marks a real cartridge read of ROM byte i_adr. The cache's block RAM is
//      read at i_adr every clock, so a hit answers a clock after the address appears, as
//      the built-in ROM does. o_rdy says o_dat is the byte at i_adr in this clock. On a
//      miss (i_rd with the address a clock old and no hit) the 2^LINE_ADR-byte line is
//      fetched with one INCR burst of 4 beats; o_rdy stays low until the line is in.
//
//      Errors (o_err, sticky until reset): a write or read response other than OKAY, or
//      no AXI handshake for TIMEOUT clocks (e.g. ps7_init has not run: the DDR is not up
//      and the HP port never answers). After a timeout the cart gives up the transfer.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_ddr_cart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CACHE_ADR = 16,      // Cache bytes, log 2 (64 KB)
    parameter logic [31:0] BASE      = 32'h1000_0000, // ROM byte 0 in the DDR (256 MB in)
    parameter int          TIMEOUT   = 1 << 20  // Clocks without a handshake: an error
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock, also the AXI clock
    input  wire           i_rst_n,              // Active-low synchronous reset: clears the cache
    //------------------------------------------//---------------------------------------
    // Loading                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_we,                 // Write a ROM byte
    input  wire  [21:0]   i_wadr,               // ROM byte
    input  wire  [7:0]    i_wdat,               // Data
    output logic          o_busy,               // Writing, or clearing the cache
    //------------------------------------------//---------------------------------------
    // Reading                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd,                 // A cartridge read of the ROM
    input  wire  [21:0]   i_adr,                // ROM byte (masked to the ROM size)
    output logic [7:0]    o_dat,                // Data
    output logic          o_rdy,                // o_dat is the byte at i_adr
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_err,                // AXI error or timeout (sticky)
    output logic          o_fill,               // A line is being fetched
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64-bit (to S_AXI_HP0)       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);

    localparam int LINE_ADR = 5;                        // 32-byte lines: 4 beats of 8 bytes
    localparam int LINES    = 1 << (CACHE_ADR - LINE_ADR);
    localparam int WORDS    = 1 << (CACHE_ADR - 3);
    localparam int IDX_W    = CACHE_ADR - LINE_ADR;
    localparam int TAG_W    = 22 - CACHE_ADR;
    localparam int TO_W     = $clog2(TIMEOUT + 1);

    //-----------------------------------------------------------------------------------
    // Cache memories: 64-bit data words and {valid, tag} per line
    //-----------------------------------------------------------------------------------
    logic [63:0]       r_data [0:WORDS-1];
    logic [TAG_W:0]    r_tag  [0:LINES-1];
    logic [63:0]       r_word_q;
    logic [TAG_W:0]    r_tag_q;
    logic [21:0]       r_adr_q;
    logic              r_clean_q;                       // Last clock's reads saw no write

    logic              w_data_we, w_tag_we;
    logic [CACHE_ADR-4:0] w_data_wadr;
    logic [IDX_W-1:0]  w_tag_wadr;
    logic [TAG_W:0]    w_tag_wdat;

    always_ff @(posedge i_clk) begin : DATA_RAM
        r_word_q <= r_data[i_adr[CACHE_ADR-1:3]];
        if (w_data_we) r_data[w_data_wadr] <= i_rdata;
    end : DATA_RAM

    always_ff @(posedge i_clk) begin : TAG_RAM
        r_tag_q <= r_tag[i_adr[CACHE_ADR-1:LINE_ADR]];
        if (w_tag_we) r_tag[w_tag_wadr] <= w_tag_wdat;
    end : TAG_RAM

    wire w_hit_q   = (r_tag_q == {1'b1, r_adr_q[21:CACHE_ADR]});
    wire w_same    = (r_adr_q == i_adr);

    assign o_dat = r_word_q[8*r_adr_q[2:0] +: 8];

    //-----------------------------------------------------------------------------------
    // Read side: clear the tags after reset, then fetch a line on each miss
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { R_CLEAR, R_IDLE, R_ADDR, R_DATA } rstate_t;
    rstate_t           r_rst;
    logic [IDX_W-1:0]  r_clr;
    logic [IDX_W-1:0]  r_fill_idx;
    logic [TAG_W-1:0]  r_fill_tag;
    logic [1:0]        r_beat;
    logic [TO_W-1:0]   r_rto;
    logic              r_rerr;

    assign o_rdy  = (r_rst == R_IDLE) && r_clean_q && w_hit_q && w_same;
    assign o_fill = (r_rst == R_ADDR) || (r_rst == R_DATA);

    wire w_miss = i_rd && (r_rst == R_IDLE) && r_clean_q && w_same && !w_hit_q;

    assign w_data_we   = (r_rst == R_DATA) && i_rvalid;
    assign w_data_wadr = {r_fill_idx, r_beat};
    assign w_tag_we    = (r_rst == R_CLEAR) || (w_data_we && i_rlast);
    assign w_tag_wadr  = (r_rst == R_CLEAR) ? r_clr : r_fill_idx;
    assign w_tag_wdat  = (r_rst == R_CLEAR) ? '0 : {1'b1, r_fill_tag};

    assign o_araddr  = BASE + {10'd0, r_fill_tag, r_fill_idx, 5'd0};
    assign o_arvalid = (r_rst == R_ADDR);
    assign o_arlen   = 4'd3;
    assign o_rready  = (r_rst == R_DATA);

    always_ff @(posedge i_clk) begin : READ_SIDE
        r_adr_q   <= i_adr;
        r_clean_q <= !w_data_we && !w_tag_we;
        if (!i_rst_n) begin
            r_rst  <= R_CLEAR;
            r_clr  <= '0;
            r_beat <= '0;
            r_rto  <= '0;
            r_rerr <= 1'b0;
        end
        else begin
            case (r_rst)
                R_CLEAR: begin
                    r_clr <= r_clr + 1'b1;
                    if (r_clr == IDX_W'(LINES - 1)) r_rst <= R_IDLE;
                end
                R_IDLE: if (w_miss) begin
                    r_fill_idx <= r_adr_q[CACHE_ADR-1:LINE_ADR];
                    r_fill_tag <= r_adr_q[21:CACHE_ADR];
                    r_beat     <= '0;
                    r_rto      <= '0;
                    r_rst      <= R_ADDR;
                end
                R_ADDR: begin
                    r_rto <= r_rto + 1'b1;
                    if (i_arready) begin
                        r_rto <= '0; r_rst <= R_DATA;
                    end
                    else if (r_rto == TO_W'(TIMEOUT)) begin
                        r_rerr <= 1'b1; r_rst <= R_IDLE;
                    end
                end
                R_DATA: begin
                    r_rto <= r_rto + 1'b1;
                    if (i_rvalid) begin
                        r_rto  <= '0;
                        r_beat <= r_beat + 2'd1;
                        if (i_rresp != 2'b00) r_rerr <= 1'b1;
                        if (i_rlast) r_rst <= R_IDLE;
                    end
                    else if (r_rto == TO_W'(TIMEOUT)) begin
                        r_rerr <= 1'b1; r_rst <= R_IDLE;
                    end
                end
                default: r_rst <= R_IDLE;
            endcase
        end
    end : READ_SIDE

    //-----------------------------------------------------------------------------------
    // Write side: eight bytes, then one single-beat write (address and data together)
    //-----------------------------------------------------------------------------------
    logic [63:0]       r_wbuf;
    logic              r_aw_pend, r_w_pend, r_b_pend;
    logic [TO_W-1:0]   r_wto;
    logic              r_werr;

    assign o_awvalid = r_aw_pend;
    assign o_wvalid  = r_w_pend;
    assign o_bready  = r_b_pend;

    always_ff @(posedge i_clk) begin : WRITE_SIDE
        if (!i_rst_n) begin
            r_aw_pend <= 1'b0;
            r_w_pend  <= 1'b0;
            r_b_pend  <= 1'b0;
            r_wto     <= '0;
            r_werr    <= 1'b0;
        end
        else begin
            if (i_we) begin
                r_wbuf[8*i_wadr[2:0] +: 8] <= i_wdat;
                if (i_wadr[2:0] == 3'd7) begin
                    // A word still outstanding means the loader is faster than the DDR
                    if (r_aw_pend || r_w_pend || r_b_pend) r_werr <= 1'b1;
                    o_awaddr  <= BASE + {10'd0, i_wadr[21:3], 3'd0};
                    o_wdata   <= {i_wdat, r_wbuf[55:0]};
                    r_aw_pend <= 1'b1;
                    r_w_pend  <= 1'b1;
                    r_b_pend  <= 1'b1;
                    r_wto     <= '0;
                end
            end
            if (r_b_pend && !(i_we && i_wadr[2:0] == 3'd7)) begin
                if (r_aw_pend && i_awready) r_aw_pend <= 1'b0;
                if (r_w_pend  && i_wready)  r_w_pend  <= 1'b0;
                if (!r_aw_pend && !r_w_pend && i_bvalid) begin
                    r_b_pend <= 1'b0;
                    if (i_bresp != 2'b00) r_werr <= 1'b1;
                end
                r_wto <= r_wto + 1'b1;
                if (r_wto == TO_W'(TIMEOUT)) begin
                    r_werr <= 1'b1; r_aw_pend <= 1'b0; r_w_pend <= 1'b0; r_b_pend <= 1'b0;
                end
            end
        end
    end : WRITE_SIDE

    assign o_busy = (r_rst == R_CLEAR) || r_b_pend;
    assign o_err  = r_rerr || r_werr;

endmodule
`default_nettype wire
