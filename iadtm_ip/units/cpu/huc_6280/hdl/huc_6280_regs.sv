// Author: Kyle D. Gilsdorf
/*
2.1 Register Set
The HuC6280 has a total of ten 8-bit registers:
1 Accumulator (general-purpose) (ACC)
2 Register X (X)
3 Register Y (Y)
4 Program counter high (PCH)
5 Program counter low (PCL)
NOTE: PCH and PCL make up a complete program counter.
6 Stack pointer (S)
7 Status register (P)
8 Source high (SH)
9 Destination high (DH)
10 Length high (LH)
NOTE: SH, DH and LH are used when a block transfer instruction is executed.

2.1.1 Accumulator (ACC)
The ACC is an 8-bit general-purpose register. When the memory operation flag (T) is set to "O",
most ALU operations are performed by the ACC. The contents of the ACC are loaded into the
ALU, and the result of an operation is stored in the ACC.
The ACC also is used for the transfer of data from memory to memory, or between memory and
a peripheral circuit.
When a block transfer instruction (TII-TDD) is executed, the ACC saves the current data into the
stack and functions as a length low register for counting the block length.

2.1.2 Registers X and Y
Both X and Y registers are an 8-bit general-purpose register that works mainly for index
addressing.
With the memory operation flag (T) set to "1", register X is used to specify a memory address
on page O which is the destination of an operation.
When a block transfer instruction (TII-TDD) is executed, register X saves the current data into
the stack and functions as a source low register for specifying the source address.
When a block transfer instruction (TII-TDD) is executed, register Y saves the current data into
the stack and functions as a destination low register for specifying the destination address.


pointer. When the stack pointer is output

2.1.3 Program Counter (PCH, PCL)
The program counter is a 16bit upcounter which consists of a program counter high (PCH) and
a program counter low (PCL).
Each time an instruction is executed, the program counter is automatically incremented and
specifies the address of the next instruction to execute or the address of its operand.
When a system reset occurs, the CPU loads low byte of address data into the PCL from physical
address 001FFE16 and high byte into the PCH from physical address 001FFF16, then starts.
. Save or Restore Operations of Program Counter
(a) BSR or JSR instruction
When a BSR or JSR instruction is executed, the contents of the program counter are saved
into the stack with the PCH preceding the PCL. The saved data in the stack points the address
of the last byte of the BSR or JSR instruction.
When an RTS instruction is executed, the program counter loads the address data from the
stack and increments by 1. Then the program returns from the subroutine.
(b) Interrupt
When an interrupt occurs, the contents of the program counter are also saved into the stack.
(The PCH, PCL and P are pushed into the stack in that order.) The data thus pushed in the
stack points the address of the instruction that follows the interrupt handling routine
inserted. When an RTI instruction is executed, the program counter loads the address data
from the stack and the program returns from the interrupt handling routine. At the same time,
the value of the status register (P) is also restored from the stack.
(c) BRK instruction
When a BRK instruction is executed, the contents of the program counter are saved into the
stack after completion of the instruction. The saved data in the stack points the address of
the BRK instruction + 2. (The PCH, PCL and P are pushed into the stack in that order.)
When an RTI instruction is executed, the program returns to the address "BRK + 2". At the
same time, the value of the status register (P) is also restored from the stack.

2.1.4 Stack Pointer (S)
The stack pointer (S) is an 8bit register which contains the loworder 8 bits of the highest address
of a free stack area. The stack pointer is decremented after the data is pushed into the stack,
and incremented before it is pulled from the stack. After a system reset occurs, the contents
of the stack pointer become invalid. The initial routine must set appropriate data in the stack
onto the address bus, the high byte should always
be 2116. Therefore, the stack area of the HuC6280 consists of up to 256 bytes at logical
addresses from 21FF16 to 210016.


Fig. 2-1-1 Bit Organization of Status Register (P)

The status register, as its name implies, shows the status of the CPU. Each bit shows different
status and is independent from each other. For instructions that affect these bits, see Section
6 INSTRUCTION SET SUMMARY.
The contents of the status register are automatically pushed into the stack when an interrupt
occurs or a BRK instruction is executed. The RTI instruction causes the status register to be
restored from the stack.
(1) Carry Flag (C)
The Carry flag (C) is set if a carry occurs out of the MSB of the result for ADC, or if a borrow
occurs during SBC, CMP, CPX or CPY. Otherwise, it is cleared.
The Carry flag is also affected by a shift or rotate instruction.
The Carry flag is set by the SEC instruction, and reset by the CLC instruction.
(2) Zero Flag (Z)
The Zero flag (Z) is set if the result of an ALU operation equals zero or the data of a transfer
instruction equals zero.
(3) Interrupt Disable (I)
The Interrupt Disable (1) is set when the system is reset, an interrupt occurs, or a BRK
instruction is executed. It is set by the SEI instruction, and reset by the CLI instruction.
When the Interrupt Disable is "1", an interrupt by IRQ 1 or IRQ2, or by the timer cannot occur.
(4) Decimal Flag (D)
The Decimal flag (D) is reset when the system is reset, an interrupt occurs, or a BRK instruction
is executed. It is set by the SED instruction, and reset by the CLD instruction.
When the Decimal flag is "1", an ADC or an SBC instruction performs a decimal operation.
In this case, the instruction cycle is supplemented by one additional cycle for decimal
adjustment.
(5) Break Command (B)
The Break Command (B) is a status which is valid only when an interrupt occurs by IRQ2
or a BRK instruction is executed.
*/

`default_nettype none
module huc_6280_regs
#(
	parameter integer A = 16,
	parameter integer D = 8
) (
	input  wire          i_clk,
	input  wire          i_rst_n,
	input  wire          i_we_a,
	input  wire          i_we_x,
	input  wire          i_we_y,
	input  wire          i_we_s,
	input  wire          i_we_p,
	input  wire          i_pc_load,
	input  wire          i_pc_inc,
	input  wire  [D-1:0] i_a,
	input  wire  [D-1:0] i_x,
	input  wire  [D-1:0] i_y,
	input  wire  [D-1:0] i_s,
	input  wire  [D-1:0] i_p,
	input  wire  [A-1:0] i_pc,
	output logic [D-1:0] o_a,
	output logic [D-1:0] o_x,
	output logic [D-1:0] o_y,
	output logic [D-1:0] o_s,
	output logic [D-1:0] o_p,
	output logic [A-1:0] o_pc
);

	always_ff @(posedge i_clk) begin : ARCHITECTURAL_STATE
		if (!i_rst_n) begin
			o_a  <= '0;
			o_x  <= '0;
			o_y  <= '0;
			o_s  <= 8'hFD;
			o_p  <= 8'h04;
			o_pc <= '0;
		end
		else begin
			if (i_we_a) o_a <= i_a;
			if (i_we_x) o_x <= i_x;
			if (i_we_y) o_y <= i_y;
			if (i_we_s) o_s <= i_s;
			if (i_we_p) o_p <= i_p;

			if      (i_pc_load) o_pc <= i_pc;
			else if (i_pc_inc)  o_pc <= o_pc + 1'b1;
		end
	end : ARCHITECTURAL_STATE

endmodule : huc_6280_regs
`default_nettype wire
