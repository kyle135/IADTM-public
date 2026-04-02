

`default_nettype none
module floating_point_compare
#(  //------------------------------//---------------------------------------------------
    // Parameters                   // Descriptions
    //------------------------------//---------------------------------------------------
    parameter int M = 12,           // Mantissa bus width in bits
    parameter int E = 7,            // Exponenent bus width in bits
    parameter int S = 1,            // Sign bus width in bits
    parameter int N = M + E + S     // Floating Point bus width in bits
)  (//------------------------------//---------------------------------------------------
    // Inputs                       // Descriptions
    //------------------------------//---------------------------------------------------
    input wire [N-1:0]  a,          // Operand A
    input wire [N-1:0]  b,          // Operand B
    //------------------------------//---------------------------------------------------
    // Outputs                      // Descriptiobns
    //------------------------------//---------------------------------------------------
    output wire         lt,         // A is less than B
    output wire         lte,        // A is less than or equal to B
    output wire         gt,         // A is greater than B
    output wire         gte,        // A is greater than or equal to B
    output wire         eq,         // A is equal to B
    output wire         neq         // A is not equal to B
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam M_LSB = 0;               // Mantissa LSB location
    localparam M_MSB = M - 1;           // Mantissa MSB location
    localparam E_LSB = M_MSB + 1;       // Exponent LSB location
    localparam E_MSB = E_LSB + E - 1;   // Exponent MSB location
    localparam S_LSB = E_MSB + 1;       // Sign LSB location
    localparam S_MSB = S_LSB + S - 1;   // Sign MSB location

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire lt_m, lteq_m, eq_m, gt_m, gteq_m, neq_m;
    wire lt_e, lteq_e, eq_e, gt_e, gteq_e, neq_e;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    fixed_point_compare
    #(  //-------------------------//----------------------------------------------------
        // Parameter(s)            // Description(s)
        //-------------------------//----------------------------------------------------
        .MODEL  ( "Structural"  ), // "Structural", "Behavioral", or "DataFlow" modeling.
        .N      ( M             )) // Width of operands in bits.
    u_fixed_point_compare            //----------------------------------------------------
    (   //-------------------------//----------------------------------------------------
        // To be compared          //  Direction, size & descriptions
        //-------------------------//----------------------------------------------------
        .a       ( a            ), // [I][M] Operand A
        .b       ( b            ), // [I][M] Operand B
        .signed  ( 1'b0         ), // [I][1] Signed comparison
        //-------------------------//----------------------------------------------------
        // Results of Comparison   // Direction, size & descriptions
        //-------------------------//----------------------------------------------------
        .lt     ( lt_m          ), // [O][1] a is less than b
        .lteq   ( lteq_m        ), // [O][1] a is less than or equal to b
        .eq     ( eq_m          ), // [O][1] a is equal to b
        .gt     ( gt_m          ), // [O][1] a is greater than b
        .gteq   ( gteq_m        ), // [O][1] a is greater than or equal to b
        .neq    ( neq_m         ));// [O][1] a is not equal to b

endmodule : floating_point_compare
`default_nettype wire