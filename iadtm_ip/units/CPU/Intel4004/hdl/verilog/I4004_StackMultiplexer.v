`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    07:52:21 08/24/2014 
// Design Name: 
// Module Name:    StackMultiplexer 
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
module StackMultiplexer
  (// Globals
   input  wire         PH1,
	input  wire         PH2,
	input  wire         RESET,
	//
   input  wire         POP,
	input  wire         PUSH,
   output wire [03:00] D_OUT,
	input  wire [03:00] D_IN);

	reg [03:00] Stack [3:0];
	reg [01:00] StackPtr;
	
	always@(posedge PH2, posedge RESET)
		if      (RESET) StackPtr <= 2'd0;
		else if (PUSH)  StackPtr <= StackPtr + 1;
		else if (POP)   StackPtr <= StackPtr - 1;
	
	always@(posedge PH2, posedge RESET)
		if (RESET) begin
			Stack[0] <= 4'd0;
			Stack[1] <= 4'd0;
			Stack[2] <= 4'd0;
			Stack[3] <= 4'd0;
		end
		else if (PUSH) Stack[StackPtr] <= D_IN;

	assign D_OUT = Stack[StackPtr];

endmodule
