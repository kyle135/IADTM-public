`timescale 1ns/1ps
`default_nettype none
module tg16_board_io (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire [10:0] i_h_count,
    input  wire [10:0] i_v_count,
    input  wire        i_active_video,
    input  wire [3:0]  i_keys_n,
    input  wire [7:0]  i_gpio,
    output wire [3:0]  o_controller_data_n,
    output wire        o_hsync_stb,
    output wire        o_vblank_stb,
    output logic [8:0] o_pixel
);
    logic [9:0] r_scroll;
    logic r_vblank_q;
    wire [9:0] scene_x;
    wire [9:0] scene_y;

    assign o_hsync_stb = (i_h_count == 11'd0);
    assign o_vblank_stb = (i_h_count == 11'd0) && (i_v_count == 11'd480);
    assign scene_x = i_h_count[10:1] + r_scroll;
    assign scene_y = i_v_count[10:1];

    tg16_controller_port u_controller (
        .i_clk(i_clk),
        .i_rstn(i_rstn),
        .i_sel(i_gpio[0]),
        .i_clr(i_gpio[1]),
        .i_mode(2'd0),
        .i_pad1_buttons({4'b0000, ~i_keys_n}),
        .i_pad1_six_buttons(12'd0),
        .i_tap1_buttons(8'd0),
        .i_tap2_buttons(8'd0),
        .i_tap3_buttons(8'd0),
        .i_tap4_buttons(8'd0),
        .i_tap5_buttons(8'd0),
        .o_data_n(o_controller_data_n)
    );

    always_comb begin
        if ((scene_x >= 10'd120) && (scene_x < 10'd160) &&
            (scene_y >= 10'd80) && (scene_y < 10'd120))
            o_pixel = 9'h1B3;
        else if (scene_x[5] ^ scene_y[5])
            o_pixel = 9'h0A2;
        else
            o_pixel = 9'h035;
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_scroll <= 10'd0;
            r_vblank_q <= 1'b0;
        end
        else begin
            r_vblank_q <= o_vblank_stb;
            if (o_vblank_stb && !r_vblank_q)
                r_scroll <= r_scroll + 1'b1;
        end
    end
endmodule : tg16_board_io
`default_nettype wire
