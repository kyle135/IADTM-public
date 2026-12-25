//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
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
//              When D is 2**S, one rotator does all six: a left rotate by n is a right
//              rotate by D - n, and the shifts then replace the bits that wrapped round.
//              Six shifters and a mux at the end missed 10 ns at sky130's slow corner.
//
// Parameters:
//   D   — Input width in bits (default 32).
//   S   — Shift amount width (clog2(D)).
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
`default_nettype wire
import math_common_pkg::clog2;
module shift_rotate
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter int       D = 32,         // Data path width in bits.
    parameter int       S = clog2(D),  // Shift amount width in bits
    parameter TOP = "RTL"     // Top-level module type (RTL or HVL)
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

    generate
    if (D > 1 && D == (1 << S)) begin : g_rotator
        //-------------------------------------------------------------------------------
        // Right rotate by shift_amount, or by D - shift_amount = ~shift_amount + 1 to go left
        //-------------------------------------------------------------------------------
        wire [S-1:0] w_amount = shift_amount ^ {S{~shift_direction}};
        reg  [D-1:0] w_rotated;             // a, rotated
        reg  [D-1:0] w_wrapped;             // Bits that wrapped round: the lowest shift_amount
                                            // bits going left, the highest going right
        wire [D-1:0] w_fill;                // What replaces them in a shift

        always_comb begin : ROTATE
            w_rotated = shift_direction ? a : {a[0], a[D-1:1]};     // the + 1
            for (int k = 0; k < S; k++) begin
                if (w_amount[k]) w_rotated = (w_rotated >> (1 << k)) | (w_rotated << (D - (1 << k)));
            end
        end : ROTATE

        always_comb begin : WRAPPED
            for (int i = 0; i < D; i++) begin
                w_wrapped[i] = shift_direction ? (shift_amount > S'(D - 1 - i)) : (shift_amount > S'(i));
            end
        end : WRAPPED

        // An arithmetic right shift fills with the sign, the other shifts with 0
        assign w_fill = {D{(shift_type == ARITHMETIC_SHIFT) & shift_direction & a[D-1]}};

        always_comb begin : RESULT
            case (shift_type)
                LOGICAL_SHIFT,
                ARITHMETIC_SHIFT: c = (w_rotated & ~w_wrapped) | (w_fill & w_wrapped);
                CIRCULAR_SHIFT:   c = w_rotated;
                default:          c = {D{1'b0}};
            endcase
        end : RESULT
    end : g_rotator
    else begin : g_shifters
        //-------------------------------------------------------------------------------
        // Any other D and S: a shifter for each operation
        //-------------------------------------------------------------------------------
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
            case (shift_type)
                LOGICAL_SHIFT: c = shift_direction ? lsr : lsl;          // Logical right shift
                ARITHMETIC_SHIFT: c = shift_direction ? asr : asl;       // Arithmetic right shift
                CIRCULAR_SHIFT: c = shift_direction ? ror : rol;         // Rotate left shift
                default: c = {D{1'b0}};          // Default case
            endcase
        end
    end : g_shifters
    endgenerate

endmodule : shift_rotate
`default_nettype wire
