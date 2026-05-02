//---------------------------------------------------------------------------------------
//  File:        count_leading_ones.sv
//  Module:      count_leading_ones
//  Description: Parameterized leading one counter for N-bit input using hierarchical
//               encoding and summing. Outputs the number of leading ones in input 'a'.
//               Useful in DSP and real-time scheduling applications.
//
//  Parameters:  N                - Input width in bits (default: 32)
//  Inputs:      a [N-1:0]        - Input vector
//  Outputs:     c [$clog2(N)-1:0]- Number of leading ones
//
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Date:        2025-08-08
//---------------------------------------------------------------------------------------
`default_nettype none
module count_leading_ones                 //
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D = 32,               // Integer Width in bits.
    parameter int S = $clog2(D)         //
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] a,              //
    //----------------------------------//-------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-------------------------------------
    output wire [S-1:0] c
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    reg  [1:0] encoded_bit_pairs[D/2];
    wire [2:0] assembled_x3_bit_pairs[D/4];
    wire [3:0] assembled_x4_bit_pairs[D/8];
    wire [4:0] assembled_x8_bit_pairs[D/16];

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------
    function automatic logic [2:0] assemble_x2_pairs(
        input logic [1:0] encoded_msb_value,
        input logic [1:0] encoded_lsb_value
    );
    // .-------.-------.-------.-------.
    // | Case1 | Case2 | Case3 | Case4 |
    // :-------+-------+-------+-------:
    // | 10 10 | 10 01 | 10 00 | 01 00 |
    // |  100  |  011  |  010  |  001  |
    // '-------'-------'-------'-------'
        casez({encoded_msb_value, encoded_lsb_value})
            4'b1010: assemble_x2_pairs = 3'b100;
            4'b1001: assemble_x2_pairs = 3'b011;
            4'b1000: assemble_x2_pairs = 3'b010;
            4'b01??: assemble_x2_pairs = 3'b001;
            default: assemble_x2_pairs = 3'b000;
        endcase
    endfunction

    function automatic logic [3:0] assemble_x3_pairs(
        input logic [2:0] encoded_msb_value,
        input logic [2:0] encoded_lsb_value
    );
    // .----------.----------.----------.----------.----------.----------.----------.----------.
    // | Case  1  | Case  2  | Case  3  | Case  4  | Case  5  | Case  6  |  Case  7 | Case  8  |
    // :----------+----------+----------+----------+----------+----------+----------:----------:
    // | 100  100 | 100  011 | 100  010 | 100  001 | 100  000 | 011  000 | 010  000 | 001  000 |
    // |   1000   |   0111   |   0110   |   0101   |   0100   |   0011   |   0010   |   0001   |
    // '----------'----------'----------'----------'----------'----------'----------'----------'
        casez({encoded_msb_value, encoded_lsb_value})
            6'b100100: assemble_x3_pairs = 4'b1000;
            6'b100011: assemble_x3_pairs = 4'b0111;
            6'b100010: assemble_x3_pairs = 4'b0110;
            6'b100001: assemble_x3_pairs = 4'b0101;
            6'b1000??: assemble_x3_pairs = 4'b0100;
            6'b011???: assemble_x3_pairs = 4'b0011;
            6'b010???: assemble_x3_pairs = 4'b0010;
            6'b001???: assemble_x3_pairs = 4'b0001;
            default:   assemble_x3_pairs = 4'b0000;
        endcase
    endfunction

    function automatic logic [4:0] assemble_x4_pairs(
        input logic [3:0] encoded_msb_value,
        input logic [3:0] encoded_lsb_value
    );
        if (encoded_msb_value == 4'd8) assemble_x4_pairs = encoded_msb_value + encoded_lsb_value;
        else                           assemble_x4_pairs = {1'b0, encoded_msb_value};
    endfunction

    genvar i;
    generate
        // Encode bits 2 by 2:
        // 11 => 10 : 2 leading ones
        // 10 => 01 : 1 leading ones
        // 00 => 00 : 0 leading ones        
        for (i = 0; i < D; i = i + 2) begin : ENCODED_BIT_PAIRS_BLOCK
            always@* case(a[i+1:i])
                2'b11:   encoded_bit_pairs[i/2] = 2'd2;
                2'b10:   encoded_bit_pairs[i/2] = 2'd1;
                default: encoded_bit_pairs[i/2] = 2'd0;
            endcase
        end : ENCODED_BIT_PAIRS_BLOCK

        for (i = 0; i < D/2; i = i + 2) begin : ASSEMBLE_X2_BIT_PAIRS
            assign assembled_x3_bit_pairs[i/2] = assemble_x2_pairs(encoded_bit_pairs[i+1], encoded_bit_pairs[i+0]);
        end : ASSEMBLE_X2_BIT_PAIRS
    
        for (i = 0; i < D/4; i = i + 2) begin : ASSEMBLE_X3_BIT_PAIRS
            assign assembled_x4_bit_pairs[i/2] = assemble_x3_pairs(assembled_x3_bit_pairs[i+1], assembled_x3_bit_pairs[i+0]);
        end  : ASSEMBLE_X3_BIT_PAIRS
    
        for (i = 0; i < D/8; i = i + 2) begin : ASSEMBLE_X4_BIT_PAIRS
            assign assembled_x8_bit_pairs[i/2] = assemble_x4_pairs(assembled_x4_bit_pairs[i+1], assembled_x4_bit_pairs[i+0]);
        end  : ASSEMBLE_X4_BIT_PAIRS
    endgenerate

    assign c = (assembled_x8_bit_pairs[1] == 5'd16) ? (assembled_x8_bit_pairs[1] + assembled_x8_bit_pairs[0]) : assembled_x8_bit_pairs[1];


    //-----------------------------------------------------------------------------------
    // Parameter Checks
    //-----------------------------------------------------------------------------------
    initial begin
        if (D % 2 != 0) begin
            $error("Error: Parameter D must be an even number. Current value: %0d", D);
            $finish;
        end
        if (D < 2) begin
            $error("Error: Parameter D must be at least 2. Current value: %0d", D);
            $finish;
        end
        if (S != $clog2(D)) begin
            $error("Error: Parameter S must be equal to $clog2(D). Current value: S=%0d, D=%0d", S, D);
            $finish;
        end
    end

endmodule : count_leading_ones
`default_nettype wire
