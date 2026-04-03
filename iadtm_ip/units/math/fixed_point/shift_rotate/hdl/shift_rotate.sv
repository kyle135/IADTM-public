//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   shift_rotate
// Modeling:    Dataflow
// Description: Parameterised D-bit barrel shifter / rotator. Supports three
//              operation types (logical, arithmetic, circular) in both
//              directions (left, right).
//
//              shift_type  | Operation
//              ------------+-----------
//              2'b00       | Logical
//              2'b01       | Arithmetic
//              2'b10       | Circular (rotate)
//
//              shift_direction: 0 = left, 1 = right
//
// Parameters:
//   D   — Input width in bits (default 32).
//   S   — Shift amount width ($clog2(D)).
//   TOP — Modeling technique selector (default "RTL").
//
// Ports:
//   a [D-1:0]          — Input operand
//   shift_direction     — 0 = left, 1 = right
//   shift_amount [S-1:0]— Number of bit positions to shift/rotate
//   shift_type [1:0]    — Operation type select
//   c [D-1:0]           — Result output
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype none
module shift_rotate
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter int       D = 32,         // Data path width in bits.
    parameter int       S = $clog2(D),  // Shift amount width in bits
    parameter string    TOP = "RTL"     // Top-level module type (RTL or HVL)
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire [D-1:0] a,              // Operand A
    input  wire         shift_direction,// Shift direction (0 = left, 1 = right)
    input  wire [S-1:0] shift_amount,   // Shift amount
    input  wire [1:0]   shift_type,     // Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//-----------------------------------------------
    output reg  [D-1:0] c               // Result output
);


    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        LOGICAL_SHIFT = 2'b00,
        ARITHMETIC_SHIFT = 2'b01,
        CIRCULAR_SHIFT = 2'b10
    } ShiftOperation_t;

    typedef enum logic {
        RIGHT_SHIFT = 1'b1,
        LEFT_SHIFT = 1'b0
    } ShiftDirection_t;

    //------------------------------------------------------------------------------------
    // Local Variables
    //------------------------------------------------------------------------------------
    wire [D-1:0] lsr;                       // Logical shift right
    wire [D-1:0] lsl;                       // Logical shift left
    wire [D-1:0] asr;                       // Arithmetic shift right
    wire [D-1:0] asl;                       // Arithmetic shift left
    wire [D-1:0] ror;                       // Rotate right
    wire [D-1:0] rol;                       // Rotate left

    //-----------------------------------------------------------------------------------
    // Combinational Logic and Continuous Assignments
    //-----------------------------------------------------------------------------------
    assign lsr = a >> shift_amount;          // Logical right shift
    assign lsl = a << shift_amount;          // Logical left shift        
    assign asr = ((a[D-1] == 1'b1 ?  {D{1'b1}} : {D{1'b0}}) << D-shift_amount) | (a >> shift_amount); // Arithmetic right shift
    assign asl = a << shift_amount;          // Arithmetic left shift (same as logical left shift)
    assign ror = {a >> shift_amount |  a << D-shift_amount };
    assign rol = {a << shift_amount |  a >> D-shift_amount };

    always_comb begin
        case (ShiftOperation_t'(shift_type))
            LOGICAL_SHIFT: c = shift_direction ? lsr : lsl;          // Logical right shift
            ARITHMETIC_SHIFT: c = shift_direction ? asr : asl;       // Arithmetic right shift
            CIRCULAR_SHIFT: c = shift_direction ? ror : rol;         // Rotate left shift
            default: c = {D{1'b0}};          // Default case
        endcase
    end

endmodule : shift_rotate
`default_nettype wire
