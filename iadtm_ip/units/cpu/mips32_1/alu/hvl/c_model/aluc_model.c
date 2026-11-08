// #include "svdpi.h"
#include "stdio.h"
#include <stdlib.h>
#include <stdint.h>

#include "add.h"
#include "compare.h"
#include "count_leading.h"
#include "divide.h"
#include "multiply.h"
#include "shift_rotate.h"

// Global Variables because....
int OpCode;     // OpCode
int ra;         // Register A Location
int rb;         // Register C Location
int rc;         // Register C Location
int offset;     // Offset
int immediate;  // Immediate Value
int funct;      // Function Code
int gpr_a_dat;  // General Purpose Register A Data
int gpr_b_dat;  // General Purpose Register B Data
int gpr_c_dat;  // General Purpose Register C Data
int SPR_h_dat;  // Special Purpose Register High Data
int SPR_l_dat;  // Special Purpose Register Low Data

//-----------------------------------------------------------------------------
// Op Codes
//-----------------------------------------------------------------------------
#define SPECIAL_OP  0x00
#define SPECIAL2_OP 0x1C
#define ADDI_OP     0x08
#define ADDIU_OP    0x09
#define ANDI_OP     0x0C
#define ORI_OP      0x0D
#define SLTI_OP     0x0A
#define SLTIU_OP    0x0B
#define XORI_OP     0x0E
//-----------------------------------------------------------------------------
// Functions
//-----------------------------------------------------------------------------
#define ADD_FUNC    0x20
#define AND_FUNC    0x24
#define ADDU_FUNC   0x21
#define CLO_FUNC    0x21
#define CLZ_FUNC    0x20
#define DIV_FUNC    0x1A
#define DIVU_FUNC   0x1B
#define MADD_FUNC   0x00
#define MADDU_FUNC  0x01
#define MSUB_FUNC   0x04
#define MSUBU_FUNC  0x05
#define MUL_FUNC    0x02
#define MULT_FUNC   0x18
#define MULTU_FUNC  0x19
#define NOR_FUNC    0x27
#define OR_FUNC     0x25
#define SLT_FUNC    0x2A
#define SLTU_FUNC   0x2B
#define SUB_FUNC    0x22
#define SUBU_FUNC   0x23
#define XOR_FUNC    0x26

// The bench imports c_alu through DPI-C, which links by its C name; Verilator compiles
// this file as C++, so declare it with C linkage (the definition below inherits it).
#ifdef __cplusplus
extern "C"
#endif
int32_t c_alu(
    int32_t instruction,
    int32_t program_counter,
    int32_t gpr_a,
    int32_t gpr_b,
    int32_t gpr_c,
    int32_t SPR_h,
    int32_t SPR_l,
    int32_t * gpr_a_result,
    int32_t * gpr_b_result,
    int32_t * gpr_c_result,
    int32_t * SPR_h_result,
    int32_t * SPR_l_result,
    int32_t * SPR_o_result,
    int32_t * SPR_z_result
);

void instruction_partition(int instruction) {
    OpCode    = (instruction >> 26) & ((1 <<  6) - 1); /* 6 most significant gpr_bts  */
    funct     = (instruction      ) & ((1 <<  6) - 1); /* 6 least significant gpr_bts */
    ra        = (instruction >> 21) & ((1 <<  5) - 1); /* source register */
    rb        = (instruction >> 16) & ((1 <<  5) - 1); /* source register */
    rc        = (instruction >> 11) & ((1 <<  5) - 1); /* destination register */
    offset    = (instruction >>  6) & ((1 <<  5) - 1); /* offset */
    immediate = (instruction      ) & ((1 << 16) - 1); /* immediate */
}

int signExtension(int instr) {
    int value = (0x0000FFFF & instr);
    int mask = 0x00008000;
    if (mask & instr) {
        value += 0xFFFF0000;
    }
    return value;
}

int32_t c_alu(
    int32_t instruction,
    int32_t program_counter,
    int32_t gpr_a,
    int32_t gpr_b,
    int32_t gpr_c,
    int32_t SPR_h,
    int32_t SPR_l,
    int32_t * gpr_a_result,
    int32_t * gpr_b_result,
    int32_t * gpr_c_result,
    int32_t * SPR_h_result,
    int32_t * SPR_l_result,
    int32_t * SPR_o_result,
    int32_t * SPR_z_result
) {
    // Local Varibles
    uint32_t temp_uint32; // Temp
    uint64_t temp_uint64; // Result
    uint8_t  o; // Overflow
    uint8_t  z; // zero

    instruction_partition(instruction);

    switch(OpCode) {
        case SPECIAL_OP:
            switch(funct) {
                case ADD_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100000 | ADD
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]         add Word (overflow)
                    // [Assembly]     ADD c, a, b
                    // [Operation]    {OF, GPR[c]} <- GPR[a] + GPR[b]
                    // [Description]  The 32-bit value in GPR[a] is added to
                    // the 32-bit value in GPR[b] to produce a 32-bit result
                    // stored in GPR[c].
                    temp_uint64 = signed_add_32(gpr_a, gpr_b);
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *SPR_o_result = (uint8_t) (((int64_t) temp_uint64 >> 32) & 0x1);
                    if (((uint8_t) *SPR_o_result) & 0x1) {
                        // • If the addition results in 32-bit 2’s complement
                        //   arithmetic overflow, the destination register is
                        //   not modified and an Integer Overflow exception
                        //   occurs.
                        *gpr_c_result = gpr_c;
                    }
                    else {
                        // • If the addition does not overflow, the 32-bit
                        //   result is placed into GPR[c].
                        *gpr_c_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);

                    }
                    *SPR_z_result = (uint8_t) ((uint32_t) *gpr_c_result) == 0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case ADDU_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6  5     0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100001 | ADDU
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        add Unsigned Word
                    // [Assembly]    ADDU   c, a, b
                    // [Operation]   GPR[c] = GPR[a] + GPR[b]
                    // [Description] The 32-bit word value in GPR[b] is added
                    // to the 32-bit value in GPR[a] and the 32-bit arithmetic
                    // result is placed into GPR[c]. No Integer Overflow
                    // exception occurs under any circumstances.
                    temp_uint64 = unsigned_add_32(gpr_a, gpr_b);
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);
                    *SPR_z_result = ((uint32_t) (temp_uint64 & 0xFFFFFFFF) == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case AND_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100100 | AND
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]         AND
                    // [Assembly]     AND c, a, b
                    // [Operation]    GPR[c] <- (GPR[a] & GPR[b])
                    // [Description]  Combine the contents of GPR[a] and GPR[b]
                    // in a bitwise logical AND operation and place
                    // the result into GPR[c].
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = (gpr_a & gpr_b);
                    *SPR_z_result = (*gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case DIV_FUNC:
                    return 0;
                case DIVU_FUNC:
                    return 0;
                case MULT_FUNC:
                    return 0;
                case MULTU_FUNC:
                    return 0;
                case NOR_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100111 | NOR
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]         NOR
                    // [Assembly]     NOR c, a, b
                    // [Operation]    GPR[c] <- ~(GPR[a] | GPR[b])
                    // [Description]  Combine the contents of GPR[a] and GPR[b]
                    // in a bitwise logical NOR operation and place
                    // the result into GPR[c].
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = ~(gpr_a | gpr_b);
                    *SPR_z_result = (*gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case OR_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100101 | OR
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]         OR
                    // [Assembly]     OR c, a, b
                    // [Operation]    GPR[c] <- GPR[a] | GPR[b]
                    // [Description]  Combine the contents of GPR[a] and GPR[b]
                    // in a bitwise logical OR operation and place
                    // the result into GPR[c].
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = gpr_a | gpr_b;
                    *SPR_z_result =(*gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case SLT_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 101010 | SLT
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        Set On Less Than
                    // [Assembly]    SLT c, a, b
                    // [Operation]   GPR[c] = count_leading_ones(GPR[a])
                    // [Description]
                    // compare the contents of GPR rs and GPR rt as signed
                    // integers and record the Boolean result of the comparison
                    // in GPR rd. If GPR rs is less than GPR rt the result is 1
                    // (true), otherwise 0 (false).
                    // The arithmetic comparison does not cause an Integer
                    // Overflow exception
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = (int32_t) gpr_a < (int32_t) gpr_b;
                    *SPR_z_result =(*gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case SLTU_FUNC:
                  //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 101010 | SLT
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        Set On Less Than
                    // [Assembly]    SLT c, a, b
                    // [Operation]   GPR[c] = count_leading_ones(GPR[a])
                    // [Description]
                    // compare the contents of GPR rs and GPR rt as signed
                    // integers and record the Boolean result of the comparison
                    // in GPR rd. If GPR rs is less than GPR rt the result is 1
                    // (true), otherwise 0 (false).
                    // The arithmetic comparison does not cause an Integer
                    // Overflow exception
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = (int32_t) gpr_a < (int32_t) gpr_b;
                    *SPR_z_result =(*gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case SUB_FUNC:
                    //-----------------------------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100010 |
                    //   '--------'-------'-------'-------'-------'--------'
                    //       |6|     |5|     |5|     |5|     |5|     |6|
                    // [Name]        Subtraction with overflow
                    // [Assembly]    SUB  c, a, b
                    // [Operation]   GPR[c] = GPR[a] - GPR[b]
                    // [Description] The 32-bit word value in GPR[b] is
                    // subtracted from the 32-bit word value in GPR[a] to
                    // produce a 32-bit result.
                    temp_uint64 = SignedSubtract_32(gpr_a, gpr_b);
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *SPR_o_result = (temp_uint64 >> 32) & 0x1;
                    // If the subtraction results in 32-bit 2's complement
                    // arithmetic overflow, then the destination register is
                    // not modified and an Integer Overflow exception occurs.
                    if (*SPR_o_result & 0x1) {
                        *gpr_c_result = gpr_c;
                        *SPR_z_result = (gpr_c == 0);
                    }
                    // If it does not overflow, the 32-bit result is placed
                    // into GPR[c]
                    else {
                        *gpr_c_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);
                        *SPR_z_result = ((uint32_t) (temp_uint64 & 0xFFFFFFFF) == 0);
                    }
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case SUBU_FUNC:
                    //-----------------------------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100011 | SUBU
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        Subtraction Unsigned Word
                    // [Assembly]    SUBU c, a, b
                    // [Operation]   GPR[c] = GPR[a] - GPR[b]
                    // [Description] The 32-bit word value in GPR rt is
                    // subtracted from the 32-bit value in GPR rs and the 32-
                    // bit arithmetic result is placed into GPR rd.
                    // No integer overflow exception occurs under any
                    // circumstances
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    temp_uint64 = UnsignedSubtract_32(gpr_a, gpr_b);
                    *gpr_c_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);
                    *SPR_z_result = ((uint32_t) (temp_uint64 & 0xFFFFFFFF) == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case XOR_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100110 | XOR
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]         Exclusive OR
                    // [Assembly]     XOR c, a, b
                    // [Operation]    GPR[c] <- GPR[a] ^ GPR[b]
                    // [Description]  Combine the contents of GPR[a] and GPR[b]
                    // in a bitwise logical exclusive OR operation and place
                    // the result into GPR[c].
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = gpr_b;
                    *gpr_c_result = gpr_a ^ gpr_b;
                    *SPR_z_result = ((uint32_t) *gpr_c_result == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                default:
                    printf("Error: Unrecognized opcode 0x%02X [0x%08X].\n", OpCode, instruction);
                    return -1;
            }
            return -1;
        case SPECIAL2_OP:
            switch(funct) {
                case CLO_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100001 | CLO
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Assembly]    CLO  c, a
                    // [Operation]   GPR[c] = count_leading_ones(GPR[a])
                    // [Description] Bits 31..0 of GPR[a] are scanned from most
                    // significant to least significant bit. The number of
                    // leading ones is counted and the result is written to 
                    // GPR[c]. If all of bits 31..0 were set in GPR[a], the 
                    // result written to GPR[c] is 32.
                    // [Restrictions]
                    // To be compliant with the MIPS32 and MIPS64 Architecture,
                    // software must place the same GPR number in both the 
                    // GPR[b] and GPR[c] fields of the instruction. The 
                    // operation of the instruction is UNPREDICTABLE if the 
                    // GPR[b] and  GPR[c] fields of the instruction contain 
                    // different values.
                    temp_uint32 = count_leading_ones_32(gpr_a);
                    printf("CLO(%08x) = %d\n", gpr_a, temp_uint32);
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = (gpr_a == 0xFFFFFFFF) ? 32 : temp_uint32;
                    *gpr_c_result = (gpr_a == 0xFFFFFFFF) ? 32 : temp_uint32;
                    *SPR_z_result = ((uint32_t) temp_uint32 == 0);
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case CLZ_FUNC:
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100010 | CLZ
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Assembly]    CLZ  c, a
                    // [Operation]   GPR[c] = count_leading_zeros(GPR[a])
                    // [Description] Bits 31..0 of GPR[a] are scanned from most
                    // significant to least significant bit. The number of
                    // leading zeros is counted and the result is written to
                    // GPR[c]. If no bits were set in GPR[a], the result
                    // written to GPR[b] is 32.
                    // As in alu_count.sv: GPR[b] and GPR[c] both receive the count (32
                    // when GPR[a] is zero), and the zero flag stays clear. The test
                    // here used to be the address of temp_uint32, which is never null,
                    // so GPR[b] always got 32 and GPR[c] never got the count.
                    temp_uint32 = count_leading_zeros_32(gpr_a);
                    *gpr_a_result = gpr_a;
                    *gpr_b_result = temp_uint32;
                    *gpr_c_result = temp_uint32;
                    *SPR_z_result = 0x0;
                    *SPR_o_result = 0x0;
                    *SPR_h_result = SPR_h;
                    *SPR_l_result = SPR_l;
                    return 0;
                case MADD_FUNC:
                    return 0;
                case MADDU_FUNC:
                    return 0;
                case MSUB_FUNC:
                    return 0;
                case MSUBU_FUNC:
                    return 0;
                case MUL_FUNC:
                    return 0;
                default:
                    printf("Error: Unrecognized opcode 0x%02X [0x%08X].\n", OpCode, instruction);
                    return -1;
                
            }
            return 0;
        case ADDI_OP:
            //-------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001000 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ADDI
            //   '--------'-------'-------'------------------'
            //       |6|     |5|     |5|          |16|
            // [Name]        add Immediate Signed Word
            // [Assembly]    ADDI b, a, Imm16
            // [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
            // [Description] The 16-bit immediate is sign-extended and
            // added to the contents of general register GPR[a] to form a
            // 32-bit result. The result is placed in general register
            // GPR[b].An overflow exception occurs if the two highest order
            // carry-out bits differ (2’s-complement overflow). The
            // destination register GPR[b] is not modified when an integer
            // overflow exception occurs.
            temp_uint64 = signed_add_32(gpr_a, signExtension(immediate));

            *gpr_a_result = gpr_a;
            *SPR_o_result = (temp_uint64 >> 32) & 0x1;
            if (*SPR_o_result & 0x1) {
                // • If the addition results in 32-bit 2’s complement
                //   arithmetic overflow, the destination register is
                //   not modified and an Integer Overflow exception
                //   occurs.
                *gpr_b_result = gpr_b;
                *SPR_z_result = (gpr_b == 0);
            }
            else {
                // • If the addition does not overflow, the 32-bit
                //   result is placed into GPR[c].
                *gpr_b_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);
                *SPR_z_result = ((uint32_t) (temp_uint64 & 0xFFFFFFFF) == 0);
            }
            *gpr_c_result = gpr_c;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            return 0;
        case ADDIU_OP:
            //-----------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001001 | aaaaa | bbbbb | iiiiiiiiiiiiiiii |
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|          |16|
            // [Name]        add Immediate Unsigned Word
            // [Assembly]    ADDIU
            // [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
            // [Description] The 16-bit signed immediate is added to the 32-bit
            // value in GPR[a] and the 32-bit arithmetic result is placed into
            // GPR[b].
            // No Integer Overflow exception occurs under any circumstances.
            temp_uint64 = unsigned_add_32(gpr_a, signExtension(immediate));

            *gpr_a_result = gpr_a;
            *gpr_c_result = gpr_c;
            *gpr_b_result = (uint32_t) (temp_uint64 & 0xFFFFFFFF);
            *SPR_z_result = ((uint32_t) (temp_uint64 & 0xFFFFFFFF) == 0);
            *SPR_o_result = 0;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            return 0;
        case ANDI_OP:
            //-------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001100 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ANDI
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|         |16|
            // [Name]         ANDI
            // [Assembly]     ANDI b, a, immediate
            // [Operation]    GPR[c] ← GPR[a] AND zero_extend(immediate)
            // [Description]  The 16-bit immediate is zero-extended to the
            // left and combined with the contents of GPR rs in a bitwise
            // logical AND operation. The result is placed into GPR[b]
            *gpr_a_result = gpr_a;
            *gpr_b_result = gpr_a & immediate;
            *gpr_c_result = gpr_c;
            *SPR_z_result = ((uint32_t) *gpr_b_result == 0);
            *SPR_o_result = 0;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            return 0;
        case ORI_OP:
            //-----------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001101 | aaaaa | bbbbb | iiiiiiiiiiiiiiii |
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|         |16|
            // [Name]         ORI
            // [Assembly]     ORI b, a, immediate
            // [Operation]    GPR[c] ← GPR[a] OR zero_extend(immediate)
            // [Description]  The 16-bit immediate is zero-extended to the
            // left and combined with the contents of GPR[a] in a bitwise
            // logical OR operation. The result is placed into GPR[b].
            *gpr_a_result = gpr_a;
            *gpr_b_result = gpr_a | immediate;
            *gpr_c_result = gpr_c;
            *SPR_z_result = ((uint32_t) *gpr_b_result == 0);
            *SPR_o_result = 0;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            return 0;
        case SLTI_OP:
            //-----------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 010010 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTI
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|          |16|
            // [Name]        Set on less than immediate (signed)
            // [Assembly]    slti b, a, immediate
            // [Description] If GPR[a] is less than the sign extended immediate,
            //               GPR[b] is set to one. It gets zero otherwise.
            // Operation:    If GPR[a] < imm GPR[b] = 1 else GPR[b] = 0;        
            *gpr_a_result = gpr_a;
            *gpr_b_result = (gpr_a < (int32_t) signExtension(instruction)) ? 1 : 0;
            *gpr_c_result = gpr_c;
            *SPR_z_result = ((uint32_t) *gpr_b_result == 0);
            *SPR_o_result = 0;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            printf("[CML] SLTI: %d < %d = %d\n", (int32_t) *gpr_a_result, (int32_t) signExtension(instruction), *gpr_b_result);
            return 0;
        case SLTIU_OP:
            //-----------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001011 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTIU
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|          |16|
            // [Name]        Set On Less Than Immediate Unsigned
            // [Assembly]    SLTIU a, c, immediate
            // [Operation]   c = (a < i)
            // [Description] compare the contents of GPR[a] and the sign-
            // extended 16-bit immediate as unsigned integers and record 
            // the Boolean result of the comparison in GPR[b]. If GPR[a] is
            // less than immediate the result is 1 (true), otherwise 0 
            // (false). Because the 16-bit immediate is sign-extended 
            // before comparison, the instruction is able to represent the 
            // smallest or largest unsigned numbers. The representable 
            // values are at the minimum [0, 32767] or maximum 
            // [max_unsigned-32767, max_unsigned] end of the unsigned range.
            // The arithmetic comparison does not cause an Integer Overflow
            // exception.
            *gpr_a_result = gpr_a;
            *gpr_b_result = (((uint32_t) gpr_a) < ((uint32_t) signExtension(instruction))) ? 1 : 0;
            *gpr_c_result = gpr_c;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;            
            *SPR_z_result = ((uint32_t) *gpr_b_result == 0);
            *SPR_o_result = 0;
            printf("[CML] SLTIU: %u < %u = %u\n", (uint32_t) *gpr_a_result, (uint32_t) signExtension(instruction), *gpr_b_result);
            return 0;
        case XORI_OP:
            //-----------------------------------------------------------------
            //    31    26 25   21 20   16 15               0
            //   .--------.-------.-------.------------------.
            // I | 001110 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | XORI
            //   '--------'-------'-------'------------------'
            //      |6|      |5|     |5|         |16|
            // [Name]         XORI
            // [Assembly]     XORI b, a, immediate
            // [Operation]    GPR[c] ← GPR[a] XOR zero_extend(immediate)
            // [Description]  The 16-bit immediate is zero-extended to the left and combined
            // with the contents of GPR[a] in a bitwise logical XOR operation. The result is
            // placed into GPR[b]
            *gpr_a_result = gpr_a;
            *gpr_b_result = gpr_a ^ (uint32_t) immediate;
            *gpr_c_result = gpr_c;
            *SPR_z_result = ((uint32_t) *gpr_b_result == 0);
            *SPR_o_result = 0;
            *SPR_h_result = SPR_h;
            *SPR_l_result = SPR_l;
            return 0;
        default:
            printf("Error: Unrecognized opcode 0x%02X [0x%08X].\n", OpCode, instruction);
            return -1;

    }


    // printf("  | PRE      | POST     |\n");
    // printf("--:----------+----------:\n");
    // printf("A | %08x | %08x |\n", gpr_a, *gpr_a_result);
    // printf("B | %08x | %08x |\n", gpr_b, *gpr_b_result);
    // printf("C | %08x | %08x |\n", gpr_c, *gpr_c_result);
    // printf("H | %08x | %08x |\n", SPR_h, *SPR_h_result);
    // printf("L | %08x | %08x |\n", SPR_l, *SPR_l_result);
    // printf("O | %08x | %08x |\n", 0, *SPR_o_result);
    // printf("Z | %08x | %08x |\n", 0, *SPR_z_result);

    return 1;    
}
