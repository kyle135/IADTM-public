//---------------------------------------------------------------------------------------
// File Name: ps1_gpu_scanout.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 GPU scan-out to 640 x 480 VGA
//      Shows the GP1 display area on a VGA monitor rather than generating the PS1's
//      own NTSC/PAL signal: 640 x 480 at 60 Hz (800 x 525 clocks, hsync 656-751 and
//      vsync 490-491, both active low) on a 25.175 MHz (or 25 MHz) i_vclk.
//        * Width from GP1(08h): 256, 320, 368, 512 or 640. Widths up to 368 are shown
//          at two VGA pixels a VRAM pixel, the others at one; the picture is centred
//          and cut to 640. 240-line modes repeat each line; 480-line interlace (bits 2
//          and 5) shows 480 rows one to one, or with i_bob one field's rows a frame, each
//          for two lines: games that draw with E1h bit 10 clear redraw the other field's
//          rows meanwhile, and those must not show.
//        * VRAM pixel (display x + column, display y + row), wrapping at 1024 x 512, read
//          through ps1_vram's port B; its 5-bit channels go out as 8 bits (c << 3 |
//          c >> 2).
//        * 24-bit colour mode (bit 4), as films use it: VRAM pixel n of a line is the
//          bytes R, G, B at byte 3n from the display start (two halfwords: n even takes
//          the low byte of halfword 3n/2 and the whole next, n odd the high byte of
//          halfword (3n-1)/2 and the whole next). With LBUF = 0 (VRAM's port B), in the
//          modes up to 368 wide a VRAM pixel lasts two VGA clocks, one read for each
//          halfword; the picture then comes out one VGA pixel later than a 15-bit one.
//          The 512 and 640 wide modes have one clock a pixel, too few for 1.5 reads: they
//          show 15-bit pixels. With LBUF = 1 (ps1_vram_ddr's line buffer, FEAT-091 step
//          3) a read gives two halfwords, x on i_vdat and x + 1 on i_vdat2, so every
//          width shows 24-bit colour with one read a pixel, at the 15-bit picture's place.
//        * Read-ahead (LBUF = 1): in the first clock of each VGA line, o_lreq_stb gives
//          the VRAM row the line after next shows (o_lreq_y), its first halfword
//          (o_lreq_x, the display start) and its halfwords (o_lreq_n: the width, or for
//          24-bit 3(width - 1)/2 rounded down + 2; 0 when that line shows no picture),
//          from the display registers that line will use.
//        * Rows (i_rows): the lines between GP1(07h)'s Y1 and Y2, up to 240 (twice that in
//          480-line interlace), centred; the rest is black. Games with 224-line pictures
//          keep the next frame buffer right below, which must not show.
//        * Frame lock: the PS1 swaps frame buffers in its own vblank and then draws into
//          the one it showed, so the monitor must be in its vblank too. A PS1 NTSC frame
//          is 525.9 VGA lines long; frames here are 525 or 526 lines (522 or 528 while the
//          two are far apart, up to about 3 s) so that the PS1's vblank (i_vblank, its
//          rise) falls at line 480 or 481. In PAL modes (50 Hz), or without a vblank, every
//          frame is 525 lines and a swap can tear.
//        * Black outside the picture, in blanking, and while the display is off
//          (GP1(03h)).
//      The display registers come from the GPU's clock domain: each is sampled through
//      two flip-flops and the set in use is taken once a frame, just before the read-ahead
//      asks for line 0, about 1.3 ms into blanking (a multi-bit register that changes
//      while it is sampled can be seen half-changed for one frame).
//        * Late swaps: a game may swap its buffers later than that and then at once clear
//          the one that was showing. So the display start is also taken after that: any
//          start up to the first picture line's read-ahead, and inside the picture a new
//          row (the same x, mode and rows, and a distance of a multiple of 4 rows, which
//          the line buffer's slots need), shown from the third or fourth line after. Other changes
//          wait for the next frame.
//      Pipeline: the address leaves with the counters, the pixel is read a cycle later,
//      and colour and syncs leave registered together two cycles after the counters.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_gpu_scanout
#(
    parameter bit LBUF = 1'b0           // 1: VRAM through a line buffer (i_vdat2, o_lreq_*)
)
(
    input  wire         i_vclk,         // VGA pixel clock
    input  wire         i_vrst_n,       // Active-low reset, synchronous to i_vclk
    // Display registers (GPU clock domain, quasi-static)
    input  wire  [ 9:0] i_disp_x,       // GP1(05h) display start
    input  wire  [ 9:0] i_disp_y,
    input  wire  [ 7:0] i_mode,         // GP1(08h)
    input  wire         i_display_off,  // GP1(03h)
    input  wire  [ 7:0] i_rows,         // GP1(07h): lines shown, 0-240
    input  wire         i_vblank,       // The PS1's vblank (frame lock)
    input  wire         i_bob,          // 480-line interlace: show one field's rows a frame
    input  wire         i_field,        // ... this field's
    // VRAM port B
    output logic [18:0] o_vaddr,        // {y, x}
    input  wire  [15:0] i_vdat,         // the cycle after o_vaddr
    input  wire  [15:0] i_vdat2,        // LBUF: halfword (x + 1, y), with i_vdat
    // Read-ahead (LBUF)
    output wire         o_lreq_stb,     // A VGA line starts: the next line's row and span
    output logic [ 8:0] o_lreq_y,
    output logic [ 9:0] o_lreq_x,
    output logic [10:0] o_lreq_n,
    // VGA
    output logic        o_hsync_n,
    output logic        o_vsync_n,
    output logic        o_de,           // in the visible 640 x 480
    output logic [ 7:0] o_r,
    output logic [ 7:0] o_g,
    output logic [ 7:0] o_b
);

    localparam logic [9:0] H_VISIBLE = 10'd640, H_SYNC0 = 10'd656, H_SYNC1 = 10'd752,
                           H_TOTAL   = 10'd800;
    localparam logic [9:0] V_VISIBLE = 10'd480, V_SYNC0 = 10'd490, V_SYNC1 = 10'd492,
                           V_TOTAL   = 10'd525, V_DECIDE = 10'd500;

    //-----------------------------------------------------------------------------------
    // Display registers into this domain: two flops, then a frame's copy
    //-----------------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [38:0] r_sync0, r_sync1;
    logic [ 9:0] r_dx, r_dy;            // the display start, for the read-ahead
    logic [ 8:0] r_dy1, r_dy2;          // its row one and two lines later: for the line shown
    logic [ 7:0] r_md;
    logic        r_off;
    logic [ 7:0] r_rows;
    logic        r_bob, r_fld;

    //-----------------------------------------------------------------------------------
    // Counters and the picture's geometry
    //-----------------------------------------------------------------------------------
    logic [9:0] r_h, r_v;
    logic [9:0] w_width;                // VRAM pixels a line
    logic       w_double;               // two VGA pixels a VRAM pixel
    logic [9:0] w_left;                 // first VGA column of the picture
    logic [9:0] w_shown;                // VGA columns the picture covers
    logic       w_480;                  // 480 rows one to one
    always_comb begin
        if (r_md[6]) w_width = 10'd368;
        else case (r_md[1:0])
            2'd0:    w_width = 10'd256;
            2'd1:    w_width = 10'd320;
            2'd2:    w_width = 10'd512;
            default: w_width = 10'd640;
        endcase
        w_double = (w_width <= 10'd368);
        w_shown  = w_double ? ((w_width > 10'd320) ? 10'd640 : {w_width[8:0], 1'b0}) : w_width;
        w_left   = (H_VISIBLE - w_shown) >> 1;
        w_480    = r_md[2] && r_md[5];
    end

    //-----------------------------------------------------------------------------------
    // Frame lock: this frame's lines, from where the PS1's vblank fell
    //-----------------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_vb;
    logic       r_vb2, r_vb_seen;
    logic [9:0] r_vb_v;                 // the line it rose in
    logic [9:0] r_total;                // lines in this frame
    logic [9:0] w_total;
    always_comb begin
        if (!r_vb_seen || r_md[3])                           w_total = V_TOTAL;
        else if (r_vb_v == 10'd480)                          w_total = V_TOTAL;
        else if (r_vb_v > 10'd480 && r_vb_v <= 10'd483)      w_total = V_TOTAL + 10'd1;
        else if (r_vb_v > 10'd483 || r_vb_v < 10'd218)       w_total = V_TOTAL + 10'd3;
        else if (r_vb_v >= 10'd478)                          w_total = V_TOTAL - 10'd1;
        else                                                 w_total = V_TOTAL - 10'd3;
    end

    // The picture's row in VGA line v. One field a frame (r_bob): row 2k of the even field in
    // lines 2k and 2k + 1, row 2k + 1 of the odd one in lines 2k + 1 and 2k + 2, as on a TV
    function automatic logic [9:0] rel_row(input logic [9:0] v);
        logic [9:0] d;
        d = v - {1'b0, w_top, 1'b0};
        if (!w_480)                        return d >> 1;
        else if (!r_bob || v[0] == r_fld)  return d;
        else                               return (d == 10'd0) ? 10'd1 : d - 10'd1;
    endfunction

    // The rows shown, centred in the 240 (480 in 480-line interlace)
    wire  [7:0] w_top  = (8'd240 - r_rows) >> 1;
    wire  [7:0] w_bot  = w_top + r_rows;

    wire        w_hvis = (r_h < H_VISIBLE);
    wire        w_vvis = (r_v < V_VISIBLE);
    wire        w_vpic = w_vvis && (r_v[8:1] >= w_top) && (r_v[8:1] < w_bot);
    wire        w_pic  = w_hvis && w_vpic && (r_h >= w_left) && (r_h < w_left + w_shown) && !r_off;
    wire  [9:0] w_col  = w_double ? 10'((r_h - w_left) >> 1) : 10'(r_h - w_left);
    wire  [9:0] w_row  = rel_row(r_v);
    // 24-bit: a pixel's two halfwords, one each VGA clock of the pair (LBUF: both at once)
    wire        w_24   = r_md[4] && (LBUF || w_double);
    wire        w_ph   = LBUF ? 1'b0 : 1'(r_h - w_left);    // which clock of the pair
    wire  [9:0] w_k24  = w_col + (w_col >> 1) + 10'(w_ph);   // 3n/2 rounded down, +1
    wire  [9:0] w_px   = r_dx + (w_24 ? w_k24 : w_col);       // wraps at 1024
    wire  [8:0] w_py   = r_dy2 + 9'(w_row);         // wraps at 512

    // A display start that came after the frame's copy (the registers read the same twice)
    wire        w_stable = (r_sync0 == r_sync1);
    wire        w_above  = (r_v + 10'd3 <= {1'b0, w_top, 1'b0});    // no picture line asked for yet
    wire        w_mode_same = (r_sync1[36:20] == {r_rows, r_off, r_md});
    wire        w_row_only  = (r_sync1[9:0] == r_dx) && (r_sync1[11:10] == r_dy[1:0])
                              && (r_bob ? (r_v[0] != r_fld) : (w_480 || r_v[0]));   // the next line asked for has a new row
    wire        w_late_swap = w_stable && w_mode_same && (w_above || w_row_only);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    logic       r_pic1, r_de1, r_hs1, r_vs1;
    logic       r_ph1, r_odd1, r_pic2;      // 24-bit: the read's clock of the pair, n odd
    logic [15:0] r_lo;                      // 24-bit: the pixel's first halfword
    always_ff @(posedge i_vclk) begin
        r_sync0 <= {i_bob, i_field, i_rows, i_display_off, i_mode, i_disp_y, i_disp_x};
        r_sync1 <= r_sync0;
        r_vb    <= {r_vb[0], i_vblank};
        r_vb2   <= r_vb[1];
        if (!i_vrst_n) begin
            r_h   <= 10'd0;
            r_v   <= 10'd0;
            r_dx  <= 10'd0;
            r_dy  <= 10'd0;
            r_dy1 <= 9'd0;
            r_dy2 <= 9'd0;
            r_md  <= 8'd0;
            r_off <= 1'b1;
            r_rows    <= 8'd240;
            r_bob     <= 1'b0;
            r_fld     <= 1'b0;
            r_vb_seen <= 1'b0;
            r_vb_v    <= 10'd0;
            r_total   <= V_TOTAL;
            r_pic1 <= 1'b0;  r_de1 <= 1'b0;  r_hs1 <= 1'b1;  r_vs1 <= 1'b1;
            r_ph1 <= 1'b0;  r_odd1 <= 1'b0;  r_pic2 <= 1'b0;  r_lo <= 16'd0;
            o_hsync_n <= 1'b1;
            o_vsync_n <= 1'b1;
            o_de <= 1'b0;
            o_r <= 8'd0;  o_g <= 8'd0;  o_b <= 8'd0;
        end else begin
            // counters
            if (r_h == H_TOTAL - 10'd1) begin
                r_h <= 10'd0;
                r_v <= (r_v == r_total - 10'd1) ? 10'd0 : r_v + 10'd1;
                // a new frame's registers, before the read-ahead asks for line 0
                if (r_v == r_total - 10'd3)
                    {r_bob, r_fld, r_rows, r_off, r_md, r_dy, r_dx} <= r_sync1;
                else if (w_late_swap)
                    {r_dy, r_dx} <= r_sync1[19:0];
                r_dy1 <= r_dy[8:0];
                r_dy2 <= r_dy1;
                if (r_v == V_DECIDE) begin
                    r_total   <= w_total;
                    r_vb_seen <= 1'b0;
                end
            end else begin
                r_h <= r_h + 10'd1;
            end
            if (r_vb[1] && !r_vb2) begin
                r_vb_seen <= 1'b1;
                r_vb_v    <= r_v;
            end
            // stage 1: the address went out with the counters; carry the flags
            r_pic1 <= w_pic;
            r_ph1  <= w_ph;
            r_odd1 <= w_col[0];
            r_pic2 <= r_pic1;
            r_de1  <= w_hvis && w_vvis;
            r_hs1  <= !((r_h >= H_SYNC0) && (r_h < H_SYNC1));
            r_vs1  <= !((r_v >= V_SYNC0) && (r_v < V_SYNC1));
            // stage 2: the pixel
            o_hsync_n <= r_hs1;
            o_vsync_n <= r_vs1;
            o_de      <= r_de1;
            if (LBUF && w_24) begin
                // the pixel's halfwords together: lo at x, hi at x + 1
                if (!r_pic1)       {o_r, o_g, o_b} <= 24'd0;
                else if (!r_odd1) {o_r, o_g, o_b} <= {i_vdat[ 7:0], i_vdat[15:8], i_vdat2[7:0]};
                else              {o_r, o_g, o_b} <= {i_vdat[15:8], i_vdat2[7:0], i_vdat2[15:8]};
            end else if (!w_24) begin
                o_r <= r_pic1 ? {i_vdat[ 4: 0], i_vdat[ 4: 2]} : 8'd0;
                o_g <= r_pic1 ? {i_vdat[ 9: 5], i_vdat[ 9: 7]} : 8'd0;
                o_b <= r_pic1 ? {i_vdat[14:10], i_vdat[14:12]} : 8'd0;
            end else if (!r_ph1) begin
                // the first halfword: keep it, and show the last pixel a second clock
                r_lo <= i_vdat;
                if (!r_pic2) {o_r, o_g, o_b} <= 24'd0;
            end else if (!r_pic1) begin
                {o_r, o_g, o_b} <= 24'd0;
            end else if (!r_odd1) begin                 // bytes 0, 1, 2
                o_r <= r_lo[ 7:0];
                o_g <= r_lo[15:8];
                o_b <= i_vdat[7:0];
            end else begin                              // bytes 1, 2, 3
                o_r <= r_lo[15:8];
                o_g <= i_vdat[ 7:0];
                o_b <= i_vdat[15:8];
            end
        end
    end

    assign o_vaddr = {w_py, w_px};

    //-----------------------------------------------------------------------------------
    // Read-ahead: the row and span of the line after next, in the first clock of each line
    //-----------------------------------------------------------------------------------
    wire  [9:0] w_nv   = (r_v >= r_total - 10'd2) ? r_v + 10'd2 - r_total : r_v + 10'd2;
    wire        w_nvis = (w_nv < V_VISIBLE) && (w_nv[8:1] >= w_top) && (w_nv[8:1] < w_bot) && !r_off;
    wire [10:0] w_n24  = 11'((11'(w_width - 10'd1) * 11'd3) >> 1) + 11'd2;
    assign o_lreq_stb = (r_h == 10'd0);
    always_comb begin
        o_lreq_y = 9'(r_dy + rel_row(w_nv));
        o_lreq_x = r_dx;
        o_lreq_n = !w_nvis ? 11'd0 : (r_md[4] ? w_n24 : 11'(w_width));
    end

    wire w_unused = &{1'b0, r_md[7], (LBUF ? 16'd0 : i_vdat2)};

endmodule : ps1_gpu_scanout
`default_nettype wire
