
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        top.sv
//  Module:      top
//  Description:
//      Top-level ASIC integration for the IADTM_1000 SoC. Instantiates the SRAM
//      memory interface and dual AXI-MM UART controllers. AXI crossbar connections
//      to the mips32_1x4 CPU complex are stub wires (tied to '0) pending Phase 3
//      RTL hardening.
//
//  Date:        2026-05-01
//---------------------------------------------------------------------------------------
`default_nettype none

module top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer SRAM_ADDRESS_WIDTH = 18,  // SRAM address bus width in bits
    parameter integer SRAM_DATA_WIDTH    = 16   // SRAM data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                          i_clk,           // System clock
    input  wire                          i_rstn,          // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // SRAM interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [SRAM_ADDRESS_WIDTH-1:0] o_sram_address,  // SRAM address bus
    inout  wire [SRAM_DATA_WIDTH   -1:0] t_sram_io,       // SRAM bidirectional data bus
    output wire                          o_sram_oe,       // SRAM output enable
    output wire                          o_sram_we,       // SRAM write enable
    output wire                          o_sram_ce,       // SRAM chip enable
    //------------------------------------------//---------------------------------------
    // UART0 interface                          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                          o_uart0_txd,     // UART0 transmit data
    input  wire                          i_uart0_rxd,     // UART0 receive data
    //------------------------------------------//---------------------------------------
    // UART1 interface                          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                          o_uart1_txd,     // UART1 transmit data
    input  wire                          i_uart1_rxd      // UART1 receive data
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int AXA =  32;       // AXI address bus width (matches axim_uart default)
    localparam int AXL =   8;       // AXI burst-length width
    localparam int AXS =   3;       // AXI burst-size width
    localparam int AXT =   2;       // AXI burst-type width
    localparam int AXD =  64;       // AXI data bus width
    localparam int AXB = AXD / 8;   // AXI byte-strobe width (derived)
    localparam int AXR =   2;       // AXI response width

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------

    // SRAM controller fabric-side stubs — TODO Phase 3: connect to AXI-MM crossbar
    wire [SRAM_ADDRESS_WIDTH-1:0] w_sram_addr_i;
    wire                          w_sram_we_i;
    wire [SRAM_DATA_WIDTH   -1:0] w_sram_data_i;
    wire                          w_sram_go_i;
    wire [SRAM_DATA_WIDTH   -1:0] w_sram_data_o;
    wire                          w_sram_addr_valid;
    wire                          w_sram_cntl_reg_en;
    wire                          w_sram_clk_o;
    wire                          w_sram_lbe;
    wire                          w_sram_ube;

    assign w_sram_addr_i = '0;
    assign w_sram_we_i   = 1'b0;
    assign w_sram_data_i = '0;
    assign w_sram_go_i   = 1'b0;

    // UART0 AXI-MM stub wires — TODO Phase 3: connect to AXI-MM crossbar
    wire [AXA-1:0] w_axim_uart0_awaddr;
    wire [AXL-1:0] w_axim_uart0_awlen;
    wire [AXS-1:0] w_axim_uart0_awsize;
    wire [AXT-1:0] w_axim_uart0_awburst;
    wire           w_axim_uart0_awvalid;
    wire           w_axim_uart0_awready;
    wire [AXD-1:0] w_axim_uart0_wdata;
    wire [AXB-1:0] w_axim_uart0_wstrb;
    wire           w_axim_uart0_wlast;
    wire           w_axim_uart0_wvalid;
    wire           w_axim_uart0_wready;
    wire [AXR-1:0] w_axim_uart0_bresp;
    wire           w_axim_uart0_bvalid;
    wire           w_axim_uart0_bready;
    wire [AXA-1:0] w_axim_uart0_araddr;
    wire [AXL-1:0] w_axim_uart0_arlen;
    wire [AXS-1:0] w_axim_uart0_arsize;
    wire [AXT-1:0] w_axim_uart0_arburst;
    wire           w_axim_uart0_arvalid;
    wire           w_axim_uart0_arready;
    wire [AXD-1:0] w_axim_uart0_rdata;
    wire [AXR-1:0] w_axim_uart0_rresp;
    wire           w_axim_uart0_rvalid;
    wire           w_axim_uart0_rlast;
    wire           w_axim_uart0_rready;

    assign w_axim_uart0_awaddr  = '0;
    assign w_axim_uart0_awlen   = '0;
    assign w_axim_uart0_awsize  = '0;
    assign w_axim_uart0_awburst = '0;
    assign w_axim_uart0_awvalid = 1'b0;
    assign w_axim_uart0_wdata   = '0;
    assign w_axim_uart0_wstrb   = '0;
    assign w_axim_uart0_wlast   = 1'b0;
    assign w_axim_uart0_wvalid  = 1'b0;
    assign w_axim_uart0_bready  = 1'b0;
    assign w_axim_uart0_araddr  = '0;
    assign w_axim_uart0_arlen   = '0;
    assign w_axim_uart0_arsize  = '0;
    assign w_axim_uart0_arburst = '0;
    assign w_axim_uart0_arvalid = 1'b0;
    assign w_axim_uart0_rready  = 1'b0;

    // UART1 AXI-MM stub wires — TODO Phase 3: connect to AXI-MM crossbar
    wire [AXA-1:0] w_axim_uart1_awaddr;
    wire [AXL-1:0] w_axim_uart1_awlen;
    wire [AXS-1:0] w_axim_uart1_awsize;
    wire [AXT-1:0] w_axim_uart1_awburst;
    wire           w_axim_uart1_awvalid;
    wire           w_axim_uart1_awready;
    wire [AXD-1:0] w_axim_uart1_wdata;
    wire [AXB-1:0] w_axim_uart1_wstrb;
    wire           w_axim_uart1_wlast;
    wire           w_axim_uart1_wvalid;
    wire           w_axim_uart1_wready;
    wire [AXR-1:0] w_axim_uart1_bresp;
    wire           w_axim_uart1_bvalid;
    wire           w_axim_uart1_bready;
    wire [AXA-1:0] w_axim_uart1_araddr;
    wire [AXL-1:0] w_axim_uart1_arlen;
    wire [AXS-1:0] w_axim_uart1_arsize;
    wire [AXT-1:0] w_axim_uart1_arburst;
    wire           w_axim_uart1_arvalid;
    wire           w_axim_uart1_arready;
    wire [AXD-1:0] w_axim_uart1_rdata;
    wire [AXR-1:0] w_axim_uart1_rresp;
    wire           w_axim_uart1_rvalid;
    wire           w_axim_uart1_rlast;
    wire           w_axim_uart1_rready;

    assign w_axim_uart1_awaddr  = '0;
    assign w_axim_uart1_awlen   = '0;
    assign w_axim_uart1_awsize  = '0;
    assign w_axim_uart1_awburst = '0;
    assign w_axim_uart1_awvalid = 1'b0;
    assign w_axim_uart1_wdata   = '0;
    assign w_axim_uart1_wstrb   = '0;
    assign w_axim_uart1_wlast   = 1'b0;
    assign w_axim_uart1_wvalid  = 1'b0;
    assign w_axim_uart1_bready  = 1'b0;
    assign w_axim_uart1_araddr  = '0;
    assign w_axim_uart1_arlen   = '0;
    assign w_axim_uart1_arsize  = '0;
    assign w_axim_uart1_arburst = '0;
    assign w_axim_uart1_arvalid = 1'b0;
    assign w_axim_uart1_rready  = 1'b0;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------

    sram_memory_interface
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_WIDTH         ( SRAM_ADDRESS_WIDTH ), // SRAM address bus width in bits
        .DATA_WIDTH         ( SRAM_DATA_WIDTH    )) // SRAM data bus width in bits
    u_sram_memory_interface_0
    (   //-----------------------------------------//------------------------------------
        // Clock                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .clk_i              ( i_clk              ), // [I][1]          System clock
        .clk_o              ( w_sram_clk_o       ), // [O][1]          Internal clock mirror
        //-----------------------------------------//------------------------------------
        // SRAM physical pins                      // Direction, width, description
        //-----------------------------------------//------------------------------------
        .addr_o             ( o_sram_address     ), // [O][ADDR_WIDTH] Address bus
        .data_io            ( t_sram_io          ), // [IO][DATA_WIDTH] Bidirectional data
        .output_enable_o    ( o_sram_oe          ), // [O][1]          Output enable
        .write_en_o         ( o_sram_we          ), // [O][1]          Write enable
        .chip_enable_o      ( o_sram_ce          ), // [O][1]          Chip enable
        .addr_valid_o       ( w_sram_addr_valid  ), // [O][1]          Address valid (unused)
        .cntl_reg_enable_o  ( w_sram_cntl_reg_en ), // [O][1]         Control reg enable (unused)
        .lower_byte_en_o    ( w_sram_lbe         ), // [O][1]          Lower byte enable (unused)
        .upper_byte_en_o    ( w_sram_ube         ), // [O][1]          Upper byte enable (unused)
        //-----------------------------------------//------------------------------------
        // Fabric-side stubs (TODO Phase 3: AXI)   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .wait_i             ( 1'b0               ), // [I][1]          No wait states
        .addr_i             ( w_sram_addr_i      ), // [I][ADDR_WIDTH] Write address stub
        .we_i               ( w_sram_we_i        ), // [I][1]          Write enable stub
        .data_i             ( w_sram_data_i      ), // [I][DATA_WIDTH] Write data stub
        .go_i               ( w_sram_go_i        ), // [I][1]          Transaction strobe stub
        .data_o             ( w_sram_data_o      )); // [O][DATA_WIDTH] Read data stub

    axim_uart
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_FREQ           ( 100000000          )) // 100 MHz system clock
    u_axim_uart_0
    (   //-----------------------------------------//------------------------------------
        // AXI global                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_clk         ( i_clk                   ), // [I][1]   System clock
        .s_axim_rstn        ( i_rstn                  ), // [I][1]   Active-low reset
        //-----------------------------------------//------------------------------------
        // AXI write address channel               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_awaddr      ( w_axim_uart0_awaddr     ), // [I][AXA] Write address stub
        .s_axim_awlen       ( w_axim_uart0_awlen      ), // [I][AXL] Burst length stub
        .s_axim_awsize      ( w_axim_uart0_awsize     ), // [I][AXS] Burst size stub
        .s_axim_awburst     ( w_axim_uart0_awburst    ), // [I][AXT] Burst type stub
        .s_axim_awvalid     ( w_axim_uart0_awvalid    ), // [I][1]   AW valid stub
        .s_axim_awready     ( w_axim_uart0_awready    ), // [O][1]   AW ready
        //-----------------------------------------//------------------------------------
        // AXI write data channel                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_wdata       ( w_axim_uart0_wdata      ), // [I][AXD] Write data stub
        .s_axim_wstrb       ( w_axim_uart0_wstrb      ), // [I][AXB] Write strobes stub
        .s_axim_wlast       ( w_axim_uart0_wlast      ), // [I][1]   Write last stub
        .s_axim_wvalid      ( w_axim_uart0_wvalid     ), // [I][1]   W valid stub
        .s_axim_wready      ( w_axim_uart0_wready     ), // [O][1]   W ready
        //-----------------------------------------//------------------------------------
        // AXI write response channel              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_bresp       ( w_axim_uart0_bresp      ), // [O][AXR] Write response
        .s_axim_bvalid      ( w_axim_uart0_bvalid     ), // [O][1]   B valid
        .s_axim_bready      ( w_axim_uart0_bready     ), // [I][1]   B ready stub
        //-----------------------------------------//------------------------------------
        // AXI read address channel                // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_araddr      ( w_axim_uart0_araddr     ), // [I][AXA] Read address stub
        .s_axim_arlen       ( w_axim_uart0_arlen      ), // [I][AXL] Burst length stub
        .s_axim_arsize      ( w_axim_uart0_arsize     ), // [I][AXS] Burst size stub
        .s_axim_arburst     ( w_axim_uart0_arburst    ), // [I][AXT] Burst type stub
        .s_axim_arvalid     ( w_axim_uart0_arvalid    ), // [I][1]   AR valid stub
        .s_axim_arready     ( w_axim_uart0_arready    ), // [O][1]   AR ready
        //-----------------------------------------//------------------------------------
        // AXI read data channel                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_rdata       ( w_axim_uart0_rdata      ), // [O][AXD] Read data
        .s_axim_rresp       ( w_axim_uart0_rresp      ), // [O][AXR] Read response
        .s_axim_rvalid      ( w_axim_uart0_rvalid     ), // [O][1]   R valid
        .s_axim_rlast       ( w_axim_uart0_rlast      ), // [O][1]   R last
        .s_axim_rready      ( w_axim_uart0_rready     ), // [I][1]   R ready stub
        //-----------------------------------------//------------------------------------
        // UART0 physical pins                     // Direction, width, description
        //-----------------------------------------//------------------------------------
        .TxD                ( o_uart0_txd             ), // [O][1]   UART0 transmit
        .RxD                ( i_uart0_rxd             )); // [I][1]   UART0 receive

    axim_uart
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_FREQ           ( 100000000          )) // 100 MHz system clock
    u_axim_uart_1
    (   //-----------------------------------------//------------------------------------
        // AXI global                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_clk         ( i_clk                   ), // [I][1]   System clock
        .s_axim_rstn        ( i_rstn                  ), // [I][1]   Active-low reset
        //-----------------------------------------//------------------------------------
        // AXI write address channel               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_awaddr      ( w_axim_uart1_awaddr     ), // [I][AXA] Write address stub
        .s_axim_awlen       ( w_axim_uart1_awlen      ), // [I][AXL] Burst length stub
        .s_axim_awsize      ( w_axim_uart1_awsize     ), // [I][AXS] Burst size stub
        .s_axim_awburst     ( w_axim_uart1_awburst    ), // [I][AXT] Burst type stub
        .s_axim_awvalid     ( w_axim_uart1_awvalid    ), // [I][1]   AW valid stub
        .s_axim_awready     ( w_axim_uart1_awready    ), // [O][1]   AW ready
        //-----------------------------------------//------------------------------------
        // AXI write data channel                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_wdata       ( w_axim_uart1_wdata      ), // [I][AXD] Write data stub
        .s_axim_wstrb       ( w_axim_uart1_wstrb      ), // [I][AXB] Write strobes stub
        .s_axim_wlast       ( w_axim_uart1_wlast      ), // [I][1]   Write last stub
        .s_axim_wvalid      ( w_axim_uart1_wvalid     ), // [I][1]   W valid stub
        .s_axim_wready      ( w_axim_uart1_wready     ), // [O][1]   W ready
        //-----------------------------------------//------------------------------------
        // AXI write response channel              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_bresp       ( w_axim_uart1_bresp      ), // [O][AXR] Write response
        .s_axim_bvalid      ( w_axim_uart1_bvalid     ), // [O][1]   B valid
        .s_axim_bready      ( w_axim_uart1_bready     ), // [I][1]   B ready stub
        //-----------------------------------------//------------------------------------
        // AXI read address channel                // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_araddr      ( w_axim_uart1_araddr     ), // [I][AXA] Read address stub
        .s_axim_arlen       ( w_axim_uart1_arlen      ), // [I][AXL] Burst length stub
        .s_axim_arsize      ( w_axim_uart1_arsize     ), // [I][AXS] Burst size stub
        .s_axim_arburst     ( w_axim_uart1_arburst    ), // [I][AXT] Burst type stub
        .s_axim_arvalid     ( w_axim_uart1_arvalid    ), // [I][1]   AR valid stub
        .s_axim_arready     ( w_axim_uart1_arready    ), // [O][1]   AR ready
        //-----------------------------------------//------------------------------------
        // AXI read data channel                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .s_axim_rdata       ( w_axim_uart1_rdata      ), // [O][AXD] Read data
        .s_axim_rresp       ( w_axim_uart1_rresp      ), // [O][AXR] Read response
        .s_axim_rvalid      ( w_axim_uart1_rvalid     ), // [O][1]   R valid
        .s_axim_rlast       ( w_axim_uart1_rlast      ), // [O][1]   R last
        .s_axim_rready      ( w_axim_uart1_rready     ), // [I][1]   R ready stub
        //-----------------------------------------//------------------------------------
        // UART1 physical pins                     // Direction, width, description
        //-----------------------------------------//------------------------------------
        .TxD                ( o_uart1_txd             ), // [O][1]   UART1 transmit
        .RxD                ( i_uart1_rxd             )); // [I][1]   UART1 receive

endmodule : top
`default_nettype wire
