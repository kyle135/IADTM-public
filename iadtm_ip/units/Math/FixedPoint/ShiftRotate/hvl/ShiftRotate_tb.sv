//-------------------------------------------------------------------------------
// ShiftRotate_tb.sv
// Testbench for ShiftRotate module (parameterized N-bit shift/rotate)
// - Randomized test cases for logical, arithmetic, and circular shifts
// - Uses DPI-C imported C functions for reference results
// - Compares DUT output to reference and reports mismatches
//-------------------------------------------------------------------------------
// Parameters:
//   N: Data path width in bits
//   S: Shift amount width in bits (log2(N))
//   T: Number of test cases
//-------------------------------------------------------------------------------
// Inputs:
//   a              : Operand A (N bits)
//   shift_direction: 0 = left, 1 = right
//   shift_amount   : Shift amount (S bits)
//   shift_type     : 0 = Logical, 1 = Arithmetic, 2 = Circular
//-------------------------------------------------------------------------------
// Outputs:
//   c_act          : Result from DUT (N bits)
//-------------------------------------------------------------------------------
// DPI-C Reference Functions:
//   LogicalShift_32, ArithmeticShift_32, CircularShift_32
//-------------------------------------------------------------------------------
// Reports number of mismatches and ends simulation
//-------------------------------------------------------------------------------
// Copyright (c) 2025
//-------------------------------------------------------------------------------

module ShiftRotate_tb();
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //------------------------------------------------------------------------------------
    // Local Parameters
    //------------------------------------------------------------------------------------
    localparam int N = 32;          // Data path width in bits
    localparam int S = $clog2(N);   // Shift amount width in bits
    localparam int T = 1000;        // Number of test cases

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
    import "DPI-C" pure function uint32_t LogicalShift_32(
        input uint32_t a, 
        input uint8_t shift_direction,
        input uint8_t shift_amount);
    import "DPI-C" pure function int ArithmeticShift_32(
        input uint32_t a, 
        input uint8_t shift_direction,
        input uint8_t shift_amount);
    import "DPI-C" pure function int CircularShift_32(
        input uint32_t a, 
        input uint8_t shift_direction,
        input uint8_t shift_amount);

    //------------------------------------------------------------------------------------
    // Local Nets
    //------------------------------------------------------------------------------------
    // Test bench stimulus                  //--------------------------------------------
    reg          clk = 1'b1;                // Clock signal
    reg  [N-1:0] a = {N{1'b0}};             // Initial value for operand A
    reg  [S-1:0] shift_amount = {S{1'b0}};  // Shift amount
    reg          shift_direction = 1'b0;    // Shift direction (0 = left, 1 = right)
    reg  [  1:0] shift_type = 2'b00;        // Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
    // Test bench checks                    //-------------------------------------------
    int          error_count = 0;           // Error count
    reg  [N-1:0] c_exp;                     // Expected result
    wire [N-1:0] c_act;                     // Result output, width is N for shift/rotate 

    //------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //------------------------------------------------------------------------------------

    //------------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //------------------------------------------------------------------------------------
    // Module Instantiation
    //------------------------------------------------------------------------------------
    ShiftRotate
    #(  //-------------------------------------//----------------------------------------
        // Parameter(s)                        // Description(s)
        //-------------------------------------//----------------------------------------
        .N              ( N                 )) // Data path width in bits.
    u_ShiftRotate                              //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Inputs                              // Direction, size & descriptions
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Operand A
        .shift_direction( shift_direction   ), // [I][1] Shift direction (0 = left, 1 = right)
        .shift_amount   ( shift_amount      ), // [I][S] Shift amount
        .shift_type     ( shift_type        ), // [I][3] Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, size & descriptions
        //-------------------------------------//----------------------------------------
        .c              ( c_act             ));// [O][N] Result output

    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;  

    initial begin
        $dumpfile("ShiftRotate.vcd");
        $dumpvars(0, ShiftRotate_tb);
        $dumpon;        
        // Reset Values
        clk = 1;
        a = {N{1'b0}};
        shift_direction = 1'b0;     // Default to left shift
        shift_amount = {S{1'b0}};   // Default shift amount
        shift_type = 3'b000;        // Default to logical shift
        //

        repeat(T) begin
        // Test cases
            a = $random();
            shift_direction = $urandom_range(1, 0);
            shift_type = $urandom_range(2, 0);
            shift_amount = $urandom_range(S-1, 0);
            if      (shift_type == 2'b00) c_exp = LogicalShift_32(a, shift_direction, shift_amount);
            else if (shift_type == 2'b01) c_exp = ArithmeticShift_32(a, shift_direction, shift_amount);
            else if (shift_type == 2'b10) c_exp = CircularShift_32(a, shift_direction, shift_amount);

            @(posedge clk);

            if (c_exp !== c_act) begin
                $display("Mismatch: a=%h, dir=%b, type=%b, amt=%h, exp=%h, act=%h",
                         a, shift_direction, shift_type, shift_amount, c_exp, c_act);
                error_count = error_count + 1;
            end
            else begin
                $display("Match: a=%h, dir=%b, type=%b, amt=%h, result=%h",
                         a, shift_direction, shift_type, shift_amount, c_act);
            end

        end
        #50ns;

        if (error_count > 0)
            $display("Test completed with %d errors (out of %d).", error_count, T);
        $finish; // End simulation after some time
    end

endmodule : ShiftRotate_tb