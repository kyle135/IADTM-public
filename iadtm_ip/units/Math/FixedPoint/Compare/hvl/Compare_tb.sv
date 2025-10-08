module Compare_tb();
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //------------------------------------------------------------------------------------
    // Local Parameters
    //------------------------------------------------------------------------------------
    localparam int D = 32;                  // Data path width in bits
    localparam int R = 2 * D;               // Result width in bits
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
    import "DPI-C" pure function int64_t SignedDivide_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t UnsignedDivide_32(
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
    reg          gt_exp, eq_exp, lt_exp;    // Expected outputs
    wire         gt_act, eq_act, lt_act;    // Compare outputs

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    Compare
    #(  //---------------------------------//----------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//----------------------------------
        .D              ( D             )) // Input width in bits
    u_Compare                              //----------------------------------
    (   //---------------------------------//----------------------------------
        // Inputs                          // Direction, size and description
        //---------------------------------//----------------------------------
        .a              ( a             ), // [I][D] Input vector a
        .b              ( b             ), // [I][D] Input vector b
        .signed_unsigned(signed_unsigned), // [I][1]
        //---------------------------------//-------------------------------------
        // Outputs                         // Direction, size and description
        //---------------------------------//-------------------------------------
        .gt             ( gt_act        ), // [O][1] Greater than
        .eq             ( eq_act        ), // [O][1] Equal
        .lt             ( lt_act        ));// [O][1] Less than


    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;  

    initial begin
        $dumpfile("Compare.vcd");
        $dumpvars(0, Compare_tb);
        $dumpon;        
        // Reset Values
        clk = 1;                // Clock signal
        a = {D{1'b0}};          // Initial value for operand A
        b = {D{1'b0}};          // Initial value for operand B
        signed_unsigned = 1'b0; // Default to unsigned multiplication
        //
        repeat(T) begin
            int scenario;
            int unsigned base;
            int unsigned delta;
            scenario = $urandom_range(0,5);
            case (scenario)
                0: begin
                    // Fully random (unsigned space)
                    a = $urandom();
                    b = $urandom();
                end
                1: begin
                    // Force equality
                    a = $urandom();
                    b = a;
                end
                2: begin
                    // a < b (spaced apart, no wrap)
                    base  = $urandom_range(0, 32'h7FFF_FFFF);
                    delta = $urandom_range(1, 32'h7FFF_FFFF - base);
                    a = D'(base);
                    b = D'(base + delta);
                end
                3: begin
                    // a > b (spaced apart, no wrap)
                    base  = $urandom_range(0, 32'h7FFF_FFFF);
                    delta = $urandom_range(1, 32'h7FFF_FFFF - base);
                    b = D'(base);
                    a = D'(base + delta);
                end
                4: begin
                    // Extremes: a=0, b=max  -> a < b
                    a = 32'h0000_0000;
                    b = 32'hFFFF_FFFF;
                end
                5: begin
                    // Extremes: a=max, b=0  -> a > b
                    a = 32'hFFFF_FFFF;
                    b = 32'h0000_0000;
                end
            endcase

            // Expected results (unsigned interpretation)
            gt_exp = (a > b);
            lt_exp = (a < b);
            eq_exp = (a == b);

            @(posedge clk);

            if (gt_act !== gt_exp || lt_act !== lt_exp || eq_act !== eq_exp) begin
                error_count++;
                $display("[%0t] MISMATCH a=0x%08h b=0x%08h | exp gt/eq/lt=%0b%0b%0b act=%0b%0b%0b (scenario=%0d)",
                         $time, a, b,
                         gt_exp, eq_exp, lt_exp,
                         gt_act, eq_act, lt_act,
                         scenario);
            end
        end
        #50ns;

        if (error_count > 0)
            $display("Test completed with %d errors (out of %d).", error_count, T);
        $finish; // End simulation after some time
    end

endmodule : Compare_tb
