//---------------------------------------------------------------------------------------
//  File:        nes_vga_bg_test.sv
//  Module:      nes_vga_bg_test
//  Description:
//      Phase-1 visual bring-up VGA generator (640x480@60Hz @ 25 MHz pixel clock)
//      used to verify raster output plumbing before full PPU pixel pipeline.
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_vga_bg_test (
    input  wire i_pix_clk,
    input  wire i_rstn,
    output wire o_hsync,
    output wire o_vsync,
    output wire o_r,
    output wire o_g,
    output wire o_b
);

    localparam integer H_VISIBLE = 640;
    localparam integer H_FRONT   = 16;
    localparam integer H_SYNC    = 96;
    localparam integer H_BACK    = 48;
    localparam integer H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;

    localparam integer V_VISIBLE = 480;
    localparam integer V_FRONT   = 10;
    localparam integer V_SYNC    = 2;
    localparam integer V_BACK    = 33;
    localparam integer V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;

    reg [9:0] r_h = 10'd0;
    reg [9:0] r_v = 10'd0;

    wire w_visible;
    wire w_sync_h;
    wire w_sync_v;
    wire [2:0] w_bar;
    wire [2:0] w_rgb;

    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);

    // Active-low VGA sync pulses.
    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));

    // 8 vertical color bars with slow vertical inversion for motion cue.
    assign w_bar = r_h[9:7];
    assign w_rgb = w_bar ^ {3{r_v[6]}};

    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = w_visible ? w_rgb[2] : 1'b0;
    assign o_g     = w_visible ? w_rgb[1] : 1'b0;
    assign o_b     = w_visible ? w_rgb[0] : 1'b0;

    always_ff @(posedge i_pix_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_h <= 10'd0;
            r_v <= 10'd0;
        end else begin
            if (r_h == (H_TOTAL - 1)) begin
                r_h <= 10'd0;
                if (r_v == (V_TOTAL - 1)) begin
                    r_v <= 10'd0;
                end else begin
                    r_v <= r_v + 10'd1;
                end
            end else begin
                r_h <= r_h + 10'd1;
            end
        end
    end

endmodule
