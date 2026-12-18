//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ml505_ahb_arb2.sv
//  Module:      ml505_ahb_arb2
//  Description:
//      Shares the ML505's data bus between the CPU's AHB-Lite data port and a second
//      master that makes one transfer at a time (the PCIe endpoint's bridge). The CPU's
//      port passes straight through until the second master asks for the bus.
//
//      The CPU can present its next address in the same cycle its data phase
//      completes, so it may never leave the bus idle. When the second master is
//      waiting, the arbiter therefore lets the CPU's current data phase complete and
//      holds the CPU's next address phase aside: the CPU sees it accepted, but the
//      slaves do not. The second master's transfer follows (address, then data phase,
//      with the CPU held by HREADY low), then the held CPU transfer is replayed as an
//      address phase of its own once that data phase has ended. Its data phase then
//      belongs to the CPU again.
//
//      The replay does not overlap the second master's data phase, although AHB-Lite
//      allows it: the board's slaves take an address phase whenever they are idle and
//      see HSEL and HTRANS (ml505_ahb_sram_arb, for one, has no HREADY input), as the
//      CPU never presents an address during a stalled data phase of its own. Replayed
//      during an SRAM read, the CPU's transfer was taken by the bus but not by the
//      SRAM arbiter, which then ended the CPU's data phase with the second master's
//      read data (or dropped its write); the board bench found it (VER-068).
//
//      S_PASS   bus = CPU; when the second master asks and the bus is ready, the
//               CPU's address phase is held, not passed on.
//      S_ADDR   bus address phase = second master; the CPU waits.
//      S_DATA   second master's data phase; the bus address phase is idle. The CPU
//               waits.
//      S_REPLAY bus address phase = the held CPU transfer, until the bus takes it.
//               The CPU waits.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_arb2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU data port (AHB-Lite master)          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_c_HSEL,             // Select
    input  wire [31:0]    i_c_HADDR,            // Address
    input  wire           i_c_HWRITE,           // Write
    input  wire [2:0]     i_c_HSIZE,            // Size
    input  wire [1:0]     i_c_HTRANS,           // Transfer type
    input  wire [3:0]     i_c_HPROT,            // Protection
    input  wire [31:0]    i_c_HWDATA,           // Write data (data phase)
    output wire [31:0]    o_c_HRDATA,           // Read data
    output wire           o_c_HREADY,           // Ready
    //------------------------------------------//---------------------------------------
    // Second master: one transfer at a time    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_p_req,              // Request; held until o_p_done
    input  wire [31:0]    i_p_adr,              // Byte address
    input  wire           i_p_wr,               // 1 = write
    input  wire [2:0]     i_p_size,             // Size (HSIZE encoding)
    input  wire [31:0]    i_p_wdata,            // Write data (lanes as on HWDATA)
    output logic          o_p_done,             // One-cycle pulse: transfer complete
    output logic [31:0]   o_p_rdata,            // Read data, valid with o_p_done
    //------------------------------------------//---------------------------------------
    // Bus (to the decoder and slaves)          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_HSEL,               // Select
    output wire [31:0]    o_HADDR,              // Address
    output wire           o_HWRITE,             // Write
    output wire [2:0]     o_HSIZE,              // Size
    output wire [1:0]     o_HTRANS,             // Transfer type
    output wire [3:0]     o_HPROT,              // Protection
    output wire [31:0]    o_HWDATA,             // Write data
    input  wire [31:0]    i_HRDATA,             // Read data
    input  wire           i_HREADY              // Ready
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;  // AHB HTRANS encodings
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [3:0] HPROT_DATA    = 4'b0011; // Data access, privileged

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                  // Arbiter state
        S_PASS   = 2'd0,
        S_ADDR   = 2'd1,
        S_DATA   = 2'd2,
        S_REPLAY = 2'd3
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t        r_state;                     // Arbiter state
    logic          r_held;                      // A CPU address phase is held
    logic [31:0]   r_h_adr;                     // The held transfer's address
    logic          r_h_wr;                      // ... write
    logic [2:0]    r_h_size;                    // ... size
    logic [1:0]    r_h_trans;                   // ... transfer type
    logic [3:0]    r_h_prot;                    // ... protection

    // Combinational signals
    logic          c_c_req;                     // The CPU presents a transfer
    logic          c_take;                      // The second master takes the bus now
    logic          c_sel;                       // Bus address phase
    logic [31:0]   c_adr;
    logic          c_wr;
    logic [2:0]    c_size;
    logic [1:0]    c_trans;
    logic [3:0]    c_prot;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_c_req = i_c_HSEL && i_c_HTRANS[1];
    // In S_PASS, the cycle in which the second master takes over: the bus is ready,
    // so the CPU's data phase (if any) completes now and its address phase this
    // cycle is held instead of reaching the slaves. Not in the cycle o_p_done is
    // high: the requester still holds i_p_req for the transfer that just finished
    // and drops it on this edge.
    assign c_take  = (r_state == S_PASS) && i_p_req && i_HREADY && !o_p_done;

    always_comb begin : BUS_ADDRESS_PHASE
        c_sel   = i_c_HSEL;
        c_adr   = i_c_HADDR;
        c_wr    = i_c_HWRITE;
        c_size  = i_c_HSIZE;
        c_trans = i_c_HTRANS;
        c_prot  = i_c_HPROT;
        case (r_state)
            S_PASS: if (c_take) begin
                c_sel   = 1'b0;
                c_trans = HTRANS_IDLE;
            end
            S_ADDR: begin
                c_sel   = 1'b1;
                c_adr   = i_p_adr;
                c_wr    = i_p_wr;
                c_size  = i_p_size;
                c_trans = HTRANS_NONSEQ;
                c_prot  = HPROT_DATA;
            end
            S_DATA: begin                       // the second master's data phase only
                c_sel   = 1'b0;
                c_trans = HTRANS_IDLE;
            end
            default: begin                      // S_REPLAY: the held CPU transfer
                c_sel   = 1'b1;
                c_adr   = r_h_adr;
                c_wr    = r_h_wr;
                c_size  = r_h_size;
                c_trans = r_h_trans;
                c_prot  = r_h_prot;
            end
        endcase
    end : BUS_ADDRESS_PHASE

    assign o_HSEL     = c_sel;
    assign o_HADDR    = c_adr;
    assign o_HWRITE   = c_wr;
    assign o_HSIZE    = c_size;
    assign o_HTRANS   = c_trans;
    assign o_HPROT    = c_prot;
    // Write data belongs to the data phase: the second master's in S_DATA, otherwise
    // the CPU's.
    assign o_HWDATA   = (r_state == S_DATA) ? i_p_wdata : i_c_HWDATA;
    assign o_c_HRDATA = i_HRDATA;
    assign o_c_HREADY = (r_state == S_PASS) ? i_HREADY : 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ARBITER
        if (!i_rst_n) begin
            r_state   <= S_PASS;
            r_held    <= 1'b0;
            r_h_adr   <= '0;
            r_h_wr    <= 1'b0;
            r_h_size  <= '0;
            r_h_trans <= HTRANS_IDLE;
            r_h_prot  <= '0;
            o_p_done  <= 1'b0;
            o_p_rdata <= '0;
        end
        else begin
            o_p_done <= 1'b0;
            case (r_state)
                S_PASS: if (c_take) begin
                    r_held    <= c_c_req;
                    r_h_adr   <= i_c_HADDR;
                    r_h_wr    <= i_c_HWRITE;
                    r_h_size  <= i_c_HSIZE;
                    r_h_trans <= i_c_HTRANS;
                    r_h_prot  <= i_c_HPROT;
                    r_state   <= S_ADDR;
                end
                S_ADDR: if (i_HREADY) r_state <= S_DATA;
                S_DATA: if (i_HREADY) begin     // second master's data phase ends
                    o_p_done  <= 1'b1;
                    o_p_rdata <= i_HRDATA;
                    r_state   <= r_held ? S_REPLAY : S_PASS;
                end
                default: if (i_HREADY) begin    // S_REPLAY: the bus took the held transfer
                    r_held  <= 1'b0;
                    r_state <= S_PASS;          // its data phase follows
                end
            endcase
        end
    end : ARBITER
endmodule : ml505_ahb_arb2
`default_nettype wire
