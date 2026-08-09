`default_nettype none
module tg16_fpga_top #(
    parameter ROM_HEX = "../sw/huc6280_system_smoke.hex"
) (
    input  wire       i_clk,
    input  wire       i_rstn,
    output wire [1:0] o_leds,
    input  wire [1:0] i_ckey,
    output wire [3:0] o_dig,
    output wire [7:0] o_seg,
    output wire       o_beep,
    output wire       o_vga_hsync,
    output wire       o_vga_vsync,
    output wire [4:0] o_vga_r,
    output wire [5:0] o_vga_g,
    output wire [4:0] o_vga_b,
    output wire       o_sd_mosi,
    output wire       o_sd_cs_n,
    input  wire       i_sd_miso,
    output wire       o_sd_clk
);
    logic [1:0]  r_cpu_reset_sync;
    logic [3:0]  r_controller_meta;
    logic [3:0]  r_controller_sync;
    logic [7:0]  r_gpio_meta;
    logic [7:0]  r_gpio_sync;
    logic [24:0] r_heartbeat;
    logic [9:0]  r_audio_pwm;
    logic        r_hsync_toggle;
    logic        r_vblank_toggle;
    logic [2:0]  r_hsync_sync;
    logic [2:0]  r_vblank_sync;
    wire         w_master_clk;
    wire         w_pll_locked;
    wire         w_rstn_master;
    wire [20:0] w_physical_address;
    wire [10:0] w_h_count;
    wire [10:0] w_v_count;
    wire [7:0]  w_gpio;
    wire        w_active_video;
    wire        w_hsync_stb;
    wire        w_vblank_stb;
    wire        w_hsync_master_stb;
    wire        w_vblank_master_stb;
    wire        w_cpu_sync;
    wire        w_cpu_high_speed;
    wire [9:0]  w_psg_audio;
    wire [3:0]  w_controller_data_n;
    wire        w_vdc_irq1_n;
    wire        w_video_access;
    wire        w_video_vdc_select;
    wire        w_video_write;
    wire [2:0]  w_video_addr;
    wire [7:0]  w_video_wdata;
    wire [7:0]  w_video_rdata;
    wire [7:0]  w_vdc_rdata;
    wire [7:0]  w_vce_rdata;
    wire [8:0]  w_pixel_index;
    wire [7:0]  w_video_red;
    wire [7:0]  w_video_green;
    wire [7:0]  w_video_blue;

`ifdef VERILATOR
    assign w_master_clk = i_clk;
    assign w_pll_locked = 1'b1;
`elsif XILINX_ISE
    wire w_master_clk_unbuffered;

    DCM_SP
    #(  .CLK_FEEDBACK    ( "NONE"  ),
        .CLKFX_MULTIPLY  ( 3       ),
        .CLKFX_DIVIDE    ( 7       ),
        .CLKIN_PERIOD    ( 20.0    ),
        .STARTUP_WAIT    ( "FALSE" ))
    u_tg16_dcm
    (   .CLKIN           ( i_clk                  ),
        .CLKFX           ( w_master_clk_unbuffered),
        .LOCKED          ( w_pll_locked           ),
        .RST             ( ~i_rstn                ));

    BUFG u_tg16_clkfx_bufg
    (   .I               ( w_master_clk_unbuffered),
        .O               ( w_master_clk           ));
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
            r_controller_meta <= 4'hF;
            r_controller_sync <= 4'hF;
            r_heartbeat <= 25'd0;
            r_audio_pwm <= 10'd0;
            r_hsync_sync <= 3'b000;
            r_vblank_sync <= 3'b000;
        end
        else begin
            r_cpu_reset_sync <= {r_cpu_reset_sync[0], 1'b1};
            r_controller_meta <= w_controller_data_n;
            r_controller_sync <= r_controller_meta;
            r_heartbeat <= r_heartbeat + 1'b1;
            r_audio_pwm <= r_audio_pwm + 1'b1;
            r_hsync_sync <= {r_hsync_sync[1:0], r_hsync_toggle};
            r_vblank_sync <= {r_vblank_sync[1:0], r_vblank_toggle};
        end
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_gpio_meta <= 8'hFF;
            r_gpio_sync <= 8'hFF;
            r_hsync_toggle <= 1'b0;
            r_vblank_toggle <= 1'b0;
        end
        else begin
            r_gpio_meta <= w_gpio;
            r_gpio_sync <= r_gpio_meta;
            if (w_hsync_stb)
                r_hsync_toggle <= ~r_hsync_toggle;
            if (w_vblank_stb)
                r_vblank_toggle <= ~r_vblank_toggle;
        end
    end

    assign w_hsync_master_stb = r_hsync_sync[2] ^ r_hsync_sync[1];
    assign w_vblank_master_stb = r_vblank_sync[2] ^ r_vblank_sync[1];
    assign w_video_rdata = w_video_vdc_select ? w_vdc_rdata : w_vce_rdata;

    tg16_system #(
        .ROM_HEX(ROM_HEX)
    ) u_system (
        .i_clk(w_master_clk),
        .i_rstn(r_cpu_reset_sync[1]),
        .i_ready(1'b1),
        .i_irq1_n(w_vdc_irq1_n),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller({4'hF, r_controller_sync}),
        .i_video_rdata(w_video_rdata),
        .o_gpio(w_gpio),
        .o_physical_address(w_physical_address),
        .o_read_n(),
        .o_write_n(),
        .o_video_access(w_video_access),
        .o_video_vdc_select(w_video_vdc_select),
        .o_video_write(w_video_write),
        .o_video_addr(w_video_addr),
        .o_video_wdata(w_video_wdata),
        .o_sync(w_cpu_sync),
        .o_high_speed(w_cpu_high_speed),
        .o_audio(w_psg_audio),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    tg16_vdc #(
        .VRAM_ADDR_WIDTH(4)
    ) u_vdc (
        .i_clk(w_master_clk),
        .i_rstn(r_cpu_reset_sync[1]),
        .i_cs(w_video_access && w_video_vdc_select),
        .i_write(w_video_write),
        .i_addr(w_video_addr[0]),
        .i_wdata(w_video_wdata),
        .i_hsync_stb(w_hsync_master_stb),
        .i_vblank_stb(w_vblank_master_stb),
        .o_rdata(w_vdc_rdata),
        .o_irq1_n(w_vdc_irq1_n)
    );

    tg16_vce u_vce (
        .i_clk(w_master_clk),
        .i_pixel_clk(i_clk),
        .i_rstn(r_cpu_reset_sync[1]),
        .i_cpu_access(w_video_access && !w_video_vdc_select),
        .i_cpu_write(w_video_write),
        .i_cpu_addr(w_video_addr),
        .i_cpu_wdata(w_video_wdata),
        .o_cpu_rdata(w_vce_rdata),
        .i_pixel(w_pixel_index),
        .i_active(w_active_video),
        .o_pixel_ce(),
        .o_red(w_video_red),
        .o_green(w_video_green),
        .o_blue(w_video_blue)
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

    tg16_board_io u_board_io (
        .i_clk(i_clk),
        .i_rstn(i_rstn),
        .i_h_count(w_h_count),
        .i_v_count(w_v_count),
        .i_active_video(w_active_video),
        .i_keys_n({2'b11, i_ckey}),
        .i_gpio(r_gpio_sync),
        .o_controller_data_n(w_controller_data_n),
        .o_hsync_stb(w_hsync_stb),
        .o_vblank_stb(w_vblank_stb),
        .o_pixel(w_pixel_index)
    );

    assign o_leds = ~{w_pll_locked, r_heartbeat[24]};
    assign o_dig = 4'hF;
    assign o_seg = ~w_gpio;
    assign o_beep = (r_audio_pwm < w_psg_audio);
    assign o_vga_r = w_video_red[7:3];
    assign o_vga_g = w_video_green[7:2];
    assign o_vga_b = w_video_blue[7:3];

    // Park the card in SPI idle until the HuCard loader owns this interface.
    assign o_sd_mosi = 1'b1;
    assign o_sd_cs_n = 1'b1;
    assign o_sd_clk  = 1'b0;
endmodule : tg16_fpga_top
`default_nettype wire
