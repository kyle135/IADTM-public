// Author: Kyle D. Gilsdorf
// dvi_demo.v - Basys 2 (Spartan-3E) + Sipeed PMOD DVI: 640x480 test patterns to an
// HDMI/DVI monitor.
//
// The PMOD DVI is a passive connector board: the FPGA drives the four TMDS pairs
// (clock + red/green/blue) itself. As in Sipeed's own example (IO_TYPE LVCMOS33D),
// each pair is driven pseudo-differentially: two ordinary LVCMOS33 outputs, the N
// pin always the inverse of the P pin.
//
// Clocks (DCM_SP from the 50 MHz oscillator):
//   clk_pix  25 MHz   pixel clock (640x480 at 59.5 Hz; monitors accept it as 60 Hz)
//   clk_5x  125 MHz   and its inverse: each TMDS word goes out 2 bits per clk_5x
//                     cycle through ODDR2 cells, i.e. 250 Mbit/s per pair
//
// The Spartan-3E only allows ODDR2 DDR_ALIGNMENT "C0"/"C1" on differential I/O
// standards, so the cells use "NONE": D0 is sampled on the clk_5x rising edge and
// D1 on the clk_5x_n rising edge, half a cycle later. D1 is therefore re-registered
// on clk_5x_n first, so it still holds the second bit of the pair at that edge.
//
// SW1..SW0  pattern: 00 colour bars over a grey ramp   01 colour gradient
//                    10 scrolling checkerboard         11 bouncing square
// SW2       freeze the animation
// 7-segment "dUI" + pattern number.  LD0: clock manager locked.  LD7..LD4: frame count.

module dvi_demo (
    input  wire       mclk,              // 50 MHz
    input  wire [7:0] sw,
    // Sipeed PMOD DVI: [2] red, [1] green, [0] blue
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,       // {g,f,e,d,c,b,a}, active low
    output wire       dp,
    output reg  [3:0] an  = 4'hF
);
    assign dp = 1'b1;

    // ---------------- Clocks ----------------
    wire clk0_dcm, clkdv_dcm, clkfx_dcm, clkfx180_dcm, locked;
    wire clk0, clk_pix, clk_5x, clk_5x_n, mclk_g;

    // The Basys 2's oscillator is on B8 (GCLK8). On the XC3S100E that pin has no direct
    // route to a DCM, so it goes through a global buffer first.
    BUFG u_bufgin (.I(mclk), .O(mclk_g));

    DCM_SP #(
        .CLKIN_PERIOD      (20.0),
        .CLKDV_DIVIDE      (2.0),        // 25 MHz
        .CLKFX_MULTIPLY    (5),          // 50 x 5 / 2 = 125 MHz
        .CLKFX_DIVIDE      (2),
        .CLK_FEEDBACK      ("1X"),
        .CLKOUT_PHASE_SHIFT("NONE"),
        .DFS_FREQUENCY_MODE("LOW"),
        .DLL_FREQUENCY_MODE("LOW"),
        .STARTUP_WAIT      ("FALSE")
    ) u_dcm (
        .CLKIN   (mclk_g),
        .CLKFB   (clk0),
        .RST     (1'b0),
        .CLK0    (clk0_dcm),
        .CLKDV   (clkdv_dcm),
        .CLKFX   (clkfx_dcm),
        .CLKFX180(clkfx180_dcm),
        .LOCKED  (locked),
        .PSEN    (1'b0),
        .PSCLK   (1'b0),
        .PSINCDEC(1'b0),
        .DSSEN   (1'b0)
    );

    BUFG u_bufg0  (.I(clk0_dcm),     .O(clk0));
    BUFG u_bufgpx (.I(clkdv_dcm),    .O(clk_pix));
    BUFG u_bufg5x (.I(clkfx_dcm),    .O(clk_5x));
    BUFG u_bufg5n (.I(clkfx180_dcm), .O(clk_5x_n));

    // Hold the video logic in reset until the DCM has locked (synchronized per domain)
    reg [1:0] rst_pix = 2'b11, rst_5x = 2'b11;
    always @(posedge clk_pix) rst_pix <= {rst_pix[0], ~locked};
    always @(posedge clk_5x)  rst_5x  <= {rst_5x[0],  ~locked};
    wire rst_p = rst_pix[1];
    wire rst_s = rst_5x[1];

    // ---------------- Switches (pixel domain) ----------------
    reg [7:0] sw1 = 8'h00, sw2 = 8'h00;
    always @(posedge clk_pix) begin
        sw1 <= sw;
        sw2 <= sw1;
    end

    // ---------------- 640x480 timing: 800 x 525 total, both syncs active low ----------------
    localparam H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_TOTAL = 800;
    localparam V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_TOTAL = 525;

    reg [9:0] x = 10'd0, y = 10'd0;
    reg [6:0] bx = 7'd0;                 // 0..79 within a colour bar
    reg [2:0] bar = 3'd0;                // colour bar 0..7
    reg [4:0] rx = 5'd0;                 // 0..19 within a ramp step
    reg [4:0] ramp = 5'd0;               // 0..31 across the screen
    reg [8:0] anim = 9'd0;
    reg [7:0] frames = 8'd0;
    reg [1:0] pat = 2'd0;
    reg [9:0] box_x = 10'd100;           // 0..576
    reg [9:0] box_y = 10'd100;           // 0..416
    reg       dx = 1'b1, dy = 1'b1;
    reg [2:0] hue = 3'd4;

    wire line_end  = (x == H_TOTAL - 1);
    wire frame_end = line_end && (y == V_TOTAL - 1);

    always @(posedge clk_pix) begin
        if (rst_p) begin
            x <= 10'd0; y <= 10'd0;
        end else begin
            if (line_end) begin
                x <= 10'd0;
                y <= (y == V_TOTAL - 1) ? 10'd0 : y + 1'b1;
            end else
                x <= x + 1'b1;
        end
        // bar and ramp counters follow x
        if (line_end || rst_p) begin
            bx <= 7'd0; bar <= 3'd0; rx <= 5'd0; ramp <= 5'd0;
        end else begin
            if (bx == 7'd79) begin bx <= 7'd0; bar <= bar + 1'b1; end else bx <= bx + 1'b1;
            if (rx == 5'd19) begin rx <= 5'd0; ramp <= ramp + 1'b1; end else rx <= rx + 1'b1;
        end
        // once per frame: latch the switches, step the animation
        if (frame_end) begin
            pat    <= sw2[1:0];
            frames <= frames + 1'b1;
            if (!sw2[2]) begin
                anim <= anim + 1'b1;
                if (dx) begin if (box_x >= 10'd574) dx <= 1'b0; box_x <= box_x + 10'd2; end
                else    begin if (box_x <= 10'd2)   dx <= 1'b1; box_x <= box_x - 10'd2; end
                if (dy) begin if (box_y >= 10'd414) dy <= 1'b0; box_y <= box_y + 10'd2; end
                else    begin if (box_y <= 10'd2)   dy <= 1'b1; box_y <= box_y - 10'd2; end
                if ((dx && box_x >= 10'd574) || (!dx && box_x <= 10'd2) ||
                    (dy && box_y >= 10'd414) || (!dy && box_y <= 10'd2))
                    hue <= (hue == 3'd7) ? 3'd1 : hue + 1'b1;
            end
        end
    end

    // ---------------- Pattern (8 bits per colour) ----------------
    wire [7:0] grey   = {ramp, ramp[4:2]};
    wire [7:0] tri8   = anim[8] ? ~anim[7:0] : anim[7:0];
    wire [9:0] cx     = x - {anim, 1'b0};
    wire [9:0] cy     = y - {anim, 1'b0};
    wire       in_box = (x >= box_x) && (x < box_x + 10'd64) && (y >= box_y) && (y < box_y + 10'd64);

    reg [7:0] r, g, b;
    always @(*) begin
        case (pat)
        2'd0: if (y >= 10'd360) begin r = grey; g = grey; b = grey; end      // grey ramp, bottom quarter
              else begin                                                     // white yellow cyan green
                  r = {8{~bar[1]}}; g = {8{~bar[2]}}; b = {8{~bar[0]}};      // magenta red blue black
              end
        2'd1: begin r = grey; g = y[8:1]; b = tri8; end                     // R across, G down, B pulses
        2'd2: begin                                                          // white / dark blue squares
                  r = (cx[5] ^ cy[5]) ? 8'hFF : 8'h00;
                  g = r;
                  b = (cx[5] ^ cy[5]) ? 8'hFF : 8'h60;
              end
        default: begin
                  r = (in_box && hue[2]) ? 8'hFF : 8'h00;
                  g = (in_box && hue[1]) ? 8'hFF : 8'h00;
                  b = (in_box && hue[0]) ? 8'hFF : 8'h00;
              end
        endcase
    end

    // Register the pixel with its timing so all three encoders see aligned inputs
    reg [7:0] r_q = 8'd0, g_q = 8'd0, b_q = 8'd0;
    reg       de_q = 1'b0, hs_q = 1'b1, vs_q = 1'b1;
    always @(posedge clk_pix) begin
        r_q  <= r;
        g_q  <= g;
        b_q  <= b;
        de_q <= !rst_p && (x < H_ACTIVE) && (y < V_ACTIVE);
        hs_q <= !((x >= H_ACTIVE + H_FP) && (x < H_ACTIVE + H_FP + H_SYNC));
        vs_q <= !((y >= V_ACTIVE + V_FP) && (y < V_ACTIVE + V_FP + V_SYNC));
    end

    // ---------------- TMDS encoders (display/dvi): blue carries HSYNC/VSYNC ----------------
    wire [9:0] tmds_b, tmds_g, tmds_r;
    tmds_encoder u_enc_b (.clk(clk_pix), .rst_n(~rst_p), .data(b_q), .c0(hs_q), .c1(vs_q), .de(de_q), .tmds(tmds_b));
    tmds_encoder u_enc_g (.clk(clk_pix), .rst_n(~rst_p), .data(g_q), .c0(1'b0), .c1(1'b0), .de(de_q), .tmds(tmds_g));
    tmds_encoder u_enc_r (.clk(clk_pix), .rst_n(~rst_p), .data(r_q), .c0(1'b0), .c1(1'b0), .de(de_q), .tmds(tmds_r));

    // ---------------- 10:1 serializers (clk_5x domain, 2 bits per cycle, LSB first) ----------------
    // clk_pix and clk_5x come from the same DCM and are locked 1:5, so loading a new
    // word every fifth clk_5x cycle takes each pixel's word exactly once.
    reg [2:0] ph = 3'd0;
    reg [9:0] s_b = 10'd0, s_g = 10'd0, s_r = 10'd0, s_c = 10'd0;
    always @(posedge clk_5x) begin
        if (rst_s) begin
            ph <= 3'd0;
            s_b <= 10'd0; s_g <= 10'd0; s_r <= 10'd0; s_c <= 10'd0;
        end else if (ph == 3'd4) begin
            ph  <= 3'd0;
            s_b <= tmds_b;
            s_g <= tmds_g;
            s_r <= tmds_r;
            s_c <= 10'b00000_11111;              // clock channel: 5 bits high, then 5 low
        end else begin
            ph  <= ph + 1'b1;
            s_b <= {2'b00, s_b[9:2]};
            s_g <= {2'b00, s_g[9:2]};
            s_r <= {2'b00, s_r[9:2]};
            s_c <= {2'b00, s_c[9:2]};
        end
    end

    // ---------------- DDR output cells: D0 goes out first (clk_5x high), D1 second ----------------
    wire [3:0] d0 = {s_c[0], s_r[0], s_g[0], s_b[0]};
    reg  [3:0] d1 = 4'd0;                         // second bit, held for the clk_5x_n edge
    always @(posedge clk_5x_n) d1 <= {s_c[1], s_r[1], s_g[1], s_b[1]};
    wire [3:0] q_p, q_n;

    // Written out instead of a generate loop: sv2v turns a generate loop into one with a
    // localparam inside, which the Spartan-3E XST parser rejects.
    wire [3:0] d0_n = ~d0;
    wire [3:0] d1_n = ~d1;
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b0), .SRTYPE("ASYNC")) u_p_b (.Q(q_p[0]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0[0]),   .D1(d1[0]),   .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b1), .SRTYPE("ASYNC")) u_n_b (.Q(q_n[0]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0_n[0]), .D1(d1_n[0]), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b0), .SRTYPE("ASYNC")) u_p_g (.Q(q_p[1]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0[1]),   .D1(d1[1]),   .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b1), .SRTYPE("ASYNC")) u_n_g (.Q(q_n[1]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0_n[1]), .D1(d1_n[1]), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b0), .SRTYPE("ASYNC")) u_p_r (.Q(q_p[2]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0[2]),   .D1(d1[2]),   .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b1), .SRTYPE("ASYNC")) u_n_r (.Q(q_n[2]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0_n[2]), .D1(d1_n[2]), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b0), .SRTYPE("ASYNC")) u_p_c (.Q(q_p[3]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0[3]),   .D1(d1[3]),   .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("NONE"), .INIT(1'b1), .SRTYPE("ASYNC")) u_n_c (.Q(q_n[3]), .C0(clk_5x), .C1(clk_5x_n), .CE(1'b1), .D0(d0_n[3]), .D1(d1_n[3]), .R(1'b0), .S(1'b0));

    assign tmds_d_p   = q_p[2:0];
    assign tmds_d_n   = q_n[2:0];
    assign tmds_clk_p = q_p[3];
    assign tmds_clk_n = q_n[3];

    // ---------------- LEDs and 7-segment (clk0: the DCM's buffered 50 MHz, so mclk only feeds the DCM) ----------------
    always @(posedge clk0) led <= {frames[7:4], 3'b000, locked};

    localparam [6:0] L_d = 7'h21, L_U = 7'h41, L_I = 7'h79;
    function [6:0] hex7;
        input [1:0] dgt;
        begin
            case (dgt)
                2'd0: hex7 = 7'h40;  2'd1: hex7 = 7'h79;  2'd2: hex7 = 7'h24;  default: hex7 = 7'h30;
            endcase
        end
    endfunction

    reg [17:0] refresh = 18'd0;
    always @(posedge clk0) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    always @(posedge clk0) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd3:    seg <= L_d;                 // leftmost
            2'd2:    seg <= L_U;
            2'd1:    seg <= L_I;
            default: seg <= hex7(pat);           // rightmost
        endcase
    end
endmodule
