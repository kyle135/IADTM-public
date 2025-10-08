`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date:    18:35:47 11/01/2014
// Design Name:
// Module Name:    decoder_bev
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
///////////////////////////////////////////////////////////////////////////////
`define BEHAVOIRAL

module I4004_InstrDec (
	// Inputs
	opa0_i, 
	opr0_i, 
	opa1_i, 
	opr1_i, 
	// Outputs
	add_o, adm_o, 
	bbl_o,
	clb_o, clc_o, cma_o, cmc_o,
	daa_o, dac_o, dcl_o,
	iac_o, inc_o, isz_o,
	fim_o, fin_o,
	jcn_o, jin_o, jms_o, jun_o,
	kbp_o,
	ld_o, ldm_o, 
	nop_o,
	ral_o, rar_o, rd0_o, rd1_o, rd2_o, rd3_o, rdm_o, rdr_o, 
	sbm_o, src_o, stc_o, sub_o, 
	tcc_o, tcs_o,
	xch_o,
	wrm_o, wmp_o, wr0_o, wr1_o, wr2_o, wr3_o, wrr_o);

`include "commons.vh"

	`ifdef BEHAVOIRAL
	input  wire [3:0] opa0_i, opr0_i, opa1_i, opr1_i;
	output reg        add_o, adm_o, bbl_o, clb_o, clc_o, cma_o, cmc_o, daa_o, 
	dac_o, dcl_o, iac_o, inc_o, isz_o, fim_o, fin_o, jcn_o, jin_o, jms_o, 
	jun_o, kbp_o, ld_o, ldm_o,  nop_o, ral_o, rar_o, rd0_o, rd1_o, rd2_o, rd3_o,
	rdm_o, rdr_o,  sbm_o, src_o, stc_o, sub_o,  tcc_o, tcs_o, xch_o, wrm_o, 
	wmp_o, wr0_o, wr1_o, wr2_o, wr3_o, wrr_o;

	always@* begin
		add_o = 0;
		adm_o = 0;
		bbl_o = 0;
		clb_o = 0;
		clc_o = 0;
		cma_o = 0;
		cmc_o = 0;
		daa_o = 0;
		dac_o = 0;
		dcl_o = 0;
		iac_o = 0;
		inc_o = 0;
		isz_o = 0;
		fim_o = 0;
		fin_o = 0;
		jcn_o = 0;
		jin_o = 0;
		jms_o = 0;
		jun_o = 0;
		kbp_o = 0;
		ld_o  = 0;
		ldm_o = 0; 
		nop_o = 0;
		ral_o = 0;
		rar_o = 0;
		rd0_o = 0;
		rd1_o = 0;
		rd2_o = 0;
		rd3_o = 0;
		rdm_o = 0;
		rdr_o = 0;
		sbm_o = 0;
		src_o = 0;
		stc_o = 0;
		sub_o = 0;
		tcc_o = 0;
		tcs_o = 0;
		xch_o = 0;
		wrm_o = 0;
		wmp_o = 0;
		wr0_o = 0;
		wr1_o = 0;
		wr2_o = 0;
		wr3_o = 0;
		wrr_o = 0;
		if (first_cycle) begin // One Word machine instruction
			if      (OPR == 4'b0000 && OPA == 4'b0000) NOP = 1;
			else if (OPR == 4'b1101)                   LDM = 1;
			else if (OPR == 4'b1010)                   ld  = 1;
			else if (OPR == 4'b1011)                   XCH = 1;
			else if (OPR == 4'b1000)                   ADD = 1;
			else if (OPR == 4'b1001)                   SUB = 1;
			else if (OPR == 4'b0110)                   INC = 1;
			else if (OPR == 4'b0110)                   BBL = 1;
			else if (OPR == 4'b0011 && OPA[0] == 1)    JIN = 1;
			else if (OPR == 4'b0010 && OPA[0] == 1)    SRC = 1;
			else if (OPR == 4'b0011 && OPA[0] == 0)    FIN = 1;
		end
		else if (second_cycle) begin // Two word instructrion
		
		if (C == 4'b1111) conditional =1;
		if (A[1] == 1) PL =1;
		if (A[2] == 1) PM =1;
		if (A[3] == 1) PH =1;
		if (OPA[0] == 0) D2 = 0;
		if (OPA[0] == 1) D1 = 1;
		//----------JUMPERS----------------
		if      (OPR == 4'b0100 && OPA == PH && OPR2 == PM && OPA2 == PL)          JUN =1;
		else if (OPR == 4'b0101 && OPA == PH && OPR2 == PM && OPA2 == PL)          JMS =1;
		else if (OPR == 4'b0001 && OPA == conditional && OPR2 == PM && OPA2 == PL) JCN =1;
		else if (OPR == 4'b0111 && OPR2 == PM && OPA2 == PL)                       ISZ =1;
		else if (OPR == 4'b0010 && OPA[0] == 0 && OPR2[0] == D2 && OPA2[0] == D1)  FIM =1;
		//-------------IO and RAM instruction-------
		if(OPR == 4'b1110)
			case(OPA)
				4'b1000: sbm =1;
				4'b1001: rdm =1;
				4'b1100: rd0 =1;
				4'b1101: rd1 =1;
				4'b1110: rd2 =1;
				4'b1111: rd3 =1;
				4'b1010: rdr =1;
				4'b0000: wrm =1;
				4'b0100: wr0 =1;
				4'b0101: wr1 =1;
				4'b0110: wr2 =1;
				4'b0111: wr3 =1;
				4'b0010: wrr =1;
				4'b0001: wmp =1;
				4'b1011: adm =1;
			endcase
		//-------------Accumulator group instruction-------
		if(OPR == 4'b1111)
			case(OPA)
				4'b0000: clb=1;
				4'b0001: clc=1;
				4'b0011: cmc=1;
				4'b1010: stc=1;
				4'b0100: cma=1;
				4'b0010: iac=1;
				4'b1000: dac=1;
				4'b0101: ral=1;
				4'b0110: rar=1;
				4'b0111: tcc=1;
				4'b1011: daa=1;
				4'b1001: tcs=1;
				4'b1100: kbp=1;
				4'b1101: dcl=1;
			endcase
	end
	`endif BEHAVIORAL
	`ifdef DATAFLOW
	input  wire [03:00] OPA, OPR, OPA2, OPR2, //1st word: OPA and OPR; 2nd word: OPA2, OPR2
	input  wire [03:01] A, //From timing block
	input  wire [04:01] C, //Jump conditional
	output wire         add, clb, clc, iac, nop, ldm, ld, xch, sub,inc, bbl,
	jin, src, fin, conditional, pl, pm, ph, d2, d1, jun,
	jms, jcn, isz, fim, rdm, rd0, rd1, rd2, rd3, rdr, wrm,
	wr0, wr1, wr2, wr3, wrr, wmp, adm, sbm, cmc, stc, cma,
	dac, ral, rar, tcc, daa, tcs, kbp, dcl;	 


	/************************ Full opr Decoding ******************************/
	/*********************** Machine instructions ****************************/
	/*************************************************************************/
	// Mnemonic- NOP													                   //
	// opr-	D3 D2 D1 D0												                   //
	//			0  0  0  0												                   //
	// Description of operation- No operation					                   //
	assign	nop		= (opr == 4'b0000);
	/*************************************************************************/
	// Mnemonic- JCN													                   //
	// opr-	D3 D2 D1 D0												                   //
	//			0  0  0  1												                   //
	// Description of operation- Jump to ROM address A2 A2 A2 A2,A1 A1 A1 A1 //
	// (within the same ROM that contains this JCN instruction) if C1 C2 C3  // 
	// C4 is true, otherwise skip to next insturction in seq		             //
	assign	jcn		= (opr == 4'b0001);
	/*************************************************************************/
	// Mnemonic- FIM							                                     //
	// opr-	D3 D2 D1 D0												         //
	//			0  0  1  0												     //
	// Description of operation- Fetch immediate(direct)                     //
	// from ROM data D2,D1 to index register pair location                   //
	// RRR																     //
	assign	fim	= (opr == 4'b0010);
	assign	src	= (opr == 4'b0010);


	/*************************************************************************/
	// Mnemonic- JIN													//
	// opr-	D3 D2 D1 D0												//
	//			0  0  1  1												//
	// Description of operation- Jump indirect  				//
	// send contents of the register pair RRR out as an   //
	// address at A1 and A2 time in instruction cycle		//
	assign	fin	= (opr == 4'b0011);
	assign	jin	= (opr == 4'b0011);

	/*************************************************************************/
	// Mnemonic- JUN													     //
	// opr-	D3 D2 D1 D0												         //
	//			0  1  0  0												     //
	//			A2 A2 A2 A2												     //
	// Description of operation- Jump unconditional to   	                 //
	// ROM address A3, A2, A1									             //
	assign	jun		= (opr == 4'b0100);

	/*************************************************************************/
	// Mnemonic- JMS													     //
	// opr-	D3 D2 D1 D0												         //
	//			0  1  0  1												     //
	//			A2 A2 A2 A2												     //
	// Description of operation- Jump to subroutine ROM 	                 //
	// save old address(up 1 level instack)				                     //	
	assign	jms		= (opr == 4'b0101);

	/*************************************************************************/
	// Mnemonic- INC													//
	// opr-	D3 D2 D1 D0												//
	//			0  1  1  0												//
	// Description of operation- increment contents to 	//
	// register RRRR												   //
	assign	inc		= (opr == 4'b0110);

	/*************************************************************************/
	// Mnemonic- ISZ													//
	// opr-	D3 D2 D1 D0												//
	//			0  1  1  1												//
	//			A2 A2 A2 A2												//
	// Description of operation- Increment contaents of 	//
	// register RRRR. Go to ROM A2,A1 if result~= 0,		//
	// otherwise skip to next instruction in the sequence	//
	assign	isz		= (opr == 4'b0111);

	/*************************************************************************/
	// Mnemonic- ADD													//
	// opr-	D3 D2 D1 D0												//
	//			1  0  0  0												//
	// Description of operation- Add contents of register //
	// RRRR to accumulator with carry						   //
	assign	add		= (opr == 4'b1000);

	/*************************************************************************/
	// Mnemonic- SUB													//
	// opr-	D3 D2 D1 D0												//
	//			1  0  0  1												//
	// Description of operation- Subtarct contents of 		//
	// register RRRR to accumulator with borrow				//	
	assign	sub		= (opr == 4'b1001);

	/*************************************************************************/
	// Mnemonic- LD													//
	// opr-	D3 D2 D1 D0												//
	//			1  0  1  0												//
	// Description of operation- Load contents of 			//
	// register RRRR to accumulator 								//
	assign	ld			= (opr == 4'b1010);

	/*************************************************************************/
	// Mnemonic- XCH													//
	// opr-	D3 D2 D1 D0												//
	//			1  0  1  1												//
	// Description of operation- Exchange contents of 		//
	// index register RRRR and accumulator 					//
	assign	xch		= (opr == 4'b1011);

	/*************************************************************************/
	// Mnemonic- BBL													//
	// opr-	D3 D2 D1 D0												//
	//			1  1  0  0												//
	// Description of operation- Branch down and load data//
	// DDDD to accumulator 						 					//
	assign	bbl		= (opr == 4'b1100);

	/*************************************************************************/
	// Mnemonic- LDM													//
	// opr-	D3 D2 D1 D0												//
	//			1  1  0  1												//
	// Description of operation- load data						//
	// DDDD to accumulator 						 					//
	assign	ldm		= (opr == 4'b1101);


	/*************************** opt: opa Decoding ***************************/
	/********************** Accumulator Group Instructions *******************/
	// opr is same for all the instructions in this group 
	wire		opt		= (opr == 4'b1111);					
	/*************************************************************************/
	// Mnemonic- CLB													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  0  0							//
	//				opr			 opa									//
	// Description of operation- Clear both accumulator	//
	// and carry			 						 					//
	assign	clb		= opt & (opa == 4'b0000);

	/*************************************************************************/
	// Mnemonic- CLC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  0  1							//
	//				opr			 opa									//
	// Description of operation- Clear carry					// 
	assign	clc		= opt & (opa == 4'b0001);

	/*************************************************************************/
	// Mnemonic- IAC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  1  0							//
	//				opr			 opa									//
	// Description of operation- Increment accumulator		//
	assign	iac		= opt & (opa == 4'b0010);

	/*************************************************************************/
	// Mnemonic- CMC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  0  1  1							//
	//				opr			 opa									//
	// Description of operation- Complement carry			//
	assign   cmc		= opt & (opa == 4'b0011);

	/*************************************************************************/
	// Mnemonic- CMA													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  0  0							//
	//				opr			 opa									//
	// Description of operation- Complement accumulator	//
	assign	cma		= opt & (opa == 4'b0100);

	/*************************************************************************/
	// Mnemonic- RAL													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  0  1							//
	//				opr			 opa									//
	// Description of operation- Rotate left					//
	// accumulator and carry										//
	/******************************************************/	
	assign	ral		= opt & (opa == 4'b0101);
	/******************************************************/
	// Mnemonic- RAR													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  1  0							//
	//				opr			 opa									//
	// Description of operation- Rotate right					//
	// accumulator and carry										//
	/******************************************************/	
	assign	rar		= opt & (opa == 4'b0110);
	/******************************************************/
	// Mnemonic- TCC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  0  1  1  1							//
	//				opr			 opa									//
	// Description of operation- Transmit carry to			//
	// accumulator and clear carry								//
	/******************************************************/
	assign	tcc		= opt & (opa == 4'b0111);
	/******************************************************/
	// Mnemonic- DAC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  0  0							//
	//				opr			 opa									//
	// Description of operation- Decrement accumulator		//
	/******************************************************/
	assign	dac		= opt & (opa == 4'b1000);
	/******************************************************/
	// Mnemonic- TCS													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  0  1							//
	//				opr			 opa									//
	// Description of operation- Transfer carry subtract  //
	// and clear carry												//
	/******************************************************/
	assign	tcs		= opt & (opa == 4'b1001);
	/******************************************************/
	// Mnemonic- STC													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  1  0							//
	//				opr			 opa									//
	// Description of operation- Set carry 				   //
	/******************************************************/
	assign	stc		= opt & (opa == 4'b1010);
	/******************************************************/
	// Mnemonic- DAA													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  0  1  1							//
	//				opr			 opa									//
	// Description of operation- Decimal adjust  			//
	// accumulator														//
	/******************************************************/
	assign	daa		= opt & (opa == 4'b1011);
	/******************************************************/
	// Mnemonic- KBP													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  1  0  0							//
	//				opr			 opa									//
	// Description of operation- Keyboard process 			//
	// Converts the contents of the accumulator from a		//
	// one out of four code to a binary code					//
	/******************************************************/
	assign	kbp		= opt & (opa == 4'b1100);
	/******************************************************/
	// Mnemonic- DCL													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  1	  1  1  0  1							//
	//				opr			 opa									//
	// Description of operation- Designate command line 	//
	/******************************************************/
	assign	dcl		= opt & (opa == 4'b1101);


	//******************** IO (wm) : opa Decoding ***********************//
	//*****************Input-Ouptut group instructions ******************//
	// opr is same for all the instructions in this group                //
	wire		wm			= (opr == 4'b1110);
	///////////////////////////////////////////////////////////////////////
	// Mnemonic- WRM													 //
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							         //
	//			1  1  1  0	  0  0  0  0							     //
	//				opr			 opa									 //
	// Description of operation- Write contents of the accumulator into  //
	// previously slelected RAM main memory character.                   //
	assign	wrm		= wm & (opa	 == 4'b0000);
	/*********************************************************************/
	// Mnemonic- WRP												     //
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							         //
	//			1  1  1  0	  0  0  0  1							     //
	//				opr			 opa									 //
	// Description of operation- Write contents of the accumulator into  //
	// previously slelected RAM output port (output lines).              //
	/******************************************************/
	assign	wmp		= wm & (opa  == 4'b0001);
	/******************************************************/
	// Mnemonic- WRR													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  0  1  0							//
	//				opr			 opa									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM output 	//
	// port (input/output lines) 									//
	/******************************************************/
	assign	wrr		= wm & (opa  == 4'b0010);
	/******************************************************/
	// Mnemonic- WR0													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  0  0							//
	//				opr			 opa									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 0					 									//
	/******************************************************/
	assign	wr0		= wm & (opa  == 4'b0100);
	/******************************************************/
	// Mnemonic- WR1													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  0  1							//
	//				opr			 opa									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 1					 									//
	/******************************************************/
	assign	wr1		= wm & (opa  == 4'b0101);
	/******************************************************/
	// Mnemonic- WR2													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  1  0							//
	//				opr			 opa									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 2					 									//
	/******************************************************/
	assign	wr2		= wm & (opa  == 4'b0110);
	/******************************************************/
	// Mnemonic- WR3													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  0  1  1  1							//
	//				opr			 opa									//
	// Description of operation- Write contents of the  	//
	// accumulator into previously slelected RAM status 	//
	// character 3					 									//
	/******************************************************/
	assign	wr3		= wm & (opa  == 4'b0111);
	/******************************************************/
	// Mnemonic- SBM													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  0  0							//
	//				opr			 opa									//
	// Description of operation- Subtract the previous RAM//
	// main memory character from accumulator with borrow //
	/******************************************************/
	assign	sbm		= wm & (opa  == 4'b1000);
	/******************************************************/
	// Mnemonic- RDM													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  0  1							//
	//				opr			 opa									//
	// Description of operation- Read the previosuly		//
	// selected RAM main memory character from accumulator//
	// with borrow 													//
	/******************************************************/
	assign	rdm		= wm & (opa	 == 4'b1001);
	/******************************************************/
	// Mnemonic- RDM													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  1  0							//
	//				opr			 opa									//
	// Description of operation- Read the contents of 		//
	// previosuly selected ROM input port into accumulator//
	// (Input-Output lines)											//
	/******************************************************/
	assign	rdr		= wm & (opa	 == 4'b1010);
	/******************************************************/
	// Mnemonic- ADM													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  0  1  1							//
	//				opr			 opa									//
	// Description of operation- Add previosuly selected 	//
	// RAM main memory character to accumulator with carry//
	/******************************************************/
	assign	adm		= wm & (opa	 == 4'b1011);
	/******************************************************/
	// Mnemonic- RD0													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  0  0							//
	//				opr			 opa									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 0 into accumulator   //
	/******************************************************/
	assign	rd0		= wm & (opa	 == 4'b1100);
	/******************************************************/
	// Mnemonic- RD1													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  0  1							//
	//				opr			 opa									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 1 into accumulator   //
	/******************************************************/
	assign	rd1		= wm & (opa	 == 4'b1101);

	/******************************************************/
	// Mnemonic- RD2													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  1  0							//
	//				opr			 opa									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 2 into accumulator   //
	/******************************************************/
	assign	rd2		= wm & (opa	 == 4'b1110);
	/******************************************************/
	// Mnemonic- RD3													//
	// opr-	D3 D2 D1 D0	  D3 D2 D1 D0							//
	//			1  1  1  0	  1  1  1  1							//
	//				opr			 opa									//
	// Description of operation- read the previosuly 	   //
	// selected RAM status character 3 into accumulator   //
	/******************************************************/
	assign	rd3		= wm & (opa	 == 4'b1111);
	`endif

	`ifdef STRUCTURAL
	input  wire [03:00] OPA, OPR, OPA2, OPR2, //1st word: OPA and OPR; 2nd word: OPA2, OPR2
	input  wire [03:01] A, //From timing block
	input  wire [04:01] C, //Jump conditional
	output wire         add, clb, clc, iac, nop, ldm, ld, xch, sub,inc, bbl,
	jin, src, fin, conditional, pl, pm, ph, d2, d1, jun,
	jms, jcn, isz, fim, rdm, rd0, rd1, rd2, rd3, rdr, wrm,
	wr0, wr1, wr2, wr3, wrr, wmp, adm, sbm, cmc, stc, cma,
	dac, ral, rar, tcc, daa, tcs, kbp, dcl;	 

	wire [3:0] nopr, nopa;
	wire OPR;
	not (nopr[0], opr[0]);
	not (nopr[1], opr[1]);
	not (nopr[2], opr[2]);
	not (nopr[3], opr[3]);
	not (nopa[0], opa[0]);
	not (nopa[1], opa[1]);
	not (nopa[2], opa[2]);
	not (nopa[3], opa[3]);

	and (nop, nopr[3], nopr[2], nopr[1], nopr[0], nopa[3], nopa[2], nopa[1], nopa[0]);
	and (add, opr[3], nopr[2], nopr[1], nopr[0]);
	and (sub, opr[3], nopr[2], nopr[1], opr[0]);
	and (ld,  opr[3], nopr[2], opr[1], nopr[0]);

	and (OPR, opr[3], opr[2], opr[1], opr[0]);

	and (clb, OPR, nopa[3], nopa[2], nopa[1], nopa[0]);
	and (clc, OPR, nopa[3], nopa[2], nopa[1], opa[0]);
	and (iac, OPR, nopa[3], nopa[2], opa[1], nopa[0]);
	and (cmc, OPR, nopa[3], nopa[2], opa[1], opa[0]);
	and (cma, OPR, nopa[3], opa[2], nopa[1], nopa[0]);
	and (ral, OPR, nopa[3], opa[2], nopa[1], opa[0]);
	and (rar, OPR, nopa[3], opa[2], opa[1], nopa[0]);
	and (tcc, OPR, nopa[3], opa[2], opa[1], opa[0]);
	and (dac, OPR, opa[3], nopa[2], nopa[1], nopa[0]);
	and (stc, OPR, opa[3], nopa[2], opa[1], nopa[0]);   

	and ldm(LDM, OPR_OP[13], 1'b1);
	and ldi(LDI, OPR_OP[10], 1'b1);
	and xch(XCH, OPR_OP[11], 1'b1);

	and add(ADD, OPR_OP[8], 1'b1);
	and sub(SUB, OPR_OP[9], 1'b1);
	and inc(INC, OPR_OP[6], 1'b1);
	and bbl(BBL, OPR_OP[12], 1'b1);

	and jin(JIN, OPR_OP[3], OPA[0]); 
	and src(SRC, OPR_OP[2], OPA[0]); 
	and fin(FIN, OPR_OP[3], OPA0_b); 

	//Two Word Machine Instructions
	and jun(JUN, OPR_OP[4], 1'b1);
	and jms(JMS, OPR_OP[5], 1'b1);
	and jcn(JCN, OPR_OP[1], 1'b1);
	and isz(ISZ, OPR_OP[7], 1'b1);

	and fim(FIM, OPR_OP[2], OPA0_b);

	//IO and RAM Instructions
	and rdm(RDM, OPR_OP[14], OPA_OP[9]);
	and rd0(RD0, OPR_OP[14], OPA_OP[12]);
	and rd1(RD1, OPR_OP[14], OPA_OP[13]);
	and rd2(RD2, OPR_OP[14], OPA_OP[14]);

	and rd3(RD3, OPR_OP[14], OPA_OP[15]);
	and rdr(RDR, OPR_OP[14], OPA_OP[10]);
	and wrm(WRM, OPR_OP[14], OPA_OP[0]);
	and wr0(WR0, OPR_OP[14], OPA_OP[4]);

	and wr1(WR1, OPR_OP[14], OPA_OP[5]);
	and wr2(WR2, OPR_OP[14], OPA_OP[6]);
	and wr3(WR3, OPR_OP[14], OPA_OP[7]);
	and wrr(WRR, OPR_OP[14], OPA_OP[2]);

	and wmp(WMP, OPR_OP[14], OPA_OP[1]);
	and adm(ADM, OPR_OP[14], OPA_OP[11]);
	and sbm(SBM, OPR_OP[14], OPA_OP[8]);

	//Accumulator Group Instructions
	and clb(CLB, OPR_OP[15], OPA_OP[0]);
	and clc(CLC, OPR_OP[15], OPA_OP[1]);
	and cmc(CMC, OPR_OP[15], OPA_OP[3]);
	and stc(STC, OPR_OP[15], OPA_OP[10]);

	and cma(CMA, OPR_OP[15], OPA_OP[4]);
	and iac(IAC, OPR_OP[15], OPA_OP[2]);
	and dac(DAC, OPR_OP[15], OPA_OP[8]);
	and ral(RAL, OPR_OP[15], OPA_OP[5]);

	and rar(RAR, OPR_OP[15], OPA_OP[6]);
	and tcc(TCC, OPR_OP[15], OPA_OP[7]);
	and daa(DAA, OPR_OP[15], OPA_OP[11]);
	and tcs(TCS, OPR_OP[15], OPA_OP[9]);

	and kbp(KBP, OPR_OP[15], OPA_OP[12]);
	and dcl(DCL, OPR_OP[15], OPA_OP[13]);


	`endif

endmodule
