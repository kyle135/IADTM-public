//---------------------------------------------------------------------------------------
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Sprite Renderer Module
//
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_sprite_renderer
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,              // Clock
    input  wire         i_rst_n,             // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // Sprite Renderer Signals              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_enable,           // Sprite Renderer Enable
    input  wire [9:0]   i_x,                // Horizontal Pixel Position
    input  wire [9:0]   i_y,                // Vertical Pixel Position
    input  wire [9:0]   i_eval_line,        // Vertical Line to Evaluate for Sprite Hits
    input  wire         i_cfg_we,           // Configuration Write Enable
    input  wire [1:0]   i_cfg_type,         // Configuration Type (0=SAT, 1=Pattern)
    input  wire [15:0]  i_cfg_adr,         // Configuration Address
    input  wire [15:0]  i_cfg_wdat,        // Configuration Write Data
    //--------------------------------------//-------------------------------------------
    // Sprite Renderer Outputs              // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [3:0]  o_palette,          // Palette Index
    output logic [3:0]  o_pixel,            // Pixel Index
    output logic        o_opaque,           // Opaque Pixel Indicator
    output logic        o_priority,         // Sprite Priority (0=Front, 1=Back)
    output logic        o_collision,        // Sprite Collision Indicator
    output logic        o_overflow          // Sprite Overflow Indicator
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam [1:0] CFG_SAT = 2'd0;
    localparam [1:0] CFG_PAT = 2'd1;
    localparam integer SPRITE_COUNT = 64;
    localparam integer SPRITES_PER_LINE_LIMIT = 16;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [9:0]  sat_y [0:SPRITE_COUNT-1];      // Sprite Y Coordinates
    logic [9:0]  sat_x [0:SPRITE_COUNT-1];      // Sprite X Coordinates
    logic [10:0] sat_tile [0:SPRITE_COUNT-1];   // Sprite Tile Indices
    logic [15:0] sat_attr [0:SPRITE_COUNT-1];   // Sprite Attributes
    logic [15:0] pattern [0:32767];             // Sprite Patterns
    // Sprite Logic                             //---------------------------------------
    integer s;                                  // Sprite Index
    integer line_hits;                          // Number of Sprites Hit on the Current Line
    integer opaque_hits;                        // Number of Opaque Sprites Hit
    integer spr_w;                              // Sprite Width
    integer spr_h;                              // Sprite Height
    integer rel_x;                              // Relative X Position within the Sprite
    integer rel_y;                              // Relative Y Position within the Sprite
    integer px;                                 // Pixel X Coordinate
    integer py;                                 // Pixel Y Coordinate
    integer tile_idx;                           // Tile Index
    integer pat_adr;                           // Pattern Address
    logic [15:0] row_word;                      // Pattern Row Word
    logic [3:0] sample;                         // 
    logic chosen;                               // Indicates if a Sprite has been Chosen for the Current Pixel

    //-----------------------------------------------------------------------------------
    // Why is this here? 
    //-----------------------------------------------------------------------------------
    integer i;
    initial begin
        for (i = 0; i < SPRITE_COUNT; i = i + 1) begin
            sat_y[i] = 10'd0;
            sat_x[i] = 10'd0;
            sat_tile[i] = 11'd0;
            sat_attr[i] = 16'h0000;
        end

        for (i = 0; i < 32768; i = i + 1)
            pattern[i] = 16'h0000;
    end

    //-----------------------------------------------------------------------------------
    // Continuous Assignments & Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_palette = 4'h0;
        o_pixel = 4'h0;
        o_opaque = 1'b0;
        o_priority = 1'b0;
        o_collision = 1'b0;
        o_overflow = 1'b0;

        line_hits = 0;
        opaque_hits = 0;
        chosen = 1'b0;

        if (i_enable) begin
            for (s = 0; s < SPRITE_COUNT; s = s + 1) begin
                spr_w = sat_attr[s][14] ? 16 : 8;
                spr_h = sat_attr[s][14] ? 16 : 8;

                if ((i_eval_line >= sat_y[s]) && (i_eval_line < (sat_y[s] + spr_h)))
                    line_hits = line_hits + 1;

                if ((i_x >= sat_x[s]) && (i_x < (sat_x[s] + spr_w)) &&
                    (i_y >= sat_y[s]) && (i_y < (sat_y[s] + spr_h))) begin

                    rel_x = i_x - sat_x[s];
                    rel_y = i_y - sat_y[s];

                    if (sat_attr[s][12])
                        rel_x = (spr_w - 1) - rel_x;
                    if (sat_attr[s][13])
                        rel_y = (spr_h - 1) - rel_y;

                    if (sat_attr[s][14]) begin
                        tile_idx = sat_tile[s] + ((rel_y >= 8) ? 16 : 0) + ((rel_x >= 8) ? 1 : 0);
                        px = rel_x[2:0];
                        py = rel_y[2:0];
                    end
                    else begin
                        tile_idx = sat_tile[s];
                        px = rel_x[2:0];
                        py = rel_y[2:0];
                    end

                    pat_adr = (tile_idx << 4) + (py << 1) + (px[2] ? 1 : 0);
                    row_word = pattern[pat_adr[14:0]];
                    sample = px[2] ? row_word[3:0] : row_word[11:8];

                    if (sample != 4'h0) begin
                        opaque_hits = opaque_hits + 1;
                        if (!chosen) begin
                            chosen = 1'b1;
                            o_palette = sat_attr[s][11:8];
                            o_pixel = sample;
                            o_opaque = 1'b1;
                            o_priority = sat_attr[s][15];
                        end
                    end
                end
            end

            o_collision = (opaque_hits >= 2);
            o_overflow = (line_hits > SPRITES_PER_LINE_LIMIT);
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            // Config RAMs are modeled as persistent storage.
        end
        else if (i_cfg_we) begin
            if (i_cfg_type == CFG_SAT) begin
                case (i_cfg_adr[1:0])
                    2'd0: sat_y[i_cfg_adr[7:2]] <= i_cfg_wdat[9:0];
                    2'd1: sat_x[i_cfg_adr[7:2]] <= i_cfg_wdat[9:0];
                    2'd2: sat_tile[i_cfg_adr[7:2]] <= i_cfg_wdat[10:0];
                    2'd3: sat_attr[i_cfg_adr[7:2]] <= i_cfg_wdat;
                    default: begin
                    end
                endcase
            end
            else if (i_cfg_type == CFG_PAT)
                pattern[i_cfg_adr[14:0]] <= i_cfg_wdat;
        end
    end

endmodule : tg16_sprite_renderer
`default_nettype wire
