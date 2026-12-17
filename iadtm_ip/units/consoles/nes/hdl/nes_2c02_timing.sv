// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_timing.sv
// Module:      nes_2c02_timing
// Description: NTSC 2C02 raster timing foundation.
//              Each asserted i_ppu_tick advances one PPU dot. The module owns
//              the 341-dot, 262-scanline frame schedule and exposes the timing
//              windows needed by a cycle-accurate pixel pipeline.
//--------------------------------------------------------------------------------------
`default_nettype none

module nes_2c02_timing (
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_ppu_tick,
    input  wire       i_rendering_enabled,
    input  wire       i_pattern_table_high,   // PPUCTRL[4]: background pattern table
    input  wire       i_sprite_table_high,    // PPUCTRL[3]: 8x8 sprite pattern table
    input  wire       i_sprite_16,            // PPUCTRL[5]: 8x16 sprites
    input  wire       i_bus_a12,              // v[12]: bus A12 while not rendering
    output logic [8:0] o_dot,
    output logic [8:0] o_scanline,
    output logic       o_odd_frame,
    output logic       o_visible,
    output logic       o_vblank,
    output logic       o_vblank_start,
    output logic       o_vblank_end,
    output logic       o_prerender,
    output logic       o_rendering,
    output logic       o_background_fetch,
    output logic [7:0] o_pixel_x,
    output logic [7:0] o_pixel_y,
    output logic       o_frame_start,
    output logic       o_scanline_start
    ,output logic       o_mapper_a12
);

    localparam logic [8:0] LAST_DOT      = 9'd340;
    localparam logic [8:0] LAST_SCANLINE = 9'd261;

    always_comb begin
        o_visible        = (o_scanline < 9'd240) &&
                   (o_dot >= 9'd1) && (o_dot <= 9'd256);
        o_vblank         = ((o_scanline > 9'd241) && (o_scanline < 9'd261)) ||
                           ((o_scanline == 9'd241) && (o_dot >= 9'd1)) ||
                           ((o_scanline == 9'd261) && (o_dot == 9'd0));
        o_vblank_start   = (o_scanline == 9'd241) && (o_dot == 9'd1);
        o_vblank_end     = (o_scanline == 9'd261) && (o_dot == 9'd1);
        o_prerender      = (o_scanline == LAST_SCANLINE);
        o_rendering      = i_rendering_enabled &&
                   ((o_scanline < 9'd240) || o_prerender);
        o_background_fetch = o_rendering &&
                     (((o_dot >= 9'd1) && (o_dot <= 9'd256)) ||
                      ((o_dot >= 9'd321) && (o_dot <= 9'd336)));
        o_pixel_x        = o_dot - 9'd1;
        o_pixel_y        = o_scanline[7:0];
        o_frame_start    = (o_scanline == 9'd0) && (o_dot == 9'd0);
        o_scanline_start = (o_dot == 9'd0);
    end

    // PPU address-bus A12, which the MMC3 IRQ counter watches. While rendering,
    // each 8-dot fetch group puts the nametable and attribute addresses ($2xxx,
    // A12 = 0) on the bus for its first four dots and the two pattern bytes for
    // the last four. Dots 1-256 and 321-336 fetch background patterns (PPUCTRL[4]
    // table), dots 257-320 fetch sprite patterns (PPUCTRL[3] table), and dots
    // 0 and 337-340 fetch nametable bytes. In 8x16 mode the table comes from bit 0
    // of each sprite's tile; this model assumes table $1000, which is right for
    // the unused slots (tile $FF) but not for in-range sprites on $0000.
    // Not rendering, the bus holds v, so PPUADDR writes and PPUDATA increments
    // drive A12 (i_bus_a12). Registered so the CPU-clock mapper sees a clean level.
    logic       w_fetch_a12;
    logic [2:0] w_fetch_phase;
    always_comb begin
        w_fetch_phase = o_dot[2:0] - 3'd1;   // (dot - 1) mod 8
        if (!o_rendering)
            w_fetch_a12 = i_bus_a12;
        else if ((o_dot >= 9'd257) && (o_dot <= 9'd320))
            w_fetch_a12 = w_fetch_phase[2] && (i_sprite_16 || i_sprite_table_high);
        else if (((o_dot >= 9'd1) && (o_dot <= 9'd256)) ||
                 ((o_dot >= 9'd321) && (o_dot <= 9'd336)))
            w_fetch_a12 = w_fetch_phase[2] && i_pattern_table_high;
        else
            w_fetch_a12 = 1'b0;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            o_mapper_a12 <= 1'b0;
        else
            o_mapper_a12 <= w_fetch_a12;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_dot       <= 9'd0;
            o_scanline  <= 9'd0;
            o_odd_frame <= 1'b0;
        end else if (!i_ppu_tick) begin
            o_dot       <= o_dot;
            o_scanline  <= o_scanline;
            o_odd_frame <= o_odd_frame;
        end else if (o_prerender && (o_dot == 9'd339) &&
                     o_odd_frame && i_rendering_enabled) begin
            // NTSC odd-frame cycle: skip pre-render dot 340 when rendering is on.
            o_dot      <= 9'd0;
            o_scanline <= 9'd0;
            o_odd_frame <= 1'b0;
        end else if (o_dot == LAST_DOT) begin
            o_dot <= 9'd0;
            if (o_scanline == LAST_SCANLINE) begin
                o_scanline  <= 9'd0;
                o_odd_frame <= ~o_odd_frame;
            end else begin
                o_scanline <= o_scanline + 9'd1;
            end
        end else begin
            o_dot <= o_dot + 9'd1;
        end
    end

endmodule
`default_nettype wire