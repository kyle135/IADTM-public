`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    12:45:38 10/24/2014 
// Design Name: 
// Module Name:    intel_4001 
// Project Name: 256 x 8 BIT MASK PROGRAMMABLE ROM AND 4-BIT I/O PORT
// Target Devices: 
// Tool versions: 
// Description: 
// The 4001 is a 2048-bit metal mask programmable ROM providing custom 
// microprogramming capability for the MCS-4 micro computer set. It is organized as
// 256 x 8 bit words.
//
// Dependencies: 
//                          .---------------.                                
//                          ¦               •<-•-----------------+ PH1
//SYNC -------------------->•    TIMING     ¦  |
//                          ¦               •<-(---•-------------+ PH2
//                          '---------------'  |   |
//              .--------.                     V   V
//  D0  <------>•  DATA  ¦                 .---•---•----.         .-----------.
//  D1  <------>•  BUS   ¦                 ¦  ADDRESS   ¦         ¦    ROM    ¦
//  D2  <------>•  I/O   ¦---------------->•  REGISTER  ¦--------?•   ARRAY   ¦
//  D3  <------>• BUFFER ¦                 ¦    AND     ¦         ¦16 x 16 x 9¦
//              '--------'                 ¦  DECODER   ¦         '-----------'
//                 ^  ^                    '-----•--•---'                    
//                 |  |                          |  |             .---------.
//                 |  |                          |  `------------>•   MUX   ¦
// CM   -----------(--(--------------------------•                '---------'
//                 `--(----------•---------------(---------------------^ 
//                    `----------(---------------(---•
//                    .------.   |               |   |
//I/O 0 <----------•->|      ¦   |               |   |
//I/O 1 <--------•-(->|INPUT •<--•               V   V
//I/O 2 <------•-(-(->| PORT ¦   |             +-•---•------.
//I/O 3 <----•-(-(-(->|      •<--(-------------•            ¦
//           | | | |  '------'   |             ¦  CONTROL   ¦ 
//           | | | |  .------.   |        .----•            ¦
//           | | | `--|OUTPUT•<--'        |    '---•--------'
//           | | `----| PORT ¦            |        ^
//           | `------|      •<-----------'        |
//           `--------|      ¦                     |
//                    '-•--•-'                     |
//CL    ----------------^  ^                       |
//RESET -------------------•-----------------------'

// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
// 1. SRC Instruction [Send address to ROM and RAM]
// When the CPU executes a SRC instruction, it will send out 8-bits of data during
// X2 and X3 and will active the CM-ROM and CM-RAM line at X2. Data at X2 (which 
// represents the contents of the first register of the register pair addressed by
// the SRC instruction) with simulataneous present of CM-ROM, is interpreted as the 
// chip number of the unit that should later perform an I/O operation. Data at X3 is
// ignored.
//
//             |           |           |     A1    |     A2    |     A3    |     M1    |     M2    |     X1    |     X2    |    X3     |
//             |           |           |           |           |           |           |           | OPA 4004  |           |           |
//             |           |     X3    |           |           |           |    ROM    |    ROM    |    CPU    |IF IOR PORT|    CPU    |
//             |           |           |ADDR[03:00]|ADDR[07:40]|ADDR[11:08]|  ENABLED  |  ENABLED  |  ENABLED  |    RAM    |  ENABLED  |
//             |  __       |  __       |  __       |  __       |  __       |  __       |  __       |  __       |  __       |  __       |
// PH1     ____|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|_/  \______|
//         __  |       __  |       __  |       __  |       __  |       __  |       __  |       __  |       __  |       __  |       __  |
// PH2       \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|______/  \_|
//             |_____      |_____      |_____      |_____      |_____      |_____      |_____      |_____      |_____      |_____      |
// CLK     ____/     \_____/     \_____/     \_____/     \_____/     \_____/     \_____/     \_____/     \_____/     \_____/     \_____/
//             |           |           |           |           |           |           |           |           |           |           |
//             |     7     | __________|_          |           |           |     4     |     5     |     6     |     7     | __________|
// SYNCH   ____|___________|/          | \_________|___________|___________|___________|___________|___________|___________|/          |
//         ____|______     |           |           |           |           |           |           |           |           |           |
// RST         |      \____|___________|___________|___________|___________|___________|___________|___________|___________|___________|
//             |           |           |           |           |           |           |           |           |           |           | 
//  CM         |___________|___________|___________|___________|_          |  _________|___________|___________|_          |  _________|
//             |           |           |           |           | \_________|_/         |           |           | \_________|_/
//             |
// IO[3:0]     |
//             |
//             |
//         
//             |           |           |           |           |           |           |           |           |___________|____________| 
// D[3:0]      |                                                                                               | CONTENTS  |XXXXXXXXXXXX|
//             |           |           |           |           |           |           |           |           |OF REGISTER|XXXXXXXXXXXX|  
//         
//         
//
//  CM         |___________|___________|___________|___________|_          |  _________|_          |  _________________________________|
//             |           |           |           |           | \___________/         | \___________/
// 2. WRR - Write ROM Port
// The content of the accumulator is transferred to the ROM output port of the 
// previously selected ROM chip. The data is available on the output pins until WRR
// is executed on the same chip. The ACC content and carry/link are unaffected. The 
// LSB bit of the assumulator appers on I/O0
//






// RDR - Read ROM Port
// The data present at the input lines of the previously selected ROM chip is 
// transferred to the accumulator.
// If the I/O option  option has both inputs and outputs within the same 4 I/O
// lines, the user can choose to have either "0" or "1" transferred to the 
// accumulator for those I/O pins coded as OUTPUTS when an RDR instruction is
// executed. For example, given a port with the I/O lines coded with 2 inputs 
// and 2 outputs, when RDR is executed, the transfer is as shown below:
// I3 O2 O3 I0
// 1  X  X  0 ---> 1 {1 or 0} (1 or 0} 0
//  \      /
// Input Data

//


//////////////////////////////////////////////////////////////////////////////////
module I4001_Top (
	input wire       PH1,   // Clock Phase 1
	input wire       PH2,   // Clock Phase 2
	input wire       RST_b, // Reset input. A negative lebel on this pin will clear 
	                        // internal flip-flops and buffers. The input buffers 
									    // are not cleared by this signal.
	input wire       CM_RAM_b,  // Chip enable generated by the processor
	input wire       CL_b,      // Clear Input for I/O Lines
	input wire       SYNC,      // Sync Input
	inout wire [3:0] IO,        // A single I/O port consisting of 4 bidrectional and selectable lines.
	inout wire [3:0] D);        // Bi-Directional data bus. All address and data communication between the processor and ROM is handled by these lines.
	
	wire A1,	A2, A3, M1, M2, X1, X2, X3;

//             |  __       |
// PH1     ____|_/  \______|
//          __ |       __  |
// PH2     /  \|______/  \_|
//             |_____      |
// CLK     ____/     \_____/
	wire clk = PH1 & ~PH2;

	I4001_TmgCtrl i_I4001_TmgCtrl (
		// Inputs to the timing block
		clk,   // Clock 
		RST_b, // reset signal
		SYNC,  // 
		//outputs from the timing block
		A1,    // Lower 4bit address to ROM
		A2,    // Middle 4bit address to ROM
		A3,    // Higher 4bit address to ROM
		M1,    // OPR to CPU
		M2,    // OPA to CPU and ROM's and RAM's if IO
		X1,    // OPA out
		X2,    // Data/address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
		X3);   // Address to RAM's if SRC


	I4001_ROM256x8 i_I4001_ROM256x8 (
		clk,
		RST_b,
		IO0,
		address,
		data);







endmodule
