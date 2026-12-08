//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        bram_to_fifo.sv
//  Module:      bram_to_fifo
//  Description:
//      Reads i_length entries from a synchronous BRAM (1-cycle read latency), starting
//      at i_start_addr, and writes them sequentially into a FIFO. Transfer starts when
//      i_arm is asserted and runs until all words are written; i_arm must stay high for
//      the duration. Deasserting i_arm at any point aborts the transfer and returns the
//      FSM to S_IDLE.
//      i_start_addr and i_length are sampled on the clock edge that leaves S_IDLE (the
//      first edge with i_arm high and i_length != 0), so they may change afterwards. A
//      transfer that runs past the top of the A-bit address space wraps to address 0.
//      Backpressure: when i_fifo_full is asserted the module stalls — it stops issuing
//      new BRAM reads and holds i_bram_rdata until the FIFO has space. o_busy is high
//      while any transfer is in progress (S_PREFETCH through S_LAST_WRITE). o_done
//      pulses high for one cycle when the final word is written to the FIFO.
//
//      BIDIR = 1 adds the opposite direction. With i_write_mode high when the transfer
//      starts, i_length words are popped from a FIFO (o_fifo_rena / i_fifo_rdata /
//      i_fifo_empty; the read data is valid the clock after o_fifo_rena, as the
//      asynchronous FIFO delivers it) and written to the BRAM from i_start_addr upwards
//      with the byte enables i_wr_strb (o_bram_ena / o_bram_wena / o_bram_wdata). The BRAM
//      accepts a write every clock, so the transfer runs at one word per clock while the
//      FIFO has data and waits while it is empty. o_busy and o_done behave as for a read
//      transfer. Deasserting i_arm aborts; the word popped from the FIFO but not yet
//      written (at most one) is dropped. With BIDIR = 0 the write mode does not exist and
//      the unit is read-only as before (o_bram_wena and o_bram_wdata stay zero).
//
//  State machine:
// S_IDLE─(i_arm & len!=0)─►S_PREFETCH──►S_STREAM─(last read)─►S_LAST_WRITE──►S_DONE──►S_IDLE
//   ▲                         │ │            │                      │
//   │                         │ └─(len==1)───┼──────────────────────┤
//   │                      ~i_arm          ~i_arm                 ~i_arm
//   └◄────────────────────────┴◄─────────────┴◄──────────────────────┘
//
//  Block diagram:
//       Sync BRAM              bram_to_fifo              FIFO
//   ┌──────────────┐    ┌─────────────────────────┐    ┌───────────┐
//   │  i_bram_addr ╞════╡ o_bram_addr             │    │           │
//   │   i_bram_ena ├────┤ o_bram_ena              │    │           │
//   │  i_bram_wena ├────┤ o_bram_wena (BIDIR)     │    │           │
//   │ i_bram_wdata ╞════╡ o_bram_wdata (BIDIR)    │    │           │
//   │ o_bram_rdata ├────┤ i_bram_rdata            │    │           │
//   │              │    │                  o_busy ├────┤           │
//   │              │    │                  o_done ├────┤           │
//   │              │    │             o_fifo_wena ├────┤ i_wena    │
//   │              │    │             o_fifo_wdat ╞════╡ i_wdat    │
//   │              │    │             i_fifo_full ├────┤ o_full    │
//   └──────────────┘    │ i_clk                   │    └───────────┘
//                       │ i_rst_n                  │
//                       │ i_arm                   │
//                       │ i_start_addr            │
//                       │ i_length                │
//                       └─────────────────────────┘
//
//  BIDIR = 1 adds i_write_mode / i_wr_strb (control), the S_WRITE state (S_IDLE -> S_WRITE
//  -> S_DONE, ~i_arm aborts to S_IDLE) and the FIFO read side o_fifo_rena / i_fifo_rdata /
//  i_fifo_empty.
//
//  Date:        2026-05-02
//---------------------------------------------------------------------------------------
`default_nettype none
module bram_to_fifo
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D  = 32,             // Data bus width in bits
    parameter integer      A  = 32,             // Address bus width in bits
    parameter integer      B  = 4,              // Byte enable bus width in bits
    parameter integer      LW = 16,             // Width of i_length (longest transfer is 2**LW - 1 words)
    parameter integer      BIDIR = 0            // 1 = also transfer FIFO -> BRAM (i_write_mode)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Core clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_arm,               // Start/continue transfer (level-sensitive)
    input  wire [A-1:0]    i_start_addr,        // First BRAM word to read (sampled when the transfer starts)
    input  wire [LW-1:0]   i_length,            // Words to transfer, 0 never starts (sampled when the transfer starts)
    input  wire            i_write_mode,        // 1 = FIFO -> BRAM transfer, 0 = BRAM -> FIFO (BIDIR = 1; sampled when the transfer starts)
    input  wire [B-1:0]    i_wr_strb,           // BRAM byte write-enables for a FIFO -> BRAM transfer (BIDIR = 1; sampled when the transfer starts)
    output wire            o_busy,              // Transfer in progress
    output wire            o_done,              // One-cycle pulse: all i_length words written
    //------------------------------------------//---------------------------------------
    // BRAM read interface                      // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [A-1:0]    o_bram_addr,         // BRAM read address
    input  wire [D-1:0]    i_bram_rdata,        // BRAM read data (valid 1 cycle after ena)
    output wire [D-1:0]    o_bram_wdata,        // BRAM write data (zero unless a FIFO -> BRAM word is being written)
    output reg             o_bram_ena,          // BRAM chip-enable
    output reg  [B-1:0]    o_bram_wena,         // BRAM byte write-enable (zero unless a FIFO -> BRAM word is being written)
    //------------------------------------------//---------------------------------------
    // FIFO write interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_fifo_wena,         // FIFO write enable
    output reg  [D-1:0]    o_fifo_wdat,         // FIFO write data
    input  wire            i_fifo_full,         // FIFO full flag (backpressure)
    //------------------------------------------//---------------------------------------
    // FIFO read interface (BIDIR = 1)          // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_fifo_rena,         // FIFO read enable
    input  wire [D-1:0]    i_fifo_rdata,        // FIFO read data (valid the clock after o_fifo_rena)
    input  wire            i_fifo_empty         // FIFO empty flag
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // State encoding
        S_IDLE       = 3'b000,                  // Waiting for i_arm to start transfer
        S_PREFETCH   = 3'b001,                  // Issue first BRAM read; data arrives next cycle. No FIFO write yet.
        S_STREAM     = 3'b010,                  // Stream data from BRAM to FIFO
        S_LAST_WRITE = 3'b011,                  // Write last word to FIFO
        S_DONE       = 3'b100,                  // Transfer complete; Return to S_IDLE next cycle.
        S_WRITE      = 3'b101                   // FIFO -> BRAM transfer (BIDIR = 1): pop FIFO words, write them to the BRAM
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t        c_next_state;                // Next state (combinational)
    state_t        r_state;                     // Current state (registered)
    reg [A-1:0]    r_bram_addr;                 // Registered BRAM address counter
    reg [LW-1:0]   r_rd_left;                   // BRAM reads still to issue after the prefetch read
    reg [LW-1:0]   r_fetch_left;                // FIFO -> BRAM: words still to pop from the FIFO
    reg [LW-1:0]   r_wr_left;                   // FIFO -> BRAM: words still to write to the BRAM
    reg            r_data_v;                    // FIFO -> BRAM: i_fifo_rdata holds a popped word this clock
    reg [B-1:0]    r_strb;                      // FIFO -> BRAM: byte enables sampled at the start

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_bram_wdata = (BIDIR != 0 && r_state == S_WRITE && r_data_v) ? i_fifo_rdata : {D{1'b0}};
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
        o_fifo_rena  = 1'b0;                    // Default to no FIFO read

        case (r_state)
            // -----------------------------------------------------------------------
            // S_IDLE — wait for i_arm with a non-zero length
            // -----------------------------------------------------------------------
            S_IDLE: begin
                if (i_arm && (i_length != LW'(0))) begin
                    if (BIDIR != 0 && i_write_mode) c_next_state = S_WRITE;
                    else                            c_next_state = S_PREFETCH;
                end
            end

            // -----------------------------------------------------------------------
            // S_WRITE — FIFO -> BRAM. Pop a word whenever the FIFO has one and words are
            //            still due; the word arrives on i_fifo_rdata the next clock and is
            //            written to the BRAM in that clock (the BRAM never stalls).
            // -----------------------------------------------------------------------
            S_WRITE: begin
                if (!i_arm) begin
                    c_next_state = S_IDLE;
                end
                else begin
                    o_fifo_rena = (r_fetch_left != LW'(0)) && !i_fifo_empty;
                    if (r_data_v) begin
                        o_bram_ena  = 1'b1;
                        o_bram_wena = r_strb;
                        if (r_wr_left == LW'(1))
                            c_next_state = S_DONE;
                    end
                end
            end

            // -----------------------------------------------------------------------
            // S_PREFETCH — issue first BRAM read; data arrives next cycle.
            //              Do not write to FIFO yet (i_bram_rdata is stale).
            //              A one-word transfer has nothing more to read.
            // -----------------------------------------------------------------------
            S_PREFETCH: begin
                o_bram_ena = 1'b1;
                if (!i_arm)
                    c_next_state = S_IDLE;
                else if (r_rd_left == LW'(0))
                    c_next_state = S_LAST_WRITE;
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
                    if (r_rd_left == LW'(1))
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
            r_rd_left   <= '0;
            r_fetch_left <= '0;
            r_wr_left   <= '0;
            r_data_v    <= 1'b0;
            r_strb      <= '0;
        end
        else begin
            r_state  <= c_next_state;
            r_data_v <= (r_state == S_WRITE) && o_fifo_rena;

            case (r_state)
                S_IDLE: begin
                    r_bram_addr  <= i_start_addr;
                    r_rd_left    <= i_length - 1'b1;
                    r_fetch_left <= i_length;
                    r_wr_left    <= i_length;
                    r_strb       <= i_wr_strb;
                end
                S_WRITE: begin
                    if (o_fifo_rena)
                        r_fetch_left <= r_fetch_left - 1'b1;
                    if (o_bram_ena) begin
                        r_bram_addr <= r_bram_addr + 1'b1;
                        r_wr_left   <= r_wr_left - 1'b1;
                    end
                end
                S_PREFETCH:   r_bram_addr <= r_bram_addr + 1'b1;
                S_STREAM:     if (!i_fifo_full) begin
                                  r_bram_addr <= r_bram_addr + 1'b1;
                                  r_rd_left   <= r_rd_left - 1'b1;
                              end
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
