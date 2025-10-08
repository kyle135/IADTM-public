`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    19:22:07 10/17/2014 
// Design Name: 
// Module Name:    top_module 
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
module top_module(
		input [3:0] D,
		input wire PH2,
		input wire reset
    );
	 
	 wire A1,A2,A3,M1,M2,X1,X2,X3,W_R,ADD,CLB,CLC,IAC,double_cycle;
	 wire [3:0] DO,DI,OPA,OPR,add_inc,index_reg,acc_imm;
	 
	 TimingAndControl timing(0,PH2,reset,A1,A2,A3,M1,M2,X1,X2,X3);
	 IO_DataFlow io({A3,A2,A1},{M2,M1},{X3,X2,X1},W_R);
	 in_out_buffer iob(DO,W_R,DI,D);
	 InstructionRegister instruction(0,PH2,A1,A2,A3,M1,M2,X1,X2,X3,reset,DI,DI,OPA,OPR);
	 decoder_dataflow decoder(ADD,CLB,CLC,IAC,OPA,OPR);
	 Control_for_Address_and_Index_registers cai(0,PH2,A1,A2,A3,M1,M2,X1,X2,X3,reset,0,carry,DI,OPA,OPR,0,0,0,0,0,0,0,0,0,add_inc,index_reg,acc_imm,double_cycle);
	 Accumlator_and_Adder_b_d aaa(index_reg,ADD,CLB,CLC,IAC,X2,reset,carry,DO);


endmodule
