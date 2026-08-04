`default_nettype none
module tg16_fpga_top #(
    parameter ROM_HEX = "../sw/huc6280_system_smoke.hex"
) (
    input  wire       i_clk,
    input  wire       i_rstn,
    output wire [3:0] o_leds,
    input  wire [3:0] i_ckey,
    output wire [3:0] o_dig,
    output wire [7:0] o_seg,
    output wire       o_beep,
    output wire       o_vga_hsync,
    output wire       o_vga_vsync,
    output wire       o_vga_r,
    output wire       o_vga_g,
    output wire       o_vga_b
);
    logic        r_cpu_clk;
    logic [1:0]  r_cpu_reset_sync;
    logic [24:0] r_heartbeat;
    wire [20:0] w_physical_address;
    wire [10:0] w_h_count;
    wire [10:0] w_v_count;
    wire [7:0]  w_gpio;
    wire        w_active_video;
    wire        w_cpu_sync;
    wire        w_cpu_high_speed;

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_cpu_clk <= 1'b0;
            r_cpu_reset_sync <= 2'b00;
            r_heartbeat <= 25'd0;
        end
        else begin
            r_cpu_clk <= ~r_cpu_clk;
            r_cpu_reset_sync <= {r_cpu_reset_sync[0], 1'b1};
            r_heartbeat <= r_heartbeat + 1'b1;
        end
    end

    tg16_system #(
        .ROM_HEX(ROM_HEX)
    ) u_system (
        .i_clk(r_cpu_clk),
        .i_rstn(r_cpu_reset_sync[1]),
        .i_controller({4'hF, i_ckey}),
        .o_gpio(w_gpio),
        .o_physical_address(w_physical_address),
        .o_read_n(),
        .o_write_n(),
        .o_sync(w_cpu_sync),
        .o_high_speed(w_cpu_high_speed)
    );

    vga_syn_counters u_vga_timing (
        .i_clk(i_clk),
        .i_rstn(i_rstn),
        .o_h_count(w_h_count),
        .o_v_count(w_v_count),
        .o_h_sync(o_vga_hsync),
        .o_v_sync(o_vga_vsync),
        .o_h_blank(),
        .o_v_blank(),
        .o_active_video(w_active_video)
    );

    assign o_leds = ~{r_heartbeat[24], w_cpu_high_speed, w_cpu_sync,
                      w_physical_address[0]};
    assign o_dig = 4'hF;
    assign o_seg = ~w_gpio;
    assign o_beep = 1'b0;
    assign o_vga_r = w_active_video && w_h_count[5];
    assign o_vga_g = w_active_video && w_v_count[5];
    assign o_vga_b = w_active_video && (w_h_count[6] ^ w_v_count[6]);
endmodule : tg16_fpga_top
`default_nettype wire
