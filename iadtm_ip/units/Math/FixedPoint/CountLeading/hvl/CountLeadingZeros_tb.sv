//-------------------------------------------------------------------------------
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

module CountLeadingZeros_tb();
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
    reg  [S-1:0] c_exp;                     // Expected result
    wire [S-1:0] c_act;                     // Result output, width is N for shift/rotate 

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    CountLeadingZeros
    #(  //-----------------------------------//------------------------------------------
        // Parameters                        // Descriptions
        //-----------------------------------//------------------------------------------
        .D          ( D                   )) // Valued to count bus width in bits
    u_CountLeadingZeros                      //------------------------------------------
    (   //-----------------------------------//------------------------------------------
        // Inputs                            // Direction, Size & Descriptions
        //-----------------------------------//-----------------------------------------
        .a          ( a                   ), // [I][N]
        //-----------------------------------//------------------------------------------
        // Outputs                           // Direction, Size & Descriptions
        //-----------------------------------//------------------------------------------
        .c          ( c_act               ));// [O][N]

    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;  

    initial begin
        // Dump internal values to VCD      //-------------------------------------------
        $dumpfile("CountLeadingZeros.vcd"); // Specify the VCD file name
        $dumpvars(0, CountLeadingZeros_tb); // Collect all signals from CountLeadingZeros_tb down
        $dumpon;                            // Turn on dumping
        // Reset Values                     //-------------------------------------------
        clk = 1;                            // Clock signal
        a = {D{1'b0}};                      // Initial value for operand A
        // Test                             //-------------------------------------------
        repeat(T) begin                     // Generate T test cases
            a = $random();                  //
            c_exp = CountLeadingZeros_32(a);//

            @(posedge clk);
            if (c_exp !== c_act) begin
                $display("Error: a = 0x%08x, expected = %d, got = %d", a, c_exp, c_act);
                error_count++;
            end else begin
                $display("Success: a = 0x%08x, result = %d", a, c_act);
            end
        end
        #50ns;

        if (error_count > 0)
            $display("Test completed with %d errors (out of %d).", error_count, T);
        $finish; // End simulation after some time
    end

endmodule : CountLeadingZeros_tb
