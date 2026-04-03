




module floating_point_add_subtract_tb;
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
    floating_point_add_subtract
    #(  //---------------------//--------------------------------------------------------
        // Parameters          // Description(s)
        //---------------------//--------------------------------------------------------
        .M      ( M         ), // [I][R] Floating Point Mantissa bus width in bits
        .E      ( E         ), // [I][R] Floating Point Exponent bus width in bits
        .S      ( S         ), // [I][R] Floating Point Sign bus width in bits
        .N      ( N         )) // [I][R] Floating Point bus width in bits
    u_floating_point_add_subtract //--------------------------------------------------------
    (   //---------------------//--------------------------------------------------------
        // Inputs              // Direction, size and descriptions
        //---------------------//--------------------------------------------------------
        .add_sub( 1'b0      ), // [I][1] Control signal to enable subtract
        .a      ( a         ), // [I][N] Operand A
        .b      ( b         ), // [I][N] Operand B
        //---------------------//--------------------------------------------------------
        // Outputs             // Direction, size and descriptions
        //---------------------//--------------------------------------------------------
        .c      ( c         ), // [O][N] Result C
        .co     (           ));// [O][1] Carry Out


endmodule : floating_point_add_subtract_tb;

