//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        bram_to_fifo.sv
//  Module:      bram_to_fifo
//  Description:
//      Reads all N entries from a synchronous BRAM (1-cycle read latency) and writes
//      them sequentially into a FIFO. Transfer starts when i_arm is asserted and runs
//      until all N words are written; i_arm must stay high for the duration. Deasserting
//      i_arm at any point aborts the transfer and returns the FSM to S_IDLE.
//      Backpressure: when i_fifo_full is asserted the module stalls — it stops issuing
//      new BRAM reads and holds i_bram_rdata until the FIFO has space. o_busy is high
//      while any transfer is in progress (S_PREFETCH through S_LAST_WRITE). o_done
//      pulses high for one cycle when the final word is written to the FIFO.
//
//  State machine:
// S_IDLE─(i_arm)─►S_PREFETCH──►S_STREAM─(addr==N-1)─►S_LAST_WRITE──►S_DONE──►S_IDLE
//   ▲                  │             │                      │
//   │               ~i_arm        ~i_arm                 ~i_arm
//   └◄─────────────────┴◄────────────┴◄─────────────────────┘
//
//  Block diagram:
//       Sync BRAM              bram_to_fifo              FIFO
//   ┌──────────────┐    ┌─────────────────────────┐    ┌───────────┐
//   │  i_bram_addr ╞════╡ o_bram_addr             │    │           │
//   │   i_bram_ena ├────┤ o_bram_ena              │    │           │
//   │  i_bram_wena ├────┤ o_bram_wena (tied '0 )  │    │           │
//   │ i_bram_wdata ╞════╡ o_bram_wdata (tied '0)  │    │           │
//   │ o_bram_rdata ├────┤ i_bram_rdata            │    │           │
//   │              │    │                  o_busy ├────┤           │
//   │              │    │                  o_done ├────┤           │
//   │              │    │             o_fifo_wena ├────┤ i_wena    │
//   │              │    │             o_fifo_wdat ╞════╡ i_wdat    │
//   │              │    │             i_fifo_full ├────┤ o_full    │
//   └──────────────┘    │ i_clk                   │    └───────────┘
//                       │ i_rst_n                  │
//                       │ i_arm                   │
//                       └─────────────────────────┘
//
//  Date:        2026-05-02
//---------------------------------------------------------------------------------------
`default_nettype none
module bram_to_fifo
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D = 32,              // Data bus width in bits
    parameter integer      A = 32,              // Address bus width in bits
    parameter integer      B = 4,               // Byte enable bus width in bits
    parameter integer      N = 4096             // Number of BRAM entries to transfer
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Core clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_arm,               // Start/continue transfer (level-sensitive)
    output wire            o_busy,              // Transfer in progress
    output wire            o_done,              // One-cycle pulse: all N words written
    //------------------------------------------//---------------------------------------
    // BRAM read interface                      // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [A-1:0]    o_bram_addr,         // BRAM read address
    input  wire [D-1:0]    i_bram_rdata,        // BRAM read data (valid 1 cycle after ena)
    output wire [D-1:0]    o_bram_wdata,        // BRAM write data (unused — tied to zero)
    output reg             o_bram_ena,          // BRAM chip-enable
    output reg  [B-1:0]    o_bram_wena,         // BRAM byte write-enable (always zero)
    //------------------------------------------//---------------------------------------
    // FIFO write interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_fifo_wena,         // FIFO write enable
    output reg  [D-1:0]    o_fifo_wdat,         // FIFO write data
    input  wire            i_fifo_full          // FIFO full flag (backpressure)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Elaboration-time check: address bus must be wide enough to index N entries.
    initial begin
        if (A < $clog2(N))
            $error("%m: A=%0d is too narrow for N=%0d; need at least %0d address bits",
                   A, N, $clog2(N));
    end

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // State encoding
        S_IDLE       = 3'b000,                  // Waiting for i_arm to start transfer
        S_PREFETCH   = 3'b001,                  // Issue first BRAM read; data arrives next cycle. No FIFO write yet.
        S_STREAM     = 3'b010,                  // Stream data from BRAM to FIFO
        S_LAST_WRITE = 3'b011,                  // Write last word to FIFO
        S_DONE       = 3'b100                   // Transfer complete; Return to S_IDLE next cycle.
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t        c_next_state;                // Next state (combinational)
    state_t        r_state;                     // Current state (registered)
    reg [A-1:0]    r_bram_addr;                 // Registered BRAM address counter

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_bram_wdata = {D{1'b0}};            // Read-only — write data permanently zero
    assign o_busy       = (r_state != S_IDLE) && (r_state != S_DONE);
    assign o_done       = (r_state == S_DONE);

    always_comb begin : OUTPUT_DECODE
        // Defaults — prevent latches           //---------------------------------------
        c_next_state = r_state;                 // Default to hold state (no transition)
        o_bram_ena   = 1'b0;                    // Default to no BRAM read
        o_bram_wena  = {B{1'b0}};               // Default to no BRAM write
        o_bram_addr  = r_bram_addr;             // Default to hold current address
        o_fifo_wena  = 1'b0;                    // Default to no FIFO write
        o_fifo_wdat  = {D{1'b0}};               // Default to zero data (valid only when o_fifo_wena=1)

        case (r_state)
            // -----------------------------------------------------------------------
            // S_IDLE — wait for i_arm
            // -----------------------------------------------------------------------
            S_IDLE: begin
                if (i_arm)
                    c_next_state = S_PREFETCH;
            end

            // -----------------------------------------------------------------------
            // S_PREFETCH — issue first BRAM read; data arrives next cycle.
            //              Do not write to FIFO yet (i_bram_rdata is stale).
            // -----------------------------------------------------------------------
            S_PREFETCH: begin
                o_bram_ena = 1'b1;
                if (!i_arm)
                    c_next_state = S_IDLE;
                else
                    c_next_state = S_STREAM;
            end

            // -----------------------------------------------------------------------
            // S_STREAM — i_bram_rdata holds the word from the previous cycle.
            //            Write to FIFO and issue next read; stall when full.
            // -----------------------------------------------------------------------
            S_STREAM: begin
                o_fifo_wdat = i_bram_rdata;
                if (!i_arm) begin
                    c_next_state = S_IDLE;
                end
                else if (!i_fifo_full) begin
                    o_fifo_wena = 1'b1;
                    o_bram_ena  = 1'b1;
                    if (r_bram_addr == (N - 1))
                        c_next_state = S_LAST_WRITE;
                end
                // else: i_fifo_full → stall (o_bram_ena=0 preserves i_bram_rdata)
            end

            // -----------------------------------------------------------------------
            // S_LAST_WRITE — drain final pipeline word into FIFO.
            // -----------------------------------------------------------------------
            S_LAST_WRITE: begin
                o_fifo_wdat = i_bram_rdata;
                if (!i_arm) begin
                    c_next_state = S_IDLE;
                end
                else if (!i_fifo_full) begin
                    o_fifo_wena  = 1'b1;
                    c_next_state = S_DONE;
                end
            end

            // -----------------------------------------------------------------------
            // S_DONE — transfer complete; return to S_IDLE next cycle.
            // -----------------------------------------------------------------------
            S_DONE: begin
                c_next_state = S_IDLE;
            end

            // -----------------------------------------------------------------------
            // default — safe landing
            // -----------------------------------------------------------------------
            default: begin
                c_next_state = S_IDLE;
            end
        endcase
    end : OUTPUT_DECODE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : STATE_REG
        if (!i_rst_n) begin
            r_state     <= S_IDLE;
            r_bram_addr <= '0;
        end
        else begin
            r_state <= c_next_state;

            case (r_state)
                S_IDLE:       r_bram_addr <= '0;
                S_PREFETCH:   r_bram_addr <= r_bram_addr + 1'b1;
                S_STREAM:     if (!i_fifo_full)
                                  r_bram_addr <= r_bram_addr + 1'b1;
                S_DONE:       r_bram_addr <= '0;
                default:      r_bram_addr <= '0;
            endcase
        end
    end : STATE_REG

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------

endmodule : bram_to_fifo
`default_nettype wire
