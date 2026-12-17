// Author: Kyle D. Gilsdorf
`default_nettype none
module sms_vdp_render_ise (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_vram_wr,
    input  wire [13:0] i_vram_addr,
    input  wire [7:0]  i_vram_wdata,
    input  wire        i_cram_wr,
    input  wire [4:0]  i_cram_addr,
    input  wire [7:0]  i_cram_wdata,
    input  wire [13:0] i_vram_cpu_rd_addr,
    output wire [7:0]  o_vram_cpu_rdata,
    input  wire [7:0]  i_reg0,
    input  wire [7:0]  i_reg1,
    input  wire [7:0]  i_reg2,
    input  wire [7:0]  i_reg5,
    input  wire [7:0]  i_reg6,
    input  wire [7:0]  i_reg7,
    input  wire [7:0]  i_reg8,
    input  wire [7:0]  i_reg9,
    input  wire [7:0]  i_reg10,
    input  wire        i_status_clr,
    input  wire [10:0] i_h_count,
    input  wire [10:0] i_v_count,
    input  wire        i_active_video,
    output wire [7:0]  o_r,
    output wire [7:0]  o_g,
    output wire [7:0]  o_b,
    output wire        o_line_int_n,
    output wire        o_sprite_ovr,
    output wire        o_sprite_col
);
    wire        w_sms_active;
    wire [8:0]  w_sms_x;
    wire [8:0]  w_sms_y;
    wire [7:0]  w_vram_pixel_data;
    wire [13:0] w_vram_render_addr;
    wire [13:0] w_vram_cpu_addr;
    wire        w_pixel_on;
    wire [7:0]  w_color;
    reg  [2:0]  r_pixel_bit;
    reg         r_sms_active;
    reg  [7:0]  r_color0;
    reg  [7:0]  r_color1;

    assign w_sms_active = i_active_video &&
                          (i_h_count >= 11'd64) && (i_h_count < 11'd576) &&
                          (i_v_count >= 11'd48) && (i_v_count < 11'd432);
    assign w_sms_x = (i_h_count - 11'd64) >> 1;
    assign w_sms_y = (i_v_count - 11'd48) >> 1;
    assign w_vram_render_addr = {1'b0, w_sms_y[7:0], 5'b0} +
                                {9'd0, w_sms_x[7:3]};
    assign w_vram_cpu_addr = i_vram_wr ? i_vram_addr : i_vram_cpu_rd_addr;
    assign w_pixel_on = w_vram_pixel_data[3'd7 - r_pixel_bit];
    assign w_color = w_pixel_on ? r_color1 : r_color0;
    assign o_r = r_sms_active ? {4{w_color[1:0]}} : 8'h00;
    assign o_g = r_sms_active ? {4{w_color[3:2]}} : 8'h00;
    assign o_b = r_sms_active ? {4{w_color[5:4]}} : 8'h00;
    assign o_line_int_n = 1'b1;
    assign o_sprite_ovr = 1'b0;
    assign o_sprite_col = 1'b0;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pixel_bit <= 3'd0;
            r_sms_active <= 1'b0;
            r_color0 <= 8'h00;
            r_color1 <= 8'h3f;
        end else begin
            r_pixel_bit <= w_sms_x[2:0];
            r_sms_active <= w_sms_active;
            if (i_cram_wr && i_cram_addr == 5'd0)
                r_color0 <= i_cram_wdata;
            if (i_cram_wr && i_cram_addr == 5'd1)
                r_color1 <= i_cram_wdata;
        end
    end

    sms_vram vram (
        .i_clk(i_clk),
        .i_cpu_addr(w_vram_cpu_addr),
        .i_cpu_write(i_vram_wr),
        .i_cpu_wdata(i_vram_wdata),
        .o_cpu_rdata(o_vram_cpu_rdata),
        .i_render_addr(w_vram_render_addr),
        .o_render_rdata(w_vram_pixel_data)
    );
endmodule
`default_nettype wire
