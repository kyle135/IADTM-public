//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
//
//      USE_TKEEP = 1 carries s_axis_tkeep through the FIFO with its beat and drives WSTRB
//      with it, so a partial beat (normally the last of a packet) writes only its kept
//      bytes. With USE_TKEEP = 0, s_axis_tkeep is ignored and every data beat is written
//      in full.
//
//      m_axim_write_resp and m_axim_read_resp report the AXI response of the last write
//      and read burst (bit 1 set = SLVERR or DECERR). A burst completes on any response;
//      errors are reported, not retried. See the engines for the details.
//
//      USE_READ = 1 adds a memory-to-stream (read-back) path: axis_dma_read_engine reads
//      AXI4 INCR bursts (AR/R) into a second asynchronous FIFO, and axis_dma_stream_out
//      sends the words on the AXI-Stream master (m_axis_*, own clock domain). With
//      USE_TLAST = 1, m_axim_read_tlast marks the final beat of a burst with TLAST. The
//      write and read paths are independent and may run at the same time. With
//      USE_READ = 0 the read outputs are held idle and the read inputs are ignored.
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
    parameter integer      USE_TLAST = 0,       // 1 = TLAST-aware completion and early termination
    // TKEEP handling                           //---------------------------------------
    parameter integer      USE_TKEEP = 0,       // 1 = TKEEP drives WSTRB (partial beats)
    // Read-back path                           //---------------------------------------
    parameter integer      USE_READ  = 0,       // 1 = add the memory-to-stream path
    parameter integer      RDSAMPLE  = 2**(AXL+1) // Read-back FIFO depth in stream words
)  (//------------------------------------------//---------------------------------------
    // AXI Stream Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           s_axis_clk,           // AXI Stream clock
    input  wire           s_axis_rst_n,         // AXI Stream reset (active-low)
    input  wire [AXD-1:0] s_axis_tdata,         // AXI Stream data
    input  wire           s_axis_tlast,         // AXI Stream last beat of a packet (USE_TLAST)
    input  wire [AXB-1:0] s_axis_tkeep,         // AXI Stream byte qualifiers (USE_TKEEP)
    input  wire           s_axis_tvalid,        // AXI Stream valid signal
    output wire           s_axis_tready,        // AXI Stream ready signal
    //------------------------------------------//-----------------------------------------
    // AXI Stream Master Interface (USE_READ)   // Descriptions
    //------------------------------------------//-----------------------------------------
    input  wire           m_axis_clk,           // AXI Stream master clock
    input  wire           m_axis_rst_n,         // AXI Stream master reset (active-low)
    output wire [AXD-1:0] m_axis_tdata,         // AXI Stream master data
    output wire           m_axis_tlast,         // AXI Stream master last beat (USE_TLAST)
    output wire [AXB-1:0] m_axis_tkeep,         // AXI Stream master byte qualifiers (all ones)
    output wire           m_axis_tvalid,        // AXI Stream master valid
    input  wire           m_axis_tready,        // AXI Stream master ready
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
    output wire [AXR-1:0] m_axim_write_resp,    // DMA BRESP of the last burst (bit 1 = error)
    input  wire [   31:0] m_axim_read_addr,     // DMA Base address for read operations (USE_READ)
    input  wire           m_axim_read_start,    // DMA Start read operation signal
    input  wire [AXL-1:0] m_axim_read_length,   // DMA Length of read burst in beats minus one
    input  wire           m_axim_read_tlast,    // DMA End the packet with this burst (USE_TLAST)
    output wire           m_axim_read_busy,     // DMA Read operation in progress signal
    output wire           m_axim_read_done,     // DMA Read idle; rising edge marks completion
    output wire [AXR-1:0] m_axim_read_resp,     // DMA First error RRESP of the last read, else OKAY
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
    output wire           m_axim_bready,        // AXI Memory Mapped Ready for write response
    // AXI Read Address Channel (USE_READ)      //-----------------------------------------
    output wire [AXA-1:0] m_axim_araddr,        // AXI Memory Mapped Read address
    output wire [AXL-1:0] m_axim_arlen,         // AXI Memory Mapped Read burst length
    output wire [AXS-1:0] m_axim_arsize,        // AXI Memory Mapped Read burst size
    output wire [AXT-1:0] m_axim_arburst,       // AXI Memory Mapped Read burst type
    output wire           m_axim_arvalid,       // AXI Memory Mapped Read address is valid
    input  wire           m_axim_arready,       // AXI Memory Mapped Ready for read address
    // AXI Read Data Channel (USE_READ)         //-----------------------------------------
    input  wire [AXD-1:0] m_axim_rdata,         // AXI Memory Mapped Read data
    input  wire [AXR-1:0] m_axim_rresp,         // AXI Memory Mapped Read response
    input  wire           m_axim_rlast,         // AXI Memory Mapped Last read in burst
    input  wire           m_axim_rvalid,        // AXI Memory Mapped Read data is valid
    output wire           m_axim_rready         // AXI Memory Mapped Ready for read data
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer TLW = (USE_TLAST != 0) ? 1   : 0;   // TLAST bits in a FIFO word
    localparam integer KPW = (USE_TKEEP != 0) ? AXB : 0;   // TKEEP bits in a FIFO word
    localparam integer FW  = AXD + TLW + KPW;              // Write FIFO word: {tkeep, tlast, tdata}
    localparam integer RFW = AXD + TLW;                    // Read FIFO word:  {tlast, tdata}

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
    wire [AXB-1:0]   fifo_wkeep;          // FIFO write TKEEP (all ones without USE_TKEEP)
    wire             unused_wid;          // TID is not used by the DMA
    wire [FW-1:0]    fifo_wword;          // FIFO write word: {tkeep, tlast, tdata}, as enabled
    wire             fifo_rlast;          // TLAST flag of the FIFO read word
    wire [AXB-1:0]   fifo_rkeep;          // TKEEP of the FIFO read word

    // FIFO word layout: tdata in [AXD-1:0], then tlast at bit AXD (USE_TLAST), then tkeep
    // in the top AXB bits (USE_TKEEP).
    generate
        if (USE_TLAST != 0 && USE_TKEEP != 0) begin : G_WORD_LK
            assign fifo_wword = {fifo_wkeep, fifo_wlast, fifo_wdata};
        end else if (USE_TLAST != 0) begin : G_WORD_L
            assign fifo_wword = {fifo_wlast, fifo_wdata};
        end else if (USE_TKEEP != 0) begin : G_WORD_K
            assign fifo_wword = {fifo_wkeep, fifo_wdata};
        end else begin : G_WORD
            assign fifo_wword = fifo_wdata;
        end

        if (USE_TLAST != 0) begin : G_TLAST
            assign fifo_rlast = fifo_rdat[AXD];
        end else begin : G_NO_TLAST
            assign fifo_rlast = 1'b0;
        end

        if (USE_TKEEP != 0) begin : G_TKEEP
            assign fifo_rkeep = fifo_rdat[FW-1 -: AXB];
        end else begin : G_NO_TKEEP
            assign fifo_rkeep = {AXB{1'b1}};
            wire unused_wkeep = &{1'b0, fifo_wkeep};   // constant all ones from axis_to_fifo
        end
    endgenerate

    // The read-back path moves whole memory words, so every stream byte is valid.
    assign m_axis_tkeep = {AXB{1'b1}};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axis_to_fifo
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AXD                ( AXD               ), // AXI Stream Data bus width in bits
        .USE_TLAST          ( USE_TLAST         ), // Carry TLAST through the FIFO
        .USE_TKEEP          ( USE_TKEEP         )) // Carry TKEEP through the FIFO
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
        .axis_tkeep         ( s_axis_tkeep      ), // [I][B] AXI Stream keep (USE_TKEEP)
        .axis_tid           ( 1'b0              ), // [I][1] AXI Stream id (unused)
        //-----------------------------------------//------------------------------------
        // FIFO Interface                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .fifo_full          ( fifo_full         ), // [I][1] FIFO full signal
        .fifo_wdata         ( fifo_wdata        ), // [O][D] FIFO write data
        .fifo_wlast         ( fifo_wlast        ), // [O][1] FIFO write TLAST
        .fifo_wkeep         ( fifo_wkeep        ), // [O][B] FIFO write TKEEP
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
        .fifo_rkeep         ( fifo_rkeep        ), // [I][B] FIFO TKEEP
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
        .write_resp         ( m_axim_write_resp   ), // [O][R] BRESP of the burst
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

    //-----------------------------------------------------------------------------------
    // Read-back path: AXI4 read bursts -> asynchronous FIFO -> AXI-Stream master
    //-----------------------------------------------------------------------------------
    generate
        if (USE_READ != 0) begin : G_READ
            wire             rd_fifo_wena;        // Read FIFO write enable (AXI side)
            wire [AXD-1:0]   rd_fifo_wdata;       // Read FIFO write data
            wire             rd_fifo_wlast;       // Read FIFO write TLAST
            wire             rd_fifo_full;        // Read FIFO full (AXI side)
            wire             rd_fifo_rena;        // Read FIFO read enable (stream side)
            wire [RFW-1:0]   rd_fifo_rdat;        // Read FIFO read data (registered)
            wire             rd_fifo_empty;       // Read FIFO empty (stream side)
            wire [RFW-1:0]   rd_fifo_wword;       // Read FIFO write word: {tlast, tdata} with USE_TLAST
            wire             rd_fifo_rlast;       // TLAST flag of the read FIFO read word

            if (USE_TLAST != 0) begin : G_RD_TLAST
                assign rd_fifo_wword = {rd_fifo_wlast, rd_fifo_wdata};
                assign rd_fifo_rlast = rd_fifo_rdat[RFW-1];
            end else begin : G_RD_NO_TLAST
                assign rd_fifo_wword = rd_fifo_wdata;
                assign rd_fifo_rlast = 1'b0;
                wire unused_rd_wlast = &{1'b0, rd_fifo_wlast};
            end

            axis_dma_read_engine
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .AXA            ( AXA           ), // Address bus width in bits
                .AXL            ( AXL           ), // Burst length bus width in bits
                .AXS            ( AXS           ), // Burst size bus width in bits
                .AXT            ( AXT           ), // Burst type bus width in bits
                .AXD            ( AXD           ), // Data bus width in bits
                .AXR            ( AXR           ), // Response bus width in bits
                .USE_TLAST      ( USE_TLAST     )) // Mark the final beat of a packet
            u_AXIS_DMA_Read_Engine                 //------------------------------------
            (   //---------------------------------//------------------------------------
                // Global Signals                  // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .clk            ( m_axim_clk    ), // [I][1] AXI Memory Mapped clock
                .rst_n          ( m_axim_rst_n  ), // [I][1] AXI Memory Mapped reset
                //---------------------------------//------------------------------------
                // FIFO Write Interface            // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .fifo_wena      ( rd_fifo_wena  ), // [O][1] FIFO Write enable
                .fifo_wdata     ( rd_fifo_wdata ), // [O][D] FIFO Write data
                .fifo_wlast     ( rd_fifo_wlast ), // [O][1] FIFO Write TLAST
                .fifo_full      ( rd_fifo_full  ), // [I][1] FIFO full signal
                //---------------------------------//------------------------------------
                // DMA Control                     // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .read_addr      ( AXA'(m_axim_read_addr) ), // [I][A] Base address
                .read_start     ( m_axim_read_start  ), // [I][1] Start
                .read_length    ( m_axim_read_length ), // [I][L] Length (beats - 1)
                .read_tlast     ( m_axim_read_tlast  ), // [I][1] End the packet
                .read_busy      ( m_axim_read_busy   ), // [O][1] Busy
                .read_done      ( m_axim_read_done   ), // [O][1] Done
                .read_resp      ( m_axim_read_resp   ), // [O][R] First error RRESP
                //---------------------------------//------------------------------------
                // AXI Memory Mapped Interface     // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .m_axim_araddr  ( m_axim_araddr ), // [O][A] AXI Memory Mapped Read address
                .m_axim_arlen   ( m_axim_arlen  ), // [O][L] AXI Memory Mapped Read burst length
                .m_axim_arsize  ( m_axim_arsize ), // [O][S] AXI Memory Mapped Read burst size
                .m_axim_arburst ( m_axim_arburst), // [O][T] AXI Memory Mapped Read burst type
                .m_axim_arvalid ( m_axim_arvalid), // [O][1] AXI Memory Mapped Read address is valid
                .m_axim_arready ( m_axim_arready), // [I][1] AXI Memory Mapped Ready for read address
                .m_axim_rdata   ( m_axim_rdata  ), // [I][D] AXI Memory Mapped Read data
                .m_axim_rresp   ( m_axim_rresp  ), // [I][R] AXI Memory Mapped Read response
                .m_axim_rlast   ( m_axim_rlast  ), // [I][1] AXI Memory Mapped Last read in burst
                .m_axim_rvalid  ( m_axim_rvalid ), // [I][1] AXI Memory Mapped Read data is valid
                .m_axim_rready  ( m_axim_rready ));// [O][1] AXI Memory Mapped Ready for read data

            fifo_asynchronous
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D              ( RFW           ), // FIFO data bus width in bits
                .N              ( RDSAMPLE      )) // FIFO depth in elements
            u_rd_fifo_asynchronous                 //------------------------------------
            (   //---------------------------------//------------------------------------
                // FIFO Write Interface            // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .i_wclk         ( m_axim_clk    ),
                .i_wrst_n       ( m_axim_rst_n  ),
                .i_wena         ( rd_fifo_wena  ),
                .i_wdat         ( rd_fifo_wword ),
                .o_full         ( rd_fifo_full  ),
                .o_almost_full  (               ),
                //---------------------------------//------------------------------------
                // FIFO Read Interface             // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .i_rclk         ( m_axis_clk    ),
                .i_rrst_n       ( m_axis_rst_n  ),
                .i_rena         ( rd_fifo_rena  ),
                .o_rdat         ( rd_fifo_rdat  ),
                .o_empty        ( rd_fifo_empty ),
                .o_almost_empty (               ));

            axis_dma_stream_out
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .AXD            ( AXD           ), // Data bus width in bits
                .USE_TLAST      ( USE_TLAST     )) // Pass TLAST to the stream
            u_AXIS_DMA_Stream_Out                  //------------------------------------
            (   //---------------------------------//------------------------------------
                // Global Signals                  // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .clk            ( m_axis_clk    ), // [I][1] AXI Stream master clock
                .rst_n          ( m_axis_rst_n  ), // [I][1] AXI Stream master reset
                //---------------------------------//------------------------------------
                // FIFO Read Interface             // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .fifo_rena      ( rd_fifo_rena  ), // [O][1] FIFO Read enable
                .fifo_rdata     ( rd_fifo_rdat[AXD-1:0] ), // [I][D] FIFO Read data
                .fifo_rlast     ( rd_fifo_rlast ), // [I][1] FIFO TLAST
                .fifo_empty     ( rd_fifo_empty ), // [I][1] FIFO empty signal
                //---------------------------------//------------------------------------
                // AXI Stream Master Interface     // Direction, size and descriptions
                //---------------------------------//------------------------------------
                .m_axis_tdata   ( m_axis_tdata  ), // [O][D] AXI Stream master data
                .m_axis_tlast   ( m_axis_tlast  ), // [O][1] AXI Stream master last
                .m_axis_tvalid  ( m_axis_tvalid ), // [O][1] AXI Stream master valid
                .m_axis_tready  ( m_axis_tready ));// [I][1] AXI Stream master ready
        end else begin : G_NO_READ
            assign m_axis_tdata     = '0;
            assign m_axis_tlast     = 1'b0;
            assign m_axis_tvalid    = 1'b0;
            assign m_axim_read_busy = 1'b0;
            assign m_axim_read_done = 1'b1;
            assign m_axim_read_resp = '0;
            assign m_axim_araddr    = '0;
            assign m_axim_arlen     = '0;
            assign m_axim_arsize    = '0;
            assign m_axim_arburst   = '0;
            assign m_axim_arvalid   = 1'b0;
            assign m_axim_rready    = 1'b0;
            wire unused_read = &{1'b0, m_axis_clk, m_axis_rst_n, m_axis_tready,
                                 m_axim_read_addr, m_axim_read_start, m_axim_read_length,
                                 m_axim_read_tlast, m_axim_arready, m_axim_rdata,
                                 m_axim_rresp, m_axim_rlast, m_axim_rvalid};
        end
    endgenerate

endmodule : axis_to_axim_dma
`default_nettype wire
