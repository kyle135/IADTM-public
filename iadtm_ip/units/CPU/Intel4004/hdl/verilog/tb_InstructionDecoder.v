`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   19:39:45 09/13/2014
// Design Name:   InstructionDecoder
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_InstructionDecoder.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: InstructionDecoder
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_InstructionDecoder;

	// Inputs
	reg [3:0] OPA;
	reg [3:0] OPR;

	// Outputs
	wire nop;
	wire jcn;
	wire fim;
	wire src;
	wire fim;
	wire jin;
	wire jun;
	wire jms;
	wire inc;
	wire isz;
	wire add;
	wire sub;
	wire ld;
	wire xch;
	wire bbl;
	wire ldm;
	wire wrm;
	wire wmp;
	wire wrr;
	wire wr0;
	wire wr1;
	wire wr2;
	wire wr3;
	wire sbm;
	wire rdm;
	wire rdr;
	wire adm;
	wire rd0;
	wire rd1;
	wire rd2;
	wire rd3;
	wire clb;
	wire clc;
	wire iac;
	wire cmc;
	wire cma;
	wire ral;
	wire rar;
	wire tcc;
	wire dac;
	wire tcs;
	wire stc;
	wire daa;
	wire kbp;
	wire dcl;

	// Instantiate the Unit Under Test (UUT)
	InstructionDecoder uut (
		.OPA(OPA), 
		.OPR(OPR), 
		.nop(nop), 
		.jcn(jcn), 
		.fim(fim), 
		.src(src), 
		.fim(fim), 
		.jin(jin), 
		.jun(jun), 
		.jms(jms), 
		.inc(inc), 
		.isz(isz), 
		.add(add), 
		.sub(sub), 
		.ld(ld), 
		.xch(xch), 
		.bbl(bbl), 
		.ldm(ldm), 
		.wrm(wrm), 
		.wmp(wmp), 
		.wrr(wrr), 
		.wr0(wr0), 
		.wr1(wr1), 
		.wr2(wr2), 
		.wr3(wr3), 
		.sbm(sbm), 
		.rdm(rdm), 
		.rdr(rdr), 
		.adm(adm), 
		.rd0(rd0), 
		.rd1(rd1), 
		.rd2(rd2), 
		.rd3(rd3), 
		.clb(clb), 
		.clc(clc), 
		.iac(iac), 
		.cmc(cmc), 
		.cma(cma), 
		.ral(ral), 
		.rar(rar), 
		.tcc(tcc), 
		.dac(dac), 
		.tcs(tcs), 
		.stc(stc), 
		.daa(daa), 
		.kbp(kbp), 
		.dcl(dcl)
	);

	initial begin
		// Initialize Inputs
		OPA = 0;
		OPR = 0;

		// Wait 100 ns for global reset to finish
		#100;
        
		// Add stimulus here

	end
      
endmodule

