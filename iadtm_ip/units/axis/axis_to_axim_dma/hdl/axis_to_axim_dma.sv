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
//
//      USE_TLAST = 1 makes the transfer TLAST-aware: s_axis_tlast travels through the FIFO
//      with its beat, a burst ends normally when TLAST arrives on its final beat, and a
//      TLAST before the final beat terminates the burst early (the rest of the AXI burst
//      is sent with write strobes cleared). m_axim_write_beats and m_axim_write_tlast
//      report the outcome. See axis_dma_write_engine for the details.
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
    parameter integer      AXSAMPLE = 8192,     // Number of samples in chirp
    // TLAST handling                           //---------------------------------------
    parameter integer      USE_TLAST = 0        // 1 = TLAST-aware completion and early termination
)  (//------------------------------------------//---------------------------------------
    // AXI Stream Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           s_axis_clk,           // AXI Stream clock
    input  wire           s_axis_rst_n,         // AXI Stream reset (active-low)
    input  wire [AXD-1:0] s_axis_tdata,         // AXI Stream data
    input  wire           s_axis_tlast,         // AXI Stream last beat of a packet (USE_TLAST)
    input  wire           s_axis_tvalid,        // AXI Stream valid signal
    output wire           s_axis_tready,        // AXI Stream ready signal
    //------------------------------------------//-----------------------------------------
    // AXI Memory Mapped Interface              // Descriptions
    //------------------------------------------//-----------------------------------------
    // AXI Global Signals                       //-----------------------------------------
    input  wire           m_axim_clk,           // AXI Memory-Mapped clock
    input  wire           m_axim_rst_n,         // AXI Memory-Mapped reset (active-low)
    // Control (AXI-MM domain)                  //-----------------------------------------
    input  wire [   31:0] m_axim_write_addr,    // DMA Base address for write operations
    input  wire           m_axim_write_start,   // DMA Start write operation signal
    input  wire [AXL-1:0] m_axim_write_length,  // DMA Length of write burst in beats minus one
    output wire           m_axim_write_busy,    // DMA Write operation in progress signal
    output wire           m_axim_write_done,    // DMA Idle; rising edge marks completion
    output wire [AXL:0]   m_axim_write_beats,   // DMA Data beats transferred by the last burst
    output wire           m_axim_write_tlast,   // DMA Last burst ended on a TLAST beat
    // AXI Write Address Channel                //-----------------------------------------
    output wire [AXA-1:0] m_axim_awaddr,        // AXI Memory Mapped Write address
    output wire [AXL-1:0] m_axim_awlen,         // AXI Memory Mapped Write burst length
    output wire [AXS-1:0] m_axim_awsize,        // AXI Memory Mapped Write burst size
    output wire [AXT-1:0] m_axim_awburst,       // AXI Memory Mapped Write burst type
    output wire           m_axim_awvalid,       // AXI Memory Mapped Write address is valid
    input  wire           m_axim_awready,       // AXI Memory Mapped Ready for write address
    // AXI Write Data Channel                   //-----------------------------------------
    input  wire           m_axim_wready,        // AXI Memory Mapped Ready for write data
    output wire           m_axim_wvalid,        // AXI Memory Mapped Write data is valid
    output wire           m_axim_wlast,         // AXI Memory Mapped Last write in burst
    output wire [AXD-1:0] m_axim_wdata,         // AXI Memory Mapped Write data
    output wire [AXB-1:0] m_axim_wstrb,         // AXI Memory Mapped Write byte strobes
    // AXI Write Response Channel               //-----------------------------------------
    input  wire [AXR-1:0] m_axim_bresp,         // AXI Memory Mapped Write response
    input  wire           m_axim_bvalid,        // AXI Memory Mapped Write response valid
    output wire           m_axim_bready         // AXI Memory Mapped Ready for write response
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer FW = AXD + ((USE_TLAST != 0) ? 1 : 0);   // FIFO word: {tlast, tdata}

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire             fifo_wena;           // FIFO write enable (stream side)
    wire [AXD-1:0]   fifo_wdata;          // FIFO write data
    wire             fifo_wlast;          // FIFO write TLAST
    wire             fifo_full;           // FIFO full (stream side)
    wire             fifo_rena;           // FIFO read enable (AXI side)
    wire [FW-1:0]    fifo_rdat;           // FIFO read data (registered)
    wire             fifo_empty;          // FIFO empty (AXI side)
    wire [AXB-1:0]   unused_wkeep;        // TKEEP is not used by the DMA
    wire             unused_wid;          // TID is not used by the DMA
    wire [FW-1:0]    fifo_wword;          // FIFO write word: {tlast, tdata} with USE_TLAST
    wire             fifo_rlast;          // TLAST flag of the FIFO read word

    generate
        if (USE_TLAST != 0) begin : G_TLAST
            assign fifo_wword = {fifo_wlast, fifo_wdata};
            assign fifo_rlast = fifo_rdat[FW-1];
        end else begin : G_NO_TLAST
            assign fifo_wword = fifo_wdata;
            assign fifo_rlast = 1'b0;
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axis_to_fifo
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AXD                ( AXD               ), // AXI Stream Data bus width in bits
        .USE_TLAST          ( USE_TLAST         )) // Carry TLAST through the FIFO
    u_AXIS_To_FIFO                                 //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // AXI Stream Interface                    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .axis_clk           ( s_axis_clk        ), // [I][1] AXI Stream clock
        .axis_rst_n         ( s_axis_rst_n      ), // [I][1] AXI Stream reset (active low)
        .axis_tready        ( s_axis_tready     ), // [O][1] AXI Stream ready
        .axis_tvalid        ( s_axis_tvalid     ), // [I][1] AXI Stream valid
        .axis_tdata         ( s_axis_tdata      ), // [I][D] AXI Stream data
        .axis_tlast         ( s_axis_tlast      ), // [I][1] AXI Stream last
        .axis_tkeep         ( {AXB{1'b1}}       ), // [I][B] AXI Stream keep (unused)
        .axis_tid           ( 1'b0              ), // [I][1] AXI Stream id (unused)
        //-----------------------------------------//------------------------------------
        // FIFO Interface                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .fifo_full          ( fifo_full         ), // [I][1] FIFO full signal
        .fifo_wdata         ( fifo_wdata        ), // [O][D] FIFO write data
        .fifo_wlast         ( fifo_wlast        ), // [O][1] FIFO write TLAST
        .fifo_wkeep         ( unused_wkeep      ), // [O][B] FIFO write TKEEP (unused)
        .fifo_wid           ( unused_wid        ), // [O][1] FIFO write TID (unused)
        .fifo_wena          ( fifo_wena         ));// [O][1] FIFO write enable signal

    fifo_asynchronous
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( FW                ), // FIFO data bus width in bits
        .N                  ( AXSAMPLE          )) // FIFO depth in elements
    u_fifo_asynchronous                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // FIFO Write Interface                    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .i_wclk             ( s_axis_clk        ),
        .i_wrst_n           ( s_axis_rst_n      ),
        .i_wena             ( fifo_wena         ),
        .i_wdat             ( fifo_wword        ),
        .o_full             ( fifo_full         ),
        .o_almost_full      (                   ),
        //-----------------------------------------//------------------------------------
        // FIFO Read Interface                     // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .i_rclk             ( m_axim_clk        ),
        .i_rrst_n           ( m_axim_rst_n      ),
        .i_rena             ( fifo_rena         ),
        .o_rdat             ( fifo_rdat         ),
        .o_empty            ( fifo_empty        ),
        .o_almost_empty     (                   ));

    axis_dma_write_engine
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AXA                ( AXA               ), // Address bus width in bits
        .AXL                ( AXL               ), // Burst length bus width in bits
        .AXS                ( AXS               ), // Burst size bus width in bits
        .AXT                ( AXT               ), // Burst type bus width in bits
        .AXD                ( AXD               ), // Data bus width in bits
        .AXB                ( AXB               ), // Byte strobe bus width in bits
        .AXR                ( AXR               ), // Response bus width in bits
        .USE_TLAST          ( USE_TLAST         )) // TLAST-aware completion
    u_AXIS_DMA_Write_Engine                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .clk                ( m_axim_clk        ), // [I][1] AXI Memory Mapped clock
        .rst_n              ( m_axim_rst_n      ), // [I][1] AXI Memory Mapped reset
        //-----------------------------------------//------------------------------------
        // FIFO Read Interface                     // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .fifo_rena          ( fifo_rena         ), // [O][1] FIFO Read enable
        .fifo_rdata         ( fifo_rdat[AXD-1:0]), // [I][D] FIFO Read data
        .fifo_rlast         ( fifo_rlast        ), // [I][1] FIFO TLAST
        .fifo_empty         ( fifo_empty        ), // [I][1] FIFO empty signal
        //-----------------------------------------//------------------------------------
        // DMA Control                             // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .write_addr         ( AXA'(m_axim_write_addr) ), // [I][A] Base address
        .write_start        ( m_axim_write_start  ), // [I][1] Start
        .write_length       ( m_axim_write_length ), // [I][L] Length (beats - 1)
        .write_busy         ( m_axim_write_busy   ), // [O][1] Busy
        .write_done         ( m_axim_write_done   ), // [O][1] Done
        .write_beats        ( m_axim_write_beats  ), // [O][L+1] Data beats transferred
        .write_tlast        ( m_axim_write_tlast  ), // [O][1] Ended on TLAST
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Interface             // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .m_axim_awaddr      ( m_axim_awaddr     ), // [O][A] AXI Memory Mapped Write address
        .m_axim_awlen       ( m_axim_awlen      ), // [O][L] AXI Memory Mapped Write burst length
        .m_axim_awsize      ( m_axim_awsize     ), // [O][S] AXI Memory Mapped Write burst size
        .m_axim_awburst     ( m_axim_awburst    ), // [O][T] AXI Memory Mapped Write burst type
        .m_axim_awvalid     ( m_axim_awvalid    ), // [O][1] AXI Memory Mapped Write address is valid
        .m_axim_awready     ( m_axim_awready    ), // [I][1] AXI Memory Mapped Ready for write address
        .m_axim_wready      ( m_axim_wready     ), // [I][1] AXI Memory Mapped Ready for write data
        .m_axim_wvalid      ( m_axim_wvalid     ), // [O][1] AXI Memory Mapped Write data is valid
        .m_axim_wlast       ( m_axim_wlast      ), // [O][1] AXI Memory Mapped Last write in burst
        .m_axim_wdata       ( m_axim_wdata      ), // [O][D] AXI Memory Mapped Write data
        .m_axim_wstrb       ( m_axim_wstrb      ), // [O][B] AXI Memory Mapped Write byte strobes
        .m_axim_bresp       ( m_axim_bresp      ), // [I][R] AXI Memory Mapped Write response
        .m_axim_bvalid      ( m_axim_bvalid     ), // [I][1] AXI Memory Mapped Write response valid
        .m_axim_bready      ( m_axim_bready     ));// [O][1] AXI Memory Mapped Ready for write response

endmodule : axis_to_axim_dma
`default_nettype wire
