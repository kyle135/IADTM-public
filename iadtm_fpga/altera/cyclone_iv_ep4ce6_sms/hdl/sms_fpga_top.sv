//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_fpga_top.sv
//  Module:      sms_fpga_top
//  Description:
//      Staged SMS-focused top-level wrapper for EP4CE6 bring-up. This wrapper
//      wires the repository Z80 core to sms_cpu_map and exports board-facing I/O
//      with standards-compliant i_/o_/t_ naming.
//
//  Date:        2026-06-20
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_fpga_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                 // System clock (50 MHz)
    input  wire         i_rstn,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Board user I/O                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [3:0]   o_leds,                // User LEDs (active-low)
    input  wire [3:0]   i_ckey,                // User keys (active-low)
    output wire [3:0]   o_dig,                 // Seven-segment digit enables
    output wire [7:0]   o_seg,                 // Seven-segment segment outputs
    output wire         o_beep,                // Buzzer output
    input  wire         i_ir,                  // IR receiver input
    //------------------------------------------//---------------------------------------
    // Board serial/peripheral I/O              // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire         t_i2c_scl,             // I2C bus 0 SCL
    inout  wire         t_i2c_sda,             // I2C bus 0 SDA
    inout  wire         t_scl,                 // I2C bus 1 SCL
    inout  wire         t_sda,                 // I2C bus 1 SDA
    output wire         o_uart_txd,            // UART TX
    input  wire         i_uart_rxd,            // UART RX
    input  wire         i_ps_clock,            // PS/2 clock
    input  wire         i_ps_data,             // PS/2 data
    //------------------------------------------//---------------------------------------
    // VGA output                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_vga_hsync,           // VGA horizontal sync
    output wire         o_vga_vsync,           // VGA vertical sync
    output wire         o_vga_r,               // VGA red (1-bit)
    output wire         o_vga_g,               // VGA green (1-bit)
    output wire         o_vga_b,               // VGA blue (1-bit)
    //------------------------------------------//---------------------------------------
    // LCD output                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_lcd_rw,              // LCD read/write
    output wire         o_lcd_rs,              // LCD register select
    output wire         o_lcd_en,              // LCD enable
    output wire [7:0]   o_lcd_d,               // LCD data bus
    //------------------------------------------//---------------------------------------
    // SDRAM interface                          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_sd_clk,              // SDRAM clock
    output wire         o_sd_cke,              // SDRAM clock enable
    output wire         o_sd_cs_n,             // SDRAM chip-select (active-low)
    output wire         o_sd_ras_n,            // SDRAM RAS (active-low)
    output wire         o_sd_cas_n,            // SDRAM CAS (active-low)
    output wire         o_sd_we_n,             // SDRAM WE (active-low)
    output wire         o_sd_ldqm,             // SDRAM low-byte DQM
    output wire         o_sd_udqm,             // SDRAM high-byte DQM
    output wire [1:0]   o_sd_bs,               // SDRAM bank select
    output wire [11:0]  o_sd_a,                // SDRAM address bus
    inout  wire [15:0]  t_sd_dq                // SDRAM data bus
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [2:0]  r_div_cnt    = 3'd0;
    reg         r_cpu_clk    = 1'b0;
    reg  [1:0]  r_rst_n_sync = 2'b00;
    reg  [24:0] r_heartbeat  = 25'd0;

    wire        w_cpu_rstn;

    wire [7:0]  w_cpu_dat_i;
    wire [7:0]  w_cpu_dat_o;
    wire [15:0] w_cpu_adr;
    wire        w_cpu_m1_n;
    wire        w_cpu_mreq_n;
    wire        w_cpu_iorq_n;
    wire        w_cpu_rd_n;
    wire        w_cpu_wr_n;
    wire        w_cpu_rfsh_n;
    wire        w_cpu_halt_n;
    wire        w_cpu_busak_n;

    wire [7:0]  w_joypad1_state;
    wire [7:0]  w_joypad2_state;

    wire [10:0] w_h_count;
    wire [10:0] w_v_count;
    wire        w_h_blank;
    wire        w_v_blank;
    wire        w_active_video;

    wire        w_vdp_data_wr;
    wire        w_vdp_ctrl_wr;
    wire [7:0]  w_vdp_wdata;
    wire        w_psg_wr;
    wire [7:0]  w_psg_wdata;
    wire        w_cpu_int_n;

    wire [7:0]  w_vdp_data_rdata;
    wire [7:0]  w_vdp_ctrl_rdata;
    wire        w_vdp_int_n;
    wire [7:0]  w_vdp_reg0;
    wire [7:0]  w_vdp_reg1;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_rstn = r_rst_n_sync[1];

    // Keys are active-low on this board; map to active-high SMS logical inputs.
    assign w_joypad1_state = {4'b1111, ~i_ckey[3], ~i_ckey[2], ~i_ckey[1], ~i_ckey[0]};
    assign w_joypad2_state = 8'hFF;

    // Board LEDs are active-low.
    assign o_leds[0] = ~r_heartbeat[24];
    assign o_leds[1] = ~w_cpu_mreq_n;
    assign o_leds[2] = ~w_cpu_iorq_n;
    assign o_leds[3] = ~w_cpu_halt_n;

    // Seven-segment display debug: lower nibble mirrors current address low nibble.
    assign o_dig = 4'hF;
    assign o_seg = {4'hF, ~w_cpu_adr[3:0]};

    assign o_beep     = 1'b0;
    assign o_uart_txd = 1'b1;

    assign o_lcd_rw = 1'b1;
    assign o_lcd_rs = 1'b0;
    assign o_lcd_en = 1'b0;
    assign o_lcd_d  = 8'h00;

    assign t_i2c_scl = 1'bz;
    assign t_i2c_sda = 1'bz;
    assign t_scl     = 1'bz;
    assign t_sda     = 1'bz;

    assign o_sd_clk   = 1'b0;
    assign o_sd_cke   = 1'b0;
    assign o_sd_cs_n  = 1'b1;
    assign o_sd_ras_n = 1'b1;
    assign o_sd_cas_n = 1'b1;
    assign o_sd_we_n  = 1'b1;
    assign o_sd_ldqm  = 1'b1;
    assign o_sd_udqm  = 1'b1;
    assign o_sd_bs    = 2'b00;
    assign o_sd_a     = 12'h000;
    assign t_sd_dq    = 16'hzzzz;

    assign o_vga_r = w_active_video ? w_h_count[5] : 1'b0;
    assign o_vga_g = w_active_video ? w_h_count[6] : 1'b0;
    assign o_vga_b = w_active_video ? w_v_count[5] : 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // 50 MHz / (2*7) ~= 3.571 MHz CPU clock.
    always_ff @(posedge i_clk, negedge i_rstn) begin : CLK_DIVIDER
        if (!i_rstn) begin
            r_div_cnt <= 3'd0;
            r_cpu_clk <= 1'b0;
        end
        else if (r_div_cnt == 3'd6) begin
            r_div_cnt <= 3'd0;
            r_cpu_clk <= ~r_cpu_clk;
        end
        else begin
            r_div_cnt <= r_div_cnt + 3'd1;
        end
    end : CLK_DIVIDER

    always_ff @(posedge r_cpu_clk, negedge i_rstn) begin : RST_SYNC
        if (!i_rstn) begin
            r_rst_n_sync <= 2'b00;
        end
        else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end : RST_SYNC

    always_ff @(posedge r_cpu_clk, negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rstn) begin
            r_heartbeat <= 25'd0;
        end
        else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end : HEARTBEAT_COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    z80
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                   ( 16               ), // Address bus width
        .D                   ( 8                )) // Data bus width
    u_z80                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk               ( r_cpu_clk         ), // [ 1] CPU clock
        .i_rstn              ( w_cpu_rstn        ), // [ 1] CPU reset

        .i_wait_n            ( 1'b1              ), // [ 1] WAIT inactive
        .i_int_n             ( w_cpu_int_n       ), // [ 1] INT input
        .i_nmi_n             ( 1'b1              ), // [ 1] NMI inactive
        .i_busrq_n           ( 1'b1              ), // [ 1] BUSRQ inactive
        .i_dat               ( w_cpu_dat_i       ), // [ 8] Read data bus
        .o_dat               ( w_cpu_dat_o       ), // [ 8] Write data bus
        .o_adr               ( w_cpu_adr         ), // [16] Address bus
        .o_m1_n              ( w_cpu_m1_n        ), // [ 1] M1 strobe
        .o_mreq_n            ( w_cpu_mreq_n      ), // [ 1] Memory request
        .o_iorq_n            ( w_cpu_iorq_n      ), // [ 1] I/O request
        .o_rd_n              ( w_cpu_rd_n        ), // [ 1] Read strobe
        .o_wr_n              ( w_cpu_wr_n        ), // [ 1] Write strobe
        .o_rfsh_n            ( w_cpu_rfsh_n      ), // [ 1] Refresh strobe
        .o_halt_n            ( w_cpu_halt_n      ), // [ 1] Halt status
        .o_busak_n           ( w_cpu_busak_n     ));// [ 1] Bus acknowledge

    sms_cpu_map u_sms_cpu_map
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_clk           ( r_cpu_clk        ), // [I][1]  CPU clock
        .i_rstn          ( w_cpu_rstn       ), // [I][1]  CPU reset
        //-------------------------------------//----------------------------------------
        // CPU memory and I/O bus              // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_cpu_addr      ( w_cpu_adr        ), // [16] CPU address bus
        .i_cpu_wdata     ( w_cpu_dat_o      ), // [ 8]  CPU write data bus
        .i_cpu_mreq_n    ( w_cpu_mreq_n     ), // [ 1]  Memory request (active-low)
        .i_cpu_iorq_n    ( w_cpu_iorq_n     ), // [ 1] I/O request (active-low)
        .i_cpu_rd_n      ( w_cpu_rd_n       ), // [ 1]  Read strobe (active-low)
        .i_cpu_wr_n      ( w_cpu_wr_n       ), // [ 1]  Write strobe (active-low)
        .o_cpu_rdata     ( w_cpu_dat_i      ), // [ 8]  CPU read data bus
        //-------------------------------------//----------------------------------------
        // Joypad and VDP sideband             // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_joypad1_state ( w_joypad1_state  ), // [ 8] Joypad 1 state
        .i_joypad2_state ( w_joypad2_state  ), // [ 8] Joypad 2 state
        //-------------------------------------//----------------------------------------
        // VDP/PSG outgoing control            // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_vdp_data_rdata( w_vdp_data_rdata ), // [ 8] VDP data port read data
        .i_vdp_ctrl_rdata( w_vdp_ctrl_rdata ), // [ 8] VDP ctrl port read data (status)
        .i_vdp_int_n     ( w_vdp_int_n      ), // [ 1] VDP interrupt (active-low)
        .o_vdp_data_wr   ( w_vdp_data_wr    ), // [ 1] VDP data port write pulse
        .o_vdp_ctrl_wr   ( w_vdp_ctrl_wr    ), // [ 1] VDP control port write pulse
        .o_vdp_wdata     ( w_vdp_wdata      ), // [ 8] VDP write data
        .o_psg_wr        ( w_psg_wr         ), // [ 1] PSG write pulse
        .o_psg_wdata     ( w_psg_wdata      ), // [ 8] PSG write data
        .o_cpu_int_n     ( w_cpu_int_n      ));// [ 1] CPU interrupt output (active-low, not implemented)

    sms_vdp_regs u_sms_vdp_regs
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_clk            ( r_cpu_clk         ), // [I][1]  CPU clock
        .i_rstn           ( w_cpu_rstn        ), // [I][1]  CPU reset
        //-------------------------------------//----------------------------------------
        // CPU-side VDP port strobes           // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_vdp_data_wr    ( w_vdp_data_wr     ), // [ 1] Data port write pulse
        .i_vdp_ctrl_wr    ( w_vdp_ctrl_wr     ), // [ 1] Ctrl port write pulse
        .i_vdp_wdata      ( w_vdp_wdata       ), // [ 8] Write data
        .o_vdp_data_rdata ( w_vdp_data_rdata  ), // [ 8] Data port read data
        .o_vdp_ctrl_rdata ( w_vdp_ctrl_rdata  ), // [ 8] Ctrl port read data (status)
        //-------------------------------------//----------------------------------------
        // VSYNC from VGA timing              // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_vsync_n        ( o_vga_vsync       ), // [ 1] VGA vsync (active-low)
        //-------------------------------------//----------------------------------------
        // Interrupt output                   // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_vdp_int_n      ( w_vdp_int_n       ), // [ 1] VDP interrupt (active-low)
        //-------------------------------------//----------------------------------------
        // Exposed register file              // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_reg0           ( w_vdp_reg0        ), // [ 8] Mode control 1
        .o_reg1           ( w_vdp_reg1        ), // [ 8] Mode control 2
        .o_reg2           (                   ), // [ 8] Name table base (unused P1)
        .o_reg3           (                   ), // [ 8] Color table base (unused P1)
        .o_reg4           (                   ), // [ 8] Pattern gen base (unused P1)
        .o_reg5           (                   ), // [ 8] Sprite attr table (unused P1)
        .o_reg6           (                   ), // [ 8] Sprite pattern base (unused P1)
        .o_reg7           (                   ), // [ 8] Backdrop color (unused P1)
        .o_reg8           (                   ), // [ 8] Horiz scroll (unused P1)
        .o_reg9           (                   ), // [ 8] Vert scroll (unused P1)
        .o_reg10          (                   ));// [ 8] Line counter (unused P1)

    vga_syn_counters u_vga_syn_counters
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_clk          ( i_clk             ), // [ 1] Pixel clock (board 50 MHz)
        .i_rstn         ( i_rstn            ), // [ 1] Active-low reset
        //-------------------------------------//---------------------------------------
        // VGA timing outputs                  // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_h_count      ( w_h_count         ), // [11] Horizontal pixel counter
        .o_v_count      ( w_v_count         ), // [11] Vertical line counter
        .o_h_sync       ( o_vga_hsync       ), // [ 1] VGA horizontal sync output
        .o_v_sync       ( o_vga_vsync       ), // [ 1] VGA vertical sync output
        .o_h_blank      ( w_h_blank         ), // [ 1] High during horizontal blanking interval
        .o_v_blank      ( w_v_blank         ), // [ 1] High during vertical blanking interval
        .o_active_video ( w_active_video    ));// [ 1] High during active video (not blanking)

endmodule : sms_fpga_top
`default_nettype wire
