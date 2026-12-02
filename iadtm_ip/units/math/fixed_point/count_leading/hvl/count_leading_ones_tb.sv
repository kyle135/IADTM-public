//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Testbench for count_leading_ones module.
//              Generates randomised test inputs, calls the DPI-C reference
//              function count_leading_ones_32(), and compares the DUT output.
// Date:        2025-08-08
//-----------------------------------------------------------------------------

module count_leading_ones_tb();
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //------------------------------------------------------------------------------------
    // Local Parameters
    //------------------------------------------------------------------------------------
    localparam int D = 32;                  // Data path width in bits
    localparam int R = 2 * D;               // Result width in bits
    localparam int S = $clog2(D+1);         // Count width in bits (count is 0..D)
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
    import "DPI-C" pure function uint32_t count_leading_ones_32(
        input uint32_t a);
    import "DPI-C" pure function uint32_t count_leading_zeros_32(
        input uint32_t a);

    //------------------------------------------------------------------------------------
    // Local Nets
    //------------------------------------------------------------------------------------
    // Test bench stimulus                  //--------------------------------------------
    reg          clk = 1'b1;                // Clock signal
    reg  [D-1:0] a = {D{1'b0}};             // Initial value for operand A
    // Test bench checks                    //-------------------------------------------
    int          error_count = 0;           // Error count
    int          pass_count  = 0;           // Pass count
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
    count_leading_ones
    #(  //------------------------------//-----------------------------------------------
        // Parameter(s)                 // Descriptions
        //------------------------------//-----------------------------------------------
        .D      ( D                  )) // Value to count bus width in bits
    u_count_leadingOnes                  //-----------------------------------------------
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
        $dumpfile("count_leading_ones.vcd");  // Specify the VCD file name
        $dumpvars(0, count_leading_ones_tb);  // Collect all signals from count_leading_ones_tb down
        $dumpon;                            // Turn on dumping
        // Reset Values                     //-------------------------------------------
        clk = 1;                            // Clock signal
        a = {D{1'b0}};                      // Initial value for operand A
        // Test                             //-------------------------------------------
        repeat(T+2) begin                   // All zeros, all ones, then T random cases
            if      (pass_count + error_count == 0) a = {D{1'b0}}; // CLO = 0
            else if (pass_count + error_count == 1) a = {D{1'b1}}; // CLO = D
            else                                a = $random();  // Randomize input
            c_exp = count_leading_ones_32(a); // Get expected output from C function

            @(posedge clk);
            if (c_exp[S-1:0] !== c_act[S-1:0]) begin
                $display("Error: a = 0x%02x, expected = %d, got = %d", a, c_exp[S-1:0], c_act[S-1:0]);
                error_count++;
            end else begin
                $display("Success: a = 0x%08x, result = %d", a, c_act[S-1:0]);
                pass_count++;
            end
        end
        #50ns;

        $display("[count_leading_ones_tb] RESULTS: %0d passed, %0d failed", pass_count, error_count);
        if (error_count == 0)
            $display("[count_leading_ones_tb] SIMULATION PASS");
        else
            $display("[count_leading_ones_tb] SIMULATION FAIL — %0d error(s)", error_count);
        $finish; // End simulation after some time
    end

endmodule : count_leading_ones_tb
