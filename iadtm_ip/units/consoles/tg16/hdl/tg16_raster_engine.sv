//---------------------------------------------------------------------------------------
// File Name: tg16_raster_engine.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Scanline Compose Engine
//
// Runs entirely in the pixel-clock domain (matching the sibling SMS core's
// proven vdp_render architecture in this repo, not the CPU/master clock),
// so it shares one clock with vga_syn_counters and needs no synchronization
// against h_count/v_count. Once per "world line" (2 VGA lines, matching this
// project's existing 2x pixel-doubled scaling), it: scans the 64-entry SAT
// for lines hitting the *next* world line, fetches detail and pattern data
// for up to SLOT_COUNT hits, then walks all 40 8-pixel background tile
// columns, composing background + sprite priority into a 9-bit VCE palette
// index per column and writing it into the double-buffered line buffer. All
// VRAM accesses are simple 2-cycle (issue/capture) reads against the shared
// VDC VRAM's registered raster port -- worst case ~1000 cycles, comfortably
// inside the ~1600-cycle real-time budget one world line provides at this
// display timing, so no aggressive read pipelining is required.
//
// BAT and pattern data share one VRAM region (BAT_BASE.. , PATTERN_BASE..),
// matching real HuC6270 hardware where one VRAM holds everything; SAT is
// located by the CPU-set SAT base (VDC's DVSSR register).
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_raster_engine
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer VRAM_ADR_W   = 15,    // VRAM Address Width
    parameter integer WORLD_WIDTH  = 320,   // Composed Columns per World Line
    parameter integer V_TOTAL      = 525,   // vga_syn_counters Total Lines per Frame
    parameter integer BAT_BASE     = 0,     // VRAM Word Offset: BAT Region
    parameter integer PATTERN_BASE = 4096,  // VRAM Word Offset: Pattern Table Region
    parameter integer SLOT_COUNT   = 16,    // Maximum Resolved Sprite Hits per Line
    parameter integer SPRITE_COUNT = 64     // Total SAT Entries
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,              // Pixel Clock
    input  wire         i_rst_n,             // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // VGA Timing Reference                 // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [10:0]  i_h_count,          // Horizontal Pixel Counter
    input  wire [10:0]  i_v_count,          // Vertical Line Counter
    //--------------------------------------//-------------------------------------------
    // Shared VRAM Raster Read Port         // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [VRAM_ADR_W-1:0] o_vram_adr, // VRAM Read Address
    output logic        o_vram_ena,         // VRAM Read Enable
    input  wire [15:0]  i_vram_rdat,        // VRAM Read Data (1-Cycle Latency)
    //--------------------------------------//-------------------------------------------
    // Background/Sprite Config (Master Domain, Synchronized Internally)
    //--------------------------------------//-------------------------------------------
    input  wire [9:0]   i_scroll_x,         // Background Scroll X (BXR)
    input  wire [9:0]   i_scroll_y,         // Background Scroll Y (BYR)
    input  wire [1:0]   i_bat_size,         // Background Tilemap Size (MWR)
    input  wire [15:0]  i_sat_base,         // SAT Base Address (DVSSR)
    input  wire         i_bg_enable,        // Background Renderer Enable
    input  wire         i_sprite_enable,    // Sprite Renderer Enable
    output logic         o_sprite_overflow, // >SLOT_COUNT Sprites Hit the Last Evaluated Line
    //--------------------------------------//-------------------------------------------
    // Line Buffer Write Port               // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic         o_new_line,        // Pulse: Swap the Line Buffer's Write Bank
    output logic [8:0]   o_col_adr,         // Column Being Written
    output logic [8:0]   o_col_pixel,       // Composed 9-Bit VCE Palette Index
    output logic         o_col_we           // Column Write Enable
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam integer TILES_PER_LINE = WORLD_WIDTH / 8;
    localparam [2:0] S_IDLE       = 3'd0;
    localparam [2:0] S_EVAL       = 3'd1;
    localparam [2:0] S_DETAIL     = 3'd2;
    localparam [2:0] S_PATTERN    = 3'd3;
    localparam [2:0] S_BG_BAT     = 3'd4;
    localparam [2:0] S_BG_PAT_LO  = 3'd5;
    localparam [2:0] S_BG_PAT_HI  = 3'd6;
    localparam [2:0] S_BG_WRITE   = 3'd7;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [2:0]  r_state;                   // Major Compose State
    logic        r_read_phase;              // 0=Issue Address, 1=Capture Data
    logic [9:0]  r_target_y;                // World Line Being Composed
    logic [9:0]  r_scroll_x_sync, r_scroll_x_sync2;
    logic [9:0]  r_scroll_y_sync, r_scroll_y_sync2;
    logic [1:0]  r_bat_size_sync, r_bat_size_sync2;
    logic [15:0] r_sat_base_sync, r_sat_base_sync2;

    // Sprite evaluation/detail/pattern
    logic [6:0]  r_eval_idx;                // SAT Entry Being Evaluated (0..63)
    logic        r_eval_sub;                // 0=Read Y, 1=Read Attr (Height)
    logic [9:0]  r_eval_y;                  // Latched Y for the Entry Being Evaluated
    logic [4:0]  r_hit_count;               // Slots Filled (0..SLOT_COUNT)
    logic [6:0]  r_total_hits;              // All Y-Range Hits, Uncapped (Overflow Detection)
    logic [9:0]  hit_y      [0:SLOT_COUNT-1];
    logic [9:0]  hit_x      [0:SLOT_COUNT-1];
    logic [10:0] hit_tile   [0:SLOT_COUNT-1];
    logic [15:0] hit_attr   [0:SLOT_COUNT-1];
    logic [4:0]  r_detail_idx;              // Hit Slot Being Detailed (0..hit_count-1)
    logic        r_detail_sub;              // 0=Read X, 1=Read Tile
    logic [4:0]  r_pat_idx;                 // Hit Slot Being Pattern-Fetched
    logic [1:0]  r_pat_word;                // Which of up to 4 Pattern Words
    logic [9:0]  eff_rel_y;                 // Vflip-Resolved Row within the Sprite
    logic [10:0] pat_tile_base;             // Tile Index for the Current Pattern Word
    logic [14:0] pat_word_addr;             // Pattern Address for the Current Pattern Word

    logic [3:0]  slot_valid_bits;           // Populated as a 16-Bit Vector Below
    logic [SLOT_COUNT-1:0] r_slot_valid;
    logic        r_slot_wide     [0:SLOT_COUNT-1];
    logic [3:0]  r_slot_palette  [0:SLOT_COUNT-1];
    logic        r_slot_priority [0:SLOT_COUNT-1];
    logic [3:0]  r_slot_pixel    [0:SLOT_COUNT-1][0:3];

    // Background tile walk
    logic [5:0]  r_tile_col;                // Tile Column Being Composed (0..TILES_PER_LINE-1)
    logic [15:0] r_bat_entry;               // Latched BAT Entry for This Tile
    logic [15:0] r_pat_lo;                  // Pattern Word for Columns 0-3 of This Tile
    logic [15:0] r_pat_hi;                  // Pattern Word for Columns 4-7 of This Tile
    logic [2:0]  r_write_sub;               // Column within the Current Tile (0..7)

    wire         w_trigger;                 // Once per World Line: Start Composing the Next One
    wire [9:0]   w_next_target_y;

    // Background renderer instance (address generation reused for both the
    // BAT/pattern address-generation steps and the final per-pixel decode).
    logic [9:0]  bg_x;
    wire [11:0]  bg_bat_addr;
    wire [14:0]  bg_pat_addr;
    wire [3:0]   bg_palette;
    wire [3:0]   bg_pixel;
    wire         bg_opaque;

    tg16_bg_renderer u_bg (
        .i_enable       ( i_bg_enable        ),
        .i_x            ( bg_x               ),
        .i_y            ( r_target_y         ),
        .i_scroll_x     ( r_scroll_x_sync2   ),
        .i_scroll_y     ( r_scroll_y_sync2   ),
        .i_bat_size     ( r_bat_size_sync2   ),
        .o_bat_addr     ( bg_bat_addr        ),
        .i_bat_entry    ( r_bat_entry        ),
        .o_pat_addr     ( bg_pat_addr        ),
        .i_pattern_word ( (bg_x[2] == 1'b0) ? r_pat_lo : r_pat_hi ),
        .o_palette      ( bg_palette         ),
        .o_pixel        ( bg_pixel           ),
        .o_opaque       ( bg_opaque          )
    );

    wire [9:0] spr_x;
    wire [3:0] spr_palette;
    wire [3:0] spr_pixel;
    wire       spr_opaque;
    wire       spr_priority;
    wire       spr_collision;

    assign spr_x = bg_x;

    tg16_sprite_renderer #(.SLOT_COUNT(SLOT_COUNT)) u_sprite (
        .i_enable       ( i_sprite_enable    ),
        .i_x            ( spr_x              ),
        .i_slot_valid   ( r_slot_valid       ),
        .i_slot_x       ( hit_x              ),
        .i_slot_wide    ( r_slot_wide        ),
        .i_slot_palette ( r_slot_palette     ),
        .i_slot_priority( r_slot_priority    ),
        .i_slot_pixel   ( r_slot_pixel       ),
        .o_palette      ( spr_palette        ),
        .o_pixel        ( spr_pixel          ),
        .o_opaque       ( spr_opaque         ),
        .o_priority     ( spr_priority       ),
        .o_collision    ( spr_collision      )
    );

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_trigger = (i_h_count == 11'd0) && (i_v_count[0] == 1'b0);
    assign w_next_target_y = (i_v_count == 11'(V_TOTAL - 1)) ? 10'd0 : (i_v_count[10:1] + 10'd1);

    assign bg_x = {4'd0, r_tile_col, 3'd0} + {7'd0, r_write_sub};

    // Combinational compose for the column bg_x/spr_x currently point at.
    // Latched into o_col_pixel (see S_BG_WRITE below) in the same cycle as
    // o_col_adr/o_col_we so all three stay aligned even as r_write_sub
    // advances on the very same clock edge.
    logic [8:0] w_composed_pixel;
    always_comb begin
        w_composed_pixel = 9'h000;
        // Sprite in front unless it is back-priority over an opaque bg pixel.
        if (spr_opaque && (!spr_priority || !bg_opaque))
            w_composed_pixel = {1'b1, spr_palette, spr_pixel};
        else if (bg_opaque)
            w_composed_pixel = {1'b0, bg_palette, bg_pixel};
        else if (spr_opaque)
            w_composed_pixel = {1'b1, spr_palette, spr_pixel};
    end

    // VRAM address mux. o_vram_adr/o_vram_ena must be combinational, not
    // registered: the memory samples them at the end of whatever cycle
    // they're stable during, so a registered address would arrive at the
    // memory one cycle later than the FSM's own read_phase bookkeeping
    // expects, capturing stale data. This mirrors tg16_vdc's Port A mux.
    always_comb begin
        o_vram_adr = {VRAM_ADR_W{1'b0}};
        o_vram_ena = 1'b0;
        case (r_state)
            S_EVAL: begin
                if (!r_read_phase) begin
                    o_vram_adr = r_sat_base_sync2[VRAM_ADR_W-1:0] +
                                 {6'd0, r_eval_idx, 2'd0} + (r_eval_sub ? 15'd3 : 15'd0);
                    o_vram_ena = 1'b1;
                end
            end
            S_DETAIL: begin
                if ((r_detail_idx < r_hit_count[4:0]) && !r_read_phase) begin
                    o_vram_adr = r_sat_base_sync2[VRAM_ADR_W-1:0] +
                                 {8'd0, r_detail_idx, 2'd0} + (r_detail_sub ? 15'd2 : 15'd1);
                    o_vram_ena = 1'b1;
                end
            end
            S_PATTERN: begin
                if ((r_pat_idx < r_hit_count[4:0]) && !r_read_phase) begin
                    o_vram_adr = PATTERN_BASE[VRAM_ADR_W-1:0] + pat_word_addr;
                    o_vram_ena = 1'b1;
                end
            end
            S_BG_BAT: begin
                if ((r_tile_col < TILES_PER_LINE[5:0]) && !r_read_phase) begin
                    o_vram_adr = BAT_BASE[VRAM_ADR_W-1:0] + {3'd0, bg_bat_addr};
                    o_vram_ena = 1'b1;
                end
            end
            S_BG_PAT_LO, S_BG_PAT_HI: begin
                if (!r_read_phase) begin
                    o_vram_adr = PATTERN_BASE[VRAM_ADR_W-1:0] + bg_pat_addr;
                    o_vram_ena = 1'b1;
                end
            end
            default: ;
        endcase
    end

    always_comb begin
        // Pattern word address for the sprite currently being pattern-fetched.
        eff_rel_y = r_target_y - hit_y[r_pat_idx];
        if (hit_attr[r_pat_idx][13]) begin
            if (hit_attr[r_pat_idx][14])
                eff_rel_y = 10'd15 - eff_rel_y;
            else
                eff_rel_y = 10'd7 - eff_rel_y;
        end

        // r_pat_word: 0/1 = left half-tile groups 0/1; 2/3 = right half-tile
        // groups 0/1. Only 0/1 are used for narrow (8-wide) sprites.
        pat_tile_base = hit_tile[r_pat_idx] +
                         ((hit_attr[r_pat_idx][14] && (eff_rel_y[3])) ? 11'd16 : 11'd0) +
                         (r_pat_word[1] ? 11'd1 : 11'd0);
        pat_word_addr = {pat_tile_base, 4'b0000} + {8'd0, eff_rel_y[2:0], 1'b0} + (r_pat_word[0] ? 15'd1 : 15'd0);
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    integer si;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_read_phase <= 1'b0;
            r_target_y <= 10'd0;
            r_scroll_x_sync <= 10'd0;
            r_scroll_x_sync2 <= 10'd0;
            r_scroll_y_sync <= 10'd0;
            r_scroll_y_sync2 <= 10'd0;
            r_bat_size_sync <= 2'd0;
            r_bat_size_sync2 <= 2'd0;
            r_sat_base_sync <= 16'd0;
            r_sat_base_sync2 <= 16'd0;
            r_eval_idx <= 7'd0;
            r_eval_sub <= 1'b0;
            r_eval_y <= 10'd0;
            r_hit_count <= 5'd0;
            r_total_hits <= 7'd0;
            r_detail_idx <= 5'd0;
            r_detail_sub <= 1'b0;
            r_pat_idx <= 5'd0;
            r_pat_word <= 2'd0;
            r_tile_col <= 6'd0;
            r_bat_entry <= 16'd0;
            r_pat_lo <= 16'd0;
            r_pat_hi <= 16'd0;
            r_write_sub <= 3'd0;
            o_new_line <= 1'b0;
            o_col_adr <= 9'd0;
            o_col_pixel <= 9'd0;
            o_col_we <= 1'b0;
            o_sprite_overflow <= 1'b0;
            r_slot_valid <= '0;
            for (si = 0; si < SLOT_COUNT; si = si + 1) begin
                r_slot_wide[si] <= 1'b0;
                r_slot_palette[si] <= 4'h0;
                r_slot_priority[si] <= 1'b0;
                r_slot_pixel[si][0] <= 4'h0;
                r_slot_pixel[si][1] <= 4'h0;
                r_slot_pixel[si][2] <= 4'h0;
                r_slot_pixel[si][3] <= 4'h0;
            end
        end
        else begin
            // 2-flop synchronizers for the VDC's master-domain config regs.
            r_scroll_x_sync <= i_scroll_x;
            r_scroll_x_sync2 <= r_scroll_x_sync;
            r_scroll_y_sync <= i_scroll_y;
            r_scroll_y_sync2 <= r_scroll_y_sync;
            r_bat_size_sync <= i_bat_size;
            r_bat_size_sync2 <= r_bat_size_sync;
            r_sat_base_sync <= i_sat_base;
            r_sat_base_sync2 <= r_sat_base_sync;

            o_new_line <= 1'b0;
            o_col_we <= 1'b0;

            case (r_state)
                S_IDLE: begin
                    if (w_trigger) begin
                        r_target_y <= w_next_target_y;
                        r_eval_idx <= 7'd0;
                        r_eval_sub <= 1'b0;
                        r_hit_count <= 5'd0;
                        r_total_hits <= 7'd0;
                        r_read_phase <= 1'b0;
                        o_new_line <= 1'b1;
                        r_state <= S_EVAL;
                    end
                end

                S_EVAL: begin
                    if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        r_read_phase <= 1'b0;
                        if (!r_eval_sub) begin
                            r_eval_y <= i_vram_rdat[9:0];
                            r_eval_sub <= 1'b1;
                        end
                        else begin
                            automatic logic [4:0] height;
                            automatic logic hit;
                            height = i_vram_rdat[14] ? 5'd16 : 5'd8;
                            hit = (r_target_y >= r_eval_y) && (r_target_y < (r_eval_y + {5'd0, height}));
                            if (hit) begin
                                r_total_hits <= r_total_hits + 7'd1;
                                if (r_hit_count < SLOT_COUNT[4:0]) begin
                                    hit_y[r_hit_count] <= r_eval_y;
                                    hit_attr[r_hit_count] <= i_vram_rdat;
                                    r_hit_count <= r_hit_count + 5'd1;
                                end
                            end
                            r_eval_sub <= 1'b0;
                            if (r_eval_idx == SPRITE_COUNT[6:0] - 7'd1) begin
                                o_sprite_overflow <= (r_total_hits > SLOT_COUNT[6:0]);
                                r_detail_idx <= 5'd0;
                                r_detail_sub <= 1'b0;
                                r_state <= S_DETAIL;
                            end
                            else
                                r_eval_idx <= r_eval_idx + 7'd1;
                        end
                    end
                end

                S_DETAIL: begin
                    if (r_detail_idx >= r_hit_count[4:0]) begin
                        r_pat_idx <= 5'd0;
                        r_pat_word <= 2'd0;
                        r_state <= S_PATTERN;
                    end
                    else if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        r_read_phase <= 1'b0;
                        if (!r_detail_sub) begin
                            hit_x[r_detail_idx] <= i_vram_rdat[9:0];
                            r_detail_sub <= 1'b1;
                        end
                        else begin
                            hit_tile[r_detail_idx] <= i_vram_rdat[10:0];
                            r_detail_sub <= 1'b0;
                            r_detail_idx <= r_detail_idx + 5'd1;
                        end
                    end
                end

                S_PATTERN: begin
                    if (r_pat_idx >= r_hit_count[4:0]) begin
                        r_tile_col <= 6'd0;
                        r_write_sub <= 3'd0;
                        r_state <= S_BG_BAT;
                    end
                    else if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        automatic logic wide;
                        automatic logic [1:0] screen_grp;
                        r_read_phase <= 1'b0;
                        wide = hit_attr[r_pat_idx][14];
                        // Map source fetch order onto screen-left-to-right
                        // group order, mirroring the order under hflip.
                        if (!hit_attr[r_pat_idx][12])
                            screen_grp = r_pat_word;
                        else
                            screen_grp = (wide ? 2'd3 : 2'd1) - r_pat_word;

                        r_slot_pixel[r_pat_idx][screen_grp] <=
                            (r_pat_word[0] == 1'b0) ? i_vram_rdat[11:8] : i_vram_rdat[3:0];

                        if (r_pat_word == 2'd3 || (!wide && r_pat_word == 2'd1)) begin
                            r_pat_word <= 2'd0;
                            r_slot_valid[r_pat_idx] <= 1'b1;
                            r_slot_wide[r_pat_idx] <= wide;
                            r_slot_palette[r_pat_idx] <= hit_attr[r_pat_idx][11:8];
                            r_slot_priority[r_pat_idx] <= hit_attr[r_pat_idx][15];
                            r_pat_idx <= r_pat_idx + 5'd1;
                        end
                        else
                            r_pat_word <= r_pat_word + 2'd1;
                    end
                end

                S_BG_BAT: begin
                    if (r_tile_col >= TILES_PER_LINE[5:0]) begin
                        r_state <= S_IDLE;
                    end
                    else if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        r_bat_entry <= i_vram_rdat;
                        r_read_phase <= 1'b0;
                        r_write_sub <= 3'd0;
                        r_state <= S_BG_PAT_LO;
                    end
                end

                // bg_x is tile-aligned (r_write_sub=0) here, so bg_pat_addr
                // reflects the px[2]=0 (columns 0-3) pattern address.
                S_BG_PAT_LO: begin
                    if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        r_pat_lo <= i_vram_rdat;
                        r_read_phase <= 1'b0;
                        r_write_sub <= 3'd4;
                        r_state <= S_BG_PAT_HI;
                    end
                end

                // bg_x now sits at +4 (r_write_sub=4), so bg_pat_addr
                // reflects the px[2]=1 (columns 4-7) pattern address.
                S_BG_PAT_HI: begin
                    if (!r_read_phase) begin
                        r_read_phase <= 1'b1;
                    end
                    else begin
                        r_pat_hi <= i_vram_rdat;
                        r_read_phase <= 1'b0;
                        r_write_sub <= 3'd0;
                        r_state <= S_BG_WRITE;
                    end
                end

                S_BG_WRITE: begin
                    o_col_adr <= {3'd0, r_tile_col, 3'd0} + {6'd0, r_write_sub};
                    o_col_pixel <= w_composed_pixel;
                    o_col_we <= 1'b1;
                    if (r_write_sub == 3'd7) begin
                        r_tile_col <= r_tile_col + 6'd1;
                        r_state <= S_BG_BAT;
                    end
                    else
                        r_write_sub <= r_write_sub + 3'd1;
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end

endmodule : tg16_raster_engine
`default_nettype wire
