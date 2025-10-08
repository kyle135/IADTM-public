`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    08:12:55 08/24/2014 
// Design Name: 
// Module Name:    InstructionDecoder 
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
module InstructionDecoder(
	
 
	// Inputs from the InstructionDecoder
	input wire [3:0]	OPA,
	input wire [3:0]  OPR,
	// Outputs for each instruction
	output wire			nop,
	output wire			jcn,
	output wire			fim,
	output wire			src,
	
	output wire			jin,
	output wire			jun,
	output wire			jms,
	output wire			inc,
	output wire			isz,
	output wire			add,
	output wire			sub,
	output wire			ld,
	output wire			xch,
	output wire			bbl,
	output wire			ldm,
	output wire			wrm,
	output wire			wmp,
	output wire			wrr,
	output wire			wr0,
	output wire			wr1,
	output wire			wr2,
	output wire			wr3,
	output wire			sbm,
	output wire			rdm,
	output wire			rdr,
	output wire			adm,
	output wire			rd0,
	output wire			rd1,
	output wire			rd2,
	output wire			rd3,
	output wire			clb,
	output wire			clc,
	output wire			iac,
	output wire			cmc,
	output wire			cma,
	output wire			ral,
	output wire			rar,
	output wire			tcc,
	output wire			dac,
	output wire			tcs,
	output wire			stc,
	output wire			daa,
	output wire			kbp,
	output wire			dcl
		
	);
 
	
 
	// Full OPR Decoding
	assign	nop		= (OPR == 4'b0000);
	assign	jcn		= (OPR == 4'b0001);
	assign	fim_src	= (OPR == 4'b0010);
	assign	jin_fin	= (OPR == 4'b0011);
	assign	jun		= (OPR == 4'b0100);
	assign	jms		= (OPR == 4'b0101);
	assign	inc		= (OPR == 4'b0110);
	assign	isz		= (OPR == 4'b0111);
	assign	add		= (OPR == 4'b1000);
	assign	sub		= (OPR == 4'b1001);
	assign	ld			= (OPR == 4'b1010);
	assign	xch		= (OPR == 4'b1011);
	assign	bbl		= (OPR == 4'b1100);
	assign	ldm		= (OPR == 4'b1101);
	wire		wm			= (OPR == 4'b1110);
	wire		OPT		= (OPR == 4'b1111);
 
	
 
	// OPT: OPA Decoding

	assign	clb		= OPT & (OPA == 4'b0000);
	assign	clc		= OPT & (OPA == 4'b0001);
	assign	iac		= OPT & (OPA == 4'b0010);
	assign   cmc		= OPT & (OPA == 4'b0011);
	assign	cma		= OPT & (OPA == 4'b0100);
	assign	ral		= OPT & (OPA == 4'b0101);
	assign	rar		= OPT & (OPA == 4'b0110);
	assign	tcc		= OPT & (OPA == 4'b0111);
	assign	dac		= OPT & (OPA == 4'b1000);
	assign	tcs		= OPT & (OPA == 4'b1001);
	assign	stc		= OPT & (OPA == 4'b1010);
	assign	daa		= OPT & (OPA == 4'b1011);
	assign	kbp		= OPT & (OPA == 4'b1100);
	assign	dcl		= OPT & (OPA == 4'b1101);
 
	// IO (wm) : OPA Decoding
	assign	wrm		= wm & (OPA	 == 4'b0000);
	assign	wmp		= wm & (OPA  == 4'b0001);
	assign	wrr		= wm & (OPA  == 4'b0010);
	assign	wr0		= wm & (OPA  == 4'b0100);
	assign	wr1		= wm & (OPA  == 4'b0101);
	assign	wr2		= wm & (OPA  == 4'b0110);
	assign	wr3		= wm & (OPA  == 4'b0111);
	assign	sbm		= wm & (OPA  == 4'b1000);
	assign	rdm		= wm & (OPA	 == 4'b1001);
	assign	rdr		= wm & (OPA	 == 4'b1010);
	assign	adm		= wm & (OPA	 == 4'b1011);
	assign	rd0		= wm & (OPA	 == 4'b1100);
	assign	rd1		= wm & (OPA	 == 4'b1101);
	assign	rd2		= wm & (OPA	 == 4'b1110);
	assign	rd3		= wm & (OPA	 == 4'b1111);
	
endmodule