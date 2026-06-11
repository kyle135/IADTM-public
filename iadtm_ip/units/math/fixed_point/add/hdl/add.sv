//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Top:         add (wrapper)
// Modeling:    Structural (generate-based topology selection)
// Description: Top-level adder wrapper. The TOP string parameter selects
//              which adder micro-architecture is instantiated:
//
//                TOP Value                 | Module
//                --------------------------+--------------------------
//                "ripple_carry_add"           | ripple_carry_add
//                "carry_look_ahead_add"        | carry_look_ahead_add
//                "block_carry_look_ahead_add"   | block_carry_look_ahead_add
//                "carry_skip_add"             | carry_skip_add
//                "carry_save_add"             | carry_save_add
//                "carry_select_add"           | carry_select_add
//                "kogge_stone_add"            | kogge_stone_add
//                "brent_kung_add"             | brent_kung_add
//
//              Note: The `signed_unsigned` input is only meaningful for
//              ripple_carry_add, which uses it to select between unsigned
//              carry-out and signed (two's complement) overflow for `co`.
//              All other topologies output raw (unsigned) carry-out.
//
//              Also available but not selectable via add:
//                carry_look_ahead_generator  — XOR-based flat CLA
//                reduced_full_add           — AND/OR/NOT-only 1-bit adder
//
//-----------------------------------------------------------------------------
`default_nettype wire
module add
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D     = 32,              // Datapath width in bits
    parameter TOP   = "block_carry_look_ahead_add" // Fastest per Nangate45 synthesis (593 ps @ 32b)
)  (//-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] a,                       // Operand A
    input  wire [D-1:0] b,                       // Operand B
    input  wire         ci,                      // Carry in
    input  wire         signed_unsigned,         // Signed/unsigned indicator  
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output reg  [D-1:0] c,                       // Result C
    output reg          co                       // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    generate
        if (TOP == "ripple_carry_add") begin : RIPPLECARRYADD_INTANSTIATION
            ripple_carry_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits
            u_RippleCarryAdd        //
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                .signed_unsigned ( signed_unsigned ), // [I][1] Signed/unsigned indicator
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : RIPPLECARRYADD_INTANSTIATION
        else if (TOP == "carry_look_ahead_add") begin : CARRYLOOKAHEADADD_INTANSTIATION
            carry_look_ahead_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_CarryLookAheadAdd     //
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : CARRYLOOKAHEADADD_INTANSTIATION
        else if (TOP == "block_carry_look_ahead_add") begin : BLOCKCARRYLOOKAHEADADD_INSTANTIATION
            block_carry_look_ahead_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_BlockCarryLookAheadAdd//------------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : BLOCKCARRYLOOKAHEADADD_INSTANTIATION
        else if (TOP == "carry_skip_add") begin : CARRYSKIPADD_INSTANTIATION
            carry_skip_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_CarrySkipAdd          //-----------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : CARRYSKIPADD_INSTANTIATION
        else if (TOP == "carry_save_add") begin : CARRYSAVEADD_INSTANTIATION
            carry_save_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_CarrySaveAdd          //-----------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : CARRYSAVEADD_INSTANTIATION
        else if (TOP == "carry_select_add") begin : CARRYSELECTADD_INSTANTIATION
            carry_select_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_CarrySelectAdd        //-----------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : CARRYSELECTADD_INSTANTIATION
        else if (TOP == "kogge_stone_add") begin : KOGGESTONADD_INSTANTIATION
            kogge_stone_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_KoggeStoneAdd         //-----------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : KOGGESTONADD_INSTANTIATION
        else if (TOP == "brent_kung_add") begin : BRENTKUNGADD_INSTANTIATION
            brent_kung_add
            #(  //------------------//-----------------------------------------
                // Parameters       // Descriptions
                //------------------//-----------------------------------------
                .D      ( D      )) // Data-path width in bits.
            u_BrentKungAdd          //-----------------------------------------
            (   //------------------//-----------------------------------------
                // Inputs           // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .a      ( a      ), // [I][N] Operand A
                .b      ( b      ), // [I][N] Operand B
                .ci     ( ci     ), // [I][1] Carry In
                //------------------//-----------------------------------------
                // Outputs          // Direction, Size & Descriptions
                //------------------//-----------------------------------------
                .c      ( c      ), // [O][N] Result Sum
                .co     ( co     ));// [O][1] Result Carry
        end : BRENTKUNGADD_INSTANTIATION
    endgenerate

endmodule : add
`default_nettype wire
