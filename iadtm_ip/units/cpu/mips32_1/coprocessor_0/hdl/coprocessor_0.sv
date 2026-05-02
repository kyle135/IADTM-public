
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_0
// Description:     CP0 stub for early MIPS32 integration.
//                  This module currently behaves as a generic register file.
//
//                  Completion roadmap:
//                  1) Implement architectural semantics for Status/Cause/EPC.
//                  2) Add exception-event write path with priority over MTC0.
//                  3) Add eret support hooks and control outputs.
//                  4) Add optional Count/Compare timer interrupt behavior.
//                  5) Apply per-register read-only/write-mask policy.
//---------------------------------------------------------------------------------------
`default_nettype none
module coprocessor_0
#(
	parameter int D = 32,
	parameter int O = 5
) (
	input  wire         clk,
	input  wire         rstn,
	input  wire         cp0_en,
	input  wire         cp0_we,
	input  wire [O-1:0] cp0_addr,
	input  wire [D-1:0] cp0_wdata,
	output logic [D-1:0] cp0_rdata,
	output logic        cp0_ready,
	output logic        cp0_usable
);

	logic [D-1:0] cp0_regs [0:(1<<O)-1];

	always_ff @(posedge clk or negedge rstn) begin
		if (!rstn) begin
			for (int i = 0; i < (1<<O); i = i + 1)
				cp0_regs[i] <= '0;
			cp0_ready  <= 1'b1;
			cp0_usable <= 1'b1;
		end else begin
			cp0_ready  <= 1'b1;
			cp0_usable <= 1'b1;
			if (cp0_en && cp0_we)
				cp0_regs[cp0_addr] <= cp0_wdata;
		end
	end

	always_comb begin
		cp0_rdata = cp0_regs[cp0_addr];
	end

endmodule : coprocessor_0
`default_nettype wire
