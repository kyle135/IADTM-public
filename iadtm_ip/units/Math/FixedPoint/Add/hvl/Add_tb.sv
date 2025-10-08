`ifndef __ADD_TB__SV
    `define __ADD_TB__SV 
//-----------------------------------------------------------------------------
// Test-Bench
//-----------------------------------------------------------------------------
module Add_tb();
    import uvm_pkg::*;

    //------------------------------------------------------------------------------------
    // Local Parameters
    //------------------------------------------------------------------------------------
    parameter int D = 32;                  // Data path width in bits
    parameter int R = 2 * D;               // Result width in bits
    parameter int S = $clog2(D);           // Shift amount width in bits
    parameter int T = 1000;                // Number of test cases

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
    // WRONG BEFORE: returned only 32 bits, C side returns 64-bit packed (sum + flag)
    import "DPI-C" pure function uint64_t SignedAdd_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t UnsignedAdd_32(
        input uint32_t a,
        input uint32_t b);

    //-------------------------------------------------------------------------
    // Local Signals
    //-------------------------------------------------------------------------
    reg          clk = 1'b1;
    uint32_t     a;                         // Operand A
    uint32_t     b;                         // Operand B
    wire [D-1:0] c_act;                     // Result of addition
    int32_t      c_exp_signed;              // Expected result (signed)
    uint32_t     c_exp_unsigned;            // Expected result (unsigned)
    uint64_t     overflow_carry;            // Storage for packed DPI return & flag [32]=flag, [31:0]=sum
    uint8_t      flag_exp;                  // Overflow / carry flag (optional check)
    reg          signed_unsigned;           // Signed/unsigned indicator
    wire         co_act;                    // Carry out
    reg          co_exp;                    // Expected carry out
    uint32_t     error_count;               // Error count

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    Add
    #(  //-----------------------------------//------------------------------------------
        // Parameters                        // Descriptions
        //-----------------------------------//------------------------------------------
        .D              ( 32              )) // Datapath width in bits
    u_Add                                    //------------------------------------------
    (   //-----------------------------------//------------------------------------------
        // Inputs                            // Direction, size & description
        //-----------------------------------//------------------------------------------
        .a              ( a               ), // [I][N] Operand A
        .b              ( b               ), // [I][N] Operand B
        .ci             ( 1'b0            ), // [I][1] Carry in
        .signed_unsigned( signed_unsigned ), // [I][1] Signed/unsigned indicator
        //-----------------------------------//------------------------------------------
        // Outputs                           // Direction, size & description
        //-----------------------------------//------------------------------------------
        .c              ( c_act           ), // [O][N] Result C
        .co             ( co_act          ));// [O][1] Carry out

    //-----------------------------------------------------------------------------------
    // Testbench Stimulus
    //-----------------------------------------------------------------------------------
    initial forever clk = #5ns ~clk;

    initial begin
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("Add.vcd");               // VCD file name
        $dumpvars(0, Add_tb);               // Dump all variables in Add_tb
        $dumpon;                            // Turn on dumping
        // Initialize Inputs                //-------------------------------------------
        error_count = 'd0;                  // Error count
        a = 32'h00000000;                   // Operand A
        b = 32'h00000000;                   // Operand B
        c_exp_signed = {D{1'b0}};           // Expected sum (signed)
        c_exp_unsigned = {D{1'b0}};         // Expected sum (unsigned)
        co_exp = 1'b0;                      // Expected carry out
        // Apply Test Vectors               //-------------------------------------------
        for (int i = 0; i < T; i++) begin
            // Generate random operands
            a = $random();
            b = $random();
            signed_unsigned = $urandom_range(0, 1);
            // Wait for a clock cycle
            @(posedge clk);            
            if (signed_unsigned) begin : SIGNED_ADDITION
                // Packed: bit[31:0]=sum, bit[32]=overflow
                overflow_carry = SignedAdd_32(a, b);
                c_exp_signed = int'(overflow_carry[31:0]);
                co_exp = |overflow_carry[63:32];
                if ((c_exp_signed !== int'(c_act)) | (co_exp !== co_act)) begin
                    error_count = error_count + 1;
                    $display("Error: Signed addition mismatch at test vector %0d", i);
                    $display("- A      = %d, B      = %d", a, b);
                    $display("- C_exp  = %d, C_act  = %d", c_exp_signed, int'(c_act));
                    $display("- CO_exp = %b, CO_act = %b", co_exp, co_act);
                    #100ns $finish();
                end
                else begin
                    $display("Signed Add: A = %d, B = %d, C = %d (OV=%b)",
                             int'(a), int'(b), int'(c_act), co_act);
                end
            end : SIGNED_ADDITION
            else begin : UNSIGNED_ADDITION
                // Packed: bit[31:0]=sum, bit[32]=carry_out
                overflow_carry = UnsignedAdd_32(a, b);
                c_exp_unsigned  = overflow_carry[31:0];
                co_exp = |overflow_carry[63:32];
                if ((c_exp_unsigned !== c_act) | (co_exp !== co_act)) begin
                    error_count = error_count + 1;
                    $display("Error: Unsigned addition mismatch at test vector %0d", i);
                    $display("Unsigned Add: A = %d, B = %d", a, b);
                    $display("Unsigned Add: C_exp = %d, C_act = %d", c_exp_unsigned, c_act);
                    $display("Unsigned Add: CO_exp = %b, CO_act = %b", co_exp, co_act);
                    // #100ns $finish();
                end
                else begin
                    $display("Unsigned Add: A = %d, B = %d C = %d (CO=%b)",
                             a, b, c_act, co_act);
                end
            end : UNSIGNED_ADDITION
        end
        // Finish Simulation
        #100ns;
        $finish;
    end

endmodule : Add_tb
`endif //  __ADD_TB__SV
