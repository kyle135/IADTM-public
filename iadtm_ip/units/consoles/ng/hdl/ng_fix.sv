//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
//      Each tile is fetched during the 8 pixels before it is shown, at the pixel clock
//      that starts the previous group: the map entry from the VRAM read port, then its
//      four row bytes from the S ROM, one master clock each (both memories answer one
//      clock after the address). That takes 6 master clocks of the 32 the group lasts.
//
//      Output, registered at each pixel enable for the pixel at that position: o_de
//      (active), o_opaque (a fix pixel other than 0) and o_idx ({palette, color}, valid
//      with o_opaque). ng_vout turns them into colors.
//
//  Date:        2026-11-24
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
    output logic [15:0]   o_vr_adr,             // VRAM read address
    input  wire  [15:0]   i_vr_dat,             // VRAM word, one clock after the address
    output logic [16:0]   o_srom_adr,           // S ROM byte address (128 KiB)
    input  wire  [ 7:0]   i_srom_dat,           // S ROM byte, one clock after the address
    //------------------------------------------//---------------------------------------
    // Pixels                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_de,                 // The pixel is in the active picture
    output logic          o_opaque,             // The fix pixel is not 0
    output logic [ 7:0]   o_idx                 // {palette, color} of the fix pixel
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

    typedef enum logic [2:0] {
        S_IDLE = 3'd0,                          // Nothing to fetch
        S_MAP  = 3'd1,                          // Map address out
        S_B0   = 3'd2,                          // Entry in; byte 0 address out
        S_B1   = 3'd3,                          // Byte 0 in; byte 1 address out
        S_B2   = 3'd4,                          // Byte 1 in; byte 2 address out
        S_B3   = 3'd5,                          // Byte 2 in; byte 3 address out
        S_DONE = 3'd6                           // Byte 3 in
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    state_t       r_state;                      // Fetch state
    logic [ 5:0]  r_col;                        // Column being fetched
    logic [ 4:0]  r_row;                        // Map row of this line
    logic [ 2:0]  r_fy;                         // Row within the tile
    logic [11:0]  r_entry;                      // Tile of the entry being fetched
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
    logic         c_de;                         // This pixel is active
    logic [ 2:0]  c_fx;                         // Column within the tile
    logic [ 7:0]  c_byte;                       // The byte holding this pixel
    logic [ 3:0]  c_nib;                        // The pixel
    logic [ 4:0]  c_off;                        // Tile offset of the byte being addressed
    logic [11:0]  c_tile;                       // Tile being fetched: from the VRAM port
                                                // in the clock the entry arrives, then
                                                // from r_entry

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
    // At the first pixel of a group the new bytes are not in r_cb yet: use r_nb.
    assign c_byte     = c_load ? r_nb[c_fx[2:1]] : r_cb[c_fx[2:1]];
    assign c_nib      = c_fx[0] ? c_byte[7:4] : c_byte[3:0];

    always_comb begin : BYTE_OFFSET
        case (r_state)
            S_B0:    c_off = 5'h10;             // Columns 0-1
            S_B1:    c_off = 5'h18;             // Columns 2-3
            S_B2:    c_off = 5'h00;             // Columns 4-5
            default: c_off = 5'h08;             // Columns 6-7
        endcase
    end : BYTE_OFFSET

    assign o_vr_adr   = MAP_BASE + {5'd0, r_col, r_row};
    assign c_tile     = (r_state == S_B0) ? i_vr_dat[11:0] : r_entry;
    assign o_srom_adr = {c_tile, c_off + {2'b00, r_fy}};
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
            r_entry <= 12'd0;
            r_npal  <= 4'd0;
            for (int i = 0; i < 4; i++) r_nb[i] <= 8'd0;
        end
        else begin
            case (r_state)
                S_IDLE: ;
                S_MAP:  r_state <= S_B0;
                S_B0: begin
                    r_entry <= i_vr_dat[11:0];
                    r_npal  <= i_vr_dat[15:12];
                    r_state <= S_B1;
                end
                S_B1: begin r_nb[0] <= i_srom_dat; r_state <= S_B2; end
                S_B2: begin r_nb[1] <= i_srom_dat; r_state <= S_B3; end
                S_B3: begin r_nb[2] <= i_srom_dat; r_state <= S_DONE; end
                default: begin r_nb[3] <= i_srom_dat; r_state <= S_IDLE; end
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
                for (int i = 0; i < 4; i++) r_cb[i] <= r_nb[i];
                r_cpal <= r_npal;
            end
            r_de     <= c_de;
            r_opaque <= c_de && (c_nib != 4'd0);
            r_idx    <= {c_load ? r_npal : r_cpal, c_nib};
        end
    end : PIXEL

endmodule : ng_fix
`default_nettype wire
