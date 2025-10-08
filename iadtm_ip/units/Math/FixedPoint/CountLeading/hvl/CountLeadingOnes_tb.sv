//---------------------------------------------------------------------------------------
//  File:        CountLeadingOnes_tb.sv
//  Module:      CountLeadingOnes_tb
//  Description: Testbench for CountLeadingOnes module. Generates randomized test cases
//               for N-bit input, compares DUT output to DPI-C reference model, and
//               reports mismatches. Dumps VCD for waveform analysis.
//
//  Parameters:  N                - Data path width in bits (default: 32)
//               T                - Number of test cases
//  Inputs:      a [N-1:0]        - Input value to count leading ones
//  Outputs:     c_act [N-1:0]    - Count of leading ones from DUT
//
//  DPI-C Reference Functions:
//               CountLeadingOnes_32, CountLeadingZeros_32
//
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Date:        2025-08-08
//---------------------------------------------------------------------------------------
// CountLeadingZeroes_tb.sv
// Testbench for Divide module (parameterized N-bit signed/unsigned division)
// - Randomized test cases for signed and unsigned division
// - Uses DPI-C imported C functions for reference results
// - Compares DUT output to reference and reports mismatches
//-------------------------------------------------------------------------------
// Parameters:
//   N: Data path width in bits
//   R: Result width in bits (2*N)
//   S: Shift amount width in bits (log2(N))
//   T: Number of test cases
//-------------------------------------------------------------------------------
// Inputs:
//   a              : Operand A (N bits)
//   b              : Operand B (N bits)
//   signed_unsigned: 1 = signed, 0 = unsigned division
//-------------------------------------------------------------------------------
// Outputs:
//   c_act          : Result from DUT (R bits)
//-------------------------------------------------------------------------------
// DPI-C Reference Functions:
//   SignedDivide_32, UnsignedDivide_32
//-------------------------------------------------------------------------------
// Reports number of mismatches and ends simulation
//-------------------------------------------------------------------------------
// Copyright (c) 2025
//-------------------------------------------------------------------------------

module CountLeadingOnes_tb();
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //------------------------------------------------------------------------------------
    // Local Parameters
    //------------------------------------------------------------------------------------
    localparam int D = 32;                  // Data path width in bits
    localparam int R = 2 * D;               // Result width in bits
    localparam int S = $clog2(D);           // Shift amount width in bits
    localparam int T = 1000;                // Number of test cases

    //------------------------------------------------------------------------------------
    // Type Definitions
    //------------------------------------------------------------------------------------
    typedef byte unsigned       uint8_t;
    typedef byte signed         int8_t;
    typedef shortint unsigned   uint16_t;
    typedef shortint signed     int16_t;
    typedef int unsigned        uint32_t;
    typedef int signed          int32_t;
    typedef longint unsigned    uint64_t;
    typedef longint signed      int64_t;

    //------------------------------------------------------------------------------------
    // DPI
    //-----------------------------------------------------------------------------------
    // - A context function is aware of the Verilog scope in which it is imported
    // In our case we don't need to maintain state so pure will be the best approach.
    import "DPI-C" pure function uint32_t CountLeadingOnes_32(
        input uint32_t a);
    import "DPI-C" pure function uint32_t CountLeadingZeros_32(
        input uint32_t a);

    //------------------------------------------------------------------------------------
    // Local Nets
    //------------------------------------------------------------------------------------
    // Test bench stimulus                  //--------------------------------------------
    reg          clk = 1'b1;                // Clock signal
    reg  [D-1:0] a = {D{1'b0}};             // Initial value for operand A
    // Test bench checks                    //-------------------------------------------
    int          error_count = 0;           // Error count
    reg  [D-1:0] c_exp;                     // Expected count result
    wire [S-1:0] c_act;                     // Actual count result

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    CountLeadingOnes
    #(  //------------------------------//-----------------------------------------------
        // Parameter(s)                 // Descriptions
        //------------------------------//-----------------------------------------------
        .D      ( D                  )) // Value to count bus width in bits
    u_CountLeadingOnes                  //-----------------------------------------------
    (   //------------------------------//-----------------------------------------------
        // Inputs                       // Direction, size and description
        //------------------------------//-----------------------------------------------
        .a      ( a                  ), // [I][N] The input value
        //------------------------------//-----------------------------------------------
        // Outputs                      // Direction, size and description
        //------------------------------//-----------------------------------------------
        .c      ( c_act              ));// [O][N] The count of leading ones

    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;  

    initial begin
        // Dump internal values to VCD      //-------------------------------------------
        $dumpfile("CountLeadingOnes.vcd");  // Specify the VCD file name
        $dumpvars(0, CountLeadingOnes_tb);  // Collect all signals from CountLeadingOnes_tb down
        $dumpon;                            // Turn on dumping
        // Reset Values                     //-------------------------------------------
        clk = 1;                            // Clock signal
        a = {D{1'b0}};                      // Initial value for operand A
        // Test                             //-------------------------------------------
        repeat(T) begin                     // Generate T test cases
            a = $random();                  // Randomize input
            c_exp = CountLeadingOnes_32(a); // Get expected output from C function

            @(posedge clk);
            if (c_exp[S-1:0] !== c_act[S-1:0]) begin
                $display("Error: a = 0x%02x, expected = %d, got = %d", a, c_exp[S-1:0], c_act[S-1:0]);
                error_count++;
            end else begin
                $display("Success: a = 0x%08x, result = %d", a, c_act[S-1:0]);
            end
        end
        #50ns;

        if (error_count > 0)
            $display("Test completed with %d errors (out of %d).", error_count, T);
        else
            $display("Test completed successfully with no errors (out of %d).", T);
        $finish; // End simulation after some time
    end

endmodule : CountLeadingOnes_tb
