//------------------------------------------------------------------------------
// Module: mos_6502_decoder
// Description: Opcode decode stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_decoder
#(
    parameter int D = 8
) (
    input  wire [D-1:0] i_opcode,
    output reg  [3:0]   o_alu_op,
    output reg  [2:0]   o_addr_mode,
    output reg          o_is_branch,
    output reg          o_is_jump,
    output reg          o_is_store
);

    always @* begin
        o_alu_op    = 4'h0;
        o_addr_mode = 3'h0;
        o_is_branch = 1'b0;
        o_is_jump   = 1'b0;
        o_is_store  = 1'b0;

        // Minimal placeholders for common opcodes.
        case (i_opcode)
            8'hA9: begin // LDA #imm
                o_alu_op    = 4'h6; // pass B
                o_addr_mode = 3'd6; // immediate
            end
            8'hEA: begin // NOP
                o_alu_op    = 4'h0;
                o_addr_mode = 3'd0;
            end
            8'h4C: begin // JMP abs
                o_is_jump = 1'b1;
            end
            8'h6C: begin // JMP (ind)
                o_is_jump = 1'b1;
            end
            8'h8D: begin // STA abs
                o_is_store  = 1'b1;
                o_addr_mode = 3'd7;
            end
            8'h85: begin // STA zp
                o_is_store  = 1'b1;
                o_addr_mode = 3'd1;
            end
            8'h95, 8'h9D, 8'h99, 8'h81, 8'h91: begin // STA family placeholders
                o_is_store = 1'b1;
            end
            8'h10, 8'h30, 8'h50, 8'h70, 8'h90, 8'hB0, 8'hD0, 8'hF0: begin // Branches
                o_is_branch = 1'b1;
            end
            default: begin
            end
        endcase
    end

endmodule : mos_6502_decoder
`default_nettype wire
