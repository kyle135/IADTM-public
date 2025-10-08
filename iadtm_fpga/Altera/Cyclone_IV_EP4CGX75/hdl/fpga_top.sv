


`timescale 1ns / 1ns
`default_nettype none   //To avoid bugs involving implicit nets

// .--------------------------------------.-----------------------------------------.
// | Development Board                    | ALTERA Cyclone IV GX Development Board
// | FPGA                                 | EP4CGX75CF23I7N
// | Logic elements (LEs)                 | 73,290
// | Embedded memory (Kbits)              |  4,158
// | Embedded 18x18 multipliers           |    198
// | General purpose PLLs                 |      4
// | Multipurpose PLLs                    |      4
// | Global clock networks                |     30
// | High-speed transceivers              |      8
// | Transceiver maximum data rate (Gbps) |      3.125
// | PCIe (PIPE) hard IP blocks           |      1
// | User I/O banks                       |     11
// | Maximum user I/O                     |    310
// '--------------------------------------'-----------------------------------------'

// The S5600 modules are documented

// detail;
////    RXPROC Module:
//       Receive RX packets from the host PCI-E, parse the memory read, memory write, storage read complete, and memory write complete sent by the host, and write the data of various packets to the corresponding data port, for details, please refer to the PCI-E protocol;
// RXPROC module:
// Receive RX packets from the host PCI-E, read the memory from the host, write the memory, store read complete, the
// memory write completes the parsing processing, and write the data of various packets to the corresponding data port,
// please refer to the PCI-E protocol in detail;
//
// CFGSPACE module: PCI-E configuration space content generation, including PCI-E configuration space ID number, bus
// number, device number generation, for packet generation, please refer to PCI-E protocol in detail;
// The S5600 modules are documented
//
//
// Board register definition:
// Memory base address 1 plus 0x4 interrupt service register
// D(0) - '1' indicates that an interruption has been generated;
// D(1) - '1' means that PCI interrupts are allowed;
// The user writes to the register when making a DMA transfer or external interrupt input into the "0x2" to allow PCI interruption to occur;
// When an interrupt occurs, the value of the register automatically changes to '0x3', resulting in a PCI interrupt.
// At the same time, after the interrupt service program receives the interrupt, read the value of the register first, if so "0x3" indicates an outage caused by the board (because PCI allows shared interrupts),
// The program writes 0x2, clearing the interrupt so that the program can do the service program in the interrupt.

// The memory base address 1 plus 0x8 DMA transmits the first address register
// D (31 to 0) 32-bit DMA transmits physical address
// When dMA delivery is performed, the program writes the DMA transfer first address to the register, in
// During DMA transmission, the register is automatically increased, with one word automatically increased for each transfer
// Add 4 until one transfer DMA operation is complete. The program should write to the transport first address
// Is a two-word boundary, and preferably a 4K byte boundary, when transmission efficiency is highest because
// Memory is bounded by 4K bytes, such as 0x1E34F000, 0x053D1000, and so on
//
// Memory-based address 1 plus 0xC DMA transfer size register
// D (31 to 23) should be written to the full "0"
// D (22 to 0) 23-bit DMA transfer size register, represented once
// The maximum DMA transfer is 2048K bytes, both the maximum write value is 0x80000, and the minimum depth of a DMA transfer is 512 bytes of internal FIFO, so the range of write values is:
// 0x200 to 0x200000, if interrupts are allowed to occur after the transfer is complete, they will occur break.
//
// The memory base address 1 plus 0x10 DMA command register
// Writing "0x100" means dMA write delivery, both card-to-memory transfer;
// Writing "0x1" indicates a DMA read operation, both memory-to-card transfer;
// Memory-based address 1 plus 0x48 LED light control register
// D0 to D1 bit valid Write registers only
// D0: High valid, LED1 on
// D1: High valid, LED2 is on
// DDR2_SDRAM
// SPI_FLASH :M25P128/ 128M BIT (Configure FPGA)

// BANK4, BANK5, BANK6        1.8V powered.
// BANK7                    VCCIO power supplies can be set to 3.3V, 2.5V, 1.8V, 1.5V. Shorted by pin J4 with a jump
// BANK8                    VCCIO power supplies can be set to 3.3V, 2.5V, 1.8V, 1.5V. Shorted by pin J3 with a jump

// The refclk assignment may need to be renamed to match design top level port name.
// May be desireable to move refclk assignment to a top level SDC file.
// create_clock -period "100 MHz" -name {refclk} {refclk}
// testin bits are either static or treated asynchronously, cut the paths.

// Ethernet Controller Adapters
// Purchase
// - https://www.aliexpress.com/item/3256802151002991.html?gatewayAdapt=4itemAdapt
// - https://www.aliexpress.com/item/2251832756259565.html?spm=a2g0o.order_list.0.0.21ef1802mqdUXc

module fpga_top (
    //---------------------------------------------//------+----------------------------------------------
    // Globals                                     // Description(s)
    //---------------------------------------------//------+----------------------------------------------
    input  wire        clk_25p00MHz_p,             // M21  |
    input  wire        clk_25p00MHz_n,             // AA12 |
    input  wire        clk_27p00MHz,               // J10  |
    //---------------------------------------------//------+----------------------------------------------
    // Ports: Keys                                 // Pin  | Description(s)
    //---------------------------------------------//------+----------------------------------------------
    input  wire        k2,                         //      | Active-Low button
    input  wire        k3,                         //      | Active-Low button
    //---------------------------------------------//------+----------------------------------------------
    // Board LED's                                 // Pin  | Description(s)
    //---------------------------------------------//------+----------------------------------------------
    output reg        led4,                       // AB3  | (Active-High)
    output reg        led5,                       // W4   | (Active-High)
    output reg        led6,                       // Y4   | (Active-High)
    output reg        led7,                       // AA4  | (Active-High)
    // //---------------------------------------------//------+----------------------------------------------
    // // Ethernet Controller PORT A                  // Pin  | Description(s)
    // //---------------------------------------------//------+----------------------------------------------
    // input  wire        eth_port_a_rst,             // C6   |
    // input  wire        eth_port_a_mdc,             // B6   | MDC is the management data clock reference for the serial management interface
    // inout  wire        eth_port_a_mdio,            // D4   | MDIO is the management data
    // input  wire        eth_port_a_rx_clk,          // C2   | GMII and MII Receive Clock.
    // input  wire        eth_port_a_rx_data_valid,   // C1   | GMII and MII Receive Data Valid. When RX_DV is asserted, data received on the  cable is decoded and presented on RXD[7:0] and RX_ER.
    // input  wire        eth_port_a_rx_data0,        // H8   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data1,        // G8   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data2,        // F8   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data3,        // E8   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data4,        // E6   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data5,        // D6   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data6,        // E5   | GMII and MII Receive Data.
    // input  wire        eth_port_a_rx_data7,        // D5   | GMII and MII Receive Data.
    // input  wire        eth_port_a_gtx_clk,         // B1   | GMII Transmit Clock
    // output wire        eth_port_a_tx_clk,          // A1   | MII Transmit Clock. (25.00MHz)
    // input  wire        eth_port_a_tx_enable,       // A2   | GMII and MII Transmit Enable.
    // output  wire       eth_port_a_tx_data0,        // A3   | GMII and MII Transmit Data (Bit 0)
    // output  wire       eth_port_a_tx_data1,        // F6   | GMII and MII Transmit Data (Bit 1)
    // output  wire       eth_port_a_tx_data2,        // G6   | GMII and MII Transmit Data (Bit 2)
    // output  wire       eth_port_a_tx_data3,        // C3   | GMII and MII Transmit Data (Bit 3)
    // output  wire       eth_port_a_tx_data4,        // C4   | GMII and MII Transmit Data (Bit 4)
    // output  wire       eth_port_a_tx_data5,        // B3   | GMII and MII Transmit Data (Bit 5)
    // output  wire       eth_port_a_tx_data6,        // B4   | GMII and MII Transmit Data (Bit 6)
    // output  wire       eth_port_a_tx_data7,        // C5   | GMII and MII Transmit Data (Bit 7)
    // //---------------------------------------------//------+--------------------------------------
    // // Ethernet Controller PORT B                  // Pin  | Description(s)
    // //---------------------------------------------//------+--------------------------------------
    // input  wire        eth_port_b_rst,             // K12  |
    // input  wire        eth_port_b_mdc,             // J12  |
    // inout  wire        eth_port_b_mdio,            // A17  | Media Dependent Interface.
    // input  wire        eth_port_b_gtx_clk,         // A12  | GMII Transmit Clock. GTX_CLK provides a 125 MHz clock reference for TX_EN, TX_ER, and TXD[7:0]. This clock can be stopped when the device is in 10/100BASE T modes, and also during Auto-Negotiation
    // input  wire        eth_port_b_rx_clk,          // B10  | GMII and MII Receive Clock.
    // input  wire        eth_port_b_rx_data_valid,   // A10  | GMII and MII Receive Data Valid.
    // input  wire        eth_port_b_rx_data0,        // B7   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data1,        // A8   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data2,        // C9   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data3,        // D9   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data4,        // D8   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data5,        // C8   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data6,        // D7   | GMII and MII Receive Data.
    // input  wire        eth_port_b_rx_data7,        // C7   | GMII and MII Receive Data.
    // input  wire        eth_port_b_tx_clk,          // A11  | MII Transmit Clock. (25.00MHz)
    // input  wire        eth_port_b_tx_enable,       // A13  | GMII and MII Transmit Enable.
    // output wire        eth_port_b_tx_data0,        // A14  | GMII and MII Transmit Data (Bit 0)
    // output wire        eth_port_b_tx_data1,        // A15  | GMII and MII Transmit Data (Bit 1)
    // output wire        eth_port_b_tx_data2,        // B15  | GMII and MII Transmit Data (Bit 2)
    // output wire        eth_port_b_tx_data3,        // C10  | GMII and MII Transmit Data (Bit 3)
    // output wire        eth_port_b_tx_data4,        // C11  | GMII and MII Transmit Data (Bit 4)
    // output wire        eth_port_b_tx_data5,        // C12  | GMII and MII Transmit Data (Bit 5)
    // output wire        eth_port_b_tx_data6,        // C13  | GMII and MII Transmit Data (Bit 6)
    // output wire        eth_port_b_tx_data7,        // A16  | GMII and MII Transmit Data (Bit 7)
    //---------------------------------------------//------+--------------------------------------
    // PCIE X4                                     // Pin  | Description(s)
    //---------------------------------------------//------+--------------------------------------
    input  wire        refclk,                     // M11  | (100.00MHz) PCI-E Reference Clock, LVDS+
    input  wire        refclk_n,                   // N11  | (100.00MHz) PCI-E Reference Clock, LVDS-
    input  wire        pcie_rst,                   // K10  |
    input  wire        pcie_rx_in0,                // Y2   |
    input  wire        pcie_rx_in1,                // 
    input  wire        pcie_rx_in2,                // 
    input  wire        pcie_rx_in3,                // 
    input  wire        pcie_rx_in0_n,              // 
    input  wire        pcie_rx_in1_n,              // 
    input  wire        pcie_rx_in2_n,              // 
    input  wire        pcie_rx_in3_n,              // 
    output wire        pcie_tx_out0,               // 
    output wire        pcie_tx_out1,               // 
    output wire        pcie_tx_out2,               // 
    output wire        pcie_tx_out3,               // 
    output wire        pcie_tx_out0_n,             // 
    output wire        pcie_tx_out1_n,             // 
    output wire        pcie_tx_out2_n,             // 
    output wire        pcie_tx_out3_n,             // 
    //---------------------------------------------//------------------------------------
    // Ports: DDR2_SODimm                          // Description(s)
    //---------------------------------------------//------------------------------------
    output wire [12:0] ddr2_addr,                  //
    output wire [ 1:0] ddr2_ba,                    //
    output wire        ddr2_cas_n,                 //
    output wire        ddr2_cke,                   //
    inout  wire        ddr2_clk,                   //
    inout  wire        ddr2_clk_n,                 //
    output wire        ddr2_cs_n,                  //
    output wire [ 7:0] ddr2_dm,                    //
    inout  wire [63:0] ddr2_dq,                    //
    inout  wire        ddr2_dqs,                   //
    output wire        ddr2_odt,                   //
    output wire        ddr2_ras_n,                 //
    output wire        ddr2_we_n                   //
);
//

    //----------------------------------------------//---------------------------------------------
    //
    //----------------------------------------------//---------------------------------------------
//    parameter PCIE_ADDR_WIDTH = 64;
//
//    parameter AXIL_DATA_WIDTH = 32;
//    parameter AXIL_STRB_WIDTH = (AXIL_DATA_WIDTH/8);
//    parameter AXIL_ADDR_WIDTH = 32;
//
//    parameter AXI_STRB_WIDTH = (AXI_DATA_WIDTH/8);
//    parameter AXI_ADDR_WIDTH = 32;
//    parameter AXI_ID_WIDTH = 8;
//
//    parameter DMA_TAG_WIDTH = 8;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // Global Signals                               //-----------------------------------
    wire        ddr2_phy_clock;                     // 100.00MHz
    wire        core_clk;                           // 125.00MHz (from PCIe)
    wire        ddr2_aux_full_rate_clk;             // 200.00MHz
    wire        ddr2_aux_half_rate_clk;             // 100.00MHz
    // Avalon Memory Mapped Interface               //-----------------------------------
    wire        avalon_mm_ready;                    // Indicates that the target is ready to accept a read or write request. An agent asserts waitrequest when unable to respond to a read or write request.
    wire [23:0] avalon_mm_address;                  // Byte address
    wire        avalon_mm_read;                     // Asserted to indicate a read transfer.
    wire [63:0] avalon_mm_read_data;                // The readdata driven from the agent to the host in response to a read transfer.
    wire        avalon_mm_read_data_valid;          // When asserted, indicates that the readdata signal contains valid data.
    wire        avalon_mm_size;                     // The burst size of the requested access, which is encoded as a binary number. The encoding is as follows:
                                                    // 000: 1 byte
                                                    // 001: 2 bytes
                                                    // 010: 4 bytes
                                                    // 011: 8 bytes
                                                    // 100: 16 bytes
                                                    // 101-111: reserved
    wire [ 7:0] avalon_mm_byteenable;               // Byte enable signal, which you use to mask off individual bytes during writes. A bit value of '1' indicates that the corresponding byte is valid.
    wire [63:0] avalon_mm_write_data;               // The writedata driven from the host to the agent in response to a write transfer.
    wire        avalon_mm_write;                    // Asserted to indicate a write transfer.
    wire        avalon_mm_burst;                    // Asserted for the first cycle of a burst to indicate when a burst transfer is starting
   // Avalon Streaming Interface                    //--------------------------------------
    wire        pcie_avalon_stream_rx_ready;        // Indicates that the application is ready to accept data. The  application deasserts this signal to throttle the data stream
    wire        pcie_avalon_stream_rx_valid;        // Clocks rx_st_data<n> into application.
    wire [63:0] pcie_avalon_stream_rx_data;         // Receive data bus
    wire        pcie_avalon_stream_rx_sop;          // When asserted with rx_st_valid<n>, indicates that this is the first cycle of the TLP
    wire        pcie_avalon_stream_rx_eop;          // When asserted with rx_st_valid<n>, indicates that this is the final cycle of the TLP.
    wire        pcie_avalon_stream_rx_err;          // Indicates that there is an uncorrectable
    wire        pcie_avalon_stream_tx_ready;        // Indicates that the application is ready to accept data. The  application deasserts this signal to throttle the data stream
    wire        pcie_avalon_stream_tx_valid;        // Clocks rx_st_data<n> into application.
    wire [63:0] pcie_avalon_stream_tx_data;         // Receive data bus
    wire        pcie_avalon_stream_tx_sop;          // When asserted with rx_st_valid<n>, indicates that this is the first cycle of the TLP
    wire        pcie_avalon_stream_tx_eop;          // When asserted with rx_st_valid<n>, indicates that this is the final cycle of the TLP.
    wire        pcie_avalon_stream_tx_err;          // Indicates that there is an uncorrecta
    //                                              //---------------------------------------------
    wire [ 7:0] eth_port_a_rx_data;                 //
    wire [ 7:0] eth_port_a_tx_data;                 //
    wire [ 7:0] eth_port_b_rx_data;                 //
    wire [ 7:0] eth_port_b_tx_data;                 //
    // PCI Express Interrupts for Endpointss        //---------------------------------------------
    wire        pcie_app_msi_req;                   // Application MSI request
    wire        pcie_app_msi_ack;                   // Application MSI acknowledge.
    wire [ 2:0] pcie_app_msi_tc;                    // Application MSI traffic class.
    wire [ 4:0] pcie_app_msi_num;                   // Application MSI offset number.
    wire [ 4:0] pcie_pex_msi_num;                   // Power management MSI number.
    wire        pcie_app_int_sts;                   // Controls legacy interrupts.
    wire        pcie_app_int_ack;                   //
    // Transceiver Control Signals                  //---------------------------------------------
    wire [ 4:0] pcie_reconfig_fromgxb;              //
    wire [ 3:0] pcie_reconfig_togxb;                //
    wire        pcie_reconfig_clk;                  //
    wire        pcie_cal_blk_clk;                   // The cal_blk_clk input signal is connected to the transceiver calibration block clock (cal_blk_clk) input.
    wire        pcie_fixedclk_serdes;               // 125.00MHz Free-Running Clock
    wire        pcie_busy_altgxb_reconfig;          //
    wire        pcie_pll_powerdown;                 //
    wire        pcie_gxb_powerdown;                 // The gxb_powerdown signal connects to the transceiver calibration block gxb_powerdown input.
    // Slow I/O
    reg         k2_r;
    reg         k3_r;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    //    assign eth_port_a_rx_data = {eth_port_a_rx_data7, eth_port_a_rx_data6, eth_port_a_rx_data5, eth_port_a_rx_data4, eth_port_a_rx_data3, eth_port_a_rx_data2, eth_port_a_rx_data1, eth_port_a_rx_data0};
    //    assign eth_port_a_tx_data = {eth_port_a_tx_data7, eth_port_a_tx_data6, eth_port_a_tx_data5, eth_port_a_tx_data4, eth_port_a_tx_data3, eth_port_a_tx_data2, eth_port_a_tx_data1, eth_port_a_tx_data0};
    //    assign eth_port_b_rx_data = {eth_port_b_rx_data7, eth_port_b_rx_data6, eth_port_b_rx_data5, eth_port_b_rx_data4, eth_port_b_rx_data3, eth_port_b_rx_data2, eth_port_b_rx_data1, eth_port_b_rx_data0};
    //    assign eth_port_b_tx_data = {eth_port_b_tx_data7, eth_port_b_tx_data6, eth_port_b_tx_data5, eth_port_b_tx_data4, eth_port_b_tx_data3, eth_port_b_tx_data2, eth_port_b_tx_data1, eth_port_b_tx_data0};


    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge core_clk) begin
        if (!k2) begin
            led4 <= 1'b1;
            led5 <= 1'b1;
            led6 <= 1'b1;
            led7 <= 1'b1;
        end
        else begin
            led4 <= 1'b0;
            led5 <= 1'b0;
            led6 <= 1'b0;
            led7 <= 1'b0;
        end
    end

    // Add debounce to buttons
    always @(posedge core_clk) begin
        k2_r <= k2;
        k3_r <= k3;
    end 
    //-----------------------------------------------------------------------------------


//    tcpip_hw ethernet_port_a    (
//        //-----------------------------------------------------//----------------------------------
//        //                                                     // Direction, Size & Description(s)
//        //-----------------------------------------------------//----------------------------------
//        .clk                    ( core_clk                  ), // [I][ 1]
//        .rst_n                  (                           ), // [I][ 1]
//        .gtx_clk                ( eth_port_a_gtx_clk        ), // [O][ 1]
//        //-----------------------------------------------------//----------------------------------
//        //                                                     // Direction, Size & Description(s)
//        //-----------------------------------------------------//----------------------------------
//        .mdc                    ( eth_port_a_mdc            ), // [O][ 1]
//        .mdio                   ( eth_port_a_mdio           ), // [B][ 1]
//        .phy_rst_n              (~eth_port_a_rst            ), // [O][ 1]
//        .is_link_up             (                           ), // [O][ 1]
//        //                                                     //
//        .rx_clk                 ( eth_port_a_rx_clk         ), // [I][ 1]
//        .rx_data                ( eth_port_a_rx_data        ), // [I][ 8]
//        .rx_data_valid          ( eth_port_a_rx_data_valid  ), // [I][ 1]
//        //                                                     //
//        .tx_clk                 ( eth_port_a_tx_clk         ), // [I][ 1]
//        .tx_data                ( eth_port_a_tx_data        ), // [O][ 8]
//        .tx_en                  ( eth_port_a_tx_enable      )  // [O][ 1]
//    );
//    //
//
//    tcpip_hw ethernet_port_b    (
//        //-----------------------------------------------------//----------------------------------
//        //                                                     // Direction, Size & Description(s)
//        //-----------------------------------------------------//----------------------------------
//        .clk                    ( core_clk                  ), // [I][ 1]
//        .rst_n                  (                           ), // [I][ 1]
//        .gtx_clk                ( eth_port_b_gtx_clk        ), // [O][ 1]
//        //-----------------------------------------------------//----------------------------------
//        //                                                     // Direction, Size & Description(s)
//        //-----------------------------------------------------//----------------------------------
//        .mdc                    ( eth_port_b_mdc            ), // [O][ 1]
//        .mdio                   ( eth_port_b_mdio           ), // [B][ 1]
//        .phy_rst_n              (~eth_port_b_rest           ), // [O][ 1]
//        .is_link_up             (                           ), // [O][ 1]
//        //                                                     //
//        .rx_clk                 ( eth_port_b_rx_clk         ), // [I][ 1]
//        .rx_data                ( eth_port_b_rx_data        ), // [I][ 8]
//        .rx_data_valid          ( eth_port_b_rx_data_valid  ), // [I][ 1]
//        //
//        .tx_clk                 ( eth_port_b_tx_clk         ), // [I][ 1]
//        .tx_data                ( eth_port_b_tx_data        ), // [O][ 8]
//        .tx_en                  ( eth_port_b_tx_enable      )  // [O][  1]
//    );

    // Our shipping default is a memory bar with a DDR2_667M_1G, 1G x 1024M bytes
    DDR2 u_ddr2_controller (
        //-----------------------------------------------------//----------------------------------
        // Globals                                             // Direction, Size & Description(s)
        //-----------------------------------------------------//----------------------------------
        .pll_ref_clk            ( clk_25p00MHz_p            ), // [I][ 1] 250.00MHz
        .global_reset_n         ( global_reset_n            ), // [I][ 1] Asynchronous reset input, active low
        .soft_reset_n           ( ddr2_soft_reset_n         ), // [I][ 1] Synchronous reset input, active low
        .phy_clk                ( ddr2_phy_clock            ), // [O][ 1] 
        .reset_phy_clk_n        ( ddr2_reset_phy_clk_n      ), // [O][ 1]
        .aux_full_rate_clk      ( ddr2_aux_full_rate_clk    ), // [O][ 1]
        .aux_half_rate_clk      ( ddr2_aux_half_rate_clk    ), // [O][ 1]
        .reset_request_n        ( ddr2_reset_request_n      ), // [O][ 1]
        //-----------------------------------------------------//----------------------------------
        // Avalon Memory Mappped                               // Direction, Size & Description(s)
        //-----------------------------------------------------//----------------------------------
        .local_ready            ( avalon_mm_ready           ), // [O][ 1] An agent asserts waitrequest when unable to respond to a read or write request.
        .local_address          ( avalon_mm_address         ), // [I][24] Byte address
        .local_be               ( avalon_mm_byteenable      ), // [I][ 2] Byte enable signal, which you use to mask off individual bytes during writes.
        .local_size             ( avalon_mm_size            ), // [I][ 3] The burst size of the requested access, which is encoded as a binary number.
        .local_burstbegin       ( avalon_mm_burst           ), // [I][ 1] Avalon-MM burst begin strobe, which indicates the beginning of an Avalon MM burst.
        // --- Read Interface                                  //-----------------------
        .local_read_req         ( avalon_mm_read            ), // [I][ 1] Asserted to indicate a read transfer. I
        .local_rdata            ( avalon_mm_read_data       ), // [O][16] The readdata driven from the agent to the host in response to a read transfer.
        .local_rdata_valid      ( avalon_mm_read_data_valid ), // [O][ 1] When asserted, indicates that the readdata signal contains valid data.
        // --- Write Interface                                 //---------------------
        .local_write_req        ( avalon_mm_write           ), // [I][ 1] Asserted to indicate a write transfer.
        .local_wdata            ( avalon_mm_write_data      ), // [I][16] Data for write transfers.
        // ---
        .local_init_done        ( ddr2_init_done            ), // [O][ 1] Memory initialization complete signal, which is asserted once the controller has completed its initialization of the memory
        .local_refresh_ack      (                           ), // [I][ 1] User controlled refresh request
        //-----------------------------------------------------//----------------------------------
        //                                                     // Direction, Size & Description(s)
        //-----------------------------------------------------//----------------------------------
        .csr_write_req          (                           ), // [I][ 1]
        .csr_read_req           (                           ), // [I][ 1]
        .csr_addr               (                           ), // [I][16]
        .csr_be                 (                           ), // [I][ 4]
        .csr_wdata              (                           ), // [I][32]
        .csr_burst_count        (                           ), // [I][ 1]
        .csr_beginbursttransfer (                           ), // [I][ 1]
        .csr_waitrequest        (                           ), // [O][ 1]
        .csr_rdata              (                           ), // [O][32]
        //-----------------------------------------------------//----------------------------------
        //                                                     // Direction, Size & Description(s)
        //-----------------------------------------------------//----------------------------------
        .mem_odt                ( ddr2_odt                   ), // [O][ 2] On-Die Termnination: Asserts on-die termination for DQ, DM, DQS, and DQS signals if enabled via the DDR2 SDRAM mode register
        .mem_cs_n               ( ddr2_cs_n                  ), // [O][ 2]
        .mem_cke                ( ddr2_cke                   ), // [O][ 2]
        .mem_addr               ( ddr2_addr                  ), // [O][14]
        .mem_ba                 ( ddr2_ba                    ), // [O][ 2] Selects internal SDRAM memory bank
        .mem_ras_n              ( ddr2_ras_n                 ), // [O][ 1]
        .mem_cas_n              ( ddr2_cas_n                 ), // [O][ 1]
        .mem_we_n               ( ddr2_we_n                  ), //
        .mem_dm                 ( ddr2_dm                    ), //
        .mem_clk                ( ddr2_clk                   ), // [B][ 2]
        .mem_clk_n              ( ddr2_clk_n                 ), // [B][ 2]
        .mem_dq                 ( ddr2_dq                    ), // [B][64]
        .mem_dqs                ( ddr2_dqs                   )  // [B][ 8]
    );
    //

//    // .------------.---------------.-----------------.-----------.--------------.
//    // | Link Width | Max Link Rate | Avalon-ST Width | core_clk  | core_clk_out |
//    // :------------+---------------+-----------------+-----------+--------------:
//    // | ×4         | Gen1          |  64             | 125.00MHz | 125.00MHz    |
//    // '------------'---------------'-----------------'-----------'--------------'
//    // We are using Figure B–2. IP Compiler for PCI Express with Descriptor Data Interface
//    // as our top-level diagram (May 21011 - IP Compiler for PCI Express User Guide).
//    PCIe u_pcie_x4
//    (   //---------------------------------------------------------//------------------------------
//        // Physical Clock Signals                                  // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .refclk                 ( refclk                        ), // [I][  1] 100.00MHz Reference clock for the IP core. It must be the frequency specified on the System Settings page accessible from the Parameter Settings tab using the parameter editor.
//        .pld_clk                ( core_clk                      ), // [I][  1] Clocks the application layer and part of the adapter. You must drive this clock from core_clk_out.
//        .core_clk_out           ( core_clk                      ), // [O][  1] 125.00MHz - This is a fixed frequency clock used by the data link and transaction layers
//        //---------------------------------------------------------//--------------------------------------
//        // 64-Bit Avalon-Streaming RX Port                         // Direction, Size & Description(s)
//        //---------------------------------------------------------//--------------------------------------
//        // Avalon Streaming Interface                              //--------------------------------------
//        .rx_st_ready0           ( pcie_avalon_stream_rx_ready   ), // [I][  1][ready] Indicates that the application is ready to accept data. The  application deasserts this signal to throttle the data stream
//        .rx_st_valid0           ( pcie_avalon_stream_rx_valid   ), // [O][  1][valid] Clocks rx_st_data<n> into application.
//        .rx_st_data0            ( pcie_avalon_stream_rx_data    ), // [O][ 64][data] Receive data bu  s
//        .rx_st_sop0             ( pcie_avalon_stream_rx_sop     ), // [O][  1][start of packet] When asserted with rx_st_valid<n>, indicates that this is the first cycle of the TLP
//        .rx_st_eop0             ( pcie_avalon_stream_rx_eop     ), // [O][  1][end of packet] When asserted with r    x_st_valid<n>, indicates that this is the final cycle of the TLP.
//        .rx_st_err0             ( pcie_avalon_stream_rx_err     ), // [O][  1][error] Indicates that there is an uncorrectable error correction coding (ECC) error in the core’s internal RX buffer of the associated VC.
//        // Side-Band                                               //---------------------------------------
//        .rx_st_be0              (                               ), // [O][  8] These are the byte enables corresponding to the transaction layer's rx_be.
//        .rx_st_mask0            ( pcie_avalon_stream_mask       ), // [I][  1] Application asserts this signal to tell the IP core to stop sending non-posted requests.
//        .rx_st_bardec0          (                               ), // [O][  8] The decoded BAR bits for the TLP
//        //---------------------------------------------------------//---------------------------------------
//        // 64-Bit Avalon-Streaming TX Port                         // Direction, Size & Description(s)
//        //---------------------------------------------------------//--------------------------------------
//        // Avalon Streaming Interface                              //
//        .tx_st_ready0           ( pcie_avalon_stream_tx_ready   ), // [O][  1] Indicates that the PCIe core is ready to accept data for transmission.
//        .tx_st_valid0           ( pcie_avalon_stream_tx_valid   ), // [I][  1] Clocks tx_st_data<n> into the core
//        .tx_st_data0            ( pcie_avalon_stream_tx_data    ), // [I][ 64] Data for transmission.Transmit data bus.
//        .tx_st_sop0             ( pcie_avalon_stream_tx_sop     ), // [I][   ] When asserted with tx_st_valid<n>, indicates first cycle of a TLP.
//        .tx_st_eop0             ( pcie_avalon_stream_tx_eop     ), // [I][  1] When asserted with tx_st_valid<n>, indicates final cycle of a TLP
//        .tx_st_err0             ( pcie_avalon_stream_tx_err     ), // [I][  1] Indicates an error on transmitted TLP.
//        .tx_fifo_full0          (                               ), // [O][  1] Indicates that the adapter TX FIFO is almost full.
//        .tx_fifo_empty0         (                               ), // [O][  1] Indicates that the adapter TX FIFO is almost full.
//        .tx_fifo_rdptr0         (                               ), // [O][  4] This is the read pointer for the adaptor TX FIFO.
//        .tx_fifo_wrptr0         (                               ), // [O][  4] This is the write pointer for the adaptor TX FIFO.
//        .tx_cred0               (                               ), // [O][ 36] This vector contains the available header and data credits for each type of TLP (completion, non-posted, and poste
//        //---------------------------------------------------------//------------------------------
//        // Reset and Training Signals                              // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        // .pcie_rstn               (                           ), // [I][ 1] pcie_rstn directly resets all sticky IP Compiler for PCI Express configuration registers.  (Asynchronous Reset)
//        // .local_rstn              (                           ), // [I][ 1] reset_n is the system-wide reset which resets all IP Compiler for PCI Express circuitry not affected by pcie_rstn. (Asynchronous Reset)
//        .suc_spd_neg            (                               ), // [O][  1]  Indicates successful speed negotiation to Gen2 when asserted.
//        .ltssm                  (                               ), // [O][  5] LTSSM state: The LTSSM state machine encoding defines the following states
//        .npor                   (                               ), // [I][  1] Power on reset. This signal is the asynchronous active-low power-on reset signal. T
//        .srst                   (                               ), // [I][  1] Synchronous datapath reset
//        .crst                   (                               ), // [I][  1] Synchronous configuration reset.
//        .l2_exit                (                               ), // [O][  1] L2 exit
//        .hotrst_exit            (                               ), // [O][  1] Hot reset exit. Asserted for 1 clock cycle when the LTSSM exits the hot reset state.
//        .dlup_exit              (                               ), // [O][  1] This signal is active for one pld_clk cycle when the IP core exits the DLCSM DLUP state.
//        .reset_status           (                               ), // [O][  1] Asserted when the IP core is in reset
//        .rc_pll_locked          (                               ), // [O][   ]
//        .rc_rx_digitalreset     (                               ), // [O][   ]
//        //---------------------------------------------------------//------------------------------
//        // ECC Error Signals                                       // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .derr_cor_ext_rcv0      (                               ), // [O][  2] Indicates a correctable error in the RX buffer for the corresponding virtual channel.
//        .derr_rpl               (                               ), // [O][  1] Indicates an uncorrectable error in the retry buffer.
//        .derr_cor_ext_rpl       (                               ), // [O][  1] Indicates a correctable error in the retry buffer.
//        .r2c_err0               (                               ), // [O][  1] Indicates an uncorrectable ECC error on VC0.
//        //---------------------------------------------------------//----------------------------------
//        // PCI Express Interrupts for Endpointss                   // Direction, Size & Description(s)
//        //---------------------------------------------------------//----------------------------------
//        .app_msi_req            ( pcie_app_msi_req              ), // [I][  1] Application MSI request
//        .app_msi_ack            ( pcie_app_msi_ack              ), // [O][  1] Application MSI acknowledge.
//        .app_msi_tc             ( pcie_app_msi_tc               ), // [I][  3] Application MSI traffic class.
//        .app_msi_num            ( pcie_app_msi_num              ), // [I][  5] Application MSI offset number.
//        .pex_msi_num            ( pcie_pex_msi_num              ), // [I][  5] Power management MSI number.
//        .app_int_sts            ( pcie_app_int_sts              ), // [I][  1] Controls legacy interrupts.
//        .app_int_ack            ( pcie_app_int_ack              ), // [O][  1] This signal is the acknowledge for app_int_sts.
//        //---------------------------------------------------------//------------------------------
//        // Power Management                                        // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .pme_to_cr              (                               ), // [I][  1]
//        .pme_to_sr              (                               ), // [O][  1]
//        .pm_event               (                               ), // [I][  1]
//        .pm_data                (                               ), // [I][  9]
//        .pm_auxpwr              (                               ), // [I][  1]
//        //---------------------------------------------------------//--------------------------------
//        // Completion Signals for the Avalon-ST Interface          // Direction, Size & Description(s)
//        //---------------------------------------------------------//-----------------------------
//        .cpl_err                (                               ), // [I][  7] Completion error. This signal reports completion errors to the configuration space.
//        .cpl_pending            (                               ), // [I][  1] Completion pending. The application layer must assert this signal when a master block is waiting for completion.
//        .ko_cpl_spc_vc0         (                               ), // [O][ 19]
//        //---------------------------------------------------------//------------------------------
//        // Transciever Control Signals                             // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .reconfig_fromgxb       ( pcie_reconfig_fromgxb         ), // [O][  4]
//        .reconfig_togxb         ( pcie_reconfig_togxb           ), // [I][  4]
//        .reconfig_clk           ( pcie_reconfig_clk             ), // [I][  1]
//        .cal_blk_clk            ( pcie_cal_blk_clk              ), // [I][  1] The cal_blk_clk input signal is connected to the transceiver calibration block clock (cal_blk_clk) input.
//        .fixedclk_serdes        ( pcie_fixedclk_serdes          ), // [I][  1] 125.00MHz Free-Running Clock
//        .busy_altgxb_reconfig   ( pcie_busy_altgxb_reconfig     ), // [I][  1]
//        .pll_powerdown          ( pcie_pll_powerdown            ), // [I][  1]
//        .gxb_powerdown          ( pcie_gxb_powerdown            ), // [I][  1] The gxb_powerdown signal connects to the transceiver calibration block gxb_powerdown input.
//        //---------------------------------------------------------//------------------------------
//        // Serial Interface Signals                                // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        //                                                         //------------------------------
//        .tx_out0                ( pcie_tx_out0                  ), // [O][  1]
//        .tx_out1                ( pcie_tx_out1                  ), // [O][  1]
//        .tx_out2                ( pcie_tx_out2                  ), // [O][  1]
//        .tx_out3                ( pcie_tx_out3                  ), // [O][  1]
//        //                                                         //------------------------------
//        .rx_in0                 ( pcie_rx_in0                   ), // [I][  1]
//        .rx_in1                 ( pcie_rx_in1                   ), // [I][  1]
//        .rx_in2                 ( pcie_rx_in2                   ), // [I][  1]
//        .rx_in3                 ( pcie_rx_in3                   ), // [I][  1]
//        //---------------------------------------------------------//------------------------------
//        // SIMULATION ONLY 8-Bit PIPE                              // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .pipe_mode              (                               ), // [I][  1]
//        .rate_ext               (                               ), // [O][  1]
//        .txdata0_ext            (                               ), // [O][ 16] Transmit data lane 0 (2 symbols on lane 0).
//        .txdata1_ext            (                               ), // [O][ 16] Transmit data lane 1 (2 symbols on lane 1).
//        .txdata2_ext            (                               ), // [O][ 16] Transmit data lane 2 (2 symbols on lane 2).
//        .txdata3_ext            (                               ), // [O][ 16] Transmit data lane 3 (2 symbols on lane 3).
//        .txdatak0_ext           (                               ), // [O][  2] Transmit data control 0 (2 symbols on lane 0).
//        .txdatak1_ext           (                               ), // [O][  2] Transmit data control 1 (2 symbols on lane 1).
//        .txdatak2_ext           (                               ), // [O][  2] Transmit data control 2 (2 symbols on lane 2).
//        .txdatak3_ext           (                               ), // [O][  2] Transmit data control 3 (2 symbols on lane 3).
//        .txdetectrx_ext         (                               ), // [O][  1]
//        .txelecidle0_ext        (                               ), // [O][  1] Transmit electrical idle 0. This signal forces the transmit output to electrical idle.
//        .txelecidle1_ext        (                               ), // [O][  1] Transmit electrical idle 1. This signal forces the transmit output to electrical idle.
//        .txelecidle2_ext        (                               ), // [O][  1] Transmit electrical idle 2. This signal forces the transmit output to electrical idle.
//        .txelecidle3_ext        (                               ), // [O][  1] Transmit electrical idle 3. This signal forces the transmit output to electrical idle.
//        .txcompl0_ext           (                               ), // [O][  1] Transmit compliance 0. This signal forces the running disparity to negative in compliance mode (negative COM character).
//        .txcompl1_ext           (                               ), // [O][  1] Transmit compliance 1. This signal forces the running disparity to negative in compliance mode (negative COM character).
//        .txcompl2_ext           (                               ), // [O][  1] Transmit compliance 2. This signal forces the running disparity to negative in compliance mode (negative COM character).
//        .txcompl3_ext           (                               ), // [O][  1] Transmit compliance 3. This signal forces the running disparity to negative in compliance mode (negative COM character).
//        .rxpolarity0_ext        (                               ), // [O][  2] Receive polarity 0. This signal instructs the PHY layer to do a polarity inversion on the 8B/10B receiver decoding block.
//        .rxpolarity1_ext        (                               ), // [O][  2] Receive polarity 1. This signal instructs the PHY layer to do a polarity inversion on the 8B/10B receiver decoding block.
//        .rxpolarity2_ext        (                               ), // [O][  2] Receive polarity 2. This signal instructs the PHY layer to do a polarity inversion on the 8B/10B receiver decoding block.
//        .rxpolarity3_ext        (                               ), // [O][  2] Receive polarity 3. This signal instructs the PHY layer to do a polarity inversion on the 8B/10B receiver decoding block.
//        .powerdown_ext          (                               ), // [O][  1] Power down <n>. This signal requests the PHY to change its power state to the specified state (P0, P0s, P1, or P2).
//        .rxdata0_ext            (                               ), // [I][  8]
//        .rxdata1_ext            (                               ), // [I][  8]
//        .rxdata2_ext            (                               ), // [I][  8]
//        .rxdata3_ext            (                               ), // [I][  8]
//        .rxdatak0_ext           (                               ), // [I][   ]
//        .rxdatak1_ext           (                               ), // [I][   ]
//        .rxdatak2_ext           (                               ), // [I][   ]
//        .rxdatak3_ext           (                               ), // [I][   ]
//        .rxvalid0_ext           (                               ), // [I][   ]
//        .rxvalid1_ext           (                               ), // [I][   ]
//        .rxvalid2_ext           (                               ), // [I][   ]
//        .rxvalid3_ext           (                               ), // [I][   ]
//        .phystatus_ext          (                               ), // [I][   ]
//        .rxelecidle0_ext        (                               ), // [I][   ]
//        .rxelecidle1_ext        (                               ), // [I][   ]
//        .rxelecidle2_ext        (                               ), // [I][   ]
//        .rxelecidle3_ext        (                               ), // [I][   ]
//        .rxstatus0_ext          (                               ), // [I][  2]
//        .rxstatus1_ext          (                               ), // [I][  2]
//        .rxstatus2_ext          (                               ), // [I][  2]
//        .rxstatus3_ext          (                               ), // [I][  2]
//        // Simulation Clock Signals                                //------------------------------
//        .pclk_in                (                               ), // [I][  1] 250.00MHz - This is used for simulation only, and is derived from the refclk. It is the PIPE interface clock used for PIPE mode simulation.
//        .clk250_out             (                               ), // [O][  1] This is used for simulation only. The testbench uses this to generate pclk_in.
//        .clk500_out             (                               ), // [O][  1] This is used for simulation only. The testbench uses this to generate pclk_in.
//        //---------------------------------------------------------//----------------------------
//        // Configuration                                           // Direction, Size & Description(s)
//        //---------------------------------------------------------//-----------------------------
//        .tl_cfg_add             (                               ), // [O][  5] Address of the register that has been updated. T
//        .tl_cfg_ctl             (                               ), // [O][ 32] The tl_cfg_ctl signal is multiplexed and contains the contents of the configuration space registers
//        .tl_cfg_ctl_wr          (                               ), // [O][  1] Write signal.
//        .tl_cfg_sts             (                               ), // [O][ 53] Configuration status bits. T
//        .tl_cfg_sts_wr          (                               ), // [O][  1] Write Signal
//        .hpg_ctrler             (                               ), // [I][  5] The hpg_ctrler signals are only available in root port mode !!(??)
//        //---------------------------------------------------------//------------------------------
//        // Local Management Interface (LMI)                        // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        // LMI writes log error descriptor information in the AER header log registers
//        .lmi_dout               (                               ), // [O][ 32] Data outputs
//        .lmi_rden               (                               ), // [I][  1] Read enable input
//        .lmi_wren               (                               ), // [I][  1] Write enable input
//        .lmi_ack                (                               ), // [O][  1] Write execution done/read data valid
//        .lmi_addr               (                               ), // [I][ 12]  Address inputs, [1:0] not use
//        .lmi_din                (                               ), // [I][ 33]
//        //---------------------------------------------------------//------------------------------
//        // Test Interface                                          // Direction, Size & Description(s)
//        //---------------------------------------------------------//------------------------------
//        .test_out               (                               ), // [O][  9] The test_out bus allows you to monitor the PIPE interface.
//        .test_in                (                               ), // [I][ 40] The test_in bus provides runtime control for specific IP core features.
//        .lane_act               (                               ), // [O][  3]
//        .rx_fifo_full0          (                               ), // [O][  1] Indicates that the adapter TX FIFO is almost full.
//        .rx_fifo_empty0         (                               )  // [O][  1] Indicates that the adapter TX FIFO is empty.
//    );
//    //


    
//
//  ////////////////////////////////////////////////////////////////////////////
//  // MODULE INSTANTIATIONS
//  ////////////////////////////////////////////////////////////////////////////
//  // This module provides the stable clocks, global reset and intensity modes.
//  //    It contains a PLL so that the clocks are stable
//  scu scu (
//      .clk_i            ( clk_i                    ), // The hardware clock on the board
//      .rstn_i             ( btnm_i                   ), //
//      .clk_100MHz_o       ( clk_100MHz               ), //
//      .clk_50MHz_o        ( clk_50MHz                ), //
//      .async_rst_100MHz_o ( reset_100MHz_b           ),
//      .async_rst_50MHz_o  ( reset_50MHz_b            ));// Global Reset
//
//  mips_sc_top mst         (
//      .clk_i              ( clk_50MHz                ), //
//      .reset_b_i          ( reset_50MHz_b                  ), // System reset
//      .stall_i            ( stall                    ), //
//      .memoryReadData_i   ( memoryReadData           ), //
//      .memoryAddress_o    ( memoryAddress            ), //
//      .memoryWrite_o      ( memoryWrite              ), //
//      .memoryRead_o       ( memoryRead               ), //
//      .memoryWriteData_o  ( memoryWriteData          ));//

//
//    // This module displays the data on the seven segment display. Primarily used to debug and observe values.
//    Seven_Segment_Display
//    #(.CLOCKFREQ          ( 50                        ), //
//        .DIGITS             ( 4                         )) //
//    ssd                                                   // ---------------------------
//    (.clk_i               ( clk_50MHz                 ), //
//        .data_i             ( memoryWriteData[15:0]     ), // Data to display
//        .dots_i             ( 4'h0                      ), // We disable dots
//        .an_o               ( an_o                      ), //
//        .ca_o               ( seg_o                     ));//

endmodule : fpga_top
