//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_add_subtract
// Modeling:    Structural
// Description: Integration wrapper for the add IP with add/subtract mode
//              select. In subtract mode, operand B is one's complemented and
//              a carry-in of 1 is forced to form the two's complement.
//
//              Mode behaviour:
//                subtract=0 : c = a + b + ci           (addition)
//                subtract=1 : c = a + ~b + ~ci = a-b-ci (subtraction)
//
// Parameters:
//   D   — Operand width in bits (default 32).
//   TOP — Adder architecture selector (default "brent_kung_add").
//
// Ports:
//   subtract         — 0 = add, 1 = subtract
//   a [D-1:0]        — Operand A
//   b [D-1:0]        — Operand B
//   ci               — Carry (add) / borrow (subtract) input
//   signed_unsigned   — 0 = unsigned, 1 = signed
//   c [D-1:0]        — Result
//   co               — Carry / overflow output
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype wire
module fixed_point_add_subtract
#(  //------------------------------------------//----------------------------------------
    // Parameter(s)                             // Descriptions
    //------------------------------------------//----------------------------------------
    parameter int    D   = 32,                  // Datapath width in bits
    parameter TOP = "brent_kung_add"           // Adder architecture selector (fastest per Quartus sweep)
)  (//----------------------------------//-----------------------------------------------
    // Controls                         // Direction, Size & Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         subtract,       // Subtract operation select
    //----------------------------------//-----------------------------------------------
    // Inputs                           // Direction, Size & Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [D-1:0] a,              // Operand A
    input  wire [D-1:0] b,              // Operand B
    input  wire         ci,             // Carry in
    input  wire         signed_unsigned,// Signed/Unsigned Control signal
    //----------------------------------//-----------------------------------
    // Outputs                          // Direction, Size & Descriptions
    //----------------------------------//-----------------------------------
    output wire [D-1:0] c,              // Result C
    output wire         co              // Overflow
);

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire [D-1:0] b_add_sub;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign b_add_sub = subtract ? ~b : b;

`ifdef XILINX_ISE
    wire [D:0] add_result;
    wire       signed_overflow;

    assign add_result = {1'b0, a} + {1'b0, b_add_sub} + (subtract ^ ci);
    assign c = add_result[D-1:0];
    assign signed_overflow = (a[D-1] == b_add_sub[D-1]) && (a[D-1] != c[D-1]);
    assign co = signed_unsigned ? signed_overflow : add_result[D];
`else

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    add
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( D                 ), // Datapath width in bits
        .TOP            ( TOP               )) // Top-level module name
    u_Add                                      //----------------------------------------
        (//------------------------------------//----------------------------------------
        // Inputs                              // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Operand A
        .b              ( b_add_sub         ), // [I][N] Operand B
        .ci             ( subtract ^ ci     ), // [I][1] Carry in (XOR: add→ci, sub→~ci)
        .signed_unsigned ( signed_unsigned), // [I][1] Signed/Unsigned
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .c              ( c                 ), // [O][N] Result C
        .co             ( co                ));// [O][1] Carry out
    `endif
    
endmodule : fixed_point_add_subtract
`default_nettype wire