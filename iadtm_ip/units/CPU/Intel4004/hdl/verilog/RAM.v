
module RAM (
	input wire PH1, 
	input wire PH2,
	input wire RST_B,
	input wire SYNC_B,
	input wire [03:00] CM_RAM, // There are the bank select signals for the 4002 RAM chips in the system.
	inout wire [03:00] D);

	parameter 	SA1 = 3'b000,	// Send the lower nibble ---- Address is 12 bits wide
	SA2 = 3'b001,  // send the middle nibble --- Address is 12 bits wide
	SA3 = 3'b010,  // send the upper nibble ---- Address is 12 bits wide
	SM1 = 3'b011,  // Retrieve Nibble 1 of byte instruction
	SM2 = 3'b100,  // Retrieve Nibble 2 of byte instruction
	SX1 = 3'b101,	// not used  
	SX2 = 3'b110,	// Data/Address sent  
	SX3 = 3'b111;	// Address sent to RAM

	`include "I4004.vh"

	reg			A1;		// Lower 4bit address to ROM
	reg			A2;		// Middle 4bit address to ROM
	reg			A3;		// Higher 4bit address to ROM
	reg			M1;		// OPR to CPU
	reg			M2;		// OPA to CPU and ROM's and RAM's if IO
	reg			X1;		// OPA out
	reg			X2;		// Data/address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	reg			X3;		// Address to RAM's if SRC
	reg [11:00] address; //
	reg [03:00] DOUT;
	reg [03:00] mem [8191:0];
	reg [02:00] timing_state;
	reg [02:00] next_timing_state;
	integer     i = 0;

	/*****************next state logic********************/
	always@(posedge PH2, negedge RST_B)			// Address is sent to ROM from CPU
		if (~RST_B)
			timing_state <= SA1;	
		else
			timing_state <= next_timing_state;

	always@(posedge PH2, negedge RST_B)
		if      (A1) address[03:00] <= D;
		else if (A2) address[07:04] <= D;
		else if (A3) address[11:08] <= D;

	/********************state assignments*****************/	
	always@* begin
		A1 = 0;
		A2 = 0;
		A3 = 0;
		M1 = 0;
		M2 = 0;
		X1 = 0;
		X2 = 0;
		X3 = 0;
		if (~SYNC_B) begin
			X3 = 1;
			next_timing_state = SA1;		
		end
		case(timing_state)
			SA1: begin
				A1 = 1;
				next_timing_state = SA2;
			end
			SA2: begin
				A2 = 1;
				next_timing_state = SA3;
			end
			SA3: begin
				A3 = 1;
				next_timing_state = SM1;
			end
			SM1: begin
				M1 = 1;
				next_timing_state = SM2;
			end
			SM2: begin
				M2 = 1;
				next_timing_state = SX1;
			end
			SX1: begin
				X1 = 1;
				next_timing_state = SX2;
			end
			SX2: begin
				X2 = 1;
				next_timing_state = SX3;
			end
			SX3: begin
				X3 = 1;
				next_timing_state = SA1;
			end
			default: begin
				next_timing_state = SA1;
			end
		endcase
	end

	assign D = M1 ? mem[address] : M2 ? mem[address] : 'bz;


	//`define OBI {mem[i + 0], mem[i + 1]} = {
	//`define TBI {mem[i + 0], mem[i + 1], mem[i + 2], mem[i + 3]} = {
	//`define EO  }; i = i + 2;
	//`define ET  }; i = i + 4;
	//
	//   initial begin
	//      `TBI JCN, AZ, 12'h000004          `ET
	//      `OBI LD,  4'h14                   `ET
	//      `OBI XCH, R0                      `ET
	//      `OBI LDM, 4'h00                   `ET
	//      `OBI ADD, R0                      `ET
	//   end

endmodule