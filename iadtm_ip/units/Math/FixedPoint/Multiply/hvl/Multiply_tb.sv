


module Multiply_tb();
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
    import "DPI-C" pure function int64_t SignedMultiply_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t UnsignedMultiply_32(
        input uint32_t a,
        input uint32_t b);


    //------------------------------------------------------------------------------------
    // Local Nets
    //------------------------------------------------------------------------------------
    // Test bench stimulus                  //--------------------------------------------
    reg          clk = 1'b1;                // Clock signal
    reg  [D-1:0] a = {D{1'b0}};             // Initial value for operand A
    reg  [D-1:0] b = {D{1'b0}};             // Initial value for operand B
    reg          signed_unsigned = 1'b0;    // Initial value for signed/unsigned
    // Test bench checks                    //-------------------------------------------
    int          error_count = 0;           // Error count
    reg  [R-1:0] c_exp;                     // Expected result
    wire [R-1:0] c_act;                     // Result output, width is N for shift/rotate 

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    Multiply
    #(  //-------------------------------------//----------------------------------------
        // Parameter(s)                        // Description(s)
        //-------------------------------------//----------------------------------------
        .D              ( D                 ), // Data path width in bits.
        .TOP            ( "RTL"             )) // Modeling Technique
    u_Multiply                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Inputs                              // Direction, size & descriptions
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Operand A
        .b              ( b                 ), // [I][N] Operand B
        .signed_unsigned( signed_unsigned   ), // [I][1] Signed/Unsigned
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, size & descriptions
        //-------------------------------------//----------------------------------------
        .c              ( c_act             ));// [O][R] Result output

    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;  

    initial begin
        $dumpfile("Multiply.vcd");
        $dumpvars(0, Multiply_tb);
        $dumpon;        
        // Reset Values
        clk = 1;                // Clock signal
        a = {D{1'b0}};          // Initial value for operand A
        b = {D{1'b0}};          // Initial value for operand B
        signed_unsigned = 1'b0; // Default to unsigned multiplication
        //
        repeat(T) begin
        // Test cases
            a = $random();
            b = $random();
            signed_unsigned = $random() % 2;
            c_exp = signed_unsigned ? SignedMultiply_32(a, b) : UnsignedMultiply_32(a, b);
            @(posedge clk);
            if (c_act !== c_exp) begin
                $display("Error: a = 0x%08x, b = 0x%08x, expected = 0x%016x, got = 0x%016x", a, b, c_exp, c_act);
                error_count++;
            end else begin
                $display("Success: a = 0x%08x, b = 0x%08x, result = 0x%016x", a, b, c_act);
            end
        end
        #50ns;

        if (error_count > 0)
            $display("Test completed with %d errors (out of %d).", error_count, T);
        $finish; // End simulation after some time
    end

endmodule : Multiply_tb
