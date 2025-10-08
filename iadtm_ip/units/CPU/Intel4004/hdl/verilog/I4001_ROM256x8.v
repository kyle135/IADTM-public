`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    14:10:45 10/31/2014 
// Design Name: 
// Module Name:    I4001_ROM256x8 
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




module I4001_ROM256x8(
	input  wire       CLK,
	input  wire       RST_B,
	input  wire       IO0,
	input  wire [7:0] address,
	output wire [7:0] data);


	always@(posedge CLK, negedge RST_B)
		if (~RST_B) begin
		
		end
		else begin
		
		
		end
		

endmodule
