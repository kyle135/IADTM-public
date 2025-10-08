`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		Nishitha Reddy vankeyreddy
// 
// Create Date:    18:38:27 10/06/2014 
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
module Instruction_Register(

	// Inputs from the Timing and I/O board
	input  wire			PH1,	//Clock phase-1
	input  wire			PH2,  //Clock phase-2
	input  wire			A1,	//Lower 4bit address to ROM
	input  wire			A2,	//Middle 4bit address to ROM
	input  wire			A3,	//Higher 4bit address to ROM
	input  wire			M1,	//OPR to CPU
	input  wire			M2,	//OPA to CPU and ROM's and RAM's if IO
	input  wire			X1,	//OPA out
	input  wire			X2,	//Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire			X3,	//Address to RAM's if SRC
	input  wire			reset,//reset signal

	
	//inputs for instruction reads into the registers
	input wire [3:0] OPA,	
	input wire [3:0] OPR,
	
	//registers to latch instructions
	output reg [3:0] O_OPA,
	output reg [3:0] O_OPR
	);


/********************First nibble -capture**************************/
	
	always @(posedge M1) 
		begin
			if (reset) 
				begin
					O_OPR = 4'b0;
				end
			else if (M1)
						begin
							O_OPR <= OPR;
						end
			else 
				begin													// to avoid uncessary latches 
				end
		end
											
/*********************Second nibble -capture*************************/
	
	always @(posedge M2) 
		begin
			if (reset) 
				begin
					O_OPA = 4'b0;
				end
			else if (M2)
						begin
							O_OPA <= OPA;
						end
			else 
				begin
				end													// to avoid uncessary latches
		end
	
endmodule
