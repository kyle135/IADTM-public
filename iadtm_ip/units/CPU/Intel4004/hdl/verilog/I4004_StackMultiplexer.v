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
module I4004_StackMultiplexer (
	// Clock and reset
	input  wire        clk_i,
	input  wire        reset_b_i, // Active-low reset
	// Stack control
	input  wire        push_i,
	input  wire        pop_i,
	// Data
	input  wire [11:0] d_in_i,    // 12-bit return address to push
	output wire [11:0] d_out_o    // 12-bit return address from stack top
);

	reg [11:0] Stack [3:0]; // 4-entry x 12-bit stack
	reg [1:0]  StackPtr;

	always @(posedge clk_i or negedge reset_b_i)
		if      (~reset_b_i) StackPtr <= 2'd0;
		else if (push_i)     StackPtr <= StackPtr + 2'd1;
		else if (pop_i)      StackPtr <= StackPtr - 2'd1;

	always @(posedge clk_i or negedge reset_b_i)
		if (~reset_b_i) begin
			Stack[0] <= 12'd0;
			Stack[1] <= 12'd0;
			Stack[2] <= 12'd0;
			Stack[3] <= 12'd0;
		end
		else if (push_i) Stack[StackPtr] <= d_in_i;

	assign d_out_o = Stack[StackPtr];

endmodule
