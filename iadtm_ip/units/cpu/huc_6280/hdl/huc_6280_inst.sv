// Author: Kyle D. Gilsdorf

/*
// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼

//  IR7 IR6 IR5 IR4
// ┌───┬───┬───┬───┐     ┌───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┐
// │   │   │   │   │     │  BRK  │  ORA  │  STO  │  SXY  │  ASL  │  RMBO │  ORA  │  TSB  │  TSB  │  ORA  │ BBRO 
// │   │   │   │ 0 │     │IMPLED │(IND.X)│  IMM  │IMPLED │   ZP  │
// │   │   │   │   │     │ 1  8  │
// │   │   │ 0 ├───┤
// │   │   │   │   │
// │   │   │   │ 1 │
// │   │   │   │   │
// │   │ 0 ├───┼───┤
// │   │   │   │   │
// │   │   │   │ 1 │
// │   │   │   │   │
// │   │   │ 1 ├───┤
// │   │   │   │   │
// │   │   │   │ 0 │
// │   │   │   │   │
// │ 0 ├───┼───┼───┤
// │   │   │   │   │
// │   │   │   │ 0 │
// │   │   │   │   │
// │   │   │ 0 ├───┤
// │   │   │   │   │
// │   │   │   │ 1 │
// │   │   │   │   │
// │   │ 1 ├───┼───┤
// │   │   │   │   │
// │   │   │   │ 1 │
// │   │   │   │   │
// │   │   │ 1 ├───┤
// │   │   │   │   │
// │   │   │   │ 0 │
// │   │   │   │   │
*/

`default_nettype none
module huc_6280_inst (
	input  wire       i_clk,
	input  wire       i_rst_n,
	input  wire       i_load,
	input  wire [7:0] i_data,
	output logic [7:0] o_opcode,
	output logic       o_valid
);

	always_ff @(posedge i_clk) begin : INSTRUCTION_REGISTER
		if (!i_rst_n) begin
			o_opcode <= 8'h00;
			o_valid  <= 1'b0;
		end
		else if (i_load) begin
			o_opcode <= i_data;
			o_valid  <= 1'b1;
		end
	end : INSTRUCTION_REGISTER

endmodule : huc_6280_inst
`default_nettype wire
