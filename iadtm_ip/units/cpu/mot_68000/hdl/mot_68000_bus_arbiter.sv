//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_bus_arbiter.sv
//  Module:      mot_68000_bus_arbiter
//  Description:
//      Shares the asynchronous bus-cycle engine between the instruction fetch client and
//      the stack sequencer. Stack requests have priority so a return or call cannot be
//      interrupted by a fetch. The selected owner is latched until the bus cycle ends;
//      completion, error, and read data are routed only to that owner. Each client
//      supplies the function code for its own cycles. When a cycle ends in /BERR the
//      arbiter latches that cycle's address, direction, and function code, which the
//      top level uses for the group-0 (bus-error) exception frame. Bus-level controls
//      (arbitration hold, /HALT, the M6800 E/VMA pins, the derived CPU clock, and the
//      data-bus and float enables) pass straight through to and from the cycle engine.
//
//      Gate 13: requests are granted whenever the cycle engine is ready, including in S7
//      of the cycle that is ending, so back-to-back transfers have no gap. A stack
//      request is a one-state pulse that is held here until it is granted; the fetch
//      client holds its own request until o_fetch_grant. Completion is routed in S7
//      itself (a state earlier than the cycle engine's registered pulse).
//
//      TAS's read (i_stack_rmw) locks the engine: no fetch is granted between it and its
//      write, which the engine runs as one bus cycle.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_arbiter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 24,                   // Address bus width
    parameter integer D = 16                    // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // Clock signal
    input  wire          i_rst_n,               // Active-low reset signal
    input  wire          i_ce,                  // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Fetch Client Signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_fetch_req,           // Fetch request signal
    input  wire          i_fetch_wr,            // Fetch write signal
    input  wire [A-1:0]  i_fetch_adr,           // Fetch address
    input  wire [D-1:0]  i_fetch_wdat,          // Fetch write data
    input  wire [  2:0]  i_fetch_fc,            // Fetch function code
    output logic         o_fetch_busy,          // Fetch busy signal
    output logic         o_fetch_grant,         // Fetch request accepted this state
    output logic         o_fetch_done,          // Fetch done signal
    output logic         o_fetch_err,           // Fetch error signal
    output logic [D-1:0] o_fetch_rdat,          // Fetch read data
    //------------------------------------------//---------------------------------------
    // Stack Client Signals                     // Descriptions
    //------------------------------------------//---------------------------------------  
    input  wire          i_stack_req,           // Stack request signal
    input  wire          i_stack_wr,            // Stack write signal
    input  wire [A-1:0]  i_stack_adr,           // Stack address   
    input  wire [D-1:0]  i_stack_wdat,          // Stack write data
    input  wire [  2:0]  i_stack_fc,            // Stack function code (111 = IACK)
    input  wire          i_stack_byte,          // Stack byte transfer (fetch is always word)
    input  wire          i_stack_rmw,           // TAS's read: no fetch until its write has run
    input  wire          i_stack_ok,            // The program reads due before a stack cycle have gone out
    input  wire          i_stack_drop,          // Forget a stack request that is waiting
    output wire          o_stack_ending,        // Two states before a stack cycle completes without an error
    output logic         o_stack_grant,         // Stack request accepted this state
    output logic         o_stack_busy,          // Stack busy signal
    output logic         o_stack_done,          // Stack done signal
    output logic         o_stack_err,           // Stack error signal
    output logic         o_stack_vpa,           // Stack IACK ended in /VPA (autovector)
    output logic [D-1:0] o_stack_rdat,          // Stack read data
    //------------------------------------------//---------------------------------------
    // Fault capture (last cycle that ended in /BERR)// Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_fault_adr,           // Faulting cycle's byte address
    output logic         o_fault_rd,            // Faulting cycle was a read
    output logic [  2:0] o_fault_fc,            // Faulting cycle's function code
    //------------------------------------------//---------------------------------------
    // Bus Interface Signals                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_dtack_n,             // Data transfer acknowledge (active low)
    input  wire          i_berr_n,              // Bus error (active low)
    input  wire          i_vpa_n,               // Valid peripheral address (active low)
    input  wire          i_halt_n,              // Halt (active low; with /BERR: rerun)
    input  wire          i_hold,                // Bus granted to another master
    input  wire [D-1:0]  t_dat,                 // Data bus input
    output logic         o_as_n,                // Address strobe (active low)
    output logic         o_rd_wr_n,             // Read/Write control (active low for write)
    output logic         o_uds_n,               // Upper data strobe (active low)
    output logic         o_lds_n,               // Lower data strobe (active low)
    output logic [A-1:1] o_adr,                 // Address bus
    output logic [  2:0] o_fc,                  // Function code
    output logic [D-1:0] o_wdat,                // Data bus output
    output logic         o_dat_oe,              // Drive o_wdat onto the data bus
    output logic         o_adr_oe,              // Drive the address lines
    output logic         o_vma_n,               // M6800 valid memory address
    output logic         o_e,                   // M6800 enable (CLK/10)
    output logic         o_clk,                 // Derived CPU clock
    output logic         o_cycle_act,           // A bus cycle is in progress
    output logic         o_wait,                // A wait clock is running
    output logic         o_float                // Bus released (rerun wait / halted)
);


    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic         r_owner_val;                  // A granted cycle is in flight
    logic         r_owner_stack;                // ...and its owner is the stack client
    logic         w_bus_req;                    // Bus request flag
    logic         w_bus_wr;                     // Bus write flag
    logic         w_bus_byte;                   // Bus byte-transfer flag
    logic [A-1:0] w_bus_adr;                    // Bus address
    logic [D-1:0] w_bus_wdat;                   // Bus write data
    logic [  2:0] w_bus_fc;                     // Bus function code
    logic         w_bus_ready;                  // The cycle engine accepts a request now
    logic         w_bus_ending;                 // Two states before that, if there is no error
    logic         w_bus_done;                   // Cycle completes (strobe in S7)
    logic         w_bus_err;                    // ...with /BERR
    logic         w_bus_vpa;                    // ...an IACK answered by /VPA
    logic [D-1:0] w_bus_rdat;                   // Bus read data
    logic [A-1:0] r_cyc_adr;                    // In-flight cycle's byte address
    logic         r_cyc_wr;                     // In-flight cycle's direction
    logic [  2:0] r_cyc_fc;                     // In-flight cycle's function code
    logic         r_dp_v;                       // A stack request is held, not yet granted
    logic         r_dp_wr;
    logic         r_dp_byte;
    logic         r_dp_rmw;
    logic [A-1:0] r_dp_adr;
    logic [D-1:0] r_dp_wdat;
    logic [  2:0] r_dp_fc;
    logic         w_d_v;                        // Stack request pending (held or live)
    logic         w_d_wr;
    logic         w_d_byte;
    logic         w_d_rmw;
    logic         w_bus_lock;                   // Between TAS's read and write
    logic [A-1:0] w_d_adr;
    logic [D-1:0] w_d_wdat;
    logic [  2:0] w_d_fc;
    logic         w_grant_d;                    // Stack request granted this state
    logic         w_grant_f;                    // Fetch request granted this state

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // A stack request that can't be granted at once is held; it beats a fetch, but waits for
    // the ones that go before it on the 68000 (i_stack_ok). Nothing is fetched on the heels of
    // a stack cycle that ended in /BERR: the exception it raises comes next.
    assign w_d_v      = r_dp_v || i_stack_req;
    assign w_d_wr     = r_dp_v ? r_dp_wr   : i_stack_wr;
    assign w_d_byte   = r_dp_v ? r_dp_byte : i_stack_byte;
    assign w_d_rmw    = r_dp_v ? r_dp_rmw  : i_stack_rmw;
    assign w_d_adr    = r_dp_v ? r_dp_adr  : i_stack_adr;
    assign w_d_wdat   = r_dp_v ? r_dp_wdat : i_stack_wdat;
    assign w_d_fc     = r_dp_v ? r_dp_fc   : i_stack_fc;
    assign w_grant_d  = w_bus_ready && w_d_v && i_stack_ok;
    assign w_grant_f  = w_bus_ready && !(w_d_v && i_stack_ok) && i_fetch_req && !w_bus_lock && !o_stack_err;
    assign o_stack_grant = w_grant_d;
    assign o_stack_ending = w_bus_ending && r_owner_val && r_owner_stack;
    assign w_bus_req  = w_grant_d || w_grant_f;
    assign w_bus_wr   = w_grant_d ? w_d_wr   : i_fetch_wr;
    assign w_bus_byte = w_grant_d && w_d_byte;      // Fetches are always whole words
    assign w_bus_adr  = w_grant_d ? w_d_adr  : i_fetch_adr;
    assign w_bus_wdat = w_grant_d ? w_d_wdat : i_fetch_wdat;
    assign w_bus_fc   = w_grant_d ? w_d_fc   : i_fetch_fc;
    assign o_fetch_grant = w_grant_f;
    // Assign output signals using owner/done       //-----------------------------
    assign o_fetch_busy = r_owner_val & !r_owner_stack; // If the owner is valid and not stack, fetch is busy;
    assign o_stack_busy = r_owner_val & r_owner_stack;  // If the owner is valid and stack, stack is busy
    // o_*_done fires on ANY completion (success or /BERR), matching
    // mot_68000_bus_cycle_unit's own o_done convention -- its clients
    // (mot_68000_fetch_sequencer, mot_68000_stack_unit) both check
    // `if (i_bus_done) begin if (i_bus_err) ... end`, expecting err to qualify
    // done rather than exclude it. Making done/err mutually exclusive here (the
    // original bug) meant a real bus error never signaled completion at all,
    // deadlocking the requesting client -- undetected until Gate 8's bus-error
    // exception trigger finally exercised a genuine /BERR through this arbiter.
    assign o_fetch_done = w_bus_done & r_owner_val & !r_owner_stack;
    assign o_stack_done = w_bus_done & r_owner_val & r_owner_stack;
    // Assign read data to both fetch and stack outputs //-----------------------------
    assign o_fetch_err = w_bus_done & w_bus_err & r_owner_val & !r_owner_stack;
    assign o_stack_err = w_bus_done & w_bus_err & r_owner_val & r_owner_stack;
    assign o_stack_vpa = w_bus_done & w_bus_vpa & r_owner_val & r_owner_stack;
    assign o_fetch_rdat = w_bus_rdat;
    assign o_stack_rdat = w_bus_rdat;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Owner and held-request registers
    always_ff @(posedge i_clk or negedge i_rst_n) begin : OWNER
        if (!i_rst_n) begin                             // Asynchronous reset: clear all owner registers
            r_owner_val <= 1'b0;
            r_owner_stack <= 1'b0;
            r_dp_v      <= 1'b0;
            r_dp_wr     <= 1'b0;
            r_dp_byte   <= 1'b0;
            r_dp_rmw    <= 1'b0;
            r_dp_adr    <= '0;
            r_dp_wdat   <= '0;
            r_dp_fc     <= 3'b000;
            r_cyc_adr   <= '0;
            r_cyc_wr    <= 1'b0;
            r_cyc_fc    <= 3'b000;
            o_fault_adr <= '0;
            o_fault_rd  <= 1'b0;
            o_fault_fc  <= 3'b000;
        end else if (i_ce) begin
            if (w_bus_done && w_bus_err) begin          // Capture the faulting cycle for the group-0 frame
                o_fault_adr <= r_cyc_adr;
                o_fault_rd  <= !r_cyc_wr;
                o_fault_fc  <= r_cyc_fc;
            end
            if (i_stack_drop) begin
                r_dp_v    <= 1'b0;
            end else if (i_stack_req && !w_grant_d) begin        // Hold a stack request until it is granted
                r_dp_v    <= 1'b1;
                r_dp_wr   <= i_stack_wr;
                r_dp_byte <= i_stack_byte;
                r_dp_rmw  <= i_stack_rmw;
                r_dp_adr  <= i_stack_adr;
                r_dp_wdat <= i_stack_wdat;
                r_dp_fc   <= i_stack_fc;
            end else if (w_grant_d) begin
                r_dp_v    <= 1'b0;
            end
            if (w_bus_req) begin                        // A new cycle is granted (maybe in S7 of the old one)
                r_owner_val   <= 1'b1;
                r_owner_stack <= w_grant_d;
                r_cyc_adr <= w_bus_adr;
                r_cyc_wr  <= w_bus_wr;
                r_cyc_fc  <= w_bus_fc;
            end else if (w_bus_done) begin              // The cycle ended and nothing follows
                r_owner_val <= 1'b0;
            end
        end
    end : OWNER

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000_bus_cycle_unit
    #(  //-----------------------------//------------------------------------------------
        // Parameters                  // Descriptions
        //-----------------------------//------------------------------------------------
        .A          ( A             ), // Address bus
        .D          ( D             )) // Data bus
    u_bus_cycle                        //------------------------------------------------
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_clk     ( i_clk          ), // [ 1] Clock signal
        .i_rst_n   ( i_rst_n        ), // [ 1] Active-low reset
        .i_ce      ( i_ce           ), // [ 1] Clock enable
        //-----------------------------//------------------------------------------------
        // Bus Signals                 // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_req      ( w_bus_req      ), // [ 1] Bus request signal
        .o_ending   ( w_bus_ending   ), // [ 1] The cycle will complete without an error
        .i_wr       ( w_bus_wr       ), // [ 1] Write enable signal
        .i_byte     ( w_bus_byte     ), // [ 1] Byte transfer
        .i_rmw      ( w_grant_d && w_d_rmw ), // [ 1] TAS's read
        .i_adr      ( w_bus_adr      ), // [32] Address bus
        .i_wdat     ( w_bus_wdat     ), // [32] Write data bus
        .i_fc       ( w_bus_fc       ), // [ 3] Function code
        .i_hold     ( i_hold         ), // [ 1] Bus granted away
        .i_dtack_n  ( i_dtack_n      ), // [ 1] Data transfer acknowledge (active low)
        .i_berr_n   ( i_berr_n       ), // [ 1] Bus error (active low)
        .i_vpa_n    ( i_vpa_n        ), // [ 1] Valid peripheral address (active low)
        .i_halt_n   ( i_halt_n       ), // [ 1] Halt (active low)
        .t_dat      ( t_dat          ), // [32] Transfer data bus
        .o_busy     (                ), // [ 1] Busy signal (unused: o_ready gates grants)
        .o_ready    ( w_bus_ready    ), // [ 1] A request is accepted now
        .o_done     (                ), // [ 1] Registered done pulse (unused: o_done_now)
        .o_err      (                ), // [ 1] Registered error pulse (unused)
        .o_vpa      (                ), // [ 1] Registered /VPA pulse (unused)
        .o_done_now ( w_bus_done     ), // [ 1] Transfer complete strobe (S7)
        .o_err_now  ( w_bus_err      ), // [ 1] Error signal
        .o_vpa_now  ( w_bus_vpa      ), // [ 1] IACK ended in /VPA
        .o_rdat     ( w_bus_rdat     ), // [32] Read data bus
        .o_as_n     ( o_as_n         ), // [ 1] Address strobe (active low)
        .o_rd_wr_n  ( o_rd_wr_n      ), // [ 1] Read/Write control (active low for read)
        .o_uds_n    ( o_uds_n        ), // [ 1] Upper data strobe (active low)
        .o_lds_n    ( o_lds_n        ), // [ 1] Lower data strobe (active low)
        .o_adr      ( o_adr          ), // [32] Address bus
        .o_fc       ( o_fc           ), // [ 3] Function code
        .o_wdat     ( o_wdat         ), // [32] Write data bus
        .o_dat_oe   ( o_dat_oe       ), // [ 1] Data bus drive enable
        .o_adr_oe   ( o_adr_oe       ), // [ 1] Address bus drive enable
        .o_vma_n    ( o_vma_n        ), // [ 1] M6800 valid memory address
        .o_e        ( o_e            ), // [ 1] M6800 enable
        .o_clk      ( o_clk          ), // [ 1] Derived CPU clock
        .o_cycle_act( o_cycle_act    ), // [ 1] Bus cycle in progress
        .o_lock     ( w_bus_lock     ), // [ 1] Between TAS's read and write
        .o_wait     ( o_wait         ), // [ 1] A wait clock is running
        .o_float    ( o_float        ));// [ 1] Bus released
    /* verilator lint_on PINCONNECTEMPTY */

endmodule : mot_68000_bus_arbiter
`default_nettype wire
