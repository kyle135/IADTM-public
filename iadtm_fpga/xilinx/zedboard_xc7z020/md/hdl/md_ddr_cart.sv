//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_ddr_cart.sv
//  Module:      md_ddr_cart
//  Description:
//      A Mega Drive cartridge ROM of up to 4 MB in the Zynq PS DDR, read over an AXI3 HP
//      port (64 bits) on the master clock through a direct-mapped cache in block RAM.
//      Read-only: the image is written into the DDR by xsdb before the PL starts
//      (tcl/ps7_program.tcl), so the write channels are not used.
//
//      The window is 2^ADR_W bytes from BASE: the ROM at BASE, and with ADR_W = 23 the
//      4 MB above it for the image's descriptor (md_zed_core reads it at reset).
//
//      Reading: i_rd marks a read of the big-endian word at byte i_adr (i_adr[0] is
//      ignored). The cache's block RAM is read at i_adr every clock, so a hit answers a
//      clock after the address appears. o_rdy says o_dat is the word at i_adr in this
//      clock. On a miss (i_rd with the address a clock old and no hit) the 32-byte line
//      is fetched with one INCR burst of 4 beats; o_rdy stays low until the line is in.
//      This is snes_ddr_cart's read side with 16-bit words.
//
//      Errors (o_err, sticky until reset): a read response other than OKAY, or no AXI
//      handshake for TIMEOUT clocks (ps7_init has not run: the HP port never answers).
//      After a timeout the fetch is given up; a read still waiting tries again.
//      o_busy is high while the tags are cleared after reset.
//
//      Reset: the DDR port does not see it. A line being fetched is fetched to its end
//      before the tags are cleared, so no beat of an old burst lands in the new state.
//
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module md_ddr_cart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CACHE_ADR = 16,      // Cache bytes, log 2 (64 KB)
    parameter int          ADR_W     = 23,      // Window bytes, log 2 (8 MB)
    parameter logic [31:0] BASE      = 32'h1000_0000, // Window byte 0 in the DDR (256 MB in)
    parameter int          TIMEOUT   = 1 << 20  // Clocks without a handshake: an error
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK] Master clock, also the AXI clock
    input  wire              i_rst_n,           // Active-low synchronous reset: clears the tags
    //------------------------------------------//---------------------------------------
    // Reading                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_rd,              // A read
    input  wire  [ADR_W-1:0] i_adr,             // Byte address of the word (bit 0 ignored)
    output logic [15:0]      o_dat,             // The word, big-endian
    output logic             o_rdy,             // o_dat is the word at i_adr
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_busy,            // Clearing the tags
    output logic             o_err,             // AXI error or timeout (sticky)
    output logic             o_fill,            // A line is being fetched
    //------------------------------------------//---------------------------------------
    // AXI3 master read channels, 64-bit (to S_AXI_HP0)
    //------------------------------------------//---------------------------------------
    output logic [31:0]      o_araddr,
    output logic             o_arvalid,
    input  wire              i_arready,
    output logic [3:0]       o_arlen,
    input  wire  [63:0]      i_rdata,
    input  wire  [1:0]       i_rresp,
    input  wire              i_rlast,
    input  wire              i_rvalid,
    output logic             o_rready
);

    localparam int LINE_ADR = 5;                        // 32-byte lines: 4 beats of 8 bytes
    localparam int LINES    = 1 << (CACHE_ADR - LINE_ADR);
    localparam int WORDS    = 1 << (CACHE_ADR - 3);
    localparam int IDX_W    = CACHE_ADR - LINE_ADR;
    localparam int TAG_W    = ADR_W - CACHE_ADR;
    localparam int TO_W     = $clog2(TIMEOUT + 1);

    //-----------------------------------------------------------------------------------
    // Cache memories: 64-bit data words and {valid, tag} per line
    //-----------------------------------------------------------------------------------
    logic [63:0]         r_data [0:WORDS-1];
    logic [TAG_W:0]      r_tag  [0:LINES-1];
    logic [63:0]         r_word_q;
    logic [TAG_W:0]      r_tag_q;
    logic [ADR_W-1:0]    r_adr_q;
    logic                r_clean_q;                     // Last clock's reads saw no write

    logic                w_data_we, w_tag_we;
    logic [CACHE_ADR-4:0] w_data_wadr;
    logic [IDX_W-1:0]    w_tag_wadr;
    logic [TAG_W:0]      w_tag_wdat;

    always_ff @(posedge i_clk) begin : DATA_RAM
        r_word_q <= r_data[i_adr[CACHE_ADR-1:3]];
        if (w_data_we) r_data[w_data_wadr] <= i_rdata;
    end : DATA_RAM

    always_ff @(posedge i_clk) begin : TAG_RAM
        r_tag_q <= r_tag[i_adr[CACHE_ADR-1:LINE_ADR]];
        if (w_tag_we) r_tag[w_tag_wadr] <= w_tag_wdat;
    end : TAG_RAM

    wire w_hit_q = (r_tag_q == {1'b1, r_adr_q[ADR_W-1:CACHE_ADR]});
    wire w_same  = (r_adr_q[ADR_W-1:1] == i_adr[ADR_W-1:1]);

    // The DDR holds the file's bytes in order (byte 0 in bits 7:0): the word's first
    // byte is its high byte
    wire [15:0] w_pair = r_word_q[16*r_adr_q[2:1] +: 16];
    assign o_dat = {w_pair[7:0], w_pair[15:8]};

    //-----------------------------------------------------------------------------------
    // Clear the tags after reset, then fetch a line on each miss
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { R_CLEAR, R_IDLE, R_ADDR, R_DATA } rstate_t;
    rstate_t             r_rst;
    logic [IDX_W-1:0]    r_clr;
    logic [IDX_W-1:0]    r_fill_idx;
    logic [TAG_W-1:0]    r_fill_tag;
    logic [1:0]          r_beat;
    logic [TO_W-1:0]     r_rto;
    logic                r_rerr;
    logic                r_drain;                       // Reset came during a burst

    assign o_rdy  = (r_rst == R_IDLE) && r_clean_q && w_hit_q && w_same;
    assign o_fill = (r_rst == R_ADDR) || (r_rst == R_DATA);

    wire w_miss = i_rd && (r_rst == R_IDLE) && r_clean_q && w_same && !w_hit_q;

    assign w_data_we   = (r_rst == R_DATA) && i_rvalid && !r_drain;
    assign w_data_wadr = {r_fill_idx, r_beat};
    assign w_tag_we    = (r_rst == R_CLEAR) || (w_data_we && i_rlast);
    assign w_tag_wadr  = (r_rst == R_CLEAR) ? r_clr : r_fill_idx;
    assign w_tag_wdat  = (r_rst == R_CLEAR) ? '0 : {1'b1, r_fill_tag};

    assign o_araddr  = BASE + 32'({r_fill_tag, r_fill_idx, 5'd0});
    assign o_arvalid = (r_rst == R_ADDR) && !r_drain;
    assign o_arlen   = 4'd3;
    assign o_rready  = (r_rst == R_DATA);

    always_ff @(posedge i_clk) begin : READ_SIDE
        r_adr_q   <= i_adr;
        r_clean_q <= !w_data_we && !w_tag_we;
        if (!i_rst_n && (r_rst != R_DATA)) begin
            r_rst   <= R_CLEAR;
            r_clr   <= '0;
            r_drain <= 1'b0;
            r_rerr  <= 1'b0;
            r_rto   <= '0;
        end
        else begin
            // A burst in flight is drained first (its address already taken)
            if (!i_rst_n) r_drain <= 1'b1;
            case (r_rst)
                R_CLEAR: begin
                    r_clr <= r_clr + 1'b1;
                    if (r_clr == IDX_W'(LINES - 1)) r_rst <= R_IDLE;
                end
                R_IDLE: if (w_miss) begin
                    r_fill_idx <= r_adr_q[CACHE_ADR-1:LINE_ADR];
                    r_fill_tag <= r_adr_q[ADR_W-1:CACHE_ADR];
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
                        if (i_rlast) begin
                            r_rst   <= r_drain ? R_CLEAR : R_IDLE;
                            r_clr   <= '0;
                            r_drain <= 1'b0;
                        end
                    end
                    else if (r_rto == TO_W'(TIMEOUT)) begin
                        r_rerr  <= 1'b1;
                        r_rst   <= r_drain ? R_CLEAR : R_IDLE;
                        r_clr   <= '0;
                        r_drain <= 1'b0;
                    end
                end
                default: r_rst <= R_IDLE;
            endcase
        end
    end : READ_SIDE

    assign o_busy = (r_rst == R_CLEAR) || r_drain;
    assign o_err  = r_rerr;

endmodule : md_ddr_cart
`default_nettype wire
