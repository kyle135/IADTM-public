//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_peripherals.sv
//  Module:      apb_peripherals
//  Description:
//      APB peripheral cluster wrapper for the Cyclone IV fpga_top. Decodes 8 APB slots
//      (PADDR[8:6], 64 B each) behind a single response mux:
//        0 VGA, 2 UART, 3 apb_spi_nor (Pmod SF3 QSPI NOR, BIOS), 6 apb_sdram
//        (SDRAM #2 = J4 Tang PMOD, 64 MB dual-particle), 7 apb_sdcard (microSD disk).
//      Slots 1, 4, 5 are RESERVED (no peripheral); accesses to a reserved slot return
//      PSLVERR (terminated below so a stray access can never hang the bus).
//      SDRAM #1 (core-board bank 6, main memory) is NOT APB-mapped -- the dedicated
//      sdram_256m16_controller in fpga_top drives it on the CPU instruction/data path.
//      SDRAM #2 is also CPU main memory (0x0200_0000-0x05FF_FFFF): apb_sdram's memory port
//      (o_sd2_mem_*) carries fpga_top's halfword commands to the same controller as the
//      slot-6 register window.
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
    input  wire            i_clk,               // Peripheral / APB clock (25 MHz)
    input  wire            i_rst_n,              // Active-low asynchronous reset
    input  wire            i_clk_sdram,         // SDRAM #2 controller clock (50 MHz, async to i_clk)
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
    // UART                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_uart_rxd,          // UART RX pin
    output wire            o_uart_txd,          // UART TX pin
    //------------------------------------------//---------------------------------------
    // SPI-NOR flash (slot 3, Pmod SF3)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_flash_cs_n,        // SPI-NOR chip select (active-low)
    output wire            o_flash_sclk,        // SPI-NOR serial clock
    output wire [3:0]      o_flash_io,          // SPI-NOR DQ0..DQ3 out (DQ0 = MOSI)
    output wire [3:0]      o_flash_io_oe,       // SPI-NOR DQ0..DQ3 output enables
    input  wire [3:0]      i_flash_io,          // SPI-NOR DQ0..DQ3 in (DQ1 = MISO)
    //------------------------------------------//---------------------------------------
    // 12-bit VGA                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_vga_hsync,         // VGA HSync pin
    output wire            o_vga_vsync,         // VGA VSync pin
    output wire            o_vga_r,             // VGA red pin
    output wire            o_vga_g,             // VGA green pin
    output wire            o_vga_b,             // VGA blue pin
    //------------------------------------------//---------------------------------------
    // microSD "disk" (slot 7, 4-bit SD mode)   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_sd_card_clk,       // SD clock
    inout  wire            t_sd_card_cmd,       // SD command line (bidir)
    inout  wire [3:0]      t_sd_card_dat,       // SD data DAT[3:0] (bidir)
    input  wire            i_sd_card_cd,        // Card detect
    //------------------------------------------//---------------------------------------
    // SDRAM #2 (slot 6, J4 Tang PMOD, 64 MB dual-particle) // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_sd2_clk,           // SDRAM #2 clock  (CKE tied high on the Pmod)
    output wire            o_sd2_cs_n,          // SDRAM #2 chip select
    output wire            o_sd2_ras_n,         // SDRAM #2 RAS#
    output wire            o_sd2_cas_n,         // SDRAM #2 CAS#
    output wire            o_sd2_we_n,          // SDRAM #2 WE#
    output wire            o_sd2_ldqm,          // SDRAM #2 LDQM
    output wire            o_sd2_udqm,          // SDRAM #2 UDQM
    output wire [1:0]      o_sd2_bs,            // SDRAM #2 BA[1:0]
    output wire [12:0]     o_sd2_a,             // SDRAM #2 A[12:0]
    inout  wire [15:0]     io_sd2_dq,           // SDRAM #2 DQ[15:0]
    //------------------------------------------//---------------------------------------
    // SDRAM #2 memory port (CPU main memory)   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_sd2_mem_valid,     // Halfword command strobe (taken while o_sd2_mem_ready)
    output wire            o_sd2_mem_ready,     // Memory port idle
    input  wire            i_sd2_mem_write,     // 1 = write, 0 = read
    input  wire [24:0]     i_sd2_mem_addr,      // SDRAM #2 halfword address
    input  wire [15:0]     i_sd2_mem_wdata,     // Write data
    input  wire [1:0]      i_sd2_mem_wstrb,     // Byte enables for a write
    output wire            o_sd2_mem_done,      // 1-cycle pulse: command complete
    output wire [15:0]     o_sd2_mem_rdata,     // Read data, valid at o_sd2_mem_done
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_irq                // microSD transaction-complete IRQ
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

    wire                   w_sdcard_irq;
    wire                   w_sd2_cke_nc;        // SDRAM #2 CKE: unused (tied high on the Pmod)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (8'b0000_0001 << w_apb_slv_idx)
                                      : 8'b0000_0000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx];

    // Reserved slots 1, 4, 5 have no peripheral. Terminate them so a stray access returns
    // an error rather than hanging the bus.
    // (Slot 3 = apb_spi_nor; slots 0/2/6/7 = VGA/UART/SDRAM#2/microSD.)
    assign w_s_pready[1] = 1'b1;  assign w_s_prdata[1] = '0;  assign w_s_pslverr[1] = 1'b1;
    assign w_s_pready[4] = 1'b1;  assign w_s_prdata[4] = '0;  assign w_s_pslverr[4] = 1'b1;
    assign w_s_pready[5] = 1'b1;  assign w_s_prdata[5] = '0;  assign w_s_pslverr[5] = 1'b1;

    assign o_vga_r = w_vga_r10[9];
    assign o_vga_g = w_vga_g10[9];
    assign o_vga_b = w_vga_b10[9];
    assign o_irq   = w_sdcard_irq;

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
        .D              ( D                 ), // APB data width in bits
        .A              ( 24                ), // APB address width in bits (16 MB address space)
        .O              ( 8                 ), // APB read data width in bits
        .I              ( 0                 ), // APB interrupt width in bits (not used, tied to 0)
        .MAX_W          ( 320               ), // Maximum horizontal resolution supported by the VGA controller
        .MAX_H          ( 240               )) // Maximum vertical resolution supported by the VGA controller
    u_apb_vga                                  //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn      ( i_rst_n            ), // [ 1] Active-low asynchronous reset
        .i_paddr        ( i_apb_paddr[23:0] ), // [24] Byte address (16 MB address space)
        .i_pprot        ( 3'b000            ), // [ 3] APB protection (not used, tied to 0)
        .i_pselx        ( w_apb_pselx       ), // [ 8] APB slave select (one-hot from decoder)
        .i_penable      ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite       ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata       ( i_apb_pwdata      ), // [ D] APB write data
        .i_pstrb        ( 4'hF              ), // [ 4] APB write strobe (all bytes valid)
        .o_pready       ( w_s_pready[0]     ), // [ 1] APB ready
        .o_prdata       ( w_s_prdata[0]     ), // [ D] APB read data
        .o_pslverr      ( w_s_pslverr[0]    ), // [ 1] APB slave error
        .i_red          ( 10'd0             ), // [10] Red input
        .i_green        ( 10'd0             ), // [10] Green input
        .i_blue         ( 10'd0             ), // [10] Blue input
        .o_vga_r        ( w_vga_r10         ), // [10] Red output
        .o_vga_g        ( w_vga_g10         ), // [10] Green output
        .o_vga_b        ( w_vga_b10         ), // [10] Blue output
        .o_hsync        ( o_vga_hsync       ), // [ 1] Horizontal sync
        .o_vsync        ( o_vga_vsync       ), // [ 1] Vertical sync
        .o_vga_sync     (                   ), // [ 1] Composite sync output (not used, tied to 0)
        .o_vga_blank    (                   ), // [ 1] VGA blanking signal (not used, tied to 0)
        .o_vga_clock    (                   ));// [ 1] Pixel clock output (not used, tied to 0)

    apb_uart
    #(  //---------------------------------------//--------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//--------------------------------------
        .CLK_FREQ       ( 25_000_000        ), // APB clock (25 MHz); sets UART baud divisor (target 9600)
        .TX_HEARTBEAT   ( 1'b0              ), // no free-running TX ping: it sent a stray 'Z' (0x5A) every 2^24 cycles (BUG-051)
        .D              ( D                 ), //
        .A              ( 8                 ), //
        .O              ( 8                 ), //
        .I              ( 2                 )) //
    u_apb_uart                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      //
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), //
        .i_presetn      ( i_rst_n            ), //
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_paddr        ( i_apb_paddr[7:0]  ), // [8] 
        .i_pprot        ( 3'b000            ),
        .i_pselx        ( w_apb_pselx       ),
        .i_penable      ( i_apb_penable     ),
        .i_pwrite       ( i_apb_pwrite      ),
        .i_pwdata       ( i_apb_pwdata      ),
        .i_pstrb        ( 4'hF              ),
        .o_pready       ( w_s_pready[2]     ),
        .o_prdata       ( w_s_prdata[2]     ),
        .o_pslverr      ( w_s_pslverr[2]    ),
        .o_txd          ( o_uart_txd        ),
        .i_rxd          ( i_uart_rxd        ));

    // Slot 3 (0x1000_00C0) = apb_spi_nor: an APB SPI master (apb_spi) driving the Pmod SF3
    // QSPI NOR flash (BIOS / stage-0 firmware store). SC=8 command, SA=32 (4-byte address
    // -> full 32 MB), SD=32; SPI mode 0; 5 MHz SCLK = PCLK/4 (the spi_master divider needs
    // SCLK <= PCLK/4 so its half-period counter is >= 1 bit wide). Single-lane SPI out of
    // reset; the QSPI register (0x24) selects 1-1-4 / 1-4-4 reads, dummy clocks and a
    // held-CS burst. All four DQ lanes have output enables (DQ2/DQ3 = WP#/HOLD# driven high
    // except in quad phases).
    apb_spi
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .PCLK_IN_MHZ    ( 20                ), // APB clock (MHz)
        .SPI_CLK_IN_MHZ ( 5                 ), // target SCLK (MHz) = PCLK/4
        .SC             ( 8                 ), // command width (bits)
        .SA             ( 32                ), // address width (bits) -> 4-byte addressing
        .SD             ( 32                ), // data width (bits)
        .D              ( D                 ), //
        .A              ( 8                 ), //
        .O              ( 8                 ), //
        .I              ( 3                 ), // slot 3
        .CPOL           ( 0                 ), //
        .CPHA           ( 0                 ), //
        .NUM_CS         ( 1                 )) //
    u_apb_spi_nor                              //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_pclk         ( i_clk             ), //
        .i_presetn      ( i_rst_n            ), //
        .i_paddr        ( i_apb_paddr[7:0]  ), //
        .i_pprot        ( 3'b000            ), // [3]
        .i_pselx        ( w_apb_pselx       ), //
        .i_penable      ( i_apb_penable     ),
        .i_pwrite       ( i_apb_pwrite      ),
        .i_pwdata       ( i_apb_pwdata      ),
        .i_pstrb        ( 4'hF              ),
        .o_pready       ( w_s_pready[3]     ),
        .o_prdata       ( w_s_prdata[3]     ),
        .o_pslverr      ( w_s_pslverr[3]    ),
        .o_spi_cs       ( o_flash_cs_n      ), // [1] active-low CS
        .o_spi_sclk     ( o_flash_sclk      ),
        .o_spi_mosi     (                   ), // = o_flash_io[0]
        .i_spi_miso     ( i_flash_io[1]     ), // DQ1 = MISO in single-lane reads
        .o_spi_dir      (                   ), // full-duplex flash; unused
        .o_spi_io       ( o_flash_io        ), // [4] DQ0..DQ3 out
        .o_spi_io_oe    ( o_flash_io_oe     ), // [4] DQ0..DQ3 output enables
        .i_spi_io       ( i_flash_io        ), // [4] DQ0..DQ3 in
        .o_irq          (                   ));// stage-0 polls STATUS.busy; IRQ unused

    // Slot 6 (0x1000_0180) = SDRAM #2 (J4 TANG SDRAM V1.1, 64 MB: dual 256Mbit x16 dies, single CS0, no CKE) as an
    // APB register window driven by sdram_512m16_controller (COL=10, A9=die-select) for the full 64 MB
    // (ported from github.com/ZiyangYE/LicheeTang25k_SDRAM).
    apb_sdram
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .CLK_HZ         ( 50_000_000        ), // Controller clock = 50 MHz (i_clk_sdram); sets refresh/timing cycle counts
        .D              ( D                 ), // APB data width
        .A              ( 8                 ), // APB address width
        .O              ( 8                 ), // APB slave-select width
        .I              ( 6                 ), // Slave index (slot 6)
        .SD_512M16      ( 1'b1              ), // 512 Mbit dual-die engine (TANG SDRAM V1.1, 64 MB)
        .SD_ASYNC       ( 1'b1              ), // run the controller on i_sdclk (50 MHz) with a CDC
        .BURST_LEN      ( 8                 ), // SDRAM bursts of up to 8 words (CTRL.LEN_LOG2)
        .MEM_PORT       ( 1'b1              )) // halfword memory port: SDRAM #2 as CPU main memory (FEAT-012)
    u_apb_sdram                                //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] APB register-file clock (25 MHz)
        .i_presetn      ( i_rst_n            ), // [ 1] Active-low reset
        .i_sdclk        ( i_clk_sdram       ), // [ 1] SDRAM controller clock (50 MHz)
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_paddr        ( i_apb_paddr[7:0]  ), // [ 8] APB address
        .i_pprot        ( 3'b000            ), // [ 3] APB protection (unused)
        .i_pselx        ( w_apb_pselx       ), // [ 8] APB slave select (one-hot)
        .i_penable      ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite       ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata       ( i_apb_pwdata      ), // [ D] APB write data
        .i_pstrb        ( 4'hF              ), // [ 4] APB write strobe
        .o_pready       ( w_s_pready[6]     ), // [ 1] APB ready
        .o_prdata       ( w_s_prdata[6]     ), // [ D] APB read data
        .o_pslverr      ( w_s_pslverr[6]    ), // [ 1] APB slave error
        //-------------------------------------//----------------------------------------
        // Memory port (CPU main memory)       // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_mem_valid    ( i_sd2_mem_valid   ), // [ 1] Halfword command strobe
        .o_mem_ready    ( o_sd2_mem_ready   ), // [ 1] Port idle
        .i_mem_write    ( i_sd2_mem_write   ), // [ 1] Write (1) / read (0)
        .i_mem_addr     ( i_sd2_mem_addr    ), // [25] Halfword address
        .i_mem_wdata    ( i_sd2_mem_wdata   ), // [16] Write data
        .i_mem_wstrb    ( i_sd2_mem_wstrb   ), // [ 2] Byte enables
        .o_mem_done     ( o_sd2_mem_done    ), // [ 1] Command complete (pulse)
        .o_mem_rdata    ( o_sd2_mem_rdata   ), // [16] Read data
        //-------------------------------------//----------------------------------------
        // SDRAM #2 pins (J4 Tang PMOD)        // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_sd_clk       ( o_sd2_clk         ), // [ 1] clock
        .o_sd_cke       ( w_sd2_cke_nc      ), // [ 1] CKE (unused; Pmod ties high)
        .o_sd_cs_n      ( o_sd2_cs_n        ), // [ 1] chip select
        .o_sd_ras_n     ( o_sd2_ras_n       ), // [ 1] RAS#
        .o_sd_cas_n     ( o_sd2_cas_n       ), // [ 1] CAS#
        .o_sd_we_n      ( o_sd2_we_n        ), // [ 1] WE#
        .o_sd_ldqm      ( o_sd2_ldqm        ), // [ 1] LDQM
        .o_sd_udqm      ( o_sd2_udqm        ), // [ 1] UDQM
        .o_sd_bs        ( o_sd2_bs          ), // [ 2] BA[1:0]
        .o_sd_a         ( o_sd2_a           ), // [13] A[12:0]
        .io_sd_dq       ( io_sd2_dq         ));// [16] DQ[15:0]

    apb_sdcard
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( D                 ), // APB data width in bits
        .A              ( 8                 ), // APB address width in bits
        .O              ( 8                 ), // APB slave-select bus width (one-hot)
        .I              ( 7                 )) // Slave index in i_pselx (slot 7)
    u_apb_sdcard                               //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] Peripheral clock
        .i_presetn      ( i_rst_n            ), // [ 1] Active-low reset
        //-------------------------------------//----------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_paddr        ( i_apb_paddr[7:0]  ), // [ 8] APB address
        .i_pprot        ( 3'b000            ), // [ 3] APB protection (unused)
        .i_pselx        ( w_apb_pselx       ), // [ 8] APB slave select (one-hot)
        .i_penable      ( i_apb_penable     ), // [ 1] APB enable
        .i_pwrite       ( i_apb_pwrite      ), // [ 1] APB write enable
        .i_pwdata       ( i_apb_pwdata      ), // [ D] APB write data
        .i_pstrb        ( 4'hF              ), // [ 4] APB write strobe
        .o_pready       ( w_s_pready[7]     ), // [ 1] APB ready
        .o_prdata       ( w_s_prdata[7]     ), // [ D] APB read data
        .o_pslverr      ( w_s_pslverr[7]    ), // [ 1] APB slave error
        //-------------------------------------//----------------------------------------
        // microSD pads                        // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_sd_clk       ( o_sd_card_clk     ), // [ 1] SD clock
        .t_sd_cmd       ( t_sd_card_cmd     ), // [ 1] SD command (bidir)
        .t_sd_dat       ( t_sd_card_dat     ), // [ 4] SD data DAT[3:0] (bidir)
        .i_sd_cd        ( i_sd_card_cd      ), // [ 1] Card detect
        .o_irq          ( w_sdcard_irq      ));// [ 1] Transaction-complete interrupt

endmodule : apb_peripherals
`default_nettype wire
