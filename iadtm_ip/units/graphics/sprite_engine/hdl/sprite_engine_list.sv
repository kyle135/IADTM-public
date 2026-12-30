//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_list.sv
//  Module:      sprite_engine_list
//  Description:
//      Loads the sprite list in vertical blank (specification, section 5). It reads one
//      descriptor of 64 bytes at a time, follows its link, call or return, and writes the
//      ones to draw into the table with everything settled that drawing need not know: the
//      origin is added to XY, the animation frame to TEX_ADR, and without AFFINE the steps
//      are those of one texel a dot. A sprite counts, in o_count, once all of it is there.
//
//      Loading ends at the list's end, at an error (section 11), or when a line begins or a
//      new frame does: then what has been loaded stands, and the read under way is waited
//      for but not used. o_done comes when no read is on its way any more.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_list
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES = 256,   // Sprites in the table
    parameter int          SW = $clog2(MAX_SPRITES) // Bits of a place in it (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // Vertical blank begins: load a list
    input  wire            i_line_go,           // A line begins: loading has to stop
    input  wire            i_enable,            // With i_frame_go: load one at all
    input  wire  [31:6]    i_list_adr,          // First descriptor
    input  wire  [18:0]    i_frame,             // FRAME's low bits, for the animation
    output logic           o_done,              // Pulse: loading has ended
    output logic           o_list_err,          // With o_done: LIST_ERR
    output logic           o_bus_err,           // With o_done: BUS_ERR
    //------------------------------------------//---------------------------------------
    // Table                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_tab_wr,            // Write
    output logic [SW+2:0]  o_tab_adr,           // {sprite, beat}: two words of a descriptor
    output logic [63:0]    o_tab_dat,           // The words, the even one in 31:0
    output logic [SW:0]    o_count,             // Sprites in the table
    //------------------------------------------//---------------------------------------
    // AXI read master, shared with textures    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_reading,           // A read is asked for or on its way
    output logic [31:0]    o_araddr,            // Aligned to 64 bytes
    output logic           o_arvalid,           // Eight beats of 8 bytes, INCR
    input  wire            i_arready,           // The address is taken
    input  wire  [63:0]    i_rdata,             // Read data
    input  wire  [1:0]     i_rresp,             // Bit 1: an error
    input  wire            i_rvalid,            // A beat is there
    output logic           o_rready             // It is taken
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int MAX_READS = 4 * MAX_SPRITES; // Descriptors before a list never ends

    // Beats of a descriptor, two words each
    localparam logic [2:0] B_CTRL = 3'd0;       // CTRL, LINK
    localparam logic [2:0] B_BOX  = 3'd1;       // XY, BOX
    localparam logic [2:0] B_TEX  = 3'd2;       // TEX_ADR, TEX_SIZE
    localparam logic [2:0] B_AB   = 3'd4;       // A, B
    localparam logic [2:0] B_CD   = 3'd5;       // C, D
    localparam logic [2:0] B_UV   = 3'd6;       // U0, V0
    localparam logic [2:0] B_ANIM = 3'd7;       // ANIM_STEP, ANIM

    localparam logic [1:0] T_SPRITE = 2'd0;     // CTRL's TYPE
    localparam logic [1:0] T_ORIGIN = 2'd1;
    localparam logic [1:0] T_END    = 2'd2;

    localparam logic [31:0] ONE  = 32'h0001_0000;   // 1 and 0.5 in 16.16
    localparam logic [31:0] HALF = 32'h0000_8000;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_IDLE   = 3'd0,                        // Nothing to load
        S_ASK    = 3'd1,                        // The descriptor's address is out
        S_TAKE   = 3'd2,                        // Its eight beats come in
        S_NEXT   = 3'd3,                        // All of it is here: what comes after it
        S_ANIM   = 3'd4,                        // TEX_ADR + picture x ANIM_STEP, four clocks
        S_STORE  = 3'd5,                        // TEX_ADR goes into the table: a sprite more
        S_END    = 3'd6                         // Loading has ended
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t       r_state;
    logic         r_again;                      // A frame began while a read was on its way
    logic         r_stop;                       // Loading has to stop, from the clock after
    logic         r_list_err;                   // LIST_ERR and BUS_ERR of this list
    logic         r_bus_err;
    logic [31:6]  r_adr;                        // The descriptor
    logic [31:6]  r_ret;                        // Where a return goes
    logic         r_called;                     // There is such a place
    logic [15:0]  r_org_x;                      // The origin
    logic [15:0]  r_org_y;
    logic [SW+2:0] r_reads;                     // Descriptors done with
    logic [SW:0]  r_count;                      // Sprites in the table
    logic [2:0]   r_beat;                       // Beat to come; step of the sum in S_ANIM
    logic         r_resp;                       // A beat had an error
    logic [1:0]   r_type;                       // From CTRL
    logic         r_skip;
    logic [1:0]   r_jump;
    logic         r_affine;
    logic         r_no_format;                  // Its FORMAT is above 4
    logic [31:6]  r_link;                       // LINK
    logic [31:3]  r_tex_adr;                    // TEX_ADR, then the animation frame's
    logic [31:0]  r_tex_size;                   // TEX_SIZE
    logic [31:3]  r_step;                       // ANIM_STEP, doubled each clock of S_ANIM
    logic [3:0]   r_picture;                    // The animation frame, shifted down likewise

    // Combinational signals
    logic         c_take;                       // A beat is taken
    logic         c_draw;                       // The descriptor is a sprite to be drawn
    logic         c_draw_now;                   // The same while its beats come in
    logic         c_full;                       // The table is
    logic         c_last;                       // No more descriptors after this one
    logic [31:6]  c_after;                      // The next 64 bytes
    logic [31:6]  c_next;                       // The next descriptor
    logic [3:0]   c_mask;                       // Number of animation frames - 1
    logic [3:0]   c_held;                       // FRAME shifted down

    // Wire / connectivity signals
    wire          w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // A sum of two signed 16-bit numbers that stops at the largest value
    function automatic logic [15:0] sum16(input logic [15:0] a, input logic [15:0] b);
        logic [16:0] s;
        s = {a[15], a} + {b[15], b};
        return (s[16] == s[15]) ? s[15:0] : {s[16], {15{~s[16]}}};
    endfunction

    assign w_unused   = &{1'b0, i_rresp[0]};

    assign c_take     = i_rvalid && o_rready;
    assign c_draw     = (r_type == T_SPRITE) && !r_skip;
    assign c_draw_now = (r_beat == B_CTRL) ? (i_rdata[2:0] == {1'b0, T_SPRITE}) : c_draw;
    assign c_full     = (r_count == (SW+1)'(MAX_SPRITES));
    assign c_last     = (r_reads == (SW+3)'(MAX_READS - 1));
    assign c_after    = r_adr + 26'd1;

    always_comb begin : WHERE_NEXT
        case (r_jump)
            2'd0:    c_next = c_after;
            2'd3:    c_next = r_called ? r_ret : c_after;
            default: c_next = r_link;
        endcase
    end : WHERE_NEXT

    // ANIM: 10:8 log2 of the number of frames, above 4 is 4; 3:0 how far FRAME is shifted
    always_comb begin : ANIMATION_FRAME
        case (i_rdata[32 + 8 +: 3])
            3'd0:    c_mask = 4'b0000;
            3'd1:    c_mask = 4'b0001;
            3'd2:    c_mask = 4'b0011;
            3'd3:    c_mask = 4'b0111;
            default: c_mask = 4'b1111;
        endcase
        c_held = 4'(i_frame >> i_rdata[32 +: 4]);
    end : ANIMATION_FRAME

    assign o_araddr   = {r_adr, 6'd0};
    assign o_reading  = (r_state == S_ASK) || (r_state == S_TAKE);
    assign o_arvalid  = (r_state == S_ASK);
    assign o_rready   = (r_state == S_TAKE);
    assign o_done     = (r_state == S_END);
    assign o_list_err = o_done && r_list_err;
    assign o_bus_err  = o_done && r_bus_err;
    assign o_count    = r_count;

    // TEX_ADR is written again when the last beat has given its animation frame. The last
    // beat's own words, and LINK, are in the table too, but nothing needs them there
    always_comb begin : TABLE_WRITE
        o_tab_wr  = c_take && c_draw_now && !c_full && !r_stop;
        o_tab_adr = {r_count[SW-1:0], r_beat};
        o_tab_dat = i_rdata;
        if (r_state == S_STORE) begin
            o_tab_wr  = !r_stop;
            o_tab_adr = {r_count[SW-1:0], B_TEX};
            o_tab_dat = {r_tex_size, r_tex_adr, 3'd0};
        end
        else if (r_beat == B_BOX) begin
            o_tab_dat[15:0]  = sum16(i_rdata[15:0],  r_org_x);
            o_tab_dat[31:16] = sum16(i_rdata[31:16], r_org_y);
        end
        else if (!r_affine) begin
            case (r_beat)
                B_AB:    o_tab_dat = {32'd0, ONE};
                B_CD:    o_tab_dat = {ONE, 32'd0};
                B_UV:    o_tab_dat = {HALF, HALF};
                default: ;
            endcase
        end
    end : TABLE_WRITE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : LOADER
        if (!i_rst_n) begin
            r_state    <= S_IDLE;
            r_again    <= 1'b0;
            r_stop     <= 1'b0;
            r_list_err <= 1'b0;
            r_bus_err  <= 1'b0;
            r_adr      <= '0;
            r_ret      <= '0;
            r_called   <= 1'b0;
            r_org_x    <= '0;
            r_org_y    <= '0;
            r_reads    <= '0;
            r_count    <= '0;
        end
        else begin
            case (r_state)
                S_IDLE: begin
                    r_stop     <= 1'b0;
                    r_again    <= 1'b0;
                    r_list_err <= 1'b0;
                    r_bus_err  <= 1'b0;
                    r_adr      <= i_list_adr;
                    r_called   <= 1'b0;
                    r_org_x    <= '0;
                    r_org_y    <= '0;
                    r_reads    <= '0;
                    if (((i_frame_go && i_enable) || r_again) && !i_line_go) r_state <= S_ASK;
                end
                S_ASK: if (i_arready) r_state <= S_TAKE;
                S_TAKE: if (i_rvalid) begin
                    if ((r_beat == B_BOX) && (r_type == T_ORIGIN) && !r_skip) begin
                        r_org_x <= i_rdata[15:0];
                        r_org_y <= i_rdata[31:16];
                    end
                    if (r_beat == B_ANIM) r_state <= S_NEXT;
                end
                S_NEXT: begin
                    r_adr <= c_next;
                    if (r_jump == 2'd2) r_ret <= c_after;
                    if (r_jump[1]) r_called <= !r_jump[0];
                    if (r_stop) begin
                        r_list_err <= 1'b1;
                        r_state    <= S_END;
                    end
                    else if (r_resp) begin
                        r_bus_err <= 1'b1;
                        r_state   <= S_END;
                    end
                    else if (r_type >= T_END) begin
                        if (r_type != T_END) r_list_err <= 1'b1;
                        r_state <= S_END;
                    end
                    else if (c_draw) begin
                        if (c_full || r_no_format) r_list_err <= 1'b1;
                        r_state <= c_full ? S_END : S_ANIM;
                    end
                    else begin
                        r_reads <= r_reads + (SW+3)'(1);
                        if (c_last) r_list_err <= 1'b1;
                        r_state <= c_last ? S_END : S_ASK;
                    end
                end
                S_ANIM: if (r_beat == 3'd3) r_state <= S_STORE;
                S_STORE: begin
                    if (!r_stop) begin
                        r_reads <= r_reads + (SW+3)'(1);
                        r_count <= r_count + (SW+1)'(1);
                    end
                    if (r_stop || c_last) r_list_err <= 1'b1;
                    r_state <= (r_stop || c_last) ? S_END : S_ASK;
                end
                default: r_state <= S_IDLE;     // S_END
            endcase
            if ((r_state != S_IDLE) && (r_state != S_END) && (i_line_go || i_frame_go)) r_stop <= 1'b1;
            if (r_state != S_IDLE) begin
                if (i_frame_go) r_again <= i_enable;
                else if (i_line_go) r_again <= 1'b0;
            end
            if (i_frame_go) r_count <= '0;
        end
    end : LOADER

    // The descriptor under way. S_ASK comes before each one, so these need no reset
    always_ff @(posedge i_clk) begin : DESCRIPTOR
        if (r_state == S_ASK) begin
            r_beat <= B_CTRL;
            r_resp <= 1'b0;
        end
        else if (c_take) begin
            r_beat <= r_beat + 3'd1;            // 0 again after the last
            if (i_rresp[1]) r_resp <= 1'b1;
            case (r_beat)
                B_CTRL: begin
                    r_type      <= i_rdata[1:0];
                    r_skip      <= i_rdata[2];
                    r_jump      <= i_rdata[4:3];
                    r_affine    <= i_rdata[7];
                    r_no_format <= (i_rdata[10:8] > 3'd4);
                    r_link      <= i_rdata[63:38];
                end
                B_TEX: begin
                    r_tex_adr  <= i_rdata[31:3];
                    r_tex_size <= i_rdata[63:32];
                end
                B_ANIM: begin
                    r_step    <= i_rdata[31:3];
                    r_picture <= c_held & c_mask;
                end
                default: ;
            endcase
        end
        else if (r_state == S_ANIM) begin
            r_beat    <= r_beat + 3'd1;
            r_step    <= {r_step[30:3], 1'b0};
            r_picture <= {1'b0, r_picture[3:1]};
            if (r_picture[0]) r_tex_adr <= r_tex_adr + r_step;
        end
    end : DESCRIPTOR

endmodule : sprite_engine_list
`default_nettype wire
