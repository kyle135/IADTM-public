




module floating_point_compare_tb;
    import floating_point_hvl_pkg::*;


    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int M = 12;           // Mantissa bus width in bits
    localparam int E = 7;            // Exponenent bus width in bits
    localparam int S = 1;            // Sign bus width in bits
    localparam int N = M + E + S;    // Floating Point bus width in bits

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire [N-1:0] a, b, c;           // Operands and Result

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    assign a = {1'b0, 7'b0111110, 12'b000000000000}; // Example operand A
    assign b = {1'b0, 7'b0111110, 12'b000000000001}; // Example operand B  



    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Testbench Logic
    //-----------------------------------------------------------------------------------
    initial begin
        // Display the operands and result
        $display("Operand A: %b", a);
        $display("Operand B: %b", b);
        $display("Result C: %b", c);

        // add more test cases as needed
        #10; // Wait for some time to observe the results
        $finish; // End the simulation
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    floating_point_compare
    #(  //---------------------//--------------------------------------------------------
        // Parameters          // Description(s)
        //---------------------//--------------------------------------------------------
        .M      ( M         ), // [I][R] Floating Point Mantissa bus width in bits
        .E      ( E         ), // [I][R] Floating Point Exponent bus width in bits
        .S      ( S         ), // [I][R] Floating Point Sign bus width in bits
        .N      ( N         )) // [I][R] Floating Point bus width in bits
    u_floating_point_compare     //--------------------------------------------------------
    (   //---------------------//--------------------------------------------------------
        // Inputs              // Direction, size and descriptions
        //---------------------//--------------------------------------------------------
        .a      ( a         ), // [I][N] Operand A
        .b      ( b         ), // [I][N] Operand B
        //---------------------//--------------------------------------------------------
        // Outputs             // Direction, size and descriptions
        //---------------------//--------------------------------------------------------
        .lt     ( lt        ), // a is less than b
        .lteq   ( lteq      ), // a is less than or equal to b
        .eq     ( eq        ), // a is equal to b
        .gt     ( gt        ), // a is greater than b
        .gteq   ( gteq      ), // a is greater than or equal to b
        .neq    ( neq       )  // a is not equal to b
    );


endmodule : floating_point_add_subtract_tb;

