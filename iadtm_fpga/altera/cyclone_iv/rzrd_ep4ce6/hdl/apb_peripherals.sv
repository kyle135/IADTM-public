//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_peripherals.sv
//  Module:      apb_peripherals
//  Description:
//      APB peripheral cluster wrapper for the Cyclone IV fpga_top. Decodes APB
//      slots and integrates VGA, PS/2, UART, dual I2C, and SDRAM APB slaves
//      behind a single APB response mux.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module apb_peripherals
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D = 32               // APB data width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Peripheral clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB slave-facing interface               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_apb_psel,          // APB select from bridge
    input  wire            i_apb_penable,       // APB enable from bridge
    input  wire            i_apb_pwrite,        // APB write direction
    input  wire [D-1:0]    i_apb_paddr,         // APB byte address
    input  wire [D-1:0]    i_apb_pwdata,        // APB write data
    output wire [D-1:0]    o_apb_prdata,        // APB read data muxed from slots
    output wire            o_apb_pready,        // APB ready muxed from slots
    output wire            o_apb_pslverr,       // APB error muxed from slots
    //------------------------------------------//---------------------------------------
    // External peripheral pins                 // Descriptions
    //------------------------------------------//---------------------------------------
    // $1000  slot 0 apb_vga                    //---------------------------------------
    output wire            o_vga_hsync,         // VGA HSync pin
    output wire            o_vga_vsync,         // VGA VSync pin
    output wire            o_vga_r,             // VGA red pin
    output wire            o_vga_g,             // VGA green pin
    output wire            o_vga_b,             // VGA blue pin
    // $1040 slot 1 appb_ps2_controller         //---------------------------------------
    input  wire            i_ps2_clock,         // PS/2 clock pin
    input  wire            i_ps2_data,          // PS/2 data pin
    // $1080  slot 2 apb_uart                   //---------------------------------------
    input  wire            i_uart_rxd,          // UART RX pin
    output wire            o_uart_txd,          // UART TX pin
    // $10C0  slot 3 apb_i2c bus 0              //---------------------------------------
    inout  wire            t_i2c0_scl,          // I2C0 SCL pin
    inout  wire            t_i2c0_sda,          // I2C0 SDA pin
    // $1100  slot 3 apb_i2c bus 0              //---------------------------------------
    inout  wire            t_i2c1_scl,          // I2C1 SCL pin
    inout  wire            t_i2c1_sda,          // I2C1 SDA pin
    // $1180  slot 6 16x2 character LCD         //---------------------------------------
    output wire            o_lcd_rs,            //
    output wire            o_lcd_e,             //
    output wire [  7:0]    o_lcd_d,             //
    // $11C0  slot 7  IR (InfraRed              //---------------------------------------
    input  wire         i_ir,               // IR (Infrared)
    // $1200 GPIO - Switch/4 Buttons            //---------------------------------------
    input  wire [  7:0] gpio_in,                // 4-Buttons/4-Switches on board
    output wire [  7:0] gpio_out                // 
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    ,output wire [2:0]     o_irq                // {i2c1, i2c0, ps2} IRQ outputs
);
    // NOTE: The on-board SDRAM is no longer an APB peripheral. It now backs the
    // flat 6502 user-RAM window ($0300..$BFFF) and is driven directly from
    // fpga_top via sdram_ram_adapter + sdram_hy57v641620_controller. APB slot 5
    // (formerly apb_sdram) is therefore unused and tied off below.

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // APB slave interface signals              //---------------------------------------
    wire [  2:0] w_apb_slv_idx;                 // APB slave index decoded from address
    wire [  7:0] w_apb_pselx;                   // APB slave select (one-hot encoded) 
    wire [  7:0] w_s_pready;                    // APB ready from each slave
    wire [  7:0] w_s_pslverr;                   // APB error from each slave
    wire [D-1:0] w_s_prdata [7:0];              // APB read data from each slave
    // VGA output signals                       //---------------------------------------
    wire [  9:0] w_vga_r10;                     // VGA red pixel output
    wire [  9:0] w_vga_g10;                     // VGA green pixel output
    wire [  9:0] w_vga_b10;                     // VGA blue pixel output  
    wire         w_unused_vga_sync;             // VGA sync output (not used, tied to 0)
    wire         w_unused_vga_blank;            // VGA blank output (not used, tied to 0)
    wire         w_unused_vga_clock;            // VGA clock output (not used, tied to 0)
    // Internal IRQs from peripherals           //---------------------------------------
    wire         w_ps2_irq;           // PS/2 controller IRQ
    wire         w_i2c0_irq;          // I2C0 controller IRQ
    wire         w_i2c1_irq;          // I2C1 controller IRQ

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (8'b0000_0001 << w_apb_slv_idx)
                                      : 8'b0000_0000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx];

    assign w_s_pready[5]  = 1'b1;                       // slot 5 unused (was apb_sdram)
    assign w_s_pready[6]  = 1'b1;
    assign w_s_pready[7]  = 1'b1;
    assign w_s_prdata[5]  = D'(32'd0);
    assign w_s_prdata[6]  = D'(32'd0);
    assign w_s_prdata[7]  = D'(32'd0);
    assign w_s_pslverr[5] = w_apb_pselx[5] & i_apb_penable;
    assign w_s_pslverr[6] = w_apb_pselx[6] & i_apb_penable;
    assign w_s_pslverr[7] = w_apb_pselx[7] & i_apb_penable;
    //  We got one pin per color man .... man ... lame
    assign o_vga_r = w_vga_r10[9];          // Select MSB of the pixel's 10-bit red Color VGA output
    assign o_vga_g = w_vga_g10[9];          // Select MSB of the pixel's 10-bit green color VGA output
    assign o_vga_b = w_vga_b10[9];          // Select MSB of the pixel's 10-bit blue color VGA output
    assign o_irq   = {w_i2c1_irq, w_i2c0_irq, w_ps2_irq};

    // Unused signal bits: only paddr[8:0] is decoded (slot + per-slave offset),
    // and only bit [9] (the MSB) of each 10-bit VGA channel drives the 1-bit pin.
    wire w_unused = &{1'b0, i_apb_paddr[31:24],
                      w_vga_r10[8:0], w_vga_g10[8:0], w_vga_b10[8:0]};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    apb_vga
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( D                 ), // APB data width in bits
        .A          ( 24                ), // APB address width in bits (not including byte offset bits)
        .O          ( 8                 ), // Number of APB slave select lines (i.e. number of APB slaves)
        .I          ( 0                 ), // APB slave index for this module (0-based)
        .MAX_W      ( 320               ), // Maximum supported horizontal resolution (in pixels) for framebuffer allocation
        .MAX_H      ( 240               )) // Maximum supported vertical resolution (in pixels) for framebuffer allocation
    u_apb_vga                              //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        //---------------------------------//--------------------------------------------
        // APB slave interface             // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_paddr    ( i_apb_paddr[23:0] ), // [24] APB address (not including byte offset bits)
        .i_pprot    ( 3'b000            ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx       ), // [ 8] APB slave select (one-hot encoded)
        .i_penable  ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata      ), // [32] APB write data
        .i_pstrb    ( 4'hF              ), // [ 4] APB write strobe (tied to all 1's since peripheral registers are word-aligned)
        .o_pready   ( w_s_pready[0]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[0]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[0]    ), // [ 1] APB error
        .i_red      ( 10'd0             ), // [10] VGA red pixel input 
        .i_green    ( 10'd0             ), // [10] VGA green pixel input
        .i_blue     ( 10'd0             ), // [10] VGA blue pixel input
        .o_vga_r    ( w_vga_r10         ), // [10] VGA red pixel output
        .o_vga_g    ( w_vga_g10         ), // [10] VGA green pixel output
        .o_vga_b    ( w_vga_b10         ), // [10] VGA blue pixel output
        .o_hsync    ( o_vga_hsync       ), // [1] VGA horizontal sync output
        .o_vsync    ( o_vga_vsync       ), // [1] VGA vertical sync output
        .o_vga_sync ( w_unused_vga_sync ), // [1] VGA sync output
        .o_vga_blank( w_unused_vga_blank), // [1] VGA blank output
        .o_vga_clock( w_unused_vga_clock));//[1] VGA clock output (pixel clock)

    apb_ps2_controller
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//-------------------------------------------
        .D          ( D                 ), // APB data width in bits
        .A          ( 8                 ), // APB address width in bits (not including byte offset bits)
        .O          ( 8                 ), // Number of APB slave select lines (i.e. number of APB slaves)
        .I          ( 1                 )) // APB slave index for this module (0-based)
    u_apb_ps2                              //--------------------------------------------
    (   //---------------------------------//--------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        //---------------------------------//--------------------------------------------
        // APB slave interface             // Size & Descriptions
        //---------------------------------//-----------------------------------------
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ), // [ 3] APB protection (not used, tied to 0) 
        .i_pselx    ( w_apb_pselx       ), // [ 8] APB slave select (one-hot encoded)
        .i_penable  ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata      ), // [32] APB write data
        .i_pstrb    ( 4'hF              ), // [ 4] APB write strobe (tied to all 1's since peripheral registers are word-aligned)
        .o_pready   ( w_s_pready[1]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[1]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[1]    ), // [ 1] APB error
        //---------------------------------//--------------------------------------------
        // PS/2 interface                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_ps2_clk  ( i_ps2_clock       ), // [ 1] PS/2 clock pin
        .i_ps2_data ( i_ps2_data        ), // [ 1] PS/2 data pin
        .o_irq      ( w_ps2_irq         ));// [ 1] PS/2 IRQ output

    apb_uart
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .CLK_FREQ   ( 25_000_000        ), // [32] UART clock frequency in Hz (used for baud rate generation)
        .D          ( D                 ), // [32] APB data width in bits
        .A          ( 8                 ), // [ 8] APB address width in bits (not including byte offset bits)
        .O          ( 8                 ), // [ 8] Number of APB slave select lines (i.e. number of APB slaves)
        .I          ( 2                 )) // [ 3] APB slave index for this module (0-based)
    u_apb_uart                             //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        //---------------------------------//--------------------------------------------
        // APB slave interface             // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx       ), // [ 8] APB slave select (one-hot encoded)
        .i_penable  ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata      ), // [32] APB write data
        .i_pstrb    ( 4'hF              ), // [ 4] APB write strobe (tied to all 1's since peripheral registers are word-aligned)
        .o_pready   ( w_s_pready[2]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[2]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[2]    ), // [ 1] APB error
        //---------------------------------//--------------------------------------------
        // UART interface                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .o_txd      ( o_uart_txd        ), // [ 1] UART TX pin
        .i_rxd      ( i_uart_rxd        ));// [ 1] UART RX pin

    apb_i2c
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( D                 ), // APB data width in bits
        .A          ( 8                 ), // APB address width in bits (not including byte offset bits)
        .O          ( 8                 ), // Number of APB slave select lines (i.e. number of APB slaves)
        .I          ( 3                 ), // APB slave index for this module (0-based)
        .SCL_DIV    ( 125               ), // I2C clock divider
        .STRETCH_TO ( 1024              ), // I2C clock stretch timeout
        .FIFO_DEPTH ( 16                )) // I2C FIFO depth
    u_apb_i2c0                             //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        //---------------------------------//--------------------------------------------
        // APB slave interface             // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx       ), // [ 8] APB slave select (one-hot encoded)
        .i_penable  ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata      ), // [32] APB write data
        .i_pstrb    ( 4'hF              ), // [ 4] APB write strobe (tied to all 1's since peripheral registers are word-aligned)
        .o_pready   ( w_s_pready[3]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[3]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[3]    ), // [ 1] APB error
        //---------------------------------//--------------------------------------------
        // I2C interface                   // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .io_scl     ( t_i2c0_scl        ), // [ 1] I2C clock line
        .io_sda     ( t_i2c0_sda        ), // [ 1] I2C data line
        .o_irq      ( w_i2c0_irq        ));// [ 1] I2C interrupt

    apb_i2c
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( D                 ), // APB data width in bits
        .A          ( 8                 ), // APB address width in bits (not including byte offset bits)
        .O          ( 8                 ), // Number of APB slave select lines (i.e. number of APB slaves)
        .I          ( 4                 ), // APB slave index for this module (0-based)
        .SCL_DIV    ( 125               ), // I2C clock divider
        .STRETCH_TO ( 1024              ), // I2C clock stretch timeout
        .FIFO_DEPTH ( 16                )) // I2C FIFO depth
    u_apb_i2c1                             //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx       ), // [ 8] APB slave select (one-hot encoded)
        .i_penable  ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata      ), // [32] APB write data
        .i_pstrb    ( 4'hF              ), // [ 4] APB write strobe (tied to all 1's since peripheral registers are word-aligned)
        .o_pready   ( w_s_pready[4]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[4]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[4]    ), // [ 1] APB error
        .io_scl     ( t_i2c1_scl        ), // [ 1] I2C clock line
        .io_sda     ( t_i2c1_sda        ), // [ 1] I2C data line
        .o_irq      ( w_i2c1_irq        ));// [ 1] I2C interrupt

    // APB slot 5 (formerly apb_sdram) is intentionally absent: the SDRAM is now a
    // flat 6502 RAM window owned by fpga_top. The slot is tied off above.


    apb_lcd_1602  
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .P_IN_10NS  ( 2                 )) // 10ns increment Counter 
    u_apb_lcd_1602                         //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global Signals                  // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_clk      ( i_clk             ), // [ 1] Core Clock
        //---------------------------------//-------------------------------------------
        // LCD Interface                   // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .o_rs       ( o_lcd_rs          ), // [ 1] Register Select
        .o_e        ( o_lcd_e           ), // [ 1] Enable
        .o_d        ( o_lcd_d           ), // [ 8] Data
        .o_a        (                   ), // [ 1] Backlight anode (unused)
        .o_k        (                   )); // [ 1] Backlight cathode (unused)

    endmodule : apb_peripherals
`default_nettype wire
