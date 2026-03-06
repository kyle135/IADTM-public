



module I4004_programCounter (
	// Global Signals
	input wire        clk_i,
	input wire        reset_b_i,
	// Program Counter
	output reg [11:0] programCounter,
	// Register Interface
	input wire [15:0] registerPair,
	input wire [11:0] stackPointer,
	// Instruction
	input wire [7:0] byteZero,
	input wire [7:0] byteOne,
	// Instruction Decoder
	input wire JIN, //
	input wire JUN,	// 
	input wire JMS, //
	input wire ISZ,	//
	input wire BBL, // Branch back (down 1 level in stack) and load data DDDD to accumulator.
	input wire JCN, // Jump to ROM address if condition C1, C2, C3, C4 is
	// true, otherwise go to the next instruction in sequence.
	input wire [3:0] CN, // JCN condition code
	// Status and Flags
	input wire JNT,
	input wire JT,
	input wire JNC,
	input wire JC,
	input wire JNZ,
	input wire JZ);

	reg [11:0] nextProgramCounter;

	always@(posedge clk_i, negedge reset_b_i)
		if (~reset_b_i) programCounter <= 'd0;
		else          programCounter <= nextProgramCounter;

	always@*	
		if      (JCN & (CN ==  0)      ) nextProgramCounter = programCounter;
		else if (JCN & (CN ==  1) & JNT) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN ==  2) & JC ) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN ==  3)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN ==  4) & JZ ) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN ==  5)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN ==  6)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN ==  7)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN ==  8)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN ==  9) & JT ) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN == 10) & JNC) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN == 11)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN == 12) & JNZ) nextProgramCounter = {programCounter[11:8], byteZero};
		else if (JCN & (CN == 13)      ) nextProgramCounter = programCounter + 2;
		else if (JCN & (CN == 14)      ) nextProgramCounter = programCounter + 2;		
		else if (JCN & (CN == 15)      ) nextProgramCounter = programCounter + 2;
		else if (JIN                   ) nextProgramCounter = programCounter + 2;
		else if (JUN                   ) nextProgramCounter = stackPointer;
		else if (JMS                   ) nextProgramCounter = {byteOne, byteZero};
		else if (ISZ              & JZ ) nextProgramCounter = {byteOne[3:0], byteZero};
		else							 nextProgramCounter = programCounter;

endmodule
