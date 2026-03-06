`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:  Arizona State University
// Engineer: Kyle D. Gilsdorf
//
// Create Date:    18:35:47 11/01/2014
// Design Name:    Intel 4004 CPU
// Module Name:    I4004_InstrDec
// Project Name:   MCS4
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
///////////////////////////////////////////////////////////////////////////////

module I4004_InstrDec (
	// Inputs from the Instruction Register
	input  wire [3:0] opr,  // OPR nibble (opcode high)
	input  wire [3:0] opa,  // OPA nibble (opcode low / operand)
	// Decoded instruction outputs
	// Machine Instructions
	output wire       nop,
	output wire       jcn,
	output wire       fim,
	output wire       src,
	output wire       fin,
	output wire       jin,
	output wire       jun,
	output wire       jms,
	output wire       inc,
	output wire       isz,
	output wire       add,
	output wire       sub,
	output wire       ld,
	output wire       xch,
	output wire       bbl,
	output wire       ldm,
	// Accumulator Group Instructions
	output wire       clb,
	output wire       clc,
	output wire       iac,
	output wire       cmc,
	output wire       cma,
	output wire       ral,
	output wire       rar,
	output wire       tcc,
	output wire       dac,
	output wire       tcs,
	output wire       stc,
	output wire       daa,
	output wire       kbp,
	output wire       dcl,
	// I/O and RAM Instructions
	output wire       wrm,
	output wire       wmp,
	output wire       wrr,
	output wire       wr0,
	output wire       wr1,
	output wire       wr2,
	output wire       wr3,
	output wire       sbm,
	output wire       rdm,
	output wire       rdr,
	output wire       adm,
	output wire       rd0,
	output wire       rd1,
	output wire       rd2,
	output wire       rd3
);

	/******************** Machine Instructions ***************************/
	// NOP: 0000 0000 — No operation
	assign nop = (opr == 4'b0000) & (opa == 4'b0000);
	// JCN: 0001 CCCC — Jump conditional
	assign jcn = (opr == 4'b0001);
	// FIM: 0010 RRR0 — Fetch immediate to register pair
	assign fim = (opr == 4'b0010) & ~opa[0];
	// SRC: 0010 RRR1 — Send register control
	assign src = (opr == 4'b0010) &  opa[0];
	// FIN: 0011 RRR0 — Fetch indirect from register pair 0
	assign fin = (opr == 4'b0011) & ~opa[0];
	// JIN: 0011 RRR1 — Jump indirect
	assign jin = (opr == 4'b0011) &  opa[0];
	// JUN: 0100 AAAA — Jump unconditional
	assign jun = (opr == 4'b0100);
	// JMS: 0101 AAAA — Jump to subroutine
	assign jms = (opr == 4'b0101);
	// INC: 0110 RRRR — Increment register
	assign inc = (opr == 4'b0110);
	// ISZ: 0111 RRRR — Increment and skip if zero
	assign isz = (opr == 4'b0111);
	// ADD: 1000 RRRR — Add register to accumulator with carry
	assign add = (opr == 4'b1000);
	// SUB: 1001 RRRR — Subtract register from accumulator with borrow
	assign sub = (opr == 4'b1001);
	// LD:  1010 RRRR — Load register to accumulator
	assign ld  = (opr == 4'b1010);
	// XCH: 1011 RRRR — Exchange register and accumulator
	assign xch = (opr == 4'b1011);
	// BBL: 1100 DDDD — Branch back and load data to accumulator
	assign bbl = (opr == 4'b1100);
	// LDM: 1101 DDDD — Load immediate to accumulator
	assign ldm = (opr == 4'b1101);

	/************** Accumulator Group Instructions (OPR=1111) ************/
	wire opt = (opr == 4'b1111);
	assign clb = opt & (opa == 4'b0000); // Clear both acc and carry
	assign clc = opt & (opa == 4'b0001); // Clear carry
	assign iac = opt & (opa == 4'b0010); // Increment accumulator
	assign cmc = opt & (opa == 4'b0011); // Complement carry
	assign cma = opt & (opa == 4'b0100); // Complement accumulator
	assign ral = opt & (opa == 4'b0101); // Rotate left acc and carry
	assign rar = opt & (opa == 4'b0110); // Rotate right acc and carry
	assign tcc = opt & (opa == 4'b0111); // Transfer carry to acc, clear carry
	assign dac = opt & (opa == 4'b1000); // Decrement accumulator
	assign tcs = opt & (opa == 4'b1001); // Transfer carry subtract, clear carry
	assign stc = opt & (opa == 4'b1010); // Set carry
	assign daa = opt & (opa == 4'b1011); // Decimal adjust accumulator
	assign kbp = opt & (opa == 4'b1100); // Keyboard process
	assign dcl = opt & (opa == 4'b1101); // Designate command line

	/************** I/O and RAM Instructions (OPR=1110) ******************/
	wire wm = (opr == 4'b1110);
	assign wrm = wm & (opa == 4'b0000); // Write acc to RAM main memory
	assign wmp = wm & (opa == 4'b0001); // Write acc to RAM output port
	assign wrr = wm & (opa == 4'b0010); // Write acc to ROM I/O port
	assign wr0 = wm & (opa == 4'b0100); // Write acc to RAM status char 0
	assign wr1 = wm & (opa == 4'b0101); // Write acc to RAM status char 1
	assign wr2 = wm & (opa == 4'b0110); // Write acc to RAM status char 2
	assign wr3 = wm & (opa == 4'b0111); // Write acc to RAM status char 3
	assign sbm = wm & (opa == 4'b1000); // Subtract RAM from acc with borrow
	assign rdm = wm & (opa == 4'b1001); // Read RAM main memory to acc
	assign rdr = wm & (opa == 4'b1010); // Read ROM I/O port to acc
	assign adm = wm & (opa == 4'b1011); // Add RAM to acc with carry
	assign rd0 = wm & (opa == 4'b1100); // Read RAM status char 0
	assign rd1 = wm & (opa == 4'b1101); // Read RAM status char 1
	assign rd2 = wm & (opa == 4'b1110); // Read RAM status char 2
	assign rd3 = wm & (opa == 4'b1111); // Read RAM status char 3

endmodule
