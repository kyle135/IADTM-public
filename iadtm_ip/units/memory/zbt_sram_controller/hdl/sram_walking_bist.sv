//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sram_walking_bist.sv
//  Module:      sram_walking_bist
//  Description:
//      Generic built-in self-test sequencer for a simple synchronous memory
//      command interface (i_req/i_wr_en/i_addr/i_byte_en/i_wdata, o_rdata +
//      o_rdata_valid one cycle later) - written against zbt_sram_controller
//      but not specific to it. Two phases:
//
//        1. Data-pattern test: writes/reads back a fixed set of bit patterns
//           (all-0, all-1, alternating, nibble-alternating) at one fixed
//           address, exercising every data and byte-enable line.
//        2. Walking-address test: writes address-as-data to WALK_COUNT
//           addresses spread evenly across the full 2**AW address space
//           (stride = 2**AW / WALK_COUNT), then reads every one back and
//           checks it still reads as its own address. Catches stuck-at or
//           shorted address lines without exhaustively covering every
//           location, which would take far too long for a power-on BIST.
//
//      Sticky o_pass/o_fail latch until reset; o_done pulses high once and
//      stays high when the whole program finishes.
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module sram_walking_bist
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW          = 24,          // Memory word-address width (bits)
    parameter integer DW          = 32,          // Memory data width (bits)
    parameter [AW-1:0] PATTERN_ADDR = '0,        // Fixed address used by the data-pattern phase
    parameter integer WALK_COUNT  = 64           // Number of addresses exercised by the walking-address phase
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock (shared with the memory controller)
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Memory command interface (master)        // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_req,                // 1 = issue an access this cycle
    output reg             o_wr_en,              // 1 = write, 0 = read
    output reg  [AW-1:0]   o_addr,               // Word address
    output reg  [(DW/8)-1:0] o_byte_en,          // Per-byte write enable (active-high)
    output reg  [DW-1:0]   o_wdata,              // Write data
    input  wire [DW-1:0]   i_rdata,              // Read data (valid when i_rdata_valid)
    input  wire            i_rdata_valid,        // 1-cycle pulse: i_rdata is valid this cycle
    //------------------------------------------//---------------------------------------
    // Results (sticky until reset)             // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_done,               // 1 once both phases have finished
    output reg             o_pattern_pass,       // Data-pattern phase: all patterns matched
    output reg             o_pattern_fail,       // Data-pattern phase: at least one mismatch
    output reg             o_walk_pass,          // Walking-address phase: every address matched
    output reg             o_walk_fail           // Walking-address phase: at least one mismatch
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer NUM_PATTERNS = 6;
    /* verilator lint_off WIDTH */
    localparam [AW-1:0] WALK_STRIDE = (({{(32-AW){1'b0}}, {AW{1'b1}}} + 1) / WALK_COUNT); // 2**AW / WALK_COUNT
    /* verilator lint_on WIDTH */

    function [DW-1:0] pattern_of(input integer idx);
        case (idx)
            0: pattern_of = {DW{1'b0}};
            1: pattern_of = {DW{1'b1}};
            2: pattern_of = {(DW/4){4'hA}};
            3: pattern_of = {(DW/4){4'h5}};
            4: pattern_of = {(DW/8){8'h0F}};
            default: pattern_of = {(DW/8){8'hF0}};
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        S_PAT_WRITE, S_PAT_WRITE_WAIT, S_PAT_READ, S_PAT_READ_WAIT, S_PAT_EVAL,
        S_WALK_WRITE, S_WALK_WRITE_WAIT, S_WALK_WRITE_NEXT,
        S_WALK_READ, S_WALK_READ_WAIT, S_WALK_READ_EVAL, S_WALK_READ_NEXT,
        S_DONE
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t          r_state;
    integer           r_pattern_idx;              // Which of NUM_PATTERNS is in flight
    integer           r_walk_idx;                 // Which of WALK_COUNT addresses is in flight
    reg               r_pattern_mismatch;          // Sticky mismatch flag within the pattern phase
    reg               r_walk_mismatch;             // Sticky mismatch flag within the walking-address phase

    // Plain continuous assignment (implicit truncation to AW bits) instead of
    // a SystemVerilog width-cast: sv2v lowers a `AW'(...)` cast into a
    // parameterized function whose port XST 14.7 refuses to elaborate
    // ("Illegal reference to parameter 'AW' in parameter expression").
    /* verilator lint_off WIDTH */
    wire [AW-1:0] w_walk_addr = WALK_STRIDE * r_walk_idx;
    /* verilator lint_on WIDTH */

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state            <= S_PAT_WRITE;
            r_pattern_idx      <= 0;
            r_walk_idx         <= 0;
            r_pattern_mismatch <= 1'b0;
            r_walk_mismatch    <= 1'b0;
            o_req              <= 1'b0;
            o_wr_en            <= 1'b0;
            o_addr             <= '0;
            o_byte_en          <= '0;
            o_wdata            <= '0;
            o_done             <= 1'b0;
            o_pattern_pass     <= 1'b0;
            o_pattern_fail     <= 1'b0;
            o_walk_pass        <= 1'b0;
            o_walk_fail        <= 1'b0;
        end
        else begin
            o_req <= 1'b0;          // default: no access unless a state below drives one

            case (r_state)
                //-------------------------------------------------------------------
                // Phase 1: data-pattern test at a single fixed address
                //-------------------------------------------------------------------
                S_PAT_WRITE: begin
                    o_req     <= 1'b1;
                    o_wr_en   <= 1'b1;
                    o_addr    <= PATTERN_ADDR;
                    o_byte_en <= {(DW/8){1'b1}};
                    o_wdata   <= pattern_of(r_pattern_idx);
                    r_state   <= S_PAT_WRITE_WAIT;
                end
                S_PAT_WRITE_WAIT: begin
                    r_state <= S_PAT_READ;
                end
                S_PAT_READ: begin
                    o_req   <= 1'b1;
                    o_wr_en <= 1'b0;
                    o_addr  <= PATTERN_ADDR;
                    r_state <= S_PAT_READ_WAIT;
                end
                S_PAT_READ_WAIT: begin
                    r_state <= S_PAT_EVAL;
                end
                S_PAT_EVAL: begin
                    if (i_rdata_valid) begin
                        if (i_rdata != pattern_of(r_pattern_idx))
                            r_pattern_mismatch <= 1'b1;

                        if (r_pattern_idx == NUM_PATTERNS - 1) begin
                            if (r_pattern_mismatch || (i_rdata != pattern_of(r_pattern_idx)))
                                o_pattern_fail <= 1'b1;
                            else
                                o_pattern_pass <= 1'b1;
                            r_state <= S_WALK_WRITE;
                        end
                        else begin
                            r_pattern_idx <= r_pattern_idx + 1;
                            r_state       <= S_PAT_WRITE;
                        end
                    end
                    else begin
                        r_state <= S_PAT_EVAL;   // wait for the read-data pulse
                    end
                end

                //-------------------------------------------------------------------
                // Phase 2: walking-address test (address-as-data)
                //-------------------------------------------------------------------
                S_WALK_WRITE: begin
                    o_req     <= 1'b1;
                    o_wr_en   <= 1'b1;
                    o_addr    <= w_walk_addr;
                    o_byte_en <= {(DW/8){1'b1}};
                    o_wdata   <= {{(DW-AW){1'b0}}, w_walk_addr};
                    r_state   <= S_WALK_WRITE_WAIT;
                end
                S_WALK_WRITE_WAIT: begin
                    r_state <= S_WALK_WRITE_NEXT;
                end
                S_WALK_WRITE_NEXT: begin
                    if (r_walk_idx == WALK_COUNT - 1) begin
                        r_walk_idx <= 0;
                        r_state    <= S_WALK_READ;
                    end
                    else begin
                        r_walk_idx <= r_walk_idx + 1;
                        r_state    <= S_WALK_WRITE;
                    end
                end
                S_WALK_READ: begin
                    o_req   <= 1'b1;
                    o_wr_en <= 1'b0;
                    o_addr  <= w_walk_addr;
                    r_state <= S_WALK_READ_WAIT;
                end
                S_WALK_READ_WAIT: begin
                    r_state <= S_WALK_READ_EVAL;
                end
                S_WALK_READ_EVAL: begin
                    if (i_rdata_valid) begin
                        if (i_rdata != {{(DW-AW){1'b0}}, w_walk_addr})
                            r_walk_mismatch <= 1'b1;
                        r_state <= S_WALK_READ_NEXT;
                    end
                    else begin
                        r_state <= S_WALK_READ_EVAL;
                    end
                end
                S_WALK_READ_NEXT: begin
                    if (r_walk_idx == WALK_COUNT - 1) begin
                        if (r_walk_mismatch)
                            o_walk_fail <= 1'b1;
                        else
                            o_walk_pass <= 1'b1;
                        r_state <= S_DONE;
                    end
                    else begin
                        r_walk_idx <= r_walk_idx + 1;
                        r_state    <= S_WALK_READ;
                    end
                end

                S_DONE: begin
                    o_done <= 1'b1;
                end

                default: begin
                    r_state <= S_DONE;
                end
            endcase
        end
    end

endmodule : sram_walking_bist
`default_nettype wire
