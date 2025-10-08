`timescale 1ns / 1ps
///////////////////////////////////////////////////////////////////////////////////////////////////
// Company: Arizona State University                                                             //
// Engineer: Kyle D. Gilsdorf                                                                    //
//                                                                                               //
// Create Date: 11:00:37 08/22/2014                                                              //
// Design Name: Intel 4004 CPU                                                                   //
// Module Name: cpu_top                                                                          //
// Project Name: MCS4                                                                            //
// Target Devices: Xilinx xc6slx16-3csg324                                                       //
// Tool versions: Xilinx ISE 14.1 (P.40xd)                                                       //
// Description:                                                                                  //
// The 4004 is a central processor unit (CPU) designed to work in conjunction with  the other    //
// members of the MCS-4 (4001, 4002, 4003) for microprogrammable computer applications. The CPU  //
// chip consists of a 4 bit adder, a 64 bit (16 x 4) index register, a 48 bit (4 x 12) program   //
// counter and stack (nesting up to three levels if possible), an address incrementer, an 8 bit  //
// instruction register and decoder, and control logic. Information flows between the 4004 and   //
// the other chips through a 4-line data bus. One 4004 may be combined with up to 48 ROM (4001)  //
// and RAM (4002) chips in any combination.                                                      //
//                                                                                               //
// A typical machine cycle starts  with the CPU sending a synchronization signal (SYNC) to the   //
// ROM's and RAM's. Next, 12 bits of ROM address are sent to the data bus using three clock      //
// cycles (@ .75 MHz). The address is then incremented by one and stored in the program counter. // 
// The selected ROM sends back 8 bits of instruction or data during the following 2 clock cycles.//
// This information is stored in two registers: OPR and OPA. The next three clock cycles are used//
// to execute the instruction. (See Basic Instruction Cycle on page 5.)                          //
//                                                                                               //
// The ROM bank is controlled by a command ROM control signal (CM-ROM) and up to four RAM banks  //
// are controlled by four command RAM control signals (CM-RAM0, CMRAM1, CM-RAM2, CM-RAM3). Bank  //
// switching is accomplished by the execution of the DCL instruction (see Note 1 this page).     //
//                                                                                               //
// An input test signal (TEST) is used in conjunction with the jump on condition  (JCN)          //
// instruction. An external RESET signal is used to clear all registers and flip-flops. To fully //
// clear all registers, the RESET signal must be applied for at least 8 memory cycles (8 x 8     //
// clock periods). After RESET the program will start from "O" step and CM-RAM0 will be selected.//
//                                                                                               //
// Dependencies:                                                                                 //
//                                                                                               //
//                 |<-------------------------- INSTRUCTION CYCLE ------------------------>|     //
//                 |<--- Address Sent to ---->|<- Instruction ->|<----- Execution of ----->|     //
//                 |       ROM From CPU       |   Sent to CPU   |        Instruction       |     //
//                 |                          |     From ROM    |                          |     //
//                 |                          |                 |                          |     //
//            X3   |   A1   |   A2   |   A3   |   M1   |   M2   |   X1   |   X2   |   X3   |     //
//                 |   CPU  |   CPU  |   CPU  |   ROM  |   ROM  |        |   CPU  |        |     //
// DATA_BUS        | ENABLED| ENABLED| ENABLED| ENABLED| ENABLED|        | ENABLED|        |     //
//             ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_    //
// PH1      \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_  //
//          ____   |_____   |_____   |_____   |_____   |_____   |_____   |_____   |_____   |___  //
// PH2          \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     //
//                 |  ______|________|________|________|________|________|________|_       |  _  //
// SYNCH    \______|_/      |        |        |        |        |        |        | \______|_/   //
//                 |<-- The CPU is Enabled -->|<- Instruction ->|        |        |        |     //
//                 |        |        |        |      to CPU     |        |        |        |     //
//          _______|________|________|____    |  ______|________|________|________|________|____ //
// CM-ROM          |        |        |    \___|_/      |        |        |        |        |
//          ______ | ______ | ______ | ______ | ______ | ______ | ______ | ______ | ______ | ___
//                \|/      \|/      \|/      \|/      \|/      \|/      \|/      \|/      \|/
// CM-RAM          |        |        |        |        |        |        |        |        |
//          ______/|\______/|\______/|\______/|\______/|\______/|\______/|\______/|\______/|\__
//                 |Lower   |Middle  |Higher  |OPR to  |OPA to  |OPA Out |Data or |Address |
//                 |4-bit   |4-bit   |4-bit   |CPU     |CPU &   |        |Address |to RAM's|
//                 |Address |Addresss|Address |        |ROM's & |        |to RAM's|if SRC  |
//                 |to ROM's|to ROM's|to ROM's|        |& RAM's |        |& ROM's |        |
//                 |        |        |(Chip   |        |if IO   |        |Or SRC  |        |
//                 |        |        |Select  |        |        |        |        |        |
//                 |        |        |Code)   |        |        |        |Data to |        |
//                 |        |        |        |        |        |        |CPU if  |        |
//                 |        |        |        |        |        |        |IOR     |        |
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module IC_4004(
    input  wire       PH1,    // Clock Phase 1
    input  wire       PH2,    // Clock Phase 2
    input  wire       RESET,  // RESET input. A logic "1" level at this input 
                              // clears all flags and status registers and forces
                              // the program counter to zero. To completely clear
                              // all address and index registers, RESET must be 
                              // applied for 64 clock cycles (8 machine cycles).
    output wire       CM_ROM, // CM-ROM output. This is the ROM selection signal
                              // sent out by the processor when data is required 
                              // from program memory.
    output wire [3:0] CM_RAM, // Memory Control Output
    output wire       SYNC,   // SYNC output. Synchronization signal generated by
                              // the processor and sent to the ROM and RAM chips.
                              // It indicates the beginning of an instruciton cycle.
    inout  wire [3:0] D       // BIDIRECTIONAL DATA BUS: All addreess and data 
                              // communication between the processor and the RAM
                              // and ROM chips occurs on these 4 lintes.
    );


   DataBusBuffer
      i_DataBusBuffer
         (// Global's
			 .PH1    (PH1),
          .PH2    (PH2),
          .RESET  (RESET),
          .D      (D),
			 // Timing And Control Interface
			 .A1     (A1),
	       .A2     (A2),
	       .A3     (A3),
	       .M1     (M1),
	       .M2     (M2),
	       .X1     (X1),
	       .X2     (X2),
	       .X3     (X3),
			 .D_TAC  (D_TAC));


	TimingAndControl
		i_TimingAndControl 
			(// Global's
			 .PH1    (PH1),
          .PH2    (PH2),
          .RESET  (RESET),
			 .TEST   (TEST),
	       .CM_RAM (CM_RAM),
	       .CM_ROM (CM_ROM),
			 // CPU State
			 .A1     (A1),
	       .A2     (A2),
	       .A3     (A3),
	       .M1     (M1),
	       .M2     (M2),
	       .X1     (X1),
	       .X2     (X2),
	       .X3     (X3));

	StackMultiplexer
		i_StackMultiplexer
			(// Globals
   		 .PH1    (PH1),
          .PH2    (PH2),
          .RESET  (RESET),
			//
         .POP     ( ),
	      .PUSH    ( ),
         .D_OUT   ( ),
	      .D_IN    ( ));

	ScratchPad
		i_ScratchPad
			(// Globals
   		 .PH1    (PH1),
          .PH2    (PH2),
          .RESET  (RESET));
			 	 
	InstructionDecoder
		i_InstructionDecoder
			(.instruciton         ( ),
	       .decoded_instruction ( ));
			 

endmodule
