

// The MIPS I ISA: The first version of the MIPS instruction set architecture. Among many things, it uses 32-bit words and includes multiplication and division instructions.
// 32 general-purpose registers and 2 multiplication/division registers: These are 32-bit as well. One general-purpose register (R0) is hardwired to zero, a common trait in RISC designs.
// 32-bit data bus: In the PS1, this bus branches into two:
// Main Bus (32-bit): Connects the MDEC and GPU.
// Sub Bus (16/8-bit): Connects the remaining components and I/O. This bus is bridged by the Bus Interface Unit, which also enables access to special ports of the GPU and SPU.
// 32-bit address bus: Enables access of up to 4 GB of physical memory. In other words, RAM, memory-mapped I/O, etc.
// 5-stage pipeline: Allows up to five instructions to be processed simultaneously (see a previous article for a detailed explanation).
// 4 KB of instruction cache: This can be ‘isolated’ as well, allowing the program to manipulate the instruction cache directly.
// Oddly, there is no data cache. The 1 KB of memory normally reserved for it is mapped to a fixed address [4]. This area is called Scratchpad and it’s used as ‘fast SRAM’.

https://github.com/stenzek/duckstation/tree/master/src/core



localparameter SCRATCHPAD_ADDR = 32'h1F800000;
localparameter SCRATCHPAD_ADDR_MASK = 32'h7FFFFC00;
localparameter SCRATCHPAD_OFFSET_MASK = 32'h000003FF;
localparameter SCRATCHPAD_SIZE = 32'h00000400;
localparameter ICACHE_SIZE = 32'h00001000;
localparameter ICACHE_SLOTS = ICACHE_SIZE / 4;
localparameter ICACHE_LINE_SIZE = 16;
localparameter ICACHE_LINES = ICACHE_SIZE / ICACHE_LINE_SIZE;
localparameter ICACHE_WORDS_PER_LINE = ICACHE_SLOTS / ICACHE_LINES;
localparameter ICACHE_TAG_ADDRESS_MASK = 32'hFFFFFFF0;
localparameter ICACHE_INVALID_BITS = 32'h0F;

// New instructions needed for the PS1 coprocessor 2 (GTE)
void CPU_MFC2(Instruction instr, u32 rdVal);
void CPU_MTC2(Instruction instr, u32 rtVal);
void CPU_LWC2(Instruction instr, u32 addr, u32 rtVal);
void CPU_SWC2(Instruction instr, u32 addr, u32 rtVal);