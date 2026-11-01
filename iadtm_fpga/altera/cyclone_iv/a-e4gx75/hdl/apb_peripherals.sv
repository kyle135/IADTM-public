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
    wire [2:0]             w_apb_slv_idx;
    wire [7:0]             w_apb_pselx;
    wire [7:0]             w_s_pready;
    wire [7:0]             w_s_pslverr;
    wire [D-1:0]           w_s_prdata [7:0];

    wire [9:0]             w_vga_r10;
    wire [9:0]             w_vga_g10;
    wire [9:0]             w_vga_b10;

    wire                   w_ps2_irq;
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
    apb_vga #(
        .D                  ( D               ),
        .A                  ( 24              ),
        .O                  ( 8               ),
        .I                  ( 0               ),
        .MAX_WIDTH          ( 320             ),
        .MAX_HEIGHT         ( 240             )
    ) u_apb_vga (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
        .i_paddr            ( i_apb_paddr[23:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[0]   ),
        .o_prdata           ( w_s_prdata[0]   ),
        .o_pslverr          ( w_s_pslverr[0]  ),
        .i_red              ( 10'd0           ),
        .i_green            ( 10'd0           ),
        .i_blue             ( 10'd0           ),
        .o_vga_r            ( w_vga_r10       ),
        .o_vga_g            ( w_vga_g10       ),
        .o_vga_b            ( w_vga_b10       ),
        .o_hsync            ( o_vga_hsync     ),
        .o_vsync            ( o_vga_vsync     ),
        .o_vga_sync         (                 ),
        .o_vga_blank        (                 ),
        .o_vga_clock        (                 )
    );

    apb_ps2_controller #(
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 1               )
    ) u_apb_ps2 (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[1]   ),
        .o_prdata           ( w_s_prdata[1]   ),
        .o_pslverr          ( w_s_pslverr[1]  ),
        .i_ps2_clk          ( i_ps2_clock     ),
        .i_ps2_data         ( i_ps2_data      ),
        .o_irq              ( w_ps2_irq       )
    );

    apb_uart #(
        .CLK_FREQ           ( 25_000_000      ),
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 2               )
    ) u_apb_uart (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
        .i_paddr            ( i_apb_paddr[7:0] ),
        .i_pprot            ( 3'b000          ),
        .i_pselx            ( w_apb_pselx     ),
        .i_penable          ( i_apb_penable   ),
        .i_pwrite           ( i_apb_pwrite    ),
        .i_pwdata           ( i_apb_pwdata    ),
        .i_pstrb            ( 4'hF            ),
        .o_pready           ( w_s_pready[2]   ),
        .o_prdata           ( w_s_prdata[2]   ),
        .o_pslverr          ( w_s_pslverr[2]  ),
        .o_txd              ( o_uart_txd      ),
        .i_rxd              ( i_uart_rxd      )
    );

    apb_i2c #(
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 3               ),
        .SCL_DIV            ( 125             ),
        .STRETCH_TO         ( 1024            ),
        .FIFO_DEPTH         ( 16              )
    ) u_apb_i2c0 (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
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
        .io_scl             ( t_i2c0_scl      ),
        .io_sda             ( t_i2c0_sda      ),
        .o_irq              ( w_i2c0_irq      )
    );

    apb_i2c #(
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 4               ),
        .SCL_DIV            ( 125             ),
        .STRETCH_TO         ( 1024            ),
        .FIFO_DEPTH         ( 16              )
    ) u_apb_i2c1 (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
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
        .io_scl             ( t_i2c1_scl      ),
        .io_sda             ( t_i2c1_sda      ),
        .o_irq              ( w_i2c1_irq      )
    );

    apb_sdram #(
        .CLK_HZ             ( 25_000_000      ),
        .D                  ( D               ),
        .A                  ( 8               ),
        .O                  ( 8               ),
        .I                  ( 5               )
    ) u_apb_sdram (
        .i_pclk             ( i_clk           ),
        .i_presetn          ( i_rst_n          ),
        .i_sdclk            ( i_clk           ), // SD_ASYNC=0: controller shares i_clk (single-clock)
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
        .i_mem_valid        ( 1'b0            ), // memory port unused (MEM_PORT=0)
        .o_mem_ready        (                 ),
        .i_mem_write        ( 1'b0            ),
        .i_mem_addr         ( 25'd0           ),
        .i_mem_wdata        ( 16'd0           ),
        .i_mem_wstrb        ( 2'b00           ),
        .o_mem_done         (                 ),
        .o_mem_rdata        (                 ),
        .o_sd_clk           ( o_sd_clk        ),
        .o_sd_cke           ( o_sd_cke        ),
        .o_sd_cs_n          ( o_sd_cs_n       ),
        .o_sd_ras_n         ( o_sd_ras_n      ),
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
