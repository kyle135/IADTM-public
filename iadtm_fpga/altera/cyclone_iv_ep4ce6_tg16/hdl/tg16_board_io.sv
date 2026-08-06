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
    output wire        o_irq1_n,
    output wire [7:0]  o_red,
    output wire [7:0]  o_green,
    output wire [7:0]  o_blue
);
    logic [5:0] r_init_state;
    logic [9:0] r_scroll;
    logic r_vblank_q;
    logic vce_access;
    logic [2:0] vce_addr;
    logic [7:0] vce_wdata;
    logic [8:0] pixel_index;
    logic vdc_cs;
    logic vdc_write;
    logic vdc_addr;
    logic [7:0] vdc_wdata;
    logic [6:0] r_irq_hold;
    wire vdc_irq1_n;
    wire hsync_stb;
    wire vblank_stb;
    wire [9:0] scene_x;
    wire [9:0] scene_y;

    assign hsync_stb = (i_h_count == 11'd0);
    assign vblank_stb = (i_h_count == 11'd0) && (i_v_count == 11'd480);
    assign scene_x = i_h_count[10:1] + r_scroll;
    assign scene_y = i_v_count[10:1];
    assign o_irq1_n = vdc_irq1_n;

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

    tg16_vdc #(
        .VRAM_ADDR_WIDTH(4)
    ) u_vdc (
        .i_clk(i_clk),
        .i_rstn(i_rstn),
        .i_cs(vdc_cs),
        .i_write(vdc_write),
        .i_addr(vdc_addr),
        .i_wdata(vdc_wdata),
        .i_hsync_stb(hsync_stb),
        .i_vblank_stb(vblank_stb),
        .o_rdata(),
        .o_irq1_n(vdc_irq1_n)
    );

    tg16_vce u_vce (
        .i_clk(i_clk),
        .i_rstn(i_rstn),
        .i_cpu_access(vce_access),
        .i_cpu_write(1'b1),
        .i_cpu_addr(vce_addr),
        .i_cpu_wdata(vce_wdata),
        .o_cpu_rdata(),
        .i_pixel(pixel_index),
        .i_active(i_active_video),
        .o_pixel_ce(),
        .o_red(o_red),
        .o_green(o_green),
        .o_blue(o_blue)
    );

    always_comb begin
        vce_access = 1'b0;
        vce_addr = 3'd0;
        vce_wdata = 8'd0;
        vdc_cs = 1'b0;
        vdc_write = 1'b0;
        vdc_addr = 1'b0;
        vdc_wdata = 8'd0;

        case (r_init_state)
            6'd0: begin vce_access = 1'b1; vce_addr = 3'd2; vce_wdata = 8'hA2; end
            6'd1: begin vce_access = 1'b1; vce_addr = 3'd3; vce_wdata = 8'h00; end
            6'd2: begin vce_access = 1'b1; vce_addr = 3'd4; vce_wdata = 8'b000_001_11; end
            6'd3: begin vce_access = 1'b1; vce_addr = 3'd5; vce_wdata = 8'h01; end
            6'd4: begin vce_access = 1'b1; vce_addr = 3'd2; vce_wdata = 8'h35; end
            6'd5: begin vce_access = 1'b1; vce_addr = 3'd3; vce_wdata = 8'h00; end
            6'd6: begin vce_access = 1'b1; vce_addr = 3'd4; vce_wdata = 8'b001_110_00; end
            6'd7: begin vce_access = 1'b1; vce_addr = 3'd5; vce_wdata = 8'h00; end
            6'd8: begin vce_access = 1'b1; vce_addr = 3'd2; vce_wdata = 8'hB3; end
            6'd9: begin vce_access = 1'b1; vce_addr = 3'd3; vce_wdata = 8'h01; end
            6'd10: begin vce_access = 1'b1; vce_addr = 3'd4; vce_wdata = 8'b110_000_01; end
            6'd11: begin vce_access = 1'b1; vce_addr = 3'd5; vce_wdata = 8'h00; end
            6'd12: begin vdc_cs = 1'b1; vdc_write = 1'b1; vdc_wdata = 8'h05; end
            6'd13: begin vdc_cs = 1'b1; vdc_write = 1'b1; vdc_addr = 1'b1; vdc_wdata = 8'h03; end
            6'd14: begin vdc_cs = 1'b1; vdc_write = 1'b1; vdc_wdata = 8'h06; end
            6'd15: begin vdc_cs = 1'b1; vdc_write = 1'b1; vdc_addr = 1'b1; vdc_wdata = 8'd120; end
            6'd16: begin vdc_cs = 1'b1; vdc_write = 1'b1; vdc_addr = 1'b1; vdc_wdata = 8'h00; end
            default: begin
                if (!vdc_irq1_n && (r_irq_hold == 7'd127))
                    vdc_cs = 1'b1;
            end
        endcase
    end

    always_comb begin
        if ((scene_x >= 10'd120) && (scene_x < 10'd160) &&
            (scene_y >= 10'd80) && (scene_y < 10'd120))
            pixel_index = 9'h1B3;
        else if (scene_x[5] ^ scene_y[5])
            pixel_index = 9'h0A2;
        else
            pixel_index = 9'h035;
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_init_state <= 6'd0;
            r_scroll <= 10'd0;
            r_vblank_q <= 1'b0;
            r_irq_hold <= 7'd0;
        end
        else begin
            if (r_init_state < 6'd17)
                r_init_state <= r_init_state + 1'b1;

            r_vblank_q <= vblank_stb;
            if (vblank_stb && !r_vblank_q)
                r_scroll <= r_scroll + 1'b1;

            if (vdc_irq1_n)
                r_irq_hold <= 7'd0;
            else if (r_irq_hold != 7'd127)
                r_irq_hold <= r_irq_hold + 1'b1;
        end
    end
endmodule : tg16_board_io
`default_nettype wire
