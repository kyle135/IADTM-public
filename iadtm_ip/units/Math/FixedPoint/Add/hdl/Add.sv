//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     FixedPointArithmetic
// Unit Name:   Add
// Top:         Add (wrapper)
// Modeling:    Structural (generate-based topology selection)
// Description: Top-level adder wrapper. The TOP string parameter selects
//              which adder micro-architecture is instantiated:
//
//                TOP Value                 | Module
//                --------------------------+--------------------------
//                "RippleCarryAdd"           | RippleCarryAdd
//                "CarryLookAheadAdd"        | CarryLookAheadAdd
//                "BlockCarryLookAheadAdd"   | BlockCarryLookAheadAdd
//                "CarrySkipAdd"             | CarrySkipAdd
//                "CarrySaveAdd"             | CarrySaveAdd
//                "CarrySelectAdd"           | CarrySelectAdd
//
//              Note: The `signed_unsigned` input is only meaningful for
//              RippleCarryAdd, which uses it to select between unsigned
//              carry-out and signed (two's complement) overflow for `co`.
//              All other topologies output raw (unsigned) carry-out.
//
//              Also available but not selectable via Add:
//                CarryLookAheadGenerator  — XOR-based flat CLA
//                ReducedFullAdd           — AND/OR/NOT-only 1-bit adder
//
//-----------------------------------------------------------------------------
`default_nettype none
module Add
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D     = 32,              // Datapath width in bits
    parameter string    TOP   = "RippleCarryAdd" //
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
        if (TOP == "RippleCarryAdd") begin : RIPPLECARRYADD_INTANSTIATION
            RippleCarryAdd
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
        else if (TOP == "CarryLookAheadAdd") begin : CARRYLOOKAHEADADD_INTANSTIATION
            CarryLookAheadAdd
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
        else if (TOP == "BlockCarryLookAheadAdd") begin : BLOCKCARRYLOOKAHEADADD_INSTANTIATION
            BlockCarryLookAheadAdd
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
        else if (TOP == "CarrySkipAdd") begin : CARRYSKIPADD_INSTANTIATION
            CarrySkipAdd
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
        else if (TOP == "CarrySaveAdd") begin : CARRYSAVEADD_INSTANTIATION
            CarrySaveAdd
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
        else if (TOP == "CarrySelectAdd") begin : CARRYSELECTADD_INSTANTIATION
            CarrySelectAdd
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
    endgenerate

endmodule : Add
`default_nettype wire
