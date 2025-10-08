`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Engineer:
// Design Name:
// Module Name:    Instruction_Register
// Project Name:
// Target Devices:
// Tool versions:
// Description:
//
// Dependencies:
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////
module I4004_InstrReg (
	// Inputs from the Timing and I/O board
	input  wire         PH1,  // Clock phase-1
	input  wire         PH2,  // Clock phase-2
	input  wire         M1,   // OPR to CPU
	input  wire         M2,   // OPA to CPU and ROM's and RAM's if IO
	input  wire         X1,   // OPA out
	input  wire         X2,   // Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire         X3,   // Address to RAM's if SRC
	input  wire         RST_B,// reset signal
	//inputs for instruction reads into the registers
	input wire [3:0]    DataFromPins,
	//registers to latch instructions
	output reg [3:0] opr,
	output reg [3:0] opa,
	output reg [3:0] opr_d,
	output reg [3:0] opa_d);


	/********************First nibble -capture**************************/
	always @(posedge PH2, negedge RST_B)
		if      (~RST_B) begin
			opr   <= 4'b0;
			opr_d <= 4'b0;
		end
		else if (M1) begin
			opr   <= DataFromPins;
			opr_d <= opr;
		end

	/*********************Second nibble -capture*************************/
	always @(posedge PH2, negedge RST_B)
		if      (~RST_B) begin
			opa   <= 4'b0;
			opa_d <= 4'b0;
		end
		else if (M2) begin
			opa   <= DataFromPins;
			opa_d <= opa;
		end

endmodule
