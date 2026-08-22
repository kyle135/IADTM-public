//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_interface.sv
// Description:  SystemVerilog interface for coprocessor_0 UVM verification.
//---------------------------------------------------------------------------
`timescale 1ns/1ns
interface coprocessor_0_interface
#(  parameter integer D = 32,
    // CP0 cp0_addr is the MIPS32r2 {rd[4:0], sel[2:0]} composite — 8 bits.
    parameter integer O = 8  )
(   input  wire       i_clk     );

    logic          i_rst_n;

    // Inputs (driven to DUT)
    logic          cp0_en;
    logic          cp0_we;
    logic [O-1:0]  cp0_addr;
    logic [D-1:0]  cp0_wdata;
    logic [  2:0]  cp0_tlbop;

    // Outputs (from DUT)
    logic [D-1:0]  cp0_rdata;
    logic          cp0_ready;
    logic          cp0_usable;
    logic          tlb_we;
    logic [  4:0]  tlb_index;
    logic [ 31:0]  tlb_entry_hi;
    logic [ 31:0]  tlb_entry_lo;
    logic [  5:0]  tlb_asid;

    task drive_inputs;
    input logic          i_cp0_en;
    input logic          i_cp0_we;
    input logic [O-1:0]  i_cp0_addr;
    input logic [D-1:0]  i_cp0_wdata;
    input logic [  2:0]  i_cp0_tlbop;
    begin
        cp0_en    = i_cp0_en;
        cp0_we    = i_cp0_we;
        cp0_addr  = i_cp0_addr;
        cp0_wdata = i_cp0_wdata;
        cp0_tlbop = i_cp0_tlbop;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic          o_cp0_en;
    output logic          o_cp0_we;
    output logic [O-1:0]  o_cp0_addr;
    output logic [D-1:0]  o_cp0_wdata;
    output logic [  2:0]  o_cp0_tlbop;
    begin
        #1ns;
        o_cp0_en    = cp0_en;
        o_cp0_we    = cp0_we;
        o_cp0_addr  = cp0_addr;
        o_cp0_wdata = cp0_wdata;
        o_cp0_tlbop = cp0_tlbop;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [D-1:0]  o_cp0_rdata;
    output logic          o_cp0_ready;
    output logic          o_cp0_usable;
    output logic          o_tlb_we;
    output logic [  4:0]  o_tlb_index;
    output logic [ 31:0]  o_tlb_entry_hi;
    output logic [ 31:0]  o_tlb_entry_lo;
    output logic [  5:0]  o_tlb_asid;
    begin
        #1ns;
        o_cp0_rdata    = cp0_rdata;
        o_cp0_ready    = cp0_ready;
        o_cp0_usable   = cp0_usable;
        o_tlb_we       = tlb_we;
        o_tlb_index    = tlb_index;
        o_tlb_entry_hi = tlb_entry_hi;
        o_tlb_entry_lo = tlb_entry_lo;
        o_tlb_asid     = tlb_asid;
    end
    endtask : capture_outputs

endinterface : coprocessor_0_interface
