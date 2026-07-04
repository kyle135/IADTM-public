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
    // PS/@ keyboard + mouse                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_ps2_kbd_clk,       // PS/2 clock pin
    input  wire            i_ps2_kbd_dat,       // PS/2 data pin
    input  wire            i_ps2_mse_clk,       // PS/2 clock pin
    input  wire            i_ps2_mse_dat,       // PS/2 data pin
    //------------------------------------------//---------------------------------------
    // UART                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_uart_rxd,          // UART RX pin
    output wire            o_uart_txd,          // UART TX pin
    //------------------------------------------//---------------------------------------
    // I2C0 and I2C1                            // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire            t_i2c0_scl,          // I2C0 SCL pin
    inout  wire            t_i2c0_sda,          // I2C0 SDA pin
    inout  wire            t_i2c1_scl,          // I2C1 SCL pin
    inout  wire            t_i2c1_sda,          // I2C1 SDA pin
    //------------------------------------------//---------------------------------------
    // 12-bit VGA                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_vga_hsync,         // VGA HSync pin
    output wire            o_vga_vsync,         // VGA VSync pin
    output wire            o_vga_r,             // VGA red pin
    output wire            o_vga_g,             // VGA green pin
    output wire            o_vga_b,             // VGA blue pin
    //------------------------------------------//---------------------------------------
    // SDRAM                                    // Descriptions
    //------------------------------------------//---------------------------------------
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
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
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
    wire [2:0]             w_apb_slv_idx;
    wire [7:0]             w_apb_pselx;
    wire [7:0]             w_s_pready;
    wire [7:0]             w_s_pslverr;
    wire [D-1:0]           w_s_prdata [7:0];

    wire [9:0]             w_vga_r10;
    wire [9:0]             w_vga_g10;
    wire [9:0]             w_vga_b10;

    wire                   w_ps2_irq;
    wire                   w_ps2_kbd_irq;
    wire                   w_ps2_mse_irq;
    wire                   w_i2c0_irq;
    wire                   w_i2c1_irq;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (8'b0000_0001 << w_apb_slv_idx)
                                      : 8'b0000_0000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx];

    assign w_s_pready[7]  = 1'b1;
    assign w_s_prdata[7]  = D'(32'd0);
    assign w_s_pslverr[7] = w_apb_pselx[7] & i_apb_penable;

    assign o_vga_r = w_vga_r10[9];
    assign o_vga_g = w_vga_g10[9];
    assign o_vga_b = w_vga_b10[9];
    assign w_ps2_irq = w_ps2_kbd_irq | w_ps2_mse_irq;
    assign o_irq   = {w_i2c1_irq, w_i2c0_irq, w_ps2_irq};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    apb_vga
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D          ( D                     ), // APB data width in bits
        .A          ( 24                    ), // APB address width in bits (16 MB address space)
        .O          ( 8                     ), // APB read data width in bits
        .I          ( 0                     ), // APB interrupt width in bits (not used, tied to 0)
        .MAX_W      ( 320                   ), // Maximum horizontal resolution supported by the VGA controller
        .MAX_H      ( 240                   )) // Maximum vertical resolution supported by the VGA controller
    u_apb_vga
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk     ( i_clk                 ), // [ 1] Peripheral clock
        .i_presetn  ( i_rstn                ), // [ 1] Active-low asynchronous reset
        .i_paddr    ( i_apb_paddr[23:0]     ), // [24] Byte address (16 MB address space)
        .i_pprot    ( 3'b000                ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx           ), // [ 8] APB slave select (one-hot from decoder)
        .i_penable  ( i_apb_penable         ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite          ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata          ), // [ D] APB write data
        .i_pstrb    ( 4'hF                  ), // [ 4] APB write strobe (all bytes valid)
        .o_pready   ( w_s_pready[0]         ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[0]         ), // [ D] APB read data
        .o_pslverr  ( w_s_pslverr[0]        ), // [ 1] APB slave error
        .i_red      ( 10'd0                 ), // [10] Red input
        .i_green    ( 10'd0                 ), // [10] Green input
        .i_blue     ( 10'd0                 ), // [10] Blue input
        .o_vga_r    ( w_vga_r10             ), // [10] Red output
        .o_vga_g    ( w_vga_g10             ), // [10] Green output
        .o_vga_b    ( w_vga_b10             ), // [10] Blue output
        .o_hsync    ( o_vga_hsync           ), // [ 1] Horizontal sync
        .o_vsync    ( o_vga_vsync           ), // [ 1] Vertical sync
        .o_vga_sync (                       ), // [ 1] Composite sync output (not used, tied to 0)
        .o_vga_blank(                       ), // [ 1] VGA blanking signal (not used, tied to 0)
        .o_vga_clock(                       ));// [ 1] Pixel clock output (not used, tied to 0)

    apb_ps2_controller
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D          ( D                     ), // APB data width in bits
        .A          ( 8                     ), // APB address width in bits
        .O          ( 8                     ), // APB slave-select bus width (supports up to 8 slaves, but only 1 is used for PS/2)
        .I          ( 1                     )) // Slave index in i_pselx (PS/2 controller is at index 0, so this is set to 1 to select bit 0 of the slave select bus)
    u_apb_ps2_kbd                              //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk     ( i_clk                 ), // [ 1] Peripheral clock
        .i_presetn  ( i_rstn                ), // [ 1] Active-low asynchronous reset
        .i_paddr    ( i_apb_paddr[7:0]      ), // [ 8] APB address
        .i_pprot    ( 3'b000                ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx    ( w_apb_pselx           ), // [ 8] APB slave select (one-hot from decoder)
        .i_penable  ( i_apb_penable         ), // [ 1] APB enable
        .i_pwrite   ( i_apb_pwrite          ), // [ 1] APB write enable
        .i_pwdata   ( i_apb_pwdata          ), // [ D] APB write data
        .i_pstrb    ( 4'hF                  ), // [ 4] APB write strobe (all bytes valid)
        .o_pready   ( w_s_pready[1]         ), // [ 1] APB ready
        .o_prdata   ( w_s_prdata[1]         ), // [ D] APB read data
        .o_pslverr  ( w_s_pslverr[1]        ), // [ 1] APB slave error
        .i_ps2_clk  ( i_ps2_kbd_clk         ), // [ 1] PS/2 clock input
        .i_ps2_data ( i_ps2_kbd_dat         ), // [ 1] PS/2 data input
        .o_irq      ( w_ps2_kbd_irq         ));// [ 1] PS/2 keyboard interrupt request output
    
    apb_ps2_controller
    #(  //-------------------------------------//----------------------------------------
         // Parameters                         // Descriptions
         //------------------------------------//----------------------------------------
        .D          ( D                     ), // APB data width in bits
        .A          ( 8                     ), // APB address width in bits
        .O          ( 8                     ), // APB slave-select bus width
        .I          ( 2                     )) // Slave index in i_pselx
    u_apb_ps2_mouse                            //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk     ( i_clk                 ), // [ 1] Peripheral clock
        .i_presetn  ( i_rstn                ), // [ 1] Active-low asynchronous reset
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_paddr    ( i_apb_paddr[7:0]),
        .i_pprot    ( 3'b000          ),
        .i_pselx    ( w_apb_pselx     ),
        .i_penable  ( i_apb_penable   ),
        .i_pwrite   ( i_apb_pwrite    ),
        .i_pwdata   ( i_apb_pwdata    ),
        .i_pstrb    ( 4'hF            ),
        .o_pready   ( w_s_pready[2]   ),
        .o_prdata   ( w_s_prdata[2]   ),
        .o_pslverr  ( w_s_pslverr[2]  ),
        //-------------------------------------------//---------------------------------------
        // PS/2 interface                        // Size & Descriptions
        //-------------------------------------------//---------------------------------------
        .i_ps2_clk  ( i_ps2_mse_clk   ),
        .i_ps2_data ( i_ps2_mse_dat   ),
        .o_irq      ( w_ps2_mse_irq   ));

    apb_uart #(
        .CLK_FREQ           ( 25_000_000      ),
        .TX_HEARTBEAT       ( 1'b1            ),
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 3               )
    ) u_apb_uart (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rstn          ),
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------        
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[3]   ),
        .o_prdata           ( w_s_prdata[3]   ),
        .o_pslverr          ( w_s_pslverr[3]  ),
        .o_txd              ( o_uart_txd      ),
        .i_rxd              ( i_uart_rxd      )
    );

    apb_i2c #(
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 4               ),
        .SCL_DIV            ( 125             ),
        .STRETCH_TO         ( 1024            ),
        .FIFO_DEPTH         ( 16              )
    ) u_apb_i2c0 (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rstn          ),
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------        
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[4]   ),
        .o_prdata           ( w_s_prdata[4]   ),
        .o_pslverr          ( w_s_pslverr[4]  ),
        .io_scl             ( t_i2c0_scl      ),
        .io_sda             ( t_i2c0_sda      ),
        .o_irq              ( w_i2c0_irq      )
    );

    apb_i2c #(
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 5               ),
        .SCL_DIV            ( 125             ),
        .STRETCH_TO         ( 1024            ),
        .FIFO_DEPTH         ( 16              )
    ) u_apb_i2c1 (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rstn          ),
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------        
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[5]   ),
        .o_prdata           ( w_s_prdata[5]   ),
        .o_pslverr          ( w_s_pslverr[5]  ),
        .io_scl             ( t_i2c1_scl      ),
        .io_sda             ( t_i2c1_sda      ),
        .o_irq              ( w_i2c1_irq      )
    );

    apb_sdram
    #(
        .CLK_HZ             ( 25_000_000      ),
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 6               ))
    u_apb_sdram
    (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rstn          ),
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------        
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[6]   ),
        .o_prdata           ( w_s_prdata[6]   ),
        .o_pslverr          ( w_s_pslverr[6]  ),
        //-------------------------------------//----------------------------------------
        // SDRAM                 // Size & Descriptions
        //-------------------------------------//----------------------------------------        
        .o_sd_clk           ( o_sd_clk        ),
        .o_sd_cke   ( o_sd_cke        ),
        .o_sd_cs_n  ( o_sd_cs_n       ),
        .o_sd_ras_n ( o_sd_ras_n      ),
        .o_sd_cas_n         ( o_sd_cas_n      ),
        .o_sd_we_n          ( o_sd_we_n       ),
        .o_sd_ldqm          ( o_sd_ldqm       ),
        .o_sd_udqm          ( o_sd_udqm       ),
        .o_sd_bs            ( o_sd_bs         ),
        .o_sd_a             ( o_sd_a          ),
        .io_sd_dq           ( io_sd_dq        )
    );

endmodule : apb_peripherals
`default_nettype wire
