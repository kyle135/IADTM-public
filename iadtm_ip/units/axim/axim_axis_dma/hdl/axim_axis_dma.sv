//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_axis_dma.sv
//  Module:      axim_axis_dma
//  Description:
//      This module implements a bridge between an AXI4 Memory-Mapped interface and an 
//      AXI-Stream interface for DMA-style burst reads. Memory data is read via AXI4 
//      burst transactions and buffered in an asynchronous FIFO before being streamed 
//      out via AXI-Stream. The module includes timing optimization buffers on both 
//      FIFO interfaces and provides handshake and status signals for DMA control. 
//      FIFO depth and AXI bus widths are parameterized.
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_axis_dma
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    // AXI Memory Mapped Parameters          //------------------------------------------
    parameter integer     AXI =  1,          // Read/Write User ID.
    parameter integer     AXA = 32,          // Read/Write Address bus width in bits
    parameter integer     AXL =  8,          // Read/Write Write length bus width in bits
    parameter integer     AXS =  3,          // Read/Write Burst size bus width in bits
    parameter integer     AXT =  2,          // Read/Write Burst type bus width in bits
    parameter integer     AXP =  3,          // Read/Write Protection flags bus width in bits
    parameter integer     AXC =  3,          // Read/Write Cache flags bus width in bits
    parameter integer     AXD = 64,          // Read/Write Data bus width in bits
    parameter integer     AXB = AXD/8,       // Write Byte strobe bus width in bits
    parameter integer     AXR =  2,          // Read/Write Response
    // Samples                               //------------------------------------------
    parameter integer     AXSAMPLE = 8192    // Number of elements in FIFO
)  (//---------------------------------------//------------------------------------------
    // AXI Memory Mapped Interface           // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           m_axim_clk,        // AXI Memory Mapped Clock
    input  wire           m_axim_rst_n,       // AXI Memory Mapped reset, active low
    // Control (AXI-MM domain)               //------------------------------------------
    input  wire [AXA-1:0] m_axim_read_addr,  // AXI Read address
    input  wire [AXL-1:0] m_axim_read_length,// AXI Read length
    input  wire           m_axim_read_start, // AXI Read start signal
    output reg            m_axim_read_busy,  // AXI Read busy signal
    output reg            m_axim_read_done,  // AXI Read done signal
    // AXI Read Address Channel              //------------------------------------------
    output reg  [AXA-1:0] m_axim_araddr,     // AXI Read address
    output reg  [AXL-1:0] m_axim_arlen,      // AXI Read length
    output reg  [AXS-1:0] m_axim_arsize,     // AXI Read burst size
    output reg  [AXT-1:0] m_axim_arburst,    // AXI Read burst type
    output reg            m_axim_arvalid,    // AXI Read address valid
    input  wire           m_axim_arready,    // AXI Read address ready
    // AXI Read Data Channel                 //------------------------------------------
    input  wire [AXD-1:0] m_axim_rdata,      // AXI Read data
    input  wire [AXR-1:0] m_axim_rresp,      // AXI Read response
    input  wire           m_axim_rlast,      // AXI Read last beat of data
    input  wire           m_axim_rvalid,     // AXI Read data valid
    output reg            m_axim_rready,     // AXI Read data ready
    //---------------------------------------//------------------------------------------
    // AXI Stream Interface                  // Descriptions
    //---------------------------------------//------------------------------------------
    // AXIS Clock Domain                     //------------------------------------------
    input  wire           m_axis_clk,        // AXI Stream Clock
    input  wire           m_axis_rst_n,       // AXI Stream reset, active low
    // AXI-Stream Output                     //------------------------------------------
    output wire [AXD-1:0] m_axis_tdata,      // AXI Stream data
    output wire           m_axis_tvalid,     // AXI Stream data valid
    input  wire           m_axis_tready      // AXI Stream data ready
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Response Parameters            //-------------------------------
    localparam [AXR-1:0] AXI_RESP_OKAY   = 2'b00;       // Normal response
    localparam [AXR-1:0] AXI_RESP_EXOKAY  = 2'b01;      // Exclusive OKAY response
    localparam [AXR-1:0] AXI_RESP_SLVERR  = 2'b10;      // Slave error response
    localparam [AXR-1:0] AXI_RESP_DECERR  = 2'b11;      // Decode error response
    // AXI Memory Mapped Burst Size Parameters          //-------------------------------
    localparam [AXS-1:0] AXI_SIZE_1BYTE = 3'b000;       // 1 byte
    localparam [AXS-1:0] AXI_SIZE_2BYTE = 3'b001;       // 2 bytes
    localparam [AXS-1:0] AXI_SIZE_4BYTE = 3'b010;       // 4 bytes
    localparam [AXS-1:0] AXI_SIZE_8BYTE = 3'b011;       // 8 bytes
    localparam [AXS-1:0] AXI_SIZE_16BYTE = 3'b100;      // 16 bytes
    localparam [AXS-1:0] AXI_SIZE_32BYTE = 3'b101;      // 32 bytes
    localparam [AXS-1:0] AXI_SIZE_64BYTE = 3'b110;      // 64 bytes
    localparam [AXS-1:0] AXI_SIZE_128BYTE = 3'b111;     // 128 bytes
    // AXI Memory Mapped Burst Type Parameters          //-------------------------------
    localparam [AXT-1:0] AXI_BURST_TYPE_FIXED = 2'b00;  // Fixed burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_INCR = 2'b01;   // Incrementing burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_WRAP = 2'b10;   // Wrapping burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_RSVD = 2'b11;   // Reserved burst type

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
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axim_fifo
    #(  //------------------------------------------//---------------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//---------------------------------------
        // AXI Memory Mapped Parameters             //---------------------------------------
        .AXI                ( AXI               ), // AXI User ID bus width in bits
        .AXA                ( AXA               ), // AXI address bus width in bits
        .AXL                ( AXL               ), // AXI length bus width in bits
        .AXS                ( AXS               ), // AXI burst size bus width in bits
        .AXT                ( AXT               ), // AXI burst type
        .AXP                ( AXP               ), // AXI protection
        .AXC                ( AXC               ), // AXI cache
        .AXD                ( AXD               ), // AXI data
        .AXB                ( AXB               ), // AXI byte
        .AXR                ( AXR               )) // AXI response
    u_AXIM_To_FIFO
    (   //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Interface             // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        // Global Signals                          //------------------------------------
        .m_axim_clk         ( m_axim_clk        ), // [I][1] AXI Memory Mapped Clock
        .m_axim_rst_n        ( m_axim_rst_n       ), // [I][1] AXI Memory Mapped reset, active low
        // AXI Read Control/Status Signals         //------------------------------------
        .m_axim_read_addr   ( m_axim_read_addr  ), // [I][D] AXI Read address
        .m_axim_read_length ( m_axim_read_length), // [I][L] AXI Read length
        .m_axim_read_start  ( m_axim_read_start ), // [][1] AXI Read start
        .m_axim_read_busy   ( m_axim_read_busy  ), // [O][1] AXI Read busy
        .m_axim_read_done   ( m_axim_read_done  ), // [O][1] AXI Read done
        .m_axim_read_resp   (                   ), // [O][R] First error RRESP (not brought out)
        // AXI Read Address Channel                //------------------------------------
        .m_axim_araddr      ( m_axim_araddr     ), // [O][A] AXI Read address
        .m_axim_arlen       ( m_axim_arlen      ), // [O][L] AXI Read length
        .m_axim_arsize      ( m_axim_arsize     ), // [O][S] AXI Read burst size
        .m_axim_arburst     ( m_axim_arburst    ), // [O][T] AXI Read burst type
        .m_axim_arvalid     ( m_axim_arvalid    ), // [O][1] AXI Read address valid
        .m_axim_arready     ( m_axim_arready    ), // [I][1] AXI Read address ready
        // AXI Read Data/Response Channel          //------------------------------------
        .m_axim_rdata       ( m_axim_rdata      ), // [I][D] AXI Read data
        .m_axim_rresp       ( m_axim_rresp      ), // [I][R] AXI Read response
        .m_axim_rlast       ( m_axim_rlast      ), // [I][1] AXI Read last
        .m_axim_rvalid      ( m_axim_rvalid     ), // [I][1] AXI Read valid
        .m_axim_rready      ( m_axim_rready     ), // [O][1] AXI Read ready
        //-----------------------------------------//------------------------------------
        // FIFO Interface                          // Direction, size and descriptions
        //-------------------------//------------------------------------
        .fifo_wena          ( in_fifo_wena         ), // [O][1] FIFO Write enable
        .fifo_wdata         ( in_fifo_wdata        ), // [O][D] FIFO Write data
        .fifo_full          ( in_fifo_full         ));// [I][1] FIFO Full signal

    // FIFO write buffer stages removed: the original FIFO_Write_Buffer
    // helper module is gone. Per the author's own note on the buffer
    // stages, "Feel free to remove the buffer stages if you want to
    // optimize for area." This sacrifices timing margin on the FIFO
    // write path; reintroduce a small pipeline if P&R reports timing
    // fails on these nets.
    assign out_fifo_wena  = in_fifo_wena;
    assign out_fifo_wdata = in_fifo_wdata;
    assign in_fifo_full   = out_fifo_full;

    fifo_asynchronous
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( AXD               ), // FIFO data bus width in bits
        .N              ( AXSAMPLE          )) // FIFO depth in elements
    u_fifo_asynchronous                        //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // FIFO Write Interface                // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .i_wclk         ( m_axim_clk        ), // [I][1] AXI Stream clock
        .i_wrst_n       ( m_axim_rst_n       ), // [I][1] AXI Stream reset (active low)
        .i_wena         ( out_fifo_wena     ), // [I][1] FIFO write enable signal
        .i_wdat         ( out_fifo_wdata    ), // [I][D] FIFO write data
        .o_full         ( out_fifo_full     ), // [O][1] FIFO full signal
        //-------------------------------------//----------------------------------------
        // FIFO Read Interface                 // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .i_rclk         ( m_axis_clk        ), // [I][1] AXI Memory Mapped clock
        .i_rrst_n       ( m_axis_rst_n       ), // [I][1] AXI Memory Mapped reset (active low)
        .i_rena         ( in_fifo_rena      ), // [I][1] FIFO read enable signal
        .o_rdat         ( in_fifo_rdata     ), // [O][D] FIFO read data
        .o_empty        ( in_fifo_empty     ));// [O][1] FIFO empty signal

    // Read-ahead. fifo_to_axis needs a first-word-fall-through FIFO: the data is valid
    // whenever the FIFO is not empty, and a read enable consumes it. fifo_asynchronous
    // registers its read data, which arrives the clock after the read enable, so
    // connecting them directly sent every word one beat late (the first one X). This
    // stage keeps the next word in the FIFO's read register: rd_held marks it unread
    // by fifo_to_axis, and a new read is issued when nothing is held or the held word
    // is being consumed. The register keeps its value while no read is issued.
    reg rd_held;
    assign in_fifo_rena   = ~in_fifo_empty & (~rd_held | out_fifo_rena);
    assign out_fifo_rdata = in_fifo_rdata;
    assign out_fifo_empty = ~rd_held;

    always @(posedge m_axis_clk or negedge m_axis_rst_n) begin : READ_AHEAD
        if (!m_axis_rst_n)
            rd_held <= 1'b0;
        else if (in_fifo_rena)
            rd_held <= 1'b1;
        else if (out_fifo_rena)
            rd_held <= 1'b0;
    end : READ_AHEAD

    fifo_to_axis
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions 
        //-------------------------------------//----------------------------------------
        .AXD            ( AXD               )) // AXI Stream Data bus width in bits
    u_FIFO_To_AXIS                             //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( m_axis_clk       ), // [I][1] AXI Stream clock
        .rst_n            ( m_axis_rst_n      ), // [I][1] AXI Stream reset (active low)    
        //-------------------------------------//----------------------------------------
        // FIFO Interface                      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .fifo_rena       ( out_fifo_rena    ), // [O][1] FIFO read enable signal
        .fifo_rdata      ( out_fifo_rdata   ), // [I][D] FIFO read data
        .fifo_empty      ( out_fifo_empty   ), // [I][1] FIFO empty signal
        //-------------------------------------//----------------------------------------
        // AXI Stream Interface                // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .axis_tready     ( m_axis_tready    ), // [I][1] AXI Stream ready
        .axis_tvalid     ( m_axis_tvalid    ), // [O][1] AXI Stream valid
        .axis_tdata      ( m_axis_tdata     ));// [O][D] AXI Stream data        

endmodule : axim_axis_dma
`default_nettype wire


