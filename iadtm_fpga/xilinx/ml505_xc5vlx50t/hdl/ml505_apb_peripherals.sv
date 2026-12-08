//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_apb_peripherals.sv
//  Module:      ml505_apb_peripherals
//  Description:
//      The ML505's APB peripheral cluster behind a single APB response mux, decoded
//      on paddr[8:6] (0x40 per slot) the same way the Cyclone IV boards'
//      apb_peripherals.sv does. The CPU reaches it at physical 0x1000_0000 (kseg1
//      0xB000_0000), and the PCIe host through BAR0:
//        slot 0  0x000  apb_uart            RS232 #1
//        slot 1  0x040  apb_uart            RS232 #2
//        slot 2  0x080  apb_i2c             IIC EEPROM bus
//        slot 3  0x0C0  ml505_apb_mailbox   16 words, also on the JTAG debug register
//        slot 4  0x100  ml505_apb_lcd       16 x 2 character LCD
//        slot 5  0x140  apb_ps2_controller  PS/2 port 2 (keyboard)
//        slot 6  0x180  ml505_apb_mailbox   16 more words (DDR2 results), also on JTAG
//        slot 7         unused: read 0, PSLVERR
//
//  Date:        2026-09-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_apb_peripherals
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D        = 32,            // APB data width in bits
    parameter integer CLK_FREQ = 100_000_000    // APB clock frequency (matches i_clk)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // Peripheral clock
    input  wire         i_rst_n,                // Active-low reset, synchronous to i_clk
    //------------------------------------------//---------------------------------------
    // APB slave-facing interface               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_apb_psel,             // APB select from the sequencer
    input  wire         i_apb_penable,          // APB enable from the sequencer
    input  wire         i_apb_pwrite,           // APB write direction
    input  wire [8:0]   i_apb_paddr,            // APB address (slot[8:6] + register[5:0])
    input  wire [D-1:0] i_apb_pwdata,           // APB write data
    output wire [D-1:0] o_apb_prdata,           // APB read data muxed from slots
    output wire         o_apb_pready,           // APB ready muxed from slots
    output wire         o_apb_pslverr,          // APB error muxed from slots
    //------------------------------------------//---------------------------------------
    // External peripheral pins                 // Descriptions
    //------------------------------------------//---------------------------------------
    // slot 0: apb_uart (RS232 #1)              //---------------------------------------
    output wire          o_uart0_txd,           // UART0 transmit data
    input  wire          i_uart0_rxd,           // UART0 receive data
    // slot 1: apb_uart (RS232 #2)              //---------------------------------------
    output wire          o_uart1_txd,           // UART1 transmit data
    input  wire          i_uart1_rxd,           // UART1 receive data
    // slot 2: apb_i2c (IIC EEPROM bus)          //---------------------------------------
    inout  wire          t_i2c_scl,             // I2C serial clock
    inout  wire          t_i2c_sda,             // I2C serial data
    // slot 3: ml505_apb_mailbox                //---------------------------------------
    output wire [511:0]  o_mailbox,             // Mailbox words, for the JTAG debug register
    output wire [511:0]  o_mailbox2,            // Slot 6 mailbox words, likewise
    // slot 4: ml505_apb_lcd                     //---------------------------------------
    output wire [3:0]    o_lcd_db,              // LCD DB7-DB4
    output wire          o_lcd_rs,              // LCD register select
    output wire          o_lcd_rw,              // LCD read/write
    output wire          o_lcd_e,               // LCD enable
    // slot 5: apb_ps2_controller               //---------------------------------------
    input  wire          i_ps2_clk,             // PS/2 keyboard clock
    input  wire          i_ps2_data             // PS/2 keyboard data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire [ 2:0] w_apb_slv_idx;                  // Slot index decoded from address
    wire [ 7:0] w_apb_pselx;                    // Per-slot select (one-hot)
    wire [ 7:0] w_s_pready;                     // Per-slot ready
    wire [ 7:0] w_s_pslverr;                    // Per-slot error
    wire [D-1:0] w_s_prdata [7:0];              // Per-slot read data
    wire         w_i2c_irq;                     // apb_i2c IRQ (unused, sunk)
    wire         w_ps2_irq;                     // apb_ps2_controller IRQ (unused, sunk)
    wire         w_unused;                      // Sinks the unused IRQs

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (8'b0000_0001 << w_apb_slv_idx) : 8'b0000_0000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx];

    assign w_s_pready[7]  = 1'b1;
    assign w_s_prdata[7]  = {D{1'b0}};
    assign w_s_pslverr[7] = 1'b1;

    assign w_unused = &{1'b0, w_i2c_irq, w_ps2_irq};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    apb_uart
    #(  //---------------------------------//--------------------------------------------
        .CLK_FREQ   ( CLK_FREQ          ),
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 8                 ),
        .I          ( 0                 ))
    u_apb_uart0                            //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[0]     ),
        .o_prdata   ( w_s_prdata[0]     ),
        .o_pslverr  ( w_s_pslverr[0]    ),
        .o_txd      ( o_uart0_txd       ),
        .i_rxd      ( i_uart0_rxd       ));

    apb_uart
    #(  //---------------------------------//--------------------------------------------
        .CLK_FREQ   ( CLK_FREQ          ),
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 8                 ),
        .I          ( 1                 ))
    u_apb_uart1                            //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[1]     ),
        .o_prdata   ( w_s_prdata[1]     ),
        .o_pslverr  ( w_s_pslverr[1]    ),
        .o_txd      ( o_uart1_txd       ),
        .i_rxd      ( i_uart1_rxd       ));

    apb_i2c
    #(  //---------------------------------//--------------------------------------------
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 8                 ),
        .I          ( 2                 ),
        .SCL_DIV    ( CLK_FREQ / 400_000), // ~400 kHz fast-mode SCL
        .STRETCH_TO ( 1024              ),
        .FIFO_DEPTH ( 16                ))
    u_apb_i2c                              //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[2]     ),
        .o_prdata   ( w_s_prdata[2]     ),
        .o_pslverr  ( w_s_pslverr[2]    ),
        .io_scl     ( t_i2c_scl         ),
        .io_sda     ( t_i2c_sda         ),
        .o_irq      ( w_i2c_irq         ));

    ml505_apb_mailbox
    #(  .O          ( 8                 ),
        .I          ( 3                 ))
    u_mailbox
    (   .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n           ),
        .i_paddr    ( i_apb_paddr[5:0]  ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .o_pready   ( w_s_pready[3]     ),
        .o_prdata   ( w_s_prdata[3]     ),
        .o_pslverr  ( w_s_pslverr[3]    ),
        .o_words    ( o_mailbox         ));

    ml505_apb_mailbox
    #(  .O          ( 8                 ),
        .I          ( 6                 ))
    u_mailbox2
    (   .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n           ),
        .i_paddr    ( i_apb_paddr[5:0]  ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .o_pready   ( w_s_pready[6]     ),
        .o_prdata   ( w_s_prdata[6]     ),
        .o_pslverr  ( w_s_pslverr[6]    ),
        .o_words    ( o_mailbox2        ));

    ml505_apb_lcd
    #(  .CLK_FREQ   ( CLK_FREQ          ),
        .O          ( 8                 ),
        .I          ( 4                 ))
    u_lcd
    (   .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n           ),
        .i_paddr    ( i_apb_paddr[5:0]  ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .o_pready   ( w_s_pready[4]     ),
        .o_prdata   ( w_s_prdata[4]     ),
        .o_pslverr  ( w_s_pslverr[4]    ),
        .o_lcd_db   ( o_lcd_db          ),
        .o_lcd_rs   ( o_lcd_rs          ),
        .o_lcd_rw   ( o_lcd_rw          ),
        .o_lcd_e    ( o_lcd_e           ));

    apb_ps2_controller
    #(  .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 8                 ),
        .I          ( 5                 ))
    u_ps2
    (   .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n           ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[5]     ),
        .o_prdata   ( w_s_prdata[5]     ),
        .o_pslverr  ( w_s_pslverr[5]    ),
        .i_ps2_clk  ( i_ps2_clk         ),
        .i_ps2_data ( i_ps2_data        ),
        .o_irq      ( w_ps2_irq         ));

endmodule : ml505_apb_peripherals
`default_nettype wire
