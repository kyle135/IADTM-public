`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    08:13:09 08/24/2014 
// Design Name: 
// Module Name:    InstructionRegister 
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
module InstructionRegister(

	// Inputs from the Timing and I/O board
	input  wire			PH1,
	input  wire			PH2,
	input  wire			A1,
	input  wire			A2,
	input  wire			A3,
	input  wire			M1,
	input  wire			M2,
	input  wire			X1,
	input  wire			X2,
	input  wire			X3,
	input  wire			reset,

	
	//inputs for instruction reads into the registers
	input wire [3:0] OPA,
	input wire [3:0] OPR,
	
	//registers to latch instructions
	output reg [3:0] O_OPA,
	output reg [3:0] O_OPR
	);


	// Capture the first nibble of the opcode
	
	always @(posedge M1) 
		begin
			if (reset) 
				begin
					O_OPR = 4'b0;
				end
			else
				begin
					if (M1)
						begin
							O_OPR <= OPR;
						end
				end
		end
											
	// Latch the second nibble of the opcode
	
	always @(posedge M2) 
		begin
			if (reset) 
				begin
					O_OPA = 4'b0;
				end
			else
				begin
					if (M2)
						begin
							O_OPA <= OPA;
						end
				end
		end
	
endmodule
