//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
    input  wire            i_rstn,              // Active-low asynchronous reset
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
    input  wire            i_ps2_clock,         // PS/2 clock pin
    input  wire            i_ps2_data,          // PS/2 data pin
    input  wire            i_uart_rxd,          // UART RX pin
    output wire            o_uart_txd,          // UART TX pin
    inout  wire            t_i2c0_scl,          // I2C0 SCL pin
    inout  wire            t_i2c0_sda,          // I2C0 SDA pin
    inout  wire            t_i2c1_scl,          // I2C1 SCL pin
    inout  wire            t_i2c1_sda,          // I2C1 SDA pin
    output wire            o_vga_hsync,         // VGA HSync pin
    output wire            o_vga_vsync,         // VGA VSync pin
    output wire            o_vga_r,             // VGA red pin
    output wire            o_vga_g,             // VGA green pin
    output wire            o_vga_b,             // VGA blue pin
    output wire            o_sd_clk,            // SDRAM clock pin
    output wire            o_sd_cke,            // SDRAM CKE pin
    output wire            o_sd_cs_n,           // SDRAM CS# pin
    output wire            o_sd_ras_n,          // SDRAM RAS# pin
    output wire            o_sd_cas_n,          // SDRAM CAS# pin
    output wire            o_sd_we_n,           // SDRAM WE# pin
    output wire            o_sd_ldqm,           // SDRAM LDQM pin
    output wire            o_sd_udqm,           // SDRAM UDQM pin
    output wire [1:0]      o_sd_bs,             // SDRAM BA[1:0] pins
    output wire [11:0]     o_sd_a,              // SDRAM A[11:0] pins
    inout  wire [15:0]     io_sd_dq,            // SDRAM DQ[15:0] pins
    output wire [2:0]      o_irq                // {i2c1, i2c0, ps2} IRQ outputs
);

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
    wire                   w_ps2_irq;           // PS/2 controller IRQ
    wire                   w_i2c0_irq;          // I2C0 controller IRQ
    wire                   w_i2c1_irq;          // I2C1 controller IRQ

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (8'b0000_0001 << w_apb_slv_idx)
                                      : 8'b0000_0000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx];

    assign w_s_pready[6]  = 1'b1;
    assign w_s_pready[7]  = 1'b1;
    assign w_s_prdata[6]  = D'(32'd0);
    assign w_s_prdata[7]  = D'(32'd0);
    assign w_s_pslverr[6] = w_apb_pselx[6] & i_apb_penable;
    assign w_s_pslverr[7] = w_apb_pselx[7] & i_apb_penable;

    assign o_vga_r = w_vga_r10[9];
    assign o_vga_g = w_vga_g10[9];
    assign o_vga_b = w_vga_b10[9];
    assign o_irq   = {w_i2c1_irq, w_i2c0_irq, w_ps2_irq};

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
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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

    apb_sdram
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .CLK_HZ     ( 25_000_000        ), // [32] Clock frequency in Hz
        .D          ( D                 ), // [32] Data width
        .A          ( 8                 ), // [ 8] Address width
        .O          ( 8                 ), // [ 8] Output width
        .I          ( 5                 )) // [ 5] Input width
    u_apb_sdram                            //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn  ( i_rstn            ), // [ 1] Active-low asynchronous reset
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
        .o_pready   ( w_s_pready[5]     ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[5]     ), // [32] APB read data
        .o_pslverr  ( w_s_pslverr[5]    ), // [ 1] APB error
        //---------------------------------//--------------------------------------------
        // SDRAM interface                 // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .o_sd_clk   ( o_sd_clk          ), // [ 1] SDRAM clock pin
        .o_sd_cke   ( o_sd_cke          ), // [ 1] SDRAM clock enable pin
        .o_sd_cs_n  ( o_sd_cs_n         ), // [ 1] SDRAM chip select pin
        .o_sd_ras_n ( o_sd_ras_n        ), // [ 1] SDRAM row address strobe pin
        .o_sd_cas_n ( o_sd_cas_n        ), // [ 1] SDRAM column address strobe pin
        .o_sd_we_n  ( o_sd_we_n         ), // [ 1] SDRAM write enable pin
        .o_sd_ldqm  ( o_sd_ldqm         ), // [ 1] SDRAM lower byte data mask pin
        .o_sd_udqm  ( o_sd_udqm         ), // [ 1] SDRAM upper byte data mask pin
        .o_sd_bs    ( o_sd_bs           ), // [ 2] SDRAM bank select pins
        .o_sd_a     ( o_sd_a            ), // [12] SDRAM address pins
        .io_sd_dq   ( io_sd_dq          ));// [16] SDRAM data pins (bidirectional)

endmodule : apb_peripherals
`default_nettype wire
