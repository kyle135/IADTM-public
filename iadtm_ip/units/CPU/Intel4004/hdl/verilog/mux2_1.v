`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    11:46:34 01/23/2014 
// Design Name: 
// Module Name:    mux2_1 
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
module mux2_1(
    input [3:0] p,
    input cin,
    input cp,
    output cm
    );
	
	wire flag;
	
	assign flag = p[0]&p[1]&p[2]&p[3];
	
	assign cm = flag? cin:cp;

endmodule
