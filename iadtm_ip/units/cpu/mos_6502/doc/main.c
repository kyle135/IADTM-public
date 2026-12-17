// Author: Kyle D. Gilsdorf
// 6502 CPU Emulator
// https://6502.org/users/obelisk/6502/reference.html#LDA

// B = number of bytes
// C = number of cycles, also Carry
//
// n = 1 byte boundary
// n = 2 byte boundary
//
// IRQ = Interrupt Request
// NMI = Non-Maskable Interrupt
// RES = RESet
// XOR = eXclusive OR

#include <stdio.h>

#define MAX_DATA (1024 * 64)


#define ZERO_PAGE_LO  0x0000
#define ZERO_PAGE_HI 0x00FF

#define DATA_STACK_LO 0x0010
#define DATA_STACK_HI 0x01FF

#define RAM_IO_ROM_LO 0x0200
#define RAM_IO_ROM_LO 0xFFF9

#define NMI_VECTOR_LO 0xFFFA
#define NMI_VECTOR_HI 0xFFFB

#define RES_VECTOR_LO 0xFFFC
#define RES_VECTOR_HI 0xFFFD

#define IRQ_VECTOR_LO 0xFFFE
#define IRQ_VECTOR_HI 0xFFFF

typedef unsigned short  WORD;
typedef unsigned char   BYTE;
typedef unsigned int    u32;

typedef struct SCpu {
    //
    // Program Counter Low
    // Program Counter High
    WORD PC;        // Program Counter
    BYTE SP;        // Stack Pointer
    // Registers    //--------------------------------
    BYTE A;         // Accumulator Register
    BYTE X;         // Index X Register
    BYTE Y;         // Index Y Register
    // Flags        //--------------------------------
    BYTE CF;        // Carry Flags
    BYTE ZF;        // Zero Flags  
    BYTE ID;        // Interrupt Disable
    BYTE DM;        // Decimal Mode
    BYTE BC;        // Break Commands
    BYTE OF;        // Overflow Flag
    
} CPU_s;


typedef struct SMem {
    BYTE Data[MAX_DATA];
} MEM_s;


void init_mem(MEM * mem) 
{
        for (u32 i = 0; i < MAX_DATA; i = i + 1)
        {
            mem->Data[i] = 0x00;
        }
}


void reboot(CPU * cpu, MEM * mem)
{
    // CPU Registers    //-----------------------------------------------
    cpu->PC = 0xFFFC;   // Set the Program Counter
    cpu->S = 0xFF;     // Set the Stack Pointer
    //                  // - points to the next free byte of stack
    //                  // - pushing to the stack decrements the stack pointer
    cpu->A = 0x00;      // Clear Accumulator Register
    cpu->X = 0x00;      // Clear Index Register X
    cpu->Y = 0x00;      // Clear Index Register Y
    // Processor Status //-----------------------------------------------
    //  MSB                         LSB
    // ┌───┬───┬───┬───┬───┬───┬───┬───┐
    // │ N │ V │ - │ B │ D │ I │ Z │ C │
    // └───┴───┴───┴───┴───┴───┴───┴───┘
    //   7   6   5   4   3   2   1   0
    cpu->C = 0x00;      // Clear Carry Flag
    cpu->Z = 0x00;      // Clear Zero Flags 
    cpu->I = 0x00;      // IRQ disable
    cpu->D = 0x00;      // Decimal Mode
    cpu->V = 0x00;      // Cear Overflow Flag
    cpu->N = 0x00;      // Clear Negative Flag
    // cpu->BC = 0x00;  // Clear Break Commands    
    // Memory           //--------------------------------------------------
    init_mem(mem);      // Initialize Memory
}

BYTE fetch(CPU * cpu_p, MEM * mem_p)
{
    // Fetch the instruction
    BYTE data = mem->Data[cpu->PC];
    cpu_p->PC++;
    
    return data;
}

static const BYTE INS_LDA_IM = 0xA9;    // N,Z
static const BYTE INS_LDX_IM = 0xA5;    // N,Z
static const BYTE INS_LDY_IM = 0xB5;    // 

void execute(CPU * cpu, MEM * mem, u32 cycle_count) {
    while (cycle_count > 0) {
        BYTE instruction = fetch(cpu, mem);
        cycle_count--;
        
        switch(instruction) {

            // Add Memory to Accumulator with Carry
            //                           A + M + C -> A,C
            // Status Register Flags Affected: N, Z, C, V
            // Carry Flag (C). The carry flag is set (C = 1) if the sum of a binary 
            // addition exceeds 255 or if the sum of a decimal (BCD) addition exceeds
            // 99. All other results will cause the carry flag to be reset (C = 0).
            // 
            // Negative Flag (N). The negative flag will be set (N = 1) if bit 7 of 
            // the result stored in the accumulator is 1, and reset (N = 0) if bit 7 of
            // the result is 0.
            // 
            // Overflow Flag (V). The overflow flag is set (V = 1) when the sign or bit 7
            // changes because the result in the accumulator is greater than +127 or —128.
            // All other results cause the overflow flag to be reset (V = 0).
            //
            // Zero Flag (Z). The zero flag is set (Z = 1) if the result in 
            // the accumulator is 0, and reset (Z = 0) for all other results.
            // ┌─────────────┬──────┬───┬───┬─────────────────────────┬─────────────┐
            // │ INSTRUCTION │ OP   │ C │ B │ DESCRIPTION             │ Addressing  │
            // ├─────────────┼──────┼───┼───┼─────────────────────────┼─────────────┤
            // │ ADC #n      │ 0x69 │ 2 │ 2 │ Add with carry to A     │ Immediate   │ IM
            // │ ADC nn      │ 0x6D │ 4 │ 3 │ Add with carry to A     │ Absolute    │ AB
            // │ ADC n       │ 0x65 │ 3 │ 2 │ Add with carry to A     │ Zero Page   │ ZP
            // │ ADC (n.X)   │ 0x61 │ 6 │ 2 │ Add with carry to A     │ Ind X       │ IX
            // │ ADC (n),Y   │ 0x71 │ 5+│ 2 │ Add with carry to A     │ Ind Y       │ IY
            // │ ADC n.X     │ 0x75 │ 4 │ 2 │ Add with carry to A     │ Zero Page X │ ZX
            // │ ADC nn.X    │ 0x7D │ 4+│ 3 │ Add with carry to A     │ Absolute X  │ AX
            // │ ADC nn,Y    │ 0x79 │ 4+│ 3 │ Add with carry to A     │ Absolute Y  │ AY
            // └─────────────┴──────┴───┴───┴─────────────────────────┴─────────────┘ 
            case INS_ADC_IM: { // ADC #n    
            } break;
            case INS_ADC_AB: { // ADC nn
            } break;            
            case INS_ADC_ZP: { // ADC nn
            } break;                        
            case INS_ADC_IX: { // ADC (n.X)
            } break;                   
            case INS_ADC_IY: { // ADC (n), Y
            } break;                   
            case INS_ADC_ZX: { // ADC n.X
            } break;                               
            case INS_ADC_AX: { // ADC nn.X
            } break;                                 
            case INS_ADC_AY: { // ADC nn,Y
            } break;                   
            // Logical-AND Operation Between Memory and the Accumulator
            //                       A & B -> A
            // Status Register Flags Affected: N, Z
            // The Zero Flag (Z) is set (1) if the result in the accumulator is zero
            // (00000000), otherwise it is reset (Z = 0). The Negative Flag (N) is set
            // (N = 1) if accumulator bit 7 of the result is 1, and reset (N = 0)
            // otherwise.
            // ┌─────────────┬──────┬───┬───┬─────────────────────────┬─────────────┐
            // │ INSTRUCTION │ OP   │ C │ B │ DESCRIPTION             │ Addressing  │
            // ├─────────────┼──────┼───┼───┼─────────────────────────┼─────────────┤
            // │ AND #n      │ 0x29 │ 2 │ 2 │ AND to A                │ Immediate   │
            // │ AND nn      │ 0x2D │ 4 │ 3 │ AND to A                │ Absolute    │
            // │ AND n       │ 0x25 │ 3 │ 2 │ AND to A                │ Zero Page   │
            // │ AND (n,X)   │ 0x21 │ 6 │ 2 │ AND to A                │ Ind X       │
            // │ AND (n).Y   │ 0x31 │ 5+│ 2 │ AND to A                │ Ind Y       │
            // │ AND n.X     │ 0x35 │ 4 │ 2 │ AND to A                │ Zero Page X │
            // │ AND nn.X    │ 0x3D │ 4+│ 3 │ AND to A                │ Absolute X  │
            // │ AND nn,Y    │ 0x39 │ 4+│ 3 │ AND to A                │ Absolute Y  │
            // └─────────────┴──────┴───┴───┴─────────────────────────┴─────────────┘ 
            
            
            // Shift Left 1-Bit Data in Either Accumulator or Memory
            //
            //
            // The ASL instruction will operate on either the accumulator or an addressed
            // memory location. In the ASL instruction, bit 7 is always shifted to the 
            // carry flag (C), and bit 0 is made zero. The negative flag (N) will be made
            // equal to the result in bit 7. The zero flag (Z) will be set (Z = 1) if the
            // result is zero, and reset (Z = 0) otherwise. The carry flag contains the 
            // former bit 7 data (1 or 0).
            // ┌─────────────┬──────┬───┬───┬─────────────────────────┬─────────────┐
            // │ INSTRUCTION │ OP   │ C │ B │ DESCRIPTION             │ Addressing  │
            // ├─────────────┼──────┼───┼───┼─────────────────────────┼─────────────┤
            // │ ASL nn      │ 0xOE │ 6 │ 3 │ Arithmetic shift left   │ Absolute    │
            // │ ASL n       │ 0x06 │ 5 │ 2 │ Arithmetic shift left   │ Zero Page   │
            // │ ASL A       │ 0xOA │ 2 │ 1 │ Arithmetic shift left   │ Accumulator │
            // │ ASL n,X     │ 0x16 │ 6 │ 2 │ Arithmetic shift left   │ Zero Page X │
            // │ ASL nn.X    │ 0x1E │ 7 │ 3 │ Arithmetic shift left   │ Absolute X  │
            // └─────────────┴──────┴───┴───┴─────────────────────────┴─────────────┘   
            
            
            
            
            
            
            case INS_LDA_AB: {
                BYTE value = fetch(cpu_p, mem_p);
                cycle_count--;
                
                cpu->A = value;
                cpu->ZF = (cpu->A == 0x00);
                cpu->NF = (cpu->A &  0x80) > 0;
            } break;
           case INS_LDX_ZP: {
                BYTE value = fetch(cpu_p, mem_p);
                cycle_count--;
                
                cpu->X = value;
                cpu->ZF = (cpu->X == 0x00);
                cpu->NF = (cpu->X &  0x80) > 0;           
           } break;
           case INS_LDY_IM: {            
                BYTE value = fetch(cpu_p, mem_p);
                cycle_count--;           
           
                cpu->Y = value;
                cpu->ZF = (cpu->Y == 0x00);
                cpu->NF = (cpu->Y &  0x80) > 0;           
           } break;           
            default: {
                cycles = 0;
                break;
            }
    }
}

void print_cpu_state(CPU * cpu)
{
    printf("PC: 0x%04X, SP: 0x%02X, A: 0x%02X, X: 0x%02X, Y: 0x%02X", 
        cpu.PC, 
        cpu.SP, 
        cpu.A, 
        cpu.X,
        cpu.Y);
}

int main (void)
{
    CPU_s cpu;
    MEM   mem;
    
    reboot(&cpu, &mem);
    
    
    execute(&cpu, &mem, 2);
    print_cpu_state(cpu);

    return 0;
}
