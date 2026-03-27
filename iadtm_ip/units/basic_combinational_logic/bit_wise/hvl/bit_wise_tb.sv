//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International 
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// Project Name: basic_combinational_logic
// Unit Name:    bit_wise
// Design Name:  bit_wise_tb
// Module Name:  UVM Test Bench for testing bitwise designs.
// Dependencies:
//-----------------------------------------------------------------------------
`ifndef __BIT_WISE_TB__SV
    `define __BIT_WISE_TB__SV 
module bit_wise_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter string  dut   = "unary_and",   // Design Under Test
    parameter string  model = "behavioral", // Model type
    parameter integer n     = 32,           // Bit-width
    parameter integer o     = $clog2(n)     //
);
    import uvm_pkg::*;
    // import bit_wise_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    logic [n-1:0] bit_wise_and_c;
    logic [n-1:0] bit_wise_nand_c;
    logic [n-1:0] bit_wise_or_c;
    logic [n-1:0] bit_wise_nor_c;
    logic [n-1:0] bit_wise_xor_c;
    logic [n-1:0] bit_wise_xnor_c;
    logic [n-1:0] bit_wise_not_c;
    logic [n-1:0] bit_wise_shift_left_c;
    logic [n-1:0] bit_wise_shift_right_c;

    // ...existing code...

    // //-------------------------------------------------------------------------
    // // UVM Test Start
