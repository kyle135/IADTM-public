//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
    //------------------------------------------//---------------------------------------
    // Fetch Client Signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_fetch_req,           // Fetch request signal
    input  wire          i_fetch_wr,            // Fetch write signal
    input  wire [A-1:0]  i_fetch_adr,           // Fetch address
    input  wire [D-1:0]  i_fetch_wdat,          // Fetch write data
    input  wire [  2:0]  i_fetch_fc,            // Fetch function code
    output logic         o_fetch_busy,          // Fetch busy signal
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
    output logic         o_vma_n,               // M6800 valid memory address
    output logic         o_e,                   // M6800 enable (CLK/10)
    output logic         o_clk,                 // Derived CPU clock
    output logic         o_cycle_act,           // A bus cycle is in progress
    output logic         o_float                // Bus released (rerun wait / halted)
);


    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic         r_owner_val;                  // Owner valid flag
    logic         r_owner_stack;                // Owner is stack
    logic         r_done_val;                   // Done valid flag
    logic         r_done_stack;                 // Done is stack
    logic         r_done_err;                   // Done with error
    logic         r_done_vpa;                   // Done by /VPA (IACK autovector)
    logic         w_bus_req;                    // Bus request flag
    logic         w_bus_wr;                     // Bus write flag
    logic         w_bus_byte;                   // Bus byte-transfer flag
    logic [A-1:0] w_bus_adr;                    // Bus address
    logic [D-1:0] w_bus_wdat;                   // Bus write data
    logic [  2:0] w_bus_fc;                     // Bus function code
    logic         w_bus_busy;                   // Bus busy flag
    logic         w_bus_done;                   // Bus done flag
    logic         w_bus_err;                    // Bus error flag
    logic         w_bus_vpa;                    // Bus IACK ended in /VPA
    logic [D-1:0] w_bus_rdat;                   // Bus read data
    logic [A-1:0] r_cyc_adr;                    // In-flight cycle's byte address
    logic         r_cyc_wr;                     // In-flight cycle's direction
    logic [  2:0] r_cyc_fc;                     // In-flight cycle's function code

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_bus_req = !r_owner_val &&              // If there is no current owner
                       !w_bus_busy &&               // And the bus is not busy
                       (i_stack_req || i_fetch_req);// And there is a stack or fetch request
    assign w_bus_wr = i_stack_req ? i_stack_wr :    // If stack request, use stack write
                                    i_fetch_wr;     // Otherwise use fetch write
    assign w_bus_byte = i_stack_req && i_stack_byte;// Fetches are always whole words
    assign w_bus_adr = i_stack_req ? i_stack_adr :  // If stack request, use stack address
                                     i_fetch_adr;   // Otherwise use fetch address
    assign w_bus_wdat = i_stack_req ? i_stack_wdat :// If stack request, use stack write data
                                      i_fetch_wdat; // Otherwise use fetch write data
    assign w_bus_fc   = i_stack_req ? i_stack_fc :  // If stack request, use stack function code
                                      i_fetch_fc;   // Otherwise use fetch function code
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
    //
    // Tried routing this combinationally off w_bus_done/r_owner_* instead (to save
    // the extra cycle for Gate 13 cycle-accurate timing): that exposes a 1-cycle
    // race in the ownership handoff (a new owner's grant decision landing on the
    // very edge the previous owner's r_owner_val clears sees the old, not-yet-
    // cleared value, so neither client owns the bus that cycle) -- caught by
    // mot_68000_bus_arbiter_tb.sv's back-to-back stack-then-fetch ownership test.
    // This register is load-bearing, not redundant; see doc/mc68000_timing_tables.md.
    assign o_fetch_done = r_done_val & !r_done_stack;
    assign o_stack_done = r_done_val & r_done_stack;
    // Assign read data to both fetch and stack outputs //-----------------------------
    assign o_fetch_err = r_done_val & r_done_err & !r_done_stack;
    assign o_stack_err = r_done_val & r_done_err & r_done_stack;
    assign o_stack_vpa = r_done_val & r_done_vpa & r_done_stack;
    assign o_fetch_rdat = w_bus_rdat;
    assign o_stack_rdat = w_bus_rdat;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Owner and Done Registers Management
    always_ff @(posedge i_clk or negedge i_rst_n) begin : OWNER
        if (!i_rst_n) begin                             // Asynchronous reset: clear all owner and done registers
            r_owner_val <= 1'b0;                        // Clear the owner valid register
            r_owner_stack <= 1'b0;                      // Clear the owner stack register
            r_done_val  <= 1'b0;                        // Clear the done valid register
            r_done_stack  <= 1'b0;                      // Clear the done stack register
            r_done_err  <= 1'b0;                        // Clear the done error register
            r_done_vpa  <= 1'b0;
            r_cyc_adr   <= '0;
            r_cyc_wr    <= 1'b0;
            r_cyc_fc    <= 3'b000;
            o_fault_adr <= '0;
            o_fault_rd  <= 1'b0;
            o_fault_fc  <= 3'b000;
        end else begin
            r_done_val <= w_bus_done;                   // Update the done valid register with the bus done signal

            if (w_bus_done) begin                       // If the bus cycle is done, update the done stack and error registers accordingly
                r_done_stack <= r_owner_stack;          // Update the done stack with the current stack request
                r_done_err <= w_bus_err;                // Update the done error register with the bus error signal
                r_done_vpa <= w_bus_vpa;
                if (w_bus_err) begin                    // Capture the faulting cycle for the group-0 frame
                    o_fault_adr <= r_cyc_adr;
                    o_fault_rd  <= !r_cyc_wr;
                    o_fault_fc  <= r_cyc_fc;
                end
            end                                         //
            if (!r_owner_val && w_bus_req) begin        // If the bus request is received and no owner
                r_owner_val <= 1'b1;                    // Grant ownership to the requester
                r_owner_stack <= i_stack_req;           // Update the owner stack with the current stack request
                r_cyc_adr <= w_bus_adr;
                r_cyc_wr  <= w_bus_wr;
                r_cyc_fc  <= w_bus_fc;
            end                                         //
            else if (r_owner_val && w_bus_done) begin   // If the current owner has completed the bus cycle
                r_owner_val <= 1'b0;                    // Release ownership
            end
        end
    end : OWNER

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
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
        //-----------------------------//------------------------------------------------
        // Bus Signals                 // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_req      ( w_bus_req      ), // [ 1] Bus request signal
        .i_wr       ( w_bus_wr       ), // [ 1] Write enable signal
        .i_byte     ( w_bus_byte     ), // [ 1] Byte transfer
        .i_adr      ( w_bus_adr      ), // [32] Address bus
        .i_wdat     ( w_bus_wdat     ), // [32] Write data bus
        .i_fc       ( w_bus_fc       ), // [ 3] Function code
        .i_hold     ( i_hold         ), // [ 1] Bus granted away
        .i_dtack_n  ( i_dtack_n      ), // [ 1] Data transfer acknowledge (active low)
        .i_berr_n   ( i_berr_n       ), // [ 1] Bus error (active low)
        .i_vpa_n    ( i_vpa_n        ), // [ 1] Valid peripheral address (active low)
        .i_halt_n   ( i_halt_n       ), // [ 1] Halt (active low)
        .t_dat      ( t_dat          ), // [32] Transfer data bus
        .o_busy     ( w_bus_busy     ), // [ 1] Busy signal
        .o_done     ( w_bus_done     ), // [ 1] Transfer complete signal (Done signal)
        .o_err      ( w_bus_err      ), // [ 1] Error signal
        .o_vpa      ( w_bus_vpa      ), // [ 1] IACK ended in /VPA
        .o_rdat     ( w_bus_rdat     ), // [32] Read data bus
        .o_as_n     ( o_as_n         ), // [ 1] Address strobe (active low)
        .o_rd_wr_n  ( o_rd_wr_n      ), // [ 1] Read/Write control (active low for read)
        .o_uds_n    ( o_uds_n        ), // [ 1] Upper data strobe (active low)
        .o_lds_n    ( o_lds_n        ), // [ 1] Lower data strobe (active low)
        .o_adr      ( o_adr          ), // [32] Address bus
        .o_fc       ( o_fc           ), // [ 3] Function code
        .o_wdat     ( o_wdat         ), // [32] Write data bus
        .o_dat_oe   ( o_dat_oe       ), // [ 1] Data bus drive enable
        .o_vma_n    ( o_vma_n        ), // [ 1] M6800 valid memory address
        .o_e        ( o_e            ), // [ 1] M6800 enable
        .o_clk      ( o_clk          ), // [ 1] Derived CPU clock
        .o_cycle_act( o_cycle_act    ), // [ 1] Bus cycle in progress
        .o_float    ( o_float        ));// [ 1] Bus released

endmodule : mot_68000_bus_arbiter
`default_nettype wire
