//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital To Me (IADTM)
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fifo_to_axim.sv
//  Module:      fifo_to_axim
//  Description: DMA bridge module for transferring data from a FIFO to AXI4 Memory-Mapped
//               interface. Supports configurable FIFO depth and AXI bus widths. Handles
//               AXI burst write transactions, address/data/response channels, and DMA
//               control signals. Implements a state machine for protocol compliance and
//               burst management.
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module fifo_to_axim
#(  //----------------------------------------//-----------------------------------------
    // Parameters                             // Descriptions
    //----------------------------------------//------------------------------------------
    // AXI Memory Mapped Parameters           //------------------------------------------
    parameter integer     AXI =  1,           // Read/Write User ID.
    parameter integer     AXA = 32,           // Read/Write Address bus width in bits
    parameter integer     AXL =  8,           // Read/Write Write length bus width in bits
    parameter integer     AXS =  3,           // Read/Write Burst size bus width in bits
    parameter integer     AXT =  2,           // Read/Write Burst type bus width in bits
    parameter integer     AXP =  3,           // Read/Write Protection flags bus width in bits
    parameter integer     AXC =  3,           // Read/Write Cache flags bus width in bits
    parameter integer     AXD = 64,           // Read/Write Data bus width in bits
    parameter integer     AXB = AXD/8,        // Write Byte strobe bus width in bits
    parameter integer     AXR =  2,           // Read/Write Response
    // Samples                                //-----------------------------------------
    parameter integer     AXSAMPLE = 8192     // Number of elements in FIFO
) ( //----------------------------------------//-----------------------------------------
    // Global Signals                         // Descriptions
    //----------------------------------------//-----------------------------------------
    input  wire           clk,                // clock
    input  wire           rst_n,               // reset (active-low)
    //----------------------------------------//-----------------------------------------
    // FIFO Read Interface                    // Descriptions
    //----------------------------------------//-----------------------------------------
    output wire           fifo_rena,          // FIFO Read enable
    input  wire [AXD-1:0] fifo_rdata,         // FIFO Read data
    input  wire           fifo_empty,         // FIFO empty signal
    //----------------------------------------//-----------------------------------------
    // AXI Memory Mapped Interface            // Descriptions
    //----------------------------------------//-----------------------------------------
    // Control (AXI-MM domain)                //-----------------------------------------
    input  wire [   31:0] m_axim_write_addr,  // DMA Base address for write operations
    input  wire           m_axim_write_start, // DMA Start write operation signal
    input  wire [AXL-1:0] m_axim_write_length,// DMA Length of write burst in beats
    output wire           m_axim_write_busy,  // DMA Write operation in progress signal
    output wire           m_axim_write_done,  // DMA Write operation completion signal
    // AXI Write Address Channel              //-----------------------------------------
    output reg  [AXA-1:0] m_axim_awaddr,      // AXI Memory Mapped Write address
    output reg  [AXL-1:0] m_axim_awlen,       // AXI Memory Mapped Write burst length
    output reg  [AXS-1:0] m_axim_awsize,      // AXI Memory Mapped Write burst size
    output reg  [AXT-1:0] m_axim_awburst,     // AXI Memory Mapped Write burst type
    output reg            m_axim_awvalid,     // AXI Memory Mapped Write address is valid
    input  wire           m_axim_awready,     // AXI Memory Mapped Ready for write address
    // AXI Write Data Channel                 //-----------------------------------------
    input  wire           m_axim_wready,      // AXI Memory Mapped Ready for write data
    output reg            m_axim_wvalid,      // AXI Memory Mapped Write data is valid
    output reg            m_axim_wlast,       // AXI Memory Mapped Last write in burst
    output reg  [AXD-1:0] m_axim_wdata,       // AXI Memory Mapped Write data
    output reg  [AXB-1:0] m_axim_wstrb,       // AXI Memory Mapped Write byte strobes
    // AXI Write Response Channel             //-----------------------------------------
    input  wire [AXR-1:0] m_axim_bresp,       // AXI Memory Mapped Write response
    input  wire           m_axim_bvalid,      // AXI Memory Mapped Write response valid
    output reg            m_axim_bready       // AXI Memory Mapped Ready for write response
);
    //-----------------------------------------------------------------------------------
    // Local Parameters                             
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
    // Computed Burst Size from Data Width            //-------------------------------
    localparam [AXS-1:0] AXI_BURST_SIZE = 3;  // $clog2(AXD/8) for 64-bit data // Derived from data width

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                          // State machine for AXI Write
        AXI_WRITE_RESET,                                // Reset state
        AXI_WRITE_IDLE,                                 // Wait for write start signal
        AXI_WRITE_DATA,                                 // Send AXI Write Data
        AXI_WRITE_RESPONSE                              // Wait for AXI Write Response
    } state_t;    

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // State                                            //-------------------------------
    state_t        state;                               // Write state register
    // Write Reset Control                              //-------------------------------
    reg  [    7:0] wr_rst_cnt;                          // Write reset counter
    // Burst
    reg  [    8:0] wr_burst_cnt;                        // Write burst counter

    //------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //------------------------------------------------------------------------------------
    assign m_axim_write_busy = state != AXI_WRITE_IDLE;
    assign m_axim_write_done = state == AXI_WRITE_IDLE;
    assign fifo_rena = m_axim_wready && m_axim_wvalid && ~fifo_empty && (state == AXI_WRITE_DATA);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rst_n) begin           //
        if (~rst_n) begin                                // In reset
            // Write Address Channel                    //-------------------------------
            m_axim_awaddr <= {AXA{1'b0}};               // Initialize write address
            m_axim_awlen <= {AXL{1'b0}};                // Reset write burst length
            m_axim_awburst <= {AXT{1'b0}};              // Reset write burst type
            m_axim_awsize <= {AXS{1'b0}};               // Reset burst size in bytes
            m_axim_awvalid <= 1'b0;                     // Set write address to invalid
            // Write Data Channel                       //-------------------------------
            m_axim_wvalid <= 1'b0;                      // Write data not valid
            m_axim_wdata <= {AXD{1'b0}};                // Initialize write data to zero
            m_axim_wlast <= 1'b0;                       // Write data last not valid
            m_axim_wstrb <= {AXB{1'b0}};                // Initialize write byte strobes to zero
            // Write Response Channel                   //-------------------------------
            m_axim_bready <= 1'b0;                      // Write response not ready
            // Status control signals                   //-------------------------------
            wr_burst_cnt <= 8'd0;                       // Reset write burst count
            // Reset control signals                    //-------------------------------
            wr_rst_cnt <= 'd0;                          // Reset write reset count
            state <= AXI_WRITE_RESET;                   // Set state to AXI_WRITE_RESET
        end else case (state)                           //
            AXI_WRITE_RESET: begin                      //
                // Write Address Channel                //-------------------------------
                m_axim_awaddr <= {AXA{1'b0}};           // Initialize write address
                m_axim_awlen <= {AXL{1'b0}};            // Reset write burst length
                m_axim_awburst <= {AXT{1'b0}};          // Reset write burst type
                m_axim_awsize <= {AXS{1'b0}};           // Reset burst size in bytes
                m_axim_awvalid <= 1'b0;                 // Set write address to invalid
                // Write Data Channel                   //-------------------------------
                m_axim_wvalid <= 1'b0;                  // Write data not valid
                m_axim_wdata <= {AXD{1'b0}};            // Initialize write data to zero
                m_axim_wlast <= 1'b0;                   // Write data last not valid
                m_axim_wstrb <= {AXB{1'b0}};            // Initialize write byte strobes to zero
                // Write Response Channel               //-------------------------------
                m_axim_bready <= 1'b0;                  // Write response not ready
                // Reset control signals                //-------------------------------
                wr_rst_cnt <= wr_rst_cnt + 1;           // Increment read reset count
                // State Machine                        //-------------------------------
                // ARREADY must go low after 8 cycles following the first clock edge that 
                // ARESETn goes low--UG1037 Xilinx IP generally deasserts all VALID and 
                // READY outputs within eight cycles of reset.    
                if (wr_rst_cnt !== 8) begin             // Hold in reset state for AXI Protocol
                    state <= AXI_WRITE_RESET;           // Hold in reset state for AXI Protocol
                end                                     //
                else begin                              //                      
                    state <= AXI_WRITE_IDLE;            // Stay in AXI_WRITE_IDLE if no write start signal
                end                                     //-------------------------------
            end                                         //
            AXI_WRITE_IDLE: begin                       // Wait for write start signal
                // Write Address Channel                //-------------------------------
                m_axim_awaddr <= m_axim_write_addr;     // Initialize write address
                m_axim_awlen <= m_axim_write_length;    // 255 beats in burst
                m_axim_awburst <= AXI_BURST_TYPE_INCR;  // INCR burst
                m_axim_awsize <= AXI_BURST_SIZE;        // Burst size derived from data width
                // Write Data Channel                   //-------------------------------
                m_axim_wvalid <= 1'b0;                  // Write data not valid
                m_axim_wdata <= {AXD{1'b0}};            // Initialize write data to zero
                m_axim_wstrb <= {AXB{1'b0}};            // Initialize write byte strobes to zero
                m_axim_wlast <= 1'b0;                   // Write data last not valid
                // Write Response Channel               //-------------------------------
                m_axim_bready <= 1'b0;                  // Write response not ready
                // Burst Tracking                       //-------------------------------
                wr_burst_cnt <= m_axim_write_length;      // Set burst count to write length (awlen)o write length
                // State Machine                        //-------------------------------
                if (m_axim_write_start & ~m_axim_write_busy & m_axim_awready) begin
                    m_axim_awvalid <= 1'b1;             // Set write address valid
                    // State Machine                    //-------------------------------
                    state <= AXI_WRITE_DATA;            // Transition to AXI_WRITE_DATA state
                end                                     //
                else begin                              //
                    state <= AXI_WRITE_IDLE;            // Transition to AXI_WRITE_IDLE state
                end                                     //
            end                                         //
            AXI_WRITE_DATA: begin                       //
                // AXI Write Address Channel            //-------------------------------
                m_axim_awaddr <= m_axim_write_addr;     // Initialize write address
                m_axim_awlen <= m_axim_write_length;    // Configure write burst length
                m_axim_awburst <= AXI_BURST_TYPE_INCR;  // INCR burst
                m_axim_awsize <= AXI_BURST_SIZE;        // Burst size derived from data width
                m_axim_awvalid <= 1'b0;                 // Set write address valid
                // AXI Write Data Channel               //-------------------------------
                m_axim_wstrb <= {AXB{1'b1}};            //
                m_axim_wdata <= fifo_rdata;             // Write data from FIFO
                // Burst Tracking                       //-------------------------------
                wr_burst_cnt <= wr_burst_cnt - (m_axim_wready & ~fifo_empty);
                m_axim_wlast <= (wr_burst_cnt == 0);// Set last write if burst count is zero
                // AXI Write Data Channel               //-------------------------------
                if (wr_burst_cnt == 0 && m_axim_wready & ~fifo_empty) begin
                    // AXI Write Data Channel           //-------------------------------
                    m_axim_wvalid <= 1'b1;              // Write data valid if FIFO is not empty
                    
                    // State-Machine                    //-------------------------------
                    state <= AXI_WRITE_RESPONSE;        // Transition to AXI_WRITE_RESPONSE if all data is sent
                end                                     //
                else if (wr_burst_cnt != 0 && m_axim_wready & ~fifo_empty) begin
                    // AXI Write Data Channel           //-------------------------------
                    m_axim_wvalid <= 1'b1;              // Write data valid if FIFO is not empty
                    // State-Machine                    //-------------------------------
                    state <= AXI_WRITE_DATA;            // Stay in AXI_WRITE_DATA if burst count is not zero
                end                                     //
                else begin                              //
                    // AXI Write Data Channel           //-------------------------------
                    m_axim_wvalid <= 1'b0;              // Write data valid if FIFO is not empty
                    // State Machine                    //-------------------------------
                    state <= AXI_WRITE_DATA;            // Stay in AXI_WRITE_DATA until address is ready
                end                                     //
            end                                         //
            AXI_WRITE_RESPONSE: begin                   // Wait for AXI Write Response
                // Write Address Channel                //-------------------------------
                m_axim_awaddr <= m_axim_write_addr;     // Initialize write address
                m_axim_awlen <= m_axim_write_length;    // 255 beats in burst
                m_axim_awburst <= AXI_BURST_TYPE_INCR;  // INCR burst
                m_axim_awsize <= AXI_BURST_SIZE;        // Burst size derived from data width
                m_axim_awvalid <= 1'b0;                 // Set write address to invalid
                // Write Data Channel                   //-------------------------------
                m_axim_wvalid <= 1'b0;                  // Write data not valid
                m_axim_wdata <= {AXD{1'b0}};            // Initialize write data to zero
                m_axim_wstrb <= {AXB{1'b0}};            // Initialize write byte strobes to zero
                m_axim_wlast <= 1'b0;                   // Write data last not valid
                // Write Response Channel               //-------------------------------
                m_axim_bready <= 1'b1;                  // Write response ready
                if (m_axim_bvalid) begin                // Check if write response is valid
                    state <= AXI_WRITE_IDLE;            // Transition to AXI_WRITE_IDLE state
                end                                     //
                else begin                              //
                    state <= AXI_WRITE_RESPONSE;        // Stay in SEND_W until all data is sent
                end                                     //
            end                                         //
            default: begin                              // The "Oh Crap" state
                // Write Address Channel                //-------------------------------
                m_axim_awaddr <= {AXA{1'b0}};           // Initialize write address
                m_axim_awlen <= {AXL{1'b0}};            // Reset write burst length
                m_axim_awburst <= {AXT{1'b0}};          // Reset burst type
                m_axim_awsize <= {AXS{1'b0}};           // Reset burst size in bytes
                m_axim_awvalid <= 1'b0;                 // Set write address valid
                // Write Data Channel                   //-------------------------------
                m_axim_wvalid <= 1'b0;                  // Write data not valid
                m_axim_wdata <= {AXD{1'b0}};            // Initialize write data to zero
                m_axim_wstrb <= {AXB{1'b0}};            // Initialize write byte strobes to zero
                m_axim_wlast <= 1'b0;                   // Write data last not valid
                // Write Response Channel               //-------------------------------
                m_axim_bready <= 1'b0;                  // Write response not ready
                // State Machine                        //-------------------------------
                state <= AXI_WRITE_IDLE;                // Transition to AXI_WRITE_IDLE state
            end                                         //
        endcase
    end

endmodule : fifo_to_axim
`default_nettype wire
