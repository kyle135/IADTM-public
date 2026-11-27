//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_shift_rotate
// Modeling:    Structural
// Description: Integration wrapper for the shift_rotate IP. Provides D-bit
//              logical, arithmetic, and circular (rotate) shifts in both left
//              and right directions.
//
//              shift_type  | Operation
//              ------------+-----------
//              2'b00       | Logical
//              2'b01       | Arithmetic
//              2'b10       | Circular (rotate)
//
// Parameters:
//   D   — Input width in bits (default 32).
//   S   — Shift amount width (clog2(D)).
//   TOP — Modeling technique selector (default "RTL").
//
// Ports:
//   a [D-1:0]          — Input operand
//   shift_direction     — 0 = left, 1 = right
//   shift_amount [S-1:0]— Shift positions
//   shift_type [1:0]    — Operation type
//   c [D-1:0]           — Result
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module fixed_point_shift_rotate
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Descriptions
    //----------------------------------//-------------------------------------
    parameter int       D = 32,         // Data path width in bits.
`ifdef XILINX_ISE
    // Shift amount width in bits. XST 14.7 cannot call clog2 here, so the width
    // comes from D directly. This was a fixed 3 (for the NES's 8-bit datapath),
    // which gave mips32_1's 32-bit ALU, the one user that takes the default, shift
    // amounts of 0-7 only: every SLL/SRL/SRA/SLLV/SRLV/SRAV by 8 or more was wrong on
    // ISE builds (found on the ML505, 2026-11-26).
    parameter int       S = (D <= 2)  ? 1 : (D <= 4)  ? 2 : (D <= 8)   ? 3 :
                            (D <= 16) ? 4 : (D <= 32) ? 5 : (D <= 64)  ? 6 : 7,
`else
    parameter int       S = clog2(D),  // Shift amount width in bits
`endif
    parameter TOP = "RTL"     // Top-level module type (RTL or HVL))  
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] a,              // Operand A
    input  wire         shift_direction,// Shift direction (0 = left, 1 = right)
    input  wire [S-1:0] shift_amount,   // Shift amount
    input  wire [  1:0] shift_type,     // Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//-----------------------------------------------
    output wire  [D-1:0] c               // Result output
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

`ifdef XILINX_ISE
    wire [D-1:0] shift_left;
    wire [D-1:0] shift_right;
    wire [D-1:0] arithmetic_right;
    wire [D-1:0] rotate_left;
    wire [D-1:0] rotate_right;

    assign shift_left = a << shift_amount;
    assign shift_right = a >> shift_amount;
    assign arithmetic_right = $signed(a) >>> shift_amount;
    assign rotate_left = (a << shift_amount) | (a >> (D - shift_amount));
    assign rotate_right = (a >> shift_amount) | (a << (D - shift_amount));
    assign c = (shift_type == 2'b10) ?
               (shift_direction ? rotate_right : rotate_left) :
               ((shift_type == 2'b01) && shift_direction) ? arithmetic_right :
               (shift_direction ? shift_right : shift_left);
`else

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    shift_rotate
    #(  //----------------------------------//-------------------------------------------
        // Parameter(s)                     // Description(s)
        //----------------------------------//-------------------------------------------
        .D              ( D              ), // Data path width in bits.
        .S              ( S              ), // Shift amount width in bits
        .TOP            ( TOP            )) // Top-level module type (RTL or HVL)
    u_ShiftRotate                           //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .a              ( a              ), // [I][N] Operand A
        .shift_direction( shift_direction), // [I][1] Shift direction (0 = left, 1 = right)
        .shift_amount   ( shift_amount   ), // [I][S] Shift amount
        .shift_type     ( shift_type     ), // [I][2] Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .c               ( c             ));// [O][N] Result output
    `endif

endmodule : fixed_point_shift_rotate
`default_nettype wire
