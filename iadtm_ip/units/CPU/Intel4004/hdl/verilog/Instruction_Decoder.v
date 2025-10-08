`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		Nishitha Reddy Vankeyreddy
// 
// Create Date:    18:39:39 10/06/2014  
// Design Name: 
// Module Name:    Instruction_Decoder 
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
module Instruction_Decoder(

	// Inputs from the InstructionDecoder
	input wire [3:0]	OPA,					// First nibble of the instructions
	input wire [3:0]  OPR,					// Second nibble of the instructions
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
	output wire			dcl);
 
	/********************************************** Full OPR Decoding **************************************************/
	/********************************************* Machine instructions **************************************************/
	/******************************************************/
	// Mnemonic- NOP													//
	// OPR-	D3 D2 D1 D0												//
	//			0  0  0  0												//
	// Description of operation- No operation					//
	/******************************************************/
	assign	nop		= (OPR == 4'b0000);
	/******************************************************/
	// Mnemonic- JCN													//
	// OPR-	D3 D2 D1 D0												//
	//			0  0  0  1												//
	// Description of operation- Jump to ROM address 		//
	// A2 A2 A2 A2,A1 A1 A1 A1 (within the same ROM that	//
	// contains this JCN instruction) if C1 C2 C3 C4 is	//	
	// true, otherwise skip to next insturction in seq		//
	/******************************************************/
	assign	jcn		= (OPR == 4'b0001);
	/******************************************************/
	// Mnemonic- FIM													//
	// OPR-	D3 D2 D1 D0												//
	//			0  0  1  0												//
	// Description of operation- Fetch immediate(direct)  //
	// from ROM data D2,D1 to index register pair location//
	// RRR																//
	/******************************************************/
	assign	fim_src	= (OPR == 4'b0010);
	//check for SRC
	/******************************************************/
	// Mnemonic- JIN													//
	// OPR-	D3 D2 D1 D0												//
	//			0  0  1  1												//
	// Description of operation- Jump indirect  				//
	// send contents of the register pair RRR out as an   //
	// address at A1 and A2 time in instruction cycle		//
	/******************************************************/
	assign	jin_fin	= (OPR == 4'b0011);
	//check for FIN
	/******************************************************/
	// Mnemonic- JUN													//
	// OPR-	D3 D2 D1 D0												//
	//			0  1  0  0												//
	//			A2 A2 A2 A2												//
	// Description of operation- Jump unconditional to   	//
	// ROM address A3, A2, A1									   //
	/******************************************************/
	assign	jun		= (OPR == 4'b0100);
	/******************************************************/
	// Mnemonic- JMS													//
	// OPR-	D3 D2 D1 D0												//
	//			0  1  0  1												//
	//			A2 A2 A2 A2												//
	// Description of operation- Jump to subroutine ROM 	//
	// save old address(up 1 level instack)				   //
	/******************************************************/
	assign	jms		= (OPR == 4'b0101);
	/******************************************************/
	// Mnemonic- INC													//
	// OPR-	D3 D2 D1 D0												//
	//			0  1  1  0												//
	// Description of operation- increment contents to 	//
	// register RRRR												   //
	/******************************************************/
	assign	inc		= (OPR == 4'b0110);
	/******************************************************/
	// Mnemonic- ISZ													//
	// OPR-	D3 D2 D1 D0												//
	//			0  1  1  1												//
	//			A2 A2 A2 A2												//
	// Description of operation- Increment contaents of 	//
	// register RRRR. Go to ROM A2,A1 if result~= 0,		//
	// otherwise skip to next instruction in the sequence	//
	/******************************************************/
	assign	isz		= (OPR == 4'b0111);
	/******************************************************/
	// Mnemonic- ADD													//
	// OPR-	D3 D2 D1 D0												//
	//			1  0  0  0												//
	// Description of operation- Add contents of register //
	// RRRR to accumulator with carry						   //
	/******************************************************/
	assign	add		= (OPR == 4'b1000);
	/******************************************************/
	// Mnemonic- SUB													//
	// OPR-	D3 D2 D1 D0												//
	//			1  0  0  1												//
	// Description of operation- Subtarct contents of 		//
	// register RRRR to accumulator with borrow				//
	/******************************************************/	
	assign	sub		= (OPR == 4'b1001);
	/******************************************************/
	// Mnemonic- LD													//
	// OPR-	D3 D2 D1 D0												//
	//			1  0  1  0												//
	// Description of operation- Load contents of 			//
	// register RRRR to accumulator 								//
	/******************************************************/	
	assign	ld			= (OPR == 4'b1010);
	/******************************************************/
	// Mnemonic- XCH													//
	// OPR-	D3 D2 D1 D0												//
	//			1  0  1  1												//
	// Description of operation- Exchange contents of 		//
	// index register RRRR and accumulator 					//
	/******************************************************/	
	assign	xch		= (OPR == 4'b1011);
	/******************************************************/
	// Mnemonic- BBL													//
	// OPR-	D3 D2 D1 D0												//
	//			1  1  0  0												//
	// Description of operation- Branch down and load data//
	// DDDD to accumulator 						 					//
	/******************************************************/		
	assign	bbl		= (OPR == 4'b1100);
	/******************************************************/
	// Mnemonic- LDM													//
	// OPR-	D3 D2 D1 D0												//
	//			1  1  0  1												//
	// Description of operation- load data						//
	// DDDD to accumulator 						 					//
	/******************************************************/	
	assign	ldm		= (OPR == 4'b1101);
	///////////////////////////////////////////////////////////////////////////////////////////////////////
 
	/******************************************* OPT: OPA Decoding ***************************************/
	/************************************* Accumulator Group Instructions ********************************/
	// OPR is same for all the instructions in this group 
	wire		OPT		= (OPR == 4'b1111);					
	/******************************************************/
	// Mnemonic- CLB													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Clear both accumulator	//
	// and carry			 						 					//
	/******************************************************/	
	assign	clb		= OPT & (OPA == 4'b0000);
	/******************************************************/
	// Mnemonic- CLC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Clear carry					//
	/******************************************************/	
	assign	clc		= OPT & (OPA == 4'b0001);
	/******************************************************/
	// Mnemonic- IAC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Increment accumulator		//
	/******************************************************/		
	assign	iac		= OPT & (OPA == 4'b0010);
	/******************************************************/
	// Mnemonic- CMC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  1  1							//
	//				OPR			 OPA									//
	// Description of operation- Complement carry			//
	/******************************************************/		
	assign   cmc		= OPT & (OPA == 4'b0011);
	/******************************************************/
	// Mnemonic- CMA													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Complement accumulator	//
	/******************************************************/	
	assign	cma		= OPT & (OPA == 4'b0100);
	/******************************************************/
	// Mnemonic- RAL													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Rotate left					//
	// accumulator and carry										//
	/******************************************************/	
	assign	ral		= OPT & (OPA == 4'b0101);
	/******************************************************/
	// Mnemonic- RAR													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Rotate right					//
	// accumulator and carry										//
	/******************************************************/	
	assign	rar		= OPT & (OPA == 4'b0110);
	/******************************************************/
	// Mnemonic- TCC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  1  1							//
	//				OPR			 OPA									//
	// Description of operation- Transmit carry to			//
	// accumulator and clear carry								//
	/******************************************************/
	assign	tcc		= OPT & (OPA == 4'b0111);
	/******************************************************/
	// Mnemonic- DAC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Decrement accumulator		//
	/******************************************************/
	assign	dac		= OPT & (OPA == 4'b1000);
	/******************************************************/
	// Mnemonic- TCS													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Transfer carry subtract  //
	// and clear carry												//
	/******************************************************/
	assign	tcs		= OPT & (OPA == 4'b1001);
	/******************************************************/
	// Mnemonic- STC													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Set carry 				   //
	/******************************************************/
	assign	stc		= OPT & (OPA == 4'b1010);
	/******************************************************/
	// Mnemonic- DAA													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  1  1							//
	//				OPR			 OPA									//
	// Description of operation- Decimal adjust  			//
	// accumulator														//
	/******************************************************/
	assign	daa		= OPT & (OPA == 4'b1011);
	/******************************************************/
	// Mnemonic- KBP													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  1  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Keyboard process 			//
	// Converts the contents of the accumulator from a		//
	// one out of four code to a binary code					//
	/******************************************************/
	assign	kbp		= OPT & (OPA == 4'b1100);
	/******************************************************/
	// Mnemonic- DCL													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  1  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Designate command line 	//
	/******************************************************/
	assign	dcl		= OPT & (OPA == 4'b1101);
	/////////////////////////////////////////////////////////////////////////////////////////////////////
	
	//************************************* IO (wm) : OPA Decoding ************************************//
	//**********************************Input-Ouptut group instructions *******************************//
	// OPR is same for all the instructions in this group
	wire		wm			= (OPR == 4'b1110);
	/******************************************************/
	// Mnemonic- WRM													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  0  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM main 		//
	// memory character 												//
	/******************************************************/
	assign	wrm		= wm & (OPA	 == 4'b0000);
	/******************************************************/
	// Mnemonic- WRP													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  0  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM output 	//
	// port (output lines) 											//
	/******************************************************/
	assign	wmp		= wm & (OPA  == 4'b0001);
	/******************************************************/
	// Mnemonic- WRR													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  0  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM output 	//
	// port (input/output lines) 									//
	/******************************************************/
	assign	wrr		= wm & (OPA  == 4'b0010);
	/******************************************************/
	// Mnemonic- WR0													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 0					 									//
	/******************************************************/
	assign	wr0		= wm & (OPA  == 4'b0100);
	/******************************************************/
	// Mnemonic- WR1													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 1					 									//
	/******************************************************/
	assign	wr1		= wm & (OPA  == 4'b0101);
	/******************************************************/
	// Mnemonic- WR2													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 2					 									//
	/******************************************************/
	assign	wr2		= wm & (OPA  == 4'b0110);
	/******************************************************/
	// Mnemonic- WR3													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  1  1							//
	//				OPR			 OPA									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 3					 									//
	/******************************************************/
	assign	wr3		= wm & (OPA  == 4'b0111);
	/******************************************************/
	// Mnemonic- SBM													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  0  0							//
	//				OPR			 OPA									//
	// Description of operation- Subtract the previous RAM//
	// main memory character from accumulator with borrow //
	/******************************************************/
	assign	sbm		= wm & (OPA  == 4'b1000);
	/******************************************************/
	// Mnemonic- RDM													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  0  1							//
	//				OPR			 OPA									//
	// Description of operation- Read the previosuly		//
	// selected RAM main memory character from accumulator//
	// with borrow 													//
	/******************************************************/
	assign	rdm		= wm & (OPA	 == 4'b1001);
	/******************************************************/
	// Mnemonic- RDM													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  1  0							//
	//				OPR			 OPA									//
	// Description of operation- Read the contents of 		//
	// previosuly selected ROM input port into accumulator//
	// (Input-Output lines)											//
	/******************************************************/
	assign	rdr		= wm & (OPA	 == 4'b1010);
	/******************************************************/
	// Mnemonic- ADM													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  1  1							//
	//				OPR			 OPA									//
	// Description of operation- Add previosuly selected 	//
	// RAM main memory character to accumulator with carry//
	/******************************************************/
	assign	adm		= wm & (OPA	 == 4'b1011);
	/******************************************************/
	// Mnemonic- RD0													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  0  0							//
	//				OPR			 OPA									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 0 into accumulator   //
	/******************************************************/
	assign	rd0		= wm & (OPA	 == 4'b1100);
	/******************************************************/
	// Mnemonic- RD1													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  0  1							//
	//				OPR			 OPA									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 1 into accumulator   //
	/******************************************************/
	assign	rd1		= wm & (OPA	 == 4'b1101);
	/******************************************************/
	// Mnemonic- RD2													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  1  0							//
	//				OPR			 OPA									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 2 into accumulator   //
	/******************************************************/
	assign	rd2		= wm & (OPA	 == 4'b1110);
	/******************************************************/
	// Mnemonic- RD3													//
	// OPR-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  1  1							//
	//				OPR			 OPA									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 3 into accumulator   //
	/******************************************************/
	assign	rd3		= wm & (OPA	 == 4'b1111);
	
endmodule