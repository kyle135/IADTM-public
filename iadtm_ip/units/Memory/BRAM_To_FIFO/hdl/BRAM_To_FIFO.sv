//-------------------------------------------------------------------------------------------------
// Copyright:
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
// Module:      BRAM_To_FIFO
// Description: Reads all N entries from a synchronous BRAM (1-cycle read latency) and writes
//              them sequentially into a FIFO. The transfer is initiated by asserting `arm` and
//              runs until all N words have been written. The `arm` signal must be held high for
//              the duration of the transfer; deasserting it aborts the operation.
//
//              Backpressure: When `fifo_full` is asserted the module stalls — it stops issuing
//              new BRAM reads and holds the current bram_rdata until the FIFO has space.
//
// Pipeline Stages:
//              The BRAM has 1-cycle read latency. The state machine accounts for this with a
//              dedicated PREFETCH state that issues the first read without writing to the FIFO,
//              and a LAST_WRITE state that drains the final read from the pipeline.
//
// State Machine:
//
//              IDLE ──(arm)──> PREFETCH ──> STREAM ──(addr==N-1)──> LAST_WRITE ──> DONE ──> IDLE
//                ^               |            |                        |
//                |              (~arm)       (~arm)                   (~arm)
//                '-<-<-<-<-<-<--'--<-<-<-<-<--'-<-<-<-<-<-<-<-<-<-<-<-'
//
// Block Diagram:
//
//                                   Direction of data                     \
//                  ------------------------------------------------------- \
//                  ------------------------------------------------------- /
//                 XILINX BRAM                      BRAM_To_FIFO          /       FIFO
//         .------------------------.        .------------------------.        .---------
//         | bram_addr    bram_addr |<-------| bram_addr   fifo_wena  |------->| wena
//         | bram_rdata  bram_rdata |------->| bram_rdata  fifo_wdat  |------->| wdat
//         | bram_wdata  bram_wdata |<-------| bram_wdata  fifo_full  |<-------| full
//         | bram_ena      bram_ena |<-------| bram_ena               |        |
//         | bram_wena    bram_wena |<-------| bram_wena              |        |
//         |                        |        |            arm         |        |
//    .----|> bram_clk              |    .---|> clk                   |    .---|> wclk
//    |    |        bram_rstn       |    |   |          rstn          |    |   |
//    |    '------------o-----------'    |   '------------o-----------'    |   '---------
//    |                 |                |                |                |
//  --+-----------------|----------------'----------------|----------------'
//                      |                                 |
//  --------------------'---------------------------------'-------------------------------
//
// Bugs Fixed (2026-02-25):
//   1. fifo_wdat was driven from bram_wdata (undriven output) instead of bram_rdata.
//   2. BRAM 1-cycle read latency was unaccounted for — first FIFO write had stale data
//      and the last BRAM word was never written to the FIFO.
//   3. Backpressure data loss — fifo_full stalled the address but not bram_ena, causing
//      bram_rdata to be overwritten before it was consumed.
//   4. bram_addr was only assigned in ARMED state → unintended latch inference.
//   5. bram_wdata output was never driven → tied off to zero.
//   6. bram_addr_r was [D-1:0] (data width) instead of [A-1:0] (address width).
//
//-------------------------------------------------------------------------------------------------
`default_nettype none
module BRAM_To_FIFO
#(  //-----------------------------------------//-------------------------------------------
    // Parameters                              // Descriptions
    //-----------------------------------------//-------------------------------------------
    parameter int       D = 32,                // Data bus width in bits
    parameter int       A = 32,                // Address bus width in bits
    parameter int       B = 4,                 // Byte enable bus width in bits
    parameter int       N = 4096               // Number of elements in BRAM to transfer
)  (//-----------------------------------------//-------------------------------------------
    // Global Signals                          // Descriptions
    //-----------------------------------------//-------------------------------------------
    input  wire         clk,                   // Core clock
    input  wire         rstn,                  // Core reset (active-low, asynchronous)
    input  wire         arm,                   // Start / continue transfer (level-sensitive)
    //-----------------------------------------//-------------------------------------------
    // BRAM Read Interface                     // Descriptions
    //-----------------------------------------//-------------------------------------------
    output reg  [A-1:0] bram_addr,             // BRAM address
    input  wire [D-1:0] bram_rdata,            // BRAM read data (valid 1 cycle after ena)
    output wire [D-1:0] bram_wdata,            // BRAM write data (unused — tied to zero)
    output reg          bram_ena,              // BRAM chip-enable
    output reg  [B-1:0] bram_wena,             // BRAM byte write-enable (always zero)
    //-----------------------------------------//-------------------------------------------
    // FIFO Write Interface                    // Descriptions
    //-----------------------------------------//-------------------------------------------
    output reg          fifo_wena,             // FIFO write enable
    output reg  [D-1:0] fifo_wdat,             // FIFO write data
    input  wire         fifo_full              // FIFO full flag (backpressure)
);

    //-------------------------------------------------------------------------------------
    // Continuous tie-offs
    //-------------------------------------------------------------------------------------
    // This module only reads from BRAM; write-data is permanently driven to zero.
    assign bram_wdata = {D{1'b0}};

    //-------------------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------------------
    typedef enum int {
        IDLE,                                  // Waiting for `arm`
        PREFETCH,                              // Issue first BRAM read (pipeline fill)
        STREAM,                                // Steady-state: read next addr, write prev data
        LAST_WRITE,                            // Drain last pipeline word into FIFO
        DONE                                   // Transfer complete — return to IDLE
    } state_t;

    //-------------------------------------------------------------------------------------
    // Local nets
    //-------------------------------------------------------------------------------------
    state_t        state_c;                    // Next-state (combinational)
    state_t        state_r;                    // Current state (registered)
    reg [A-1:0]    bram_addr_r;                // Registered BRAM address counter

    //-------------------------------------------------------------------------------------
    // Combinational logic — next-state and output decode
    //-------------------------------------------------------------------------------------
    always @* begin
        // ----- Defaults (prevent latches) ------------------------------------------
        bram_ena  = 1'b0;
        bram_wena = {B{1'b0}};
        bram_addr = bram_addr_r;
        fifo_wena = 1'b0;
        fifo_wdat = {D{1'b0}};
        state_c   = state_r;

        case (state_r)
            // -----------------------------------------------------------------------
            // IDLE — wait for the arm signal
            // -----------------------------------------------------------------------
            IDLE: begin
                if (arm)
                    state_c = PREFETCH;
            end

            // -----------------------------------------------------------------------
            // PREFETCH — issue the first BRAM read; data arrives next cycle.
            //            Do NOT write to FIFO yet (bram_rdata is stale).
            // -----------------------------------------------------------------------
            PREFETCH: begin
                bram_ena = 1'b1;               // Read BRAM[bram_addr_r] (addr 0)
                if (~arm)
                    state_c = IDLE;
                else
                    state_c = STREAM;
            end

            // -----------------------------------------------------------------------
            // STREAM — bram_rdata now holds the word from the previous cycle's read.
            //          Write it to the FIFO and issue the next BRAM read, unless the
            //          FIFO is full (stall: hold data, pause reads).
            // -----------------------------------------------------------------------
            STREAM: begin
                fifo_wdat = bram_rdata;        // Output data (from prev-cycle read)
                if (~arm) begin
                    state_c = IDLE;
                end
                else if (~fifo_full) begin
                    fifo_wena = 1'b1;          // Write previous read to FIFO
                    bram_ena  = 1'b1;          // Issue next BRAM read
                    if (bram_addr_r == N - 1)
                        state_c = LAST_WRITE;  // This is the last read to issue
                end
                // else: fifo_full → stall (bram_ena=0 preserves bram_rdata)
            end

            // -----------------------------------------------------------------------
            // LAST_WRITE — the final BRAM read data is on bram_rdata. Write it to
            //              the FIFO. No new BRAM reads are issued.
            // -----------------------------------------------------------------------
            LAST_WRITE: begin
                fifo_wdat = bram_rdata;        // Last word from BRAM
                if (~arm) begin
                    state_c = IDLE;
                end
                else if (~fifo_full) begin
                    fifo_wena = 1'b1;          // Write final word
                    state_c   = DONE;
                end
            end

            // -----------------------------------------------------------------------
            // DONE — transfer complete, return to IDLE
            // -----------------------------------------------------------------------
            DONE: begin
                state_c = IDLE;
            end

            // -----------------------------------------------------------------------
            // default — safe landing
            // -----------------------------------------------------------------------
            default: begin
                state_c = IDLE;
            end
        endcase
    end

    //-------------------------------------------------------------------------------------
    // Sequential logic — state register and address counter
    //-------------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn) begin
        if (~rstn) begin
            bram_addr_r <= {A{1'b0}};
            state_r     <= IDLE;
        end
        else begin
            state_r <= state_c;

            case (state_r)
                IDLE:       bram_addr_r <= {A{1'b0}};
                PREFETCH:   bram_addr_r <= bram_addr_r + 1'b1;    // 0 → 1 (addr 0 was read)
                STREAM:     if (~fifo_full)
                                bram_addr_r <= bram_addr_r + 1'b1; // Advance on successful write
                DONE:       bram_addr_r <= {A{1'b0}};
                default:    bram_addr_r <= {A{1'b0}};
            endcase
        end
    end

    //-------------------------------------------------------------------------------------
    // Module instances
    //-------------------------------------------------------------------------------------


endmodule : BRAM_To_FIFO
`default_nettype wire
