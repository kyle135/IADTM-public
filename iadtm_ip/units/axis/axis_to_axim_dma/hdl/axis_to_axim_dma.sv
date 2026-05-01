//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axis_to_axim_dma.sv
//  Module:      axis_to_axim_dma
//  Description:
//      This module implements a bridge between an AXI-Stream source and an AXI4 Memory-
//      Mapped interface for DMA-style burst writes. Incoming AXI-Stream data is buffered
//      in an asynchronous FIFO and written to memory via AXI4 burst transactions. The
//      module manages AXI4 address, data, and response channels, and provides handshake
//      and status signals for DMA control. FIFO depth and AXI bus widths are parameterized.

//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axis_to_axim_dma
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    // AXI Memory Mapped Parameters             //---------------------------------------
    parameter integer      AXI =  1,            // Read/Write User ID.
    parameter integer      AXA = 32,            // Read/Write Address bus width in bits
    parameter integer      AXL =  8,            // Read/Write Write length bus width in bits
    parameter integer      AXS =  3,            // Read/Write Burst size bus width in bits
    parameter integer      AXT =  2,            // Read/Write Burst type bus width in bits
    parameter integer      AXP =  3,            // Read/Write Protection flags bus width in bits
    parameter integer      AXC =  3,            // Read/Write Cache flags bus width in bits
    parameter integer      AXD = 64,            // Read/Write Data bus width in bits
    parameter integer      AXB = AXD/8,         // Write Byte strobe bus width in bits
    parameter integer      AXR =  2,            // Read/Write Response
    // Asynchronous FIFO Parameters             //---------------------------------------
    parameter integer      AXSAMPLE = 8192      // Number of samples in chirp
)  (//------------------------------------------//---------------------------------------
    // AXI Stream Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           s_axis_clk,           // AXI Stream clock
    input  wire           s_axis_rstn,          // AXI Stream reset (active-low)
    input  wire [AXD-1:0] s_axis_tdata,         // AXI Stream data
    input  wire           s_axis_tvalid,        // AXI Stream valid signal
    output wire           s_axis_tready,        // AXI Stream ready signal
    //------------------------------------------//-----------------------------------------
    // AXI Memory Mapped Interface              // Descriptions
    //------------------------------------------//-----------------------------------------
    // AXI Global Signals                       //-----------------------------------------
    input  wire           m_axim_clk,           // AXI Memory-Mapped clock
    input  wire           m_axim_rstn,          // AXI Memory-Mapped reset (active-low)
    // Control (AXI-MM domain)                  //-----------------------------------------
    input  wire [   31:0] m_axim_write_addr,    // DMA Base address for write operations
    input  wire           m_axim_write_start,   // DMA Start write operation signal
    input  wire [AXL-1:0] m_axim_write_length,  // DMA Length of write burst in beats
    output reg            m_axim_write_busy,    // DMA Write operation in progress signal
    output reg            m_axim_write_done,    // DMA Write operation completion signal
    // AXI Write Address Channel                //-----------------------------------------
    output reg  [AXA-1:0] m_axim_awaddr,        // AXI Memory Mapped Write address
    output reg  [AXL-1:0] m_axim_awlen,         // AXI Memory Mapped Write burst length
    output reg  [AXS-1:0] m_axim_awsize,        // AXI Memory Mapped Write burst size
    output reg  [AXT-1:0] m_axim_awburst,       // AXI Memory Mapped Write burst type
    output reg            m_axim_awvalid,       // AXI Memory Mapped Write address is valid
    input  wire           m_axim_awready,       // AXI Memory Mapped Ready for write address
    // AXI Write Data Channel                   //-----------------------------------------
    input  wire           m_axim_wready,        // AXI Memory Mapped Ready for write data
    output reg            m_axim_wvalid,        // AXI Memory Mapped Write data is valid
    output reg            m_axim_wlast,         // AXI Memory Mapped Last write in burst
    output reg  [AXD-1:0] m_axim_wdata,         // AXI Memory Mapped Write data
    output reg  [AXB-1:0] m_axim_wstrb,         // AXI Memory Mapped Write byte strobes
    // AXI Write Response Channel               //-----------------------------------------
    input  wire [AXR-1:0] m_axim_bresp,         // AXI Memory Mapped Write response
    input  wire           m_axim_bvalid,        // AXI Memory Mapped Write response valid
    output reg            m_axim_bready         // AXI Memory Mapped Ready for write response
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
    // AXI Memory Mapped Interface to FIFO Interface Buffer signals
    wire           in_fifo_rena;        // Output FIFO read enable (to upstream FIFO)
    wire [AXD-1:0] in_fifo_rdata;       // Input FIFO read data (from upstream FIFO)
    wire           in_fifo_empty;       // Input FIFO empty signal (from upstream FIFO)
    wire           out_fifo_rena;       // Input FIFO read enable (from downstream)
    wire [AXD-1:0] out_fifo_rdata;      // Output FIFO read data (buffered)
    wire           out_fifo_empty;      // Output FIFO empty signal (buffered)
    // AXI Stream Interface to FIFO Interface Buffer signals
    wire           in_fifo_wena;        // Input FIFO write enable
    wire [AXD-1:0] in_fifo_wdata;       // Input FIFO write data
    wire           in_fifo_full;        // Output FIFO full signal (buffered)
    wire           out_fifo_wena;       // Output FIFO write enable (buffered)
    wire [AXD-1:0] out_fifo_wdata;      // Output FIFO write data (buffered)
    wire           out_fifo_full;       // Input FIFO full signal from downstream  

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axis_to_fifo
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AXD                ( AXD               )) // AXI Stream Data bus width in bits
    u_AXIS_To_FIFO                                 //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // AXI Stream Interface                    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .axis_clk           ( s_axis_clk        ), // [I][1] AXI Stream clock
        .axis_rstn          ( s_axis_rstn       ), // [I][1] AXI Stream reset (active low)
        .axis_tready        ( s_axis_tready     ), // [O][1] AXI Stream ready),
        .axis_tvalid        ( s_axis_tvalid     ), // [I][1] AXI Stream valid
        .axis_tdata         ( s_axis_tdata      ), // [I][D] AXI Stream data
        //-----------------------------------------//------------------------------------
        // FIFO Interface                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .fifo_full          ( in_fifo_full         ), // [I][1] FIFO full signal
        .fifo_wdata         ( in_fifo_wdata        ), // [I][D] FIFO write data
        .fifo_wena          ( in_fifo_wena         ));// [O][1] FIFO write enable signal

    // NOTE: Timing is crap on this part. So, I put in buffer stages to help with 
    // timing. Feel free to remove the buffer stages if you want to optimize for area and
    // avoid meeting timing. Cheers
    FIFO_Write_Buffer
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .AXD            ( 64                ), // Data bus width in bits
        .BUFFER_DEPTH   ( 2                 )) // Buffer depth (1 = single stage, 2 = double stage, etc.)
    u_FIFO_Write_Buffer                        //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Clock and Reset                     // Descriptions
        //-------------------------------------//---------------------------------------
        .clk            ( s_axis_clk        ), // [I][1] Clock signal
        .rstn           ( s_axis_rstn       ), // [I][1] Reset signal (active-low)
        //-------------------------------------//---------------------------------------
        // Input FIFO Write Interface          // Descriptions
        //-------------------------------------//---------------------------------------
        .in_fifo_wena   ( in_fifo_wena      ), // [I][1] write enable
        .in_fifo_wdata  ( in_fifo_wdata     ), // [I][D] write data
        .in_fifo_full   ( in_fifo_full      ), // [I][1] full signal (buffered)
        //-------------------------------------//---------------------------------------
        // Output FIFO Write Interface         // Descriptions
        //-------------------------------------//---------------------------------------
        .out_fifo_wena  ( out_fifo_wena     ), // [O][1] write enable (buffered)
        .out_fifo_wdata ( out_fifo_wdata    ), // [O][D] write data (buffered)
        .out_fifo_full  ( out_fifo_full     ));// [O][1] full signal (buffered)

    // AsynchronousFIFO_Xilinx_8192_64
    AsynchronousFIFO
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( AXD               ), // FIFO data bus width in bits
        .N                  ( AXSAMPLE          )) // FIFO depth in elements
    u_AsynchronousFIFO                             //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // FIFO Write Interface                    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .wclk               ( s_axis_clk        ), // [I][1] AXI Stream clock
        .wrstn              ( s_axis_rstn       ), // [I][1] AXI Stream reset (active low)
        .wena               ( out_fifo_wena         ), // [O][1] FIFO write enable signal
        .wdat               ( out_fifo_wdata        ), // [I][D] FIFO write data
        .full               ( out_fifo_full         ), // [I][1] FIFO full signal
        //-----------------------------------------//------------------------------------
        // FIFO Read Interface                     // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .rclk               ( m_axim_clk        ), // [I][1] AXI Memory Mapped clock
        .rrstn              ( m_axim_rstn       ), // [I][1] AXI Memory Mapped reset (active low)
        .rena               ( in_fifo_rena         ), // [I][1] FIFO read enable signal
        .rdat               ( in_fifo_rdata        ), // [O][D] FIFO read data
        .empty              ( in_fifo_empty        ));// [O][1] FIFO empty signal

    // NOTE: Timing is crap on this part. So, I put in buffer stages to help with 
    // timing. Feel free to remove the buffer stages if you want to optimize for area and
    // avoid meeting timing. Cheers
    FIFO_Read_Buffer
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .AXD            ( 64                  ), // Data bus width in bits
        .BUFFER_DEPTH   (  2                 )) // Buffer depth (1 = single stage, 2 = double stage, etc.)
    u_FIFO_Read_Buffer                         //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Clock and Reset                     // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .clk            ( m_axim_clk        ), // [I][1] Clock signal
        .rstn           ( m_axim_rstn       ), // [I][1] Reset signal (active-low)
        //-------------------------------------//---------------------------------------
        // Input FIFO Read Interface           // Direction, size and descriptions
        //-------------------------------------//---------------------------------------
        .in_fifo_rena   ( in_fifo_rena      ), // [O][1] Read enable (to upstream FIFO)
        .in_fifo_rdata  ( in_fifo_rdata     ), // [O][D] FIFO read data (from upstream FIFO)
        .in_fifo_empty  ( in_fifo_empty     ), // [O][1] FIFO empty signal (from upstream FIFO)
        //-------------------------------------//---------------------------------------
        // Output FIFO Read Interface          // Direction, size and descriptions
        //-------------------------------------//---------------------------------------
        .out_fifo_rena  ( out_fifo_rena     ), // [I][1] FIFO read enable (from downstream)
        .out_fifo_rdata ( out_fifo_rdata    ), // [I][D] FIFO read data (buffered)
        .out_fifo_empty ( out_fifo_empty    ));// [I][1] FIFO empty signal (buffered)

    fifo_to_axim 
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .AXI                ( AXI                ), // Read/Write User ID.
        .AXA                ( AXA                ), // Read/Write Address bus width in bits
        .AXL                ( AXL                ), // Read/Write Write length bus width in bits
        .AXS                ( AXS                ), // Read/Write Burst size bus width in bits
        .AXT                ( AXT                ), // Read/Write Burst type bus width in bits
        .AXP                ( AXP                ), // Read/Write Protection flags bus width in bits
        .AXC                ( AXC                ), // Read/Write Cache flags bus width in bits
        .AXD                ( AXD                ), // Read/Write Data bus width in bits
        .AXB                ( AXB                ), // Write Byte strobe bus width in bits
        .AXR                ( AXR                )) // Read/Write Response bus width in bits
    u_FIFO_To_AXIM                                  //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( m_axim_clk         ), // [I][1] AXI Memory Mapped clock
        .rstn               ( m_axim_rstn        ), // [
        //------------------------------------------//-----------------------------------
        // FIFO Read Interface                      // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .fifo_rena          ( out_fifo_rena      ), // [O][1] FIFO Read enable
        .fifo_rdata         ( out_fifo_rdata     ), // [I][D] FIFO Read data
        .fifo_empty         ( out_fifo_empty     ), // [I][1] FIFO empty signal
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Interface              // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Control Signals        //-----------------------------------
        .m_axim_write_addr  ( m_axim_write_addr  ), // [I][A] DMA Base address for write operations
        .m_axim_write_length( m_axim_write_length), // [I][L] DMA Write length
        .m_axim_write_start ( m_axim_write_start ), // [I][1] DMA Write start signal
        .m_axim_write_busy  ( m_axim_write_busy  ), // [O][1] DMA Write busy signal
        .m_axim_write_done  ( m_axim_write_done  ), // [O][1] DMA Write done signal
        //------------------------------------------//-----------------------------------
        // AXI Write Address Channel                // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .m_axim_awaddr      ( m_axim_awaddr      ), // [O][A] AXI Memory Mapped Write address
        .m_axim_awlen       ( m_axim_awlen       ), // [O][L] AXI Memory Mapped Write burst length
        .m_axim_awsize      ( m_axim_awsize      ), // [O][S] AXI Memory Mapped Write burst size
        .m_axim_awburst     ( m_axim_awburst     ), // [O][T] AXI Memory Mapped Write burst type
        .m_axim_awvalid     ( m_axim_awvalid     ), // [O][1] AXI Memory Mapped Write address is valid
        .m_axim_awready     ( m_axim_awready     ), // [I][1] AXI Memory Mapped Ready for write address
        .m_axim_wready      ( m_axim_wready      ), // [I][1] AXI Memory Mapped Ready for write data
        //------------------------------------------//-----------------------------------
        // AXI Write Data Channel                   // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .m_axim_wvalid      ( m_axim_wvalid      ), // [O][1] AXI Memory Mapped Write data is valid
        .m_axim_wlast       ( m_axim_wlast       ), // [O][1] AXI Memory Mapped Last write in burst
        .m_axim_wdata       ( m_axim_wdata       ), // [O][D] AXI Memory Mapped Write data
        .m_axim_wstrb       ( m_axim_wstrb       ), // [O][B] AXI Memory Mapped Write byte strobes
        .m_axim_bresp       ( m_axim_bresp       ), // [I][R] AXI Memory Mapped Write response
        .m_axim_bvalid      ( m_axim_bvalid      ), // [I][1] AXI Memory Mapped Write response valid
        .m_axim_bready      ( m_axim_bready      ));// [O][1] AXI Memory Mapped Ready for write response

endmodule : axis_to_axim_dma
`default_nettype wire
