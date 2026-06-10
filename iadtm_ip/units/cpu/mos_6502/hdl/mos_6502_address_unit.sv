//------------------------------------------------------------------------------
// Module: mos_6502_address_unit
// Description: Effective address generation stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_address_unit
#(
    parameter int A = 16,
    parameter int D = 8
) (
    input  wire [A-1:0] i_pc,
    input  wire [D-1:0] i_a,
    input  wire [D-1:0] i_x,
    input  wire [D-1:0] i_y,
    input  wire [D-1:0] i_sp,
    input  wire [2:0]   i_addr_mode,
    input  wire [D-1:0] i_op_lo,
    input  wire [D-1:0] i_op_hi,
    output reg  [A-1:0] o_addr
);

    always @* begin
        o_addr = i_pc;

        case (i_addr_mode)
            3'd0: o_addr = i_pc;                                      // fetch/implied
            3'd1: o_addr = {8'h00, i_op_lo};                          // zero page
            3'd2: o_addr = {8'h00, i_op_lo} + A'({8'h00, i_x});       // zero page,X
            3'd3: o_addr = {8'h00, i_op_lo} + A'({8'h00, i_y});       // zero page,Y
            3'd4: o_addr = {8'h01, i_sp};                             // stack page
            3'd5: o_addr = {8'h00, i_op_lo} + A'({8'h00, i_a});       // placeholder indexed
            3'd6: o_addr = i_pc;                                      // immediate byte
            3'd7: o_addr = {i_op_hi, i_op_lo};                        // absolute
            default: o_addr = i_pc;
        endcase
    end

endmodule : mos_6502_address_unit
`default_nettype wire
