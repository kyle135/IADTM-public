



// https://community.silabs.com/s/article/uart-parity-bit?language=en_US
// https://www.allaboutcircuits.com/technical-articles/back-to-basics-the-universal-asynchronous-receiver-transmitter-uart/
// https://www.circuitbasics.com/basics-uart-communication/
// https://www.electronicshub.org/rs232-protocol-basics/
// https://www.analog.com/en/resources/analog-dialogue/articles/uart-a-hardware-communication-protocol.html

// https://tldp.org/HOWTO/Serial-HOWTO.html


`default_nettype none
module axim_uart
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    parameter int         CLK_FREQ = 100000000,    // Clock frequency in Hz
    // AXI Memory Mapped Parameters          //------------------------------------------
    parameter int         AXI =  1,          // Read/Write User ID.
    parameter int         AXA = 32,          // Read/Write Address bus width in bits
    parameter int         AXL =  8,          // Read/Write Write length bus width in bits
    parameter int         AXS =  3,          // Read/Write Burst size bus width in bits
    parameter int         AXT =  2,          // Read/Write Burst type bus width in bits
    parameter int         AXP =  3,          // Read/Write Protection flags bus width in bits
    parameter int         AXC =  3,          // Read/Write Cache flags bus width in bits
    parameter int         AXD = 64,          // Read/Write Data bus width in bits
    parameter int         AXB = AXD/8,       // Write Byte strobe bus width in bits
    parameter int         AXR =  2           // Read/Write Response
)  (//---------------------------------------//------------------------------------------
    // AXI Memory Mapped Interface           // Descriptions
    //---------------------------------------//------------------------------------------
    // AXI Global Signals                   //-------------------------------------------
    input  wire           s_axim_clk,       //
    input  wire           s_axim_rstn,      //
    // AXI Write Address Channel            //-------------------------------------------
    input  wire [AXA-1:0] s_axim_awaddr,    // Write Address bus
    input  wire [AXL-1:0] s_axim_awlen,     // Write Burst length bus
    input  wire [AXS-1:0] s_axim_awsize,    // Write Burst size bus
    input  wire [AXT-1:0] s_axim_awburst,   // Write Burst type bus
    input  wire           s_axim_awvalid,   // Write address valid signal
    output reg            s_axim_awready,   // Ready for write address
    // AXI Write Data Channel               //-------------------------------------------
    input  wire [AXD-1:0] s_axim_wdata,     // Write data bus
    input  wire [AXB-1:0] s_axim_wstrb,     //
    input  wire           s_axim_wlast,     //
    input  wire           s_axim_wvalid,    //
    output reg            s_axim_wready,    //
    // AXI Write Response Channel           //-------------------------------------------
    output reg  [AXR-1:0] s_axim_bresp,     //
    output reg            s_axim_bvalid,    //
    input  wire           s_axim_bready,    // 
    // AXI Read Address Channel             //-------------------------------------------
    input  wire [AXA-1:0] s_axim_araddr,    // Read Address bus
    input  wire [AXL-1:0] s_axim_arlen,     // Read Burst length bus
    input  wire [AXS-1:0] s_axim_arsize,    // Read Burst size bus
    input  wire [AXT-1:0] s_axim_arburst,   // Read burst type
    input  wire           s_axim_arvalid,   // Read address is valid
    output reg            s_axim_arready,   // Ready for read address
    // AXI Read Data Channel                //-------------------------------------------
    output reg  [AXD-1:0] s_axim_rdata,     //
    output reg  [AXR-1:0] s_axim_rresp,     //
    output reg            s_axim_rvalid,    //
    output reg            s_axim_rlast,     //
    input  wire           s_axim_rready,    //
    //--------------------------------------//-----------------------------------------------
    // uart Signals                         // Descriptions
    //--------------------------------------//-----------------------------------------------
    output wire           TxD,              // Transmit data
    input  wire           RxD               // Receive data
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int D = 9; // Width of the data bus

    //-----------------------------------------------------------------------------------
    // Type defintions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        NO_PARITY = 2'b00,
        EVEN_PARITY = 2'b01,
        ODD_PARITY = 2'b10
    } parity_t;

    typedef enum logic [1:0] {
        ONE_STOP_BIT = 2'b00,
        TWO_STOP_BITS = 2'b01
    } stop_bits_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire         oversampling_mode;                 // 
    wire  [15:0] baud_rate;                         // The baud rate for uart communication
    wire  [ 1:0] stop_count;                        // The number of stop bits
    wire  [ 1:0] data_count;                        // The number of data bits
    wire         capture;                           // Capture signal for uart
    wire         transmit;                          // Transmit signal for uart
    wire         rx_clk;                            // Receive clock for uart
    wire         tx_clk;                            // Transmit clock for uart
    wire         clk_div;                           // Clock divider for uart
    wire         clk_en;                            // Clock enable for uart

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axim_uart_receiver
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .CLK_FREQ           ( CLK_FREQ           ), // Clock frequency in hertz
        .D                  ( D                  )) // Width of the data bus
    u_AXIM_UART_Receiver                            //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           //  Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( s_axim_clk         ), // [I][1] Clock Signal
        .rstn               ( s_axim_rstn        ), // [I][1] Reset (Active-Low)
        //------------------------------------------//-----------------------------------
        // Configuration and Status Signals         // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .oversampling_mode  ( oversampling_mode  ), // [I][1] Oversampling mode
        .baud_rate          ( baud_rate          ), // [I][16] Baud rate
        .stop_count         ( stop_count         ), // [I][1] Stop bit count
        .data_count         ( data_count         ), // [I][2] Data bit count
        .capture            ( capture            ), // [I][1] Capture signal
        .rx_clk             ( rx_clk             ), // [I][1] Receive clock
        //------------------------------------------//-----------------------------------
        // External uart Signals                    // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .RxD                ( RxD                ));// [I][1] Serial Receive Data

    axim_uart_transmitter
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .CLK_FREQ           ( CLK_FREQ           ), // Clock frequency in hertz
        .D                  ( D                  )) // Width of the data bus
    u_AXIM_UART_Transmitter                         //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           //  Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( s_axim_clk         ), // [I][1] Clock Signal
        .rstn               ( s_axim_rstn        ), // [I][1] Reset (Active-Low)
        //------------------------------------------//-----------------------------------
        // Configuration and Status Signals         // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .oversampling_mode  ( oversampling_mode  ), // [I][1] Oversampling mode
        .baud_rate          ( baud_rate          ), // [I][16] Baud rate
        .stop_count         ( stop_count         ), // [I][1] Stop bit count
        .data_count         ( data_count         ), // [I][2] Data bit count
        .transmit           ( transmit           ), // [I][1] Transmit signal
        .tx_clk             ( tx_clk             ), // [I][1] Receive clock
        //------------------------------------------//-----------------------------------
        // External uart Signals                    // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .TxD                ( TxD                ));// [O][1] Serial Transmit Data

    axim_uart_timing_generator
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_FREQ           ( CLK_FREQ          )) // Clock frequency in Hz
    u_AXIM_UART_TimingGenerator                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                ( s_axim_clk        ), // [I][1] Clock signal
        .rstn               ( s_axim_rstn       ), // [I][1] Active low reset
        //-----------------------------------------//------------------------------------
        // Configuration Signals                   // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .baud_rate          ( baud_rate         ), // [I][16] Baud rate for uart communication
        .oversampling_mode  ( oversampling_mode ), // [I][1] Oversampling mode (0: 16x, 1: 13x)
        //-----------------------------------------//------------------------------------
        // Timing Strobes and clocks               // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .tx_clk             ( tx_clk            ), // [O][1] Transmit clock signal
        .rx_clk             ( rx_clk            ), // [O][1] Receive clock signal
        .clk_en             ( clk_en            ));// [O][1] Clock enable signal

endmodule : axim_uart
`default_nettype wire
