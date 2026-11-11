//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  aluc_model
// Description:  Reference model of the mips32_1 alu, called from alu_predictor
//               through DPI-C.
//
// One call models one instruction in EX. It returns the value written to the
// GPR (rd for SPECIAL and SPECIAL2 instructions, rt for I-type ones), the Hi and
// Lo values, the overflow and zero flags, and which of the GPR, Hi and Lo the
// instruction writes:
//
//   write_enables bit 0   the GPR (result in gpr_c_result)
//   write_enables bit 1   Hi      (result in SPR_h_result)
//   write_enables bit 2   Lo      (result in SPR_l_result)
//
// Values that are not written are returned unchanged (gpr_c, SPR_h, SPR_l).
// The return value is 0 for an instruction the alu executes and 1 for any other,
// which writes nothing.
//
// Results follow the MIPS32 Architecture For Programmers, Volume II. Where the
// architecture leaves a result UNPREDICTABLE, the model follows the alu's
// divider (math/fixed_point/divide): a zero divisor gives a quotient of all ones
// and a remainder equal to the dividend, and 0x80000000 / -1 gives 0x80000000
// with remainder 0.
//
// The zero flag is not architectural and the core does not read it. The model
// reproduces the alu's rule for each instruction: the result is zero for the
// add, subtract, logical and set-on-less-than instructions (for ADD that has
// overflowed, the unchanged destination value) and for CLO, and the flag is
// clear for every other instruction. The overflow flag is set by ADD, ADDI and
// SUB when the signed result overflows; the destination is then not written.
//-----------------------------------------------------------------------------
#include <stdio.h>
#include <stdint.h>

//-----------------------------------------------------------------------------
// Op Codes
//-----------------------------------------------------------------------------
#define SPECIAL_OP  0x00
#define SPECIAL2_OP 0x1C
#define ADDI_OP     0x08
#define ADDIU_OP    0x09
#define SLTI_OP     0x0A
#define SLTIU_OP    0x0B
#define ANDI_OP     0x0C
#define ORI_OP      0x0D
#define XORI_OP     0x0E
//-----------------------------------------------------------------------------
// SPECIAL functions
//-----------------------------------------------------------------------------
#define SLL_FUNC    0x00
#define SRL_FUNC    0x02
#define SRA_FUNC    0x03
#define SLLV_FUNC   0x04
#define SRLV_FUNC   0x06
#define SRAV_FUNC   0x07
#define MOVZ_FUNC   0x0A
#define MOVN_FUNC   0x0B
#define MFHI_FUNC   0x10
#define MTHI_FUNC   0x11
#define MFLO_FUNC   0x12
#define MTLO_FUNC   0x13
#define MULT_FUNC   0x18
#define MULTU_FUNC  0x19
#define DIV_FUNC    0x1A
#define DIVU_FUNC   0x1B
#define ADD_FUNC    0x20
#define ADDU_FUNC   0x21
#define SUB_FUNC    0x22
#define SUBU_FUNC   0x23
#define AND_FUNC    0x24
#define OR_FUNC     0x25
#define XOR_FUNC    0x26
#define NOR_FUNC    0x27
#define SLT_FUNC    0x2A
#define SLTU_FUNC   0x2B
//-----------------------------------------------------------------------------
// SPECIAL2 functions
//-----------------------------------------------------------------------------
#define MADD_FUNC   0x00
#define MADDU_FUNC  0x01
#define MUL_FUNC    0x02
#define MSUB_FUNC   0x04
#define MSUBU_FUNC  0x05
#define CLZ_FUNC    0x20
#define CLO_FUNC    0x21

#define WRITE_GPR   0x1
#define WRITE_HI    0x2
#define WRITE_LO    0x4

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
    int32_t * SPR_z_result,
    int32_t * write_enables
);

// Leading zeros of a 32-bit word, 32 for zero.
static uint32_t leading_zeros(uint32_t x) {
    uint32_t n = 0;
    for (int bit = 31; bit >= 0; bit--) {
        if ((x >> bit) & 1u) break;
        n++;
    }
    return n;
}

// Divide as the alu's divider does (see the header).
static void divide(uint32_t a, uint32_t b, int is_signed, uint32_t * q, uint32_t * r) {
    if (b == 0) {
        *q = 0xFFFFFFFFu;
        *r = a;
    }
    else if (a == 0) {
        *q = 0;
        *r = 0;
    }
    else if (is_signed) {
        if ((a == 0x80000000u) && (b == 0xFFFFFFFFu)) {
            *q = 0x80000000u;
            *r = 0;
        }
        else {
            // C division truncates toward zero and the remainder takes the dividend's
            // sign, as MIPS DIV specifies.
            *q = (uint32_t) ((int32_t) a / (int32_t) b);
            *r = (uint32_t) ((int32_t) a % (int32_t) b);
        }
    }
    else {
        *q = a / b;
        *r = a % b;
    }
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
    int32_t * SPR_z_result,
    int32_t * write_enables
) {
    const uint32_t op    = ((uint32_t) instruction >> 26) & 0x3F;
    const uint32_t funct = ((uint32_t) instruction      ) & 0x3F;
    const uint32_t sa    = ((uint32_t) instruction >>  6) & 0x1F;
    const uint32_t imm   = ((uint32_t) instruction      ) & 0xFFFF;
    const uint32_t simm  = (uint32_t) (int32_t) (int16_t) imm;   // sign-extended
    const uint32_t a     = (uint32_t) gpr_a;
    const uint32_t b     = (uint32_t) gpr_b;
    const uint32_t hilo_lo = (uint32_t) SPR_l;
    const uint32_t hilo_hi = (uint32_t) SPR_h;
    const uint64_t hilo  = ((uint64_t) hilo_hi << 32) | hilo_lo;

    uint32_t result = (uint32_t) gpr_c;   // GPR value written (rd or rt)
    uint32_t hi     = hilo_hi;
    uint32_t lo     = hilo_lo;
    int      we     = 0;                  // WRITE_* bits
    int      o      = 0;                  // overflow flag
    int      z      = 0;                  // zero flag
    int      known  = 1;
    uint64_t product;
    int64_t  sum;

    (void) program_counter;

    switch (op) {
        case SPECIAL_OP:
            switch (funct) {
                // Shifts: rd = rt shifted by sa, or by GPR[rs][4:0] for the variable forms
                case SLL_FUNC:  result = b << sa;                                 we = WRITE_GPR; break;
                case SRL_FUNC:  result = b >> sa;                                 we = WRITE_GPR; break;
                case SRA_FUNC:  result = (uint32_t) ((int32_t) b >> sa);          we = WRITE_GPR; break;
                case SLLV_FUNC: result = b << (a & 0x1F);                         we = WRITE_GPR; break;
                case SRLV_FUNC: result = b >> (a & 0x1F);                         we = WRITE_GPR; break;
                case SRAV_FUNC: result = (uint32_t) ((int32_t) b >> (a & 0x1F));  we = WRITE_GPR; break;
                // Conditional moves: rd = rs when rt is zero (MOVZ) or nonzero (MOVN)
                case MOVZ_FUNC: if (b == 0) { result = a; we = WRITE_GPR; } break;
                case MOVN_FUNC: if (b != 0) { result = a; we = WRITE_GPR; } break;
                // Hi and Lo moves
                case MFHI_FUNC: result = hilo_hi; we = WRITE_GPR; break;
                case MFLO_FUNC: result = hilo_lo; we = WRITE_GPR; break;
                case MTHI_FUNC: hi = a;           we = WRITE_HI;  break;
                case MTLO_FUNC: lo = a;           we = WRITE_LO;  break;
                // Multiply and divide into Hi and Lo
                case MULT_FUNC:
                    product = (uint64_t) ((int64_t) (int32_t) a * (int64_t) (int32_t) b);
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case MULTU_FUNC:
                    product = (uint64_t) a * (uint64_t) b;
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case DIV_FUNC:  divide(a, b, 1, &lo, &hi); we = WRITE_HI | WRITE_LO; break;
                case DIVU_FUNC: divide(a, b, 0, &lo, &hi); we = WRITE_HI | WRITE_LO; break;
                // Add and subtract; ADD and SUB do not write on signed overflow
                case ADD_FUNC:
                    sum = (int64_t) (int32_t) a + (int64_t) (int32_t) b;
                    o = (sum != (int64_t) (int32_t) sum);
                    if (!o) { result = (uint32_t) sum; we = WRITE_GPR; }
                    z = (result == 0);   // the unchanged destination value on overflow
                    break;
                case ADDU_FUNC: result = a + b; we = WRITE_GPR; z = (result == 0); break;
                case SUB_FUNC:
                    sum = (int64_t) (int32_t) a - (int64_t) (int32_t) b;
                    o = (sum != (int64_t) (int32_t) sum);
                    if (!o) { result = (uint32_t) sum; we = WRITE_GPR; }
                    z = ((uint32_t) sum == 0);
                    break;
                case SUBU_FUNC: result = a - b; we = WRITE_GPR; z = (result == 0); break;
                // Logical
                case AND_FUNC:  result = a & b;    we = WRITE_GPR; z = (result == 0); break;
                case OR_FUNC:   result = a | b;    we = WRITE_GPR; z = (result == 0); break;
                case XOR_FUNC:  result = a ^ b;    we = WRITE_GPR; z = (result == 0); break;
                case NOR_FUNC:  result = ~(a | b); we = WRITE_GPR; z = (result == 0); break;
                // Set on less than
                case SLT_FUNC:  result = ((int32_t) a < (int32_t) b); we = WRITE_GPR; z = (result == 0); break;
                case SLTU_FUNC: result = (a < b);                     we = WRITE_GPR; z = (result == 0); break;
                default: known = 0; break;
            }
            break;
        case SPECIAL2_OP:
            switch (funct) {
                case MADD_FUNC:
                    product = (uint64_t) ((int64_t) (int32_t) a * (int64_t) (int32_t) b);
                    product = hilo + product;
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case MADDU_FUNC:
                    product = hilo + (uint64_t) a * (uint64_t) b;
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case MSUB_FUNC:
                    product = (uint64_t) ((int64_t) (int32_t) a * (int64_t) (int32_t) b);
                    product = hilo - product;
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case MSUBU_FUNC:
                    product = hilo - (uint64_t) a * (uint64_t) b;
                    hi = (uint32_t) (product >> 32); lo = (uint32_t) product;
                    we = WRITE_HI | WRITE_LO;
                    break;
                case MUL_FUNC:
                    // rd = low word of the signed product; Hi and Lo are unchanged
                    result = (uint32_t) ((int64_t) (int32_t) a * (int64_t) (int32_t) b);
                    we = WRITE_GPR;
                    break;
                case CLZ_FUNC: result = leading_zeros(a);  we = WRITE_GPR; break;
                case CLO_FUNC: result = leading_zeros(~a); we = WRITE_GPR; z = (result == 0); break;
                default: known = 0; break;
            }
            break;
        // I-type: rt = rs op immediate
        case ADDI_OP:
            sum = (int64_t) (int32_t) a + (int64_t) (int32_t) simm;
            o = (sum != (int64_t) (int32_t) sum);
            if (!o) { result = (uint32_t) sum; we = WRITE_GPR; }
            z = ((uint32_t) sum == 0);
            break;
        case ADDIU_OP: result = a + simm;                        we = WRITE_GPR; z = (result == 0); break;
        case SLTI_OP:  result = ((int32_t) a < (int32_t) simm);  we = WRITE_GPR; z = (result == 0); break;
        case SLTIU_OP: result = (a < simm);                      we = WRITE_GPR; z = (result == 0); break;
        case ANDI_OP:  result = a & imm;                         we = WRITE_GPR; z = (result == 0); break;
        case ORI_OP:   result = a | imm;                         we = WRITE_GPR; z = (result == 0); break;
        case XORI_OP:  result = a ^ imm;                         we = WRITE_GPR; z = (result == 0); break;
        default: known = 0; break;
    }

    if (!known) {
        result = (uint32_t) gpr_c;
        hi = hilo_hi;
        lo = hilo_lo;
        we = 0;
        o = 0;
        z = 0;
    }

    *gpr_a_result  = gpr_a;
    *gpr_b_result  = gpr_b;
    *gpr_c_result  = (int32_t) result;
    *SPR_h_result  = (int32_t) hi;
    *SPR_l_result  = (int32_t) lo;
    *SPR_o_result  = o;
    *SPR_z_result  = z;
    *write_enables = we;
    return known ? 0 : 1;
}
