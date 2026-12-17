//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
//              Author: Kyle D. Gilsdorf
// Unit Name:   square_root
// Modeling:    Combinational
// Description: Integer square root: root = floor(sqrt(value)) for an unsigned
//              WIDTH-bit value. Digit-by-digit (restoring) method, one result bit
//              per step, RW = ceil(WIDTH/2) steps:
//                  rem = (rem << 2) | next two bits of value
//                  if rem >= (root << 2) | 1: rem -= that, root = (root << 1) | 1
//                  else                        root = root << 1
//              The root is RW bits wide, enough for every WIDTH-bit input. (Until
//              2026-12-07 it was clog2(WIDTH)+1 bits with a 16-candidate search,
//              right only for WIDTH up to 8.)
//-----------------------------------------------------------------------------
`default_nettype none
module square_root
#(  parameter integer WIDTH = 8,               // Input width in bits (>= 1)
    parameter integer RW    = (WIDTH + 1) / 2  // Root width in bits (do not override)
)  (
    input  wire [WIDTH-1:0] value,             // Unsigned input
    output wire [RW-1:0]    root               // floor(sqrt(value))
);
    localparam integer VW = 2 * RW;            // value padded to whole bit pairs
    localparam integer AW = 2 * RW + 2;        // remainder / trial width

    // Zero-extended to whole bit pairs (VW - WIDTH is 0 or 1).
    wire [VW-1:0] value_ext = VW'(value);

    integer        i;
    reg [AW-1:0]   rem;
    reg [AW-1:0]   trial;
    reg [RW-1:0]   r;

    always @(*) begin
        rem = {AW{1'b0}};
        r   = {RW{1'b0}};
        for (i = RW - 1; i >= 0; i = i - 1) begin
            rem   = (rem << 2) | AW'(value_ext[2*i +: 2]);
            trial = (AW'(r) << 2) | AW'(1);
            if (rem >= trial) begin
                rem = rem - trial;
                r   = (r << 1) | RW'(1);
            end else begin
                r   = r << 1;
            end
        end
    end

    assign root = r;
endmodule : square_root
`default_nettype wire
