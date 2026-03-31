//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_interface
// Description:  UVM Interface for apb_memory_interface verification.
//               Wraps all APB and memory-side signals. Provides drive/capture
//               tasks for the UVM driver and monitor.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface apb_memory_interface_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D = 32,           // Data path width in bits
    parameter integer A = 10,           // Address width in bits
    parameter integer B = D / 8,        // Number of byte lanes
    parameter integer O = 1             // Width of Slave Select bus in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Reset
    //-------------------------------------------------------------------------
    logic         presetn;              // Active-Low Reset

    //-------------------------------------------------------------------------
    // APB Master Signals (driven by UVM Driver)
    //-------------------------------------------------------------------------
    logic [A-1:0] paddr;                // Address
    logic [  2:0] pprot;                // Protection type
    logic [O-1:0] pselx;                // Slave Select
    logic         penable;              // Enable
    logic         pwrite;               // Direction (1=write, 0=read)
    logic [D-1:0] pwdata;               // Write Data
    logic [B-1:0] pstrb;                // Write Strobes

    //-------------------------------------------------------------------------
    // APB Slave Signals (driven by DUT)
    //-------------------------------------------------------------------------
    logic         pready;               // Ready
    logic [D-1:0] prdata;               // Read Data
    logic         pslverr;              // Transfer Error

    //-------------------------------------------------------------------------
    // Memory Interface Signals (observable — between DUT and Memory)
    //-------------------------------------------------------------------------
    logic         mem_wena;             // Memory Write Enable
    logic [A-1:0] mem_addr;             // Memory Address
    logic [D-1:0] mem_wdat;             // Memory Write Data
    logic         mem_rena;             // Memory Read Enable
    logic [D-1:0] mem_rdat;             // Memory Read Data

    //-------------------------------------------------------------------------
    // Drive APB Setup Phase
    //-------------------------------------------------------------------------
    task drive_setup;
    input logic [A-1:0] i_addr;
    input logic         i_write;
    input logic [D-1:0] i_wdata;
    input logic [B-1:0] i_strb;
    begin
        paddr   = i_addr;
        pprot   = 3'b000;
        pselx   = {O{1'b1}};
        penable = 1'b0;
        pwrite  = i_write;
        pwdata  = i_wdata;
        pstrb   = i_write ? i_strb : {B{1'b0}};
    end
    endtask : drive_setup

    //-------------------------------------------------------------------------
    // Drive APB Access Phase
    //-------------------------------------------------------------------------
    task drive_access;
    begin
        penable = 1'b1;
    end
    endtask : drive_access

    //-------------------------------------------------------------------------
    // Drive APB Idle Phase (deassert all master signals)
    //-------------------------------------------------------------------------
    task drive_idle;
    begin
        paddr   = {A{1'b0}};
        pprot   = 3'b000;
        pselx   = {O{1'b0}};
        penable = 1'b0;
        pwrite  = 1'b0;
        pwdata  = {D{1'b0}};
        pstrb   = {B{1'b0}};
    end
    endtask : drive_idle

    //-------------------------------------------------------------------------
    // Capture APB Response
    //-------------------------------------------------------------------------
    task capture_response;
    output logic [D-1:0] o_rdata;
    output logic         o_slverr;
    begin
        o_rdata  = prdata;
        o_slverr = pslverr;
    end
    endtask : capture_response

    //-------------------------------------------------------------------------
    // Capture APB Inputs (for Monitor → Predictor path)
    //-------------------------------------------------------------------------
    task capture_inputs;
    output logic [A-1:0] o_addr;
    output logic         o_write;
    output logic [D-1:0] o_wdata;
    output logic [B-1:0] o_strb;
    begin
        o_addr  = paddr;
        o_write = pwrite;
        o_wdata = pwdata;
        o_strb  = pstrb;
    end
    endtask : capture_inputs

endinterface : apb_memory_interface_interface
