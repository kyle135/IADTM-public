//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_fix.sv
//  Module:      ng_fix
//  Description:
//      Neo Geo fix layer (Gate 5): the 40 x 32 map of 8 x 8 tiles at VRAM
//      $7000-$74FF, drawn over the active picture from the S ROM. The map is stored
//      by columns: the entry of column c, row r is at $7000 + 32 c + r, with the
//      palette (0-15) in D15-D12 and the tile (0-4095) in D11-D0. The 224 active lines
//      show map lines 16-239 (rows 2-29); the 320 active pixels show columns 0-39.
//
//      S ROM tiles are 32 bytes, 4 bits a pixel, a byte holding two pixels side by side
//      (low nibble on the left); the eight bytes of a column pair run from the top row
//      down. The pairs of columns 0-1, 2-3, 4-5 and 6-7 are at tile offsets $10, $18,
//      $00 and $08. Pixel value 0 is transparent.
//
//      Raster positions come from ng_lspc (pixel 0-383, line counter). The active
//      pixels are 30-349 of a line and the active lines $110-$1EF; pixel 30 shows x = 0.
//      Each tile is fetched during the 8 pixels before it is shown, from the pixel
//      enable that starts the previous group: the map entry from the VRAM read port
//      (one clock after the address), then one S ROM request for the tile's row.
//      o_vr_req marks the clock in which o_vr_adr must be read (Gate 6: ng_sprite has
//      the port in the others).
//
//      S ROM port (Gate 7). o_srom_req pulses for one clock, two clocks after the fetch
//      starts, with {tile, row} on o_srom_adr; the cartridge answers with a one-clock
//      i_srom_ack and the row's four bytes on i_srom_dat: [7:0] columns 0-1 (tile byte
//      $10 + row), [15:8] columns 2-3 ($18 + row), [23:16] columns 4-5 ($00 + row),
//      [31:24] columns 6-7 ($08 + row). The ack must come 1 to 29 clocks after the
//      request, before the group goes on screen 32 clocks after the fetch started; one
//      request is outstanding at most. A later ack breaks that contract: the group is
//      drawn transparent and o_late pulses, and the late ack may be taken as the next
//      group's. An ack one clock after the request gives Gate 5's timing.
//
//      Output, registered at each pixel enable for the pixel at that position: o_de
//      (active), o_opaque (a fix pixel other than 0) and o_idx ({palette, color}, valid
//      with o_opaque). ng_vout turns them into colors.
//
//  Date:        2026-11-24 (S ROM request and acknowledge port, o_vr_req 2026-12-06)
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_fix
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_pix,             // Pixel clock enable
    //------------------------------------------//---------------------------------------
    // Raster (ng_lspc)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 8:0]   i_hcnt,               // Pixel in the line, 0-383
    input  wire  [ 8:0]   i_line,               // Line counter
    //------------------------------------------//---------------------------------------
    // Memories                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vr_req,             // o_vr_adr must be read this clock
    output logic [15:0]   o_vr_adr,             // VRAM read address
    input  wire  [15:0]   i_vr_dat,             // VRAM word, one clock after the address
    output logic          o_srom_req,           // Pulse: read the row at o_srom_adr
    output logic [14:0]   o_srom_adr,           // S ROM row: {tile, row in the tile}
    input  wire           i_srom_ack,           // Pulse: i_srom_dat is the row
    input  wire  [31:0]   i_srom_dat,           // The row's bytes, columns 0-1 in [7:0]
    //------------------------------------------//---------------------------------------
    // Pixels                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_de,                 // The pixel is in the active picture
    output logic          o_opaque,             // The fix pixel is not 0
    output logic [ 7:0]   o_idx,                // {palette, color} of the fix pixel
    output logic          o_late                // Pulse: a group shown before its row came
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0]  H_FIRST    = 9'd30;      // First active pixel
    localparam logic [8:0]  H_LAST     = 9'd349;     // Last active pixel
    localparam logic [8:0]  H_FETCH0   = 9'd22;      // First fetch (group 0)
    localparam logic [8:0]  H_FETCHN   = 9'd334;     // Last fetch (group 39)
    localparam logic [8:0]  L_FIRST    = 9'h110;     // First active line
    localparam logic [8:0]  L_LAST     = 9'h1EF;     // Last active line
    localparam logic [15:0] MAP_BASE   = 16'h7000;   // Fix map

    typedef enum logic [1:0] {
        S_IDLE = 2'd0,                          // Nothing to fetch
        S_MAP  = 2'd1,                          // Map address out
        S_ENT  = 2'd2,                          // Entry in; S ROM request out
        S_WAIT = 2'd3                           // Waiting for the acknowledge
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    state_t       r_state;                      // Fetch state
    logic [ 5:0]  r_col;                        // Column being fetched
    logic [ 4:0]  r_row;                        // Map row of this line
    logic [ 2:0]  r_fy;                         // Row within the tile
    logic [ 7:0]  r_nb [0:3];                   // Fetched bytes, columns 0-1 ... 6-7
    logic [ 3:0]  r_npal;                       // Fetched palette
    logic [ 7:0]  r_cb [0:3];                   // Bytes of the group on screen
    logic [ 3:0]  r_cpal;                       // Palette of the group on screen
    logic         r_de;                         // Output: active
    logic         r_opaque;                     // Output: opaque
    logic [ 7:0]  r_idx;                        // Output: index

    // Combinational signals
    logic         c_line_act;                   // An active line
    logic [ 7:0]  c_vpos;                       // Map line, 16-239
    logic         c_fetch;                      // Start a fetch at this enable
    logic         c_load;                       // Show the fetched group from here
    logic         c_late;                       // ... but its row has not come
    logic         c_de;                         // This pixel is active
    logic [ 2:0]  c_fx;                         // Column within the tile
    logic [ 7:0]  c_byte;                       // The byte holding this pixel
    logic [ 3:0]  c_nib;                        // The pixel

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_line_act = (i_line >= L_FIRST) && (i_line <= L_LAST);
    assign c_vpos     = 8'(i_line - 9'h100);
    assign c_fetch    = i_ce_pix && c_line_act && (i_hcnt >= H_FETCH0) && (i_hcnt <= H_FETCHN) &&
                        (i_hcnt[2:0] == H_FETCH0[2:0]);
    assign c_load     = i_ce_pix && c_line_act && (i_hcnt >= H_FIRST) && (i_hcnt <= H_LAST) &&
                        (i_hcnt[2:0] == H_FIRST[2:0]);
    assign c_de       = c_line_act && (i_hcnt >= H_FIRST) && (i_hcnt <= H_LAST);
    assign c_fx       = 3'(i_hcnt - H_FIRST);
    assign c_late     = c_load && (r_state == S_WAIT);
    // At the first pixel of a group the new bytes are not in r_cb yet: use r_nb.
    assign c_byte     = c_load ? (c_late ? 8'd0 : r_nb[c_fx[2:1]]) : r_cb[c_fx[2:1]];
    assign c_nib      = c_fx[0] ? c_byte[7:4] : c_byte[3:0];

    assign o_vr_req   = (r_state == S_MAP);
    assign o_vr_adr   = MAP_BASE + {5'd0, r_col, r_row};
    assign o_srom_req = (r_state == S_ENT);
    assign o_srom_adr = {i_vr_dat[11:0], r_fy};
    assign o_late     = c_late;
    assign o_de       = r_de;
    assign o_opaque   = r_opaque;
    assign o_idx      = r_idx;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : FETCH
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_col   <= 6'd0;
            r_row   <= 5'd0;
            r_fy    <= 3'd0;
            r_npal  <= 4'd0;
            for (int i = 0; i < 4; i++) r_nb[i] <= 8'd0;
        end
        else begin
            case (r_state)
                S_IDLE: ;
                S_MAP:  r_state <= S_ENT;
                S_ENT: begin
                    r_npal  <= i_vr_dat[15:12];
                    r_state <= S_WAIT;
                end
                default: begin                  // S_WAIT
                    if (i_srom_ack) begin
                        for (int i = 0; i < 4; i++) r_nb[i] <= i_srom_dat[8*i +: 8];
                        r_state <= S_IDLE;
                    end
                    else if (c_late)            // Abandoned: drawn transparent
                        r_state <= S_IDLE;
                end
            endcase
            if (c_fetch) begin
                r_state <= S_MAP;
                r_col   <= 6'((i_hcnt - H_FETCH0) >> 3);
                r_row   <= c_vpos[7:3];
                r_fy    <= c_vpos[2:0];
            end
        end
    end : FETCH

    always_ff @(posedge i_clk) begin : PIXEL
        if (!i_rst_n) begin
            r_cpal   <= 4'd0;
            r_de     <= 1'b0;
            r_opaque <= 1'b0;
            r_idx    <= 8'd0;
            for (int i = 0; i < 4; i++) r_cb[i] <= 8'd0;
        end
        else if (i_ce_pix) begin
            if (c_load) begin
                for (int i = 0; i < 4; i++) r_cb[i] <= c_late ? 8'd0 : r_nb[i];
                r_cpal <= r_npal;
            end
            r_de     <= c_de;
            r_opaque <= c_de && (c_nib != 4'd0);
            r_idx    <= {c_load ? r_npal : r_cpal, c_nib};
        end
    end : PIXEL

endmodule : ng_fix
`default_nettype wire
