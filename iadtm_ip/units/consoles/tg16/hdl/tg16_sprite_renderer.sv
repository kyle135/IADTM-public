//---------------------------------------------------------------------------------------
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Sprite Renderer Module
//
// This module owns no storage and performs no VRAM fetching or sprite
// evaluation. A central raster sequencer scans the SAT (up to 64 entries)
// once per scanline, selects up to SLOT_COUNT sprites that hit the current
// line, resolves each one's flip/size, fetches its pattern data for this
// line from the shared VDC VRAM, and decodes it into up to 4 four-pixel-wide
// groups per slot (matching this project's existing pattern-fetch
// granularity, one fetched word per 4 columns). This module then does only
// the pure per-pixel, per-column work: given the pixel position and that
// already-resolved per-slot cache, pick the front-most opaque sprite and
// report collision. Sprite-count overflow (>SLOT_COUNT hits on a line) is a
// property of the scanline evaluation phase, not a per-pixel one, so it is
// reported by the raster sequencer rather than here.
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_sprite_renderer
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer SLOT_COUNT = 16       // Maximum Resolved Sprite Hits per Scanline
)  (//--------------------------------------//-------------------------------------------
    // Sprite Renderer Signals              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_enable,           // Sprite Renderer Enable
    input  wire [9:0]   i_x,                // Horizontal Pixel Position (Current Column)
    //--------------------------------------//-------------------------------------------
    // Per-Slot Resolved Scanline Cache      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [SLOT_COUNT-1:0] i_slot_valid,        // Slot Holds a Sprite Hit This Line
    input  wire [9:0]   i_slot_x [0:SLOT_COUNT-1],    // Sprite Left-Edge X (Post-Flip)
    input  wire         i_slot_wide [0:SLOT_COUNT-1], // 0=8px Wide, 1=16px Wide
    input  wire [3:0]   i_slot_palette [0:SLOT_COUNT-1],  // Sprite Palette Select
    input  wire         i_slot_priority [0:SLOT_COUNT-1], // 0=Front, 1=Back
    input  wire [3:0]   i_slot_pixel [0:SLOT_COUNT-1][0:3], // 4 Decoded 4-Column Pixel Groups
    //--------------------------------------//-------------------------------------------
    // Sprite Renderer Outputs              // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [3:0]  o_palette,          // Palette Index
    output logic [3:0]  o_pixel,            // Pixel Index
    output logic        o_opaque,           // Opaque Pixel Indicator
    output logic        o_priority,         // Sprite Priority (0=Front, 1=Back)
    output logic        o_collision         // Sprite Collision Indicator (>=2 Opaque Hits)
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    integer s;                                  // Slot Index
    integer opaque_hits;                        // Number of Opaque Sprites Hit at This Column
    integer width;                              // Current Slot's Sprite Width
    logic [9:0] rel_x;                           // Relative X Position within the Sprite
    logic [1:0] grp;                             // Selected 4-Column Pixel Group
    logic [3:0] sample;                          // Sampled Pixel Value
    logic chosen;                                // A Front-Most Opaque Sprite has been Chosen

    //-----------------------------------------------------------------------------------
    // Continuous Assignments & Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_palette = 4'h0;
        o_pixel = 4'h0;
        o_opaque = 1'b0;
        o_priority = 1'b0;
        o_collision = 1'b0;

        opaque_hits = 0;
        chosen = 1'b0;
        width = 0;
        rel_x = 10'd0;
        grp = 2'd0;
        sample = 4'h0;

        if (i_enable) begin
            for (s = 0; s < SLOT_COUNT; s = s + 1) begin
                if (i_slot_valid[s]) begin
                    width = i_slot_wide[s] ? 16 : 8;

                    if ((i_x >= i_slot_x[s]) && (i_x < (i_slot_x[s] + width))) begin
                        rel_x = i_x - i_slot_x[s];
                        grp = i_slot_wide[s] ? rel_x[3:2] : {1'b0, rel_x[2]};
                        sample = i_slot_pixel[s][grp];

                        if (sample != 4'h0) begin
                            opaque_hits = opaque_hits + 1;
                            if (!chosen) begin
                                chosen = 1'b1;
                                o_palette = i_slot_palette[s];
                                o_pixel = sample;
                                o_opaque = 1'b1;
                                o_priority = i_slot_priority[s];
                            end
                        end
                    end
                end
            end

            o_collision = (opaque_hits >= 2);
        end
    end

endmodule : tg16_sprite_renderer
`default_nettype wire
