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
    logic [1:0]  r_cpu_reset_sync;
    logic [24:0] r_heartbeat;
    wire         w_master_clk;
    wire         w_pll_locked;
    wire         w_rstn_master;
    wire [20:0] w_physical_address;
    wire [10:0] w_h_count;
    wire [10:0] w_v_count;
    wire [7:0]  w_gpio;
    wire        w_active_video;
    wire        w_cpu_sync;
    wire        w_cpu_high_speed;

`ifdef VERILATOR
    assign w_master_clk = i_clk;
    assign w_pll_locked = 1'b1;
`else
    altpll
    #(  .intended_device_family  ( "Cyclone IV E"    ),
        .operation_mode          ( "NORMAL"          ),
        .inclk0_input_frequency  ( 20000             ),
        .clk0_multiply_by        ( 189               ),
        .clk0_divide_by          ( 440               ),
        .clk0_phase_shift        ( "0"               ),
        .clk0_duty_cycle         ( 50                ),
        .lpm_type                ( "altpll"          ),
        .pll_type                ( "AUTO"            ),
        .compensate_clock        ( "CLK0"            ))
    u_tg16_pll
    (   .inclk                   ( {1'b0, i_clk}      ),
        .areset                  ( 1'b0               ),
        .pllena                  ( 1'b1               ),
        .clkena                  ( 6'h3f              ),
        .extclkena               ( 4'hf               ),
        .fbin                    ( 1'b1               ),
        .clkswitch               ( 1'b0               ),
        .pfdena                  ( 1'b1               ),
        .scanclk                 ( 1'b0               ),
        .scanclkena              ( 1'b1               ),
        .scanaclr                ( 1'b0               ),
        .scandata                ( 1'b0               ),
        .scanread                ( 1'b0               ),
        .scanwrite               ( 1'b0               ),
        .phasestep               ( 1'b0               ),
        .phaseupdown             ( 1'b0               ),
        .phasecounterselect      ( 4'h0               ),
        .clk                     ( {5'b0, w_master_clk}),
        .locked                  ( w_pll_locked       ),
        .activeclock             (                    ),
        .clkbad                  (                    ),
        .enable0                 (                    ),
        .enable1                 (                    ),
        .extclk                  (                    ),
        .fbmimicbidir            (                    ),
        .fbout                   (                    ),
        .fref                    (                    ),
        .icdrclk                 (                    ),
        .phasedone               (                    ),
        .scandataout             (                    ),
        .scandone                (                    ),
        .sclkout0                (                    ),
        .sclkout1                (                    ),
        .vcooverrange            (                    ),
        .vcounderrange           (                    ));
`endif

    assign w_rstn_master = i_rstn && w_pll_locked;

    always_ff @(posedge w_master_clk or negedge w_rstn_master) begin
        if (!w_rstn_master) begin
            r_cpu_reset_sync <= 2'b00;
            r_heartbeat <= 25'd0;
        end
        else begin
            r_cpu_reset_sync <= {r_cpu_reset_sync[0], 1'b1};
            r_heartbeat <= r_heartbeat + 1'b1;
        end
    end

    tg16_system #(
        .ROM_HEX(ROM_HEX)
    ) u_system (
        .i_clk(w_master_clk),
        .i_rstn(r_cpu_reset_sync[1]),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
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

    assign o_leds = ~{r_heartbeat[24], w_pll_locked, w_cpu_sync,
                      w_physical_address[0]};
    assign o_dig = 4'hF;
    assign o_seg = ~w_gpio;
    assign o_beep = 1'b0;
    assign o_vga_r = w_active_video && w_h_count[5];
    assign o_vga_g = w_active_video && w_v_count[5];
    assign o_vga_b = w_active_video && (w_h_count[6] ^ w_v_count[6]);
endmodule : tg16_fpga_top
`default_nettype wire
