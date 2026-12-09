//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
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
// Results follow the MIPS32 Architecture For Programmers, Volume II. DIV and DIVU
// write nothing here: the core's iterative alu_divide produces Hi and Lo while
// the divide holds EX, outside this unit.
//
// The zero flag is not architectural and the core does not read it. The model
// reproduces the alu's rule for each instruction: the result is zero for the
// add, subtract, logical and set-on-less-than instructions (for ADD that has
// overflowed, the unchanged destination value) and for CLO, and the flag is
// clear for every other instruction. The overflow flag is set by ADD, ADDI and
// SUB when the signed result overflows; the destination is then not written.
//
// MIPS32 Release 2 (FEAT-051 step 2): ROTR is SRL with bit 21 (the R bit) set and
// ROTRV is SRLV with sa = 1. SPECIAL3 holds EXT and INS, which write rt, and
// WSBH, SEB and SEH (BSHFL, rs = 0), which write rd. EXT with pos+size > 32 reads
// the bits above bit 31 as zero; INS with pos+size-1 < pos leaves rt unchanged,
// as the alu does for those UNPREDICTABLE forms.
//-----------------------------------------------------------------------------
#include <stdio.h>
#include <stdint.h>

//-----------------------------------------------------------------------------
// Op Codes
//-----------------------------------------------------------------------------
#define SPECIAL_OP  0x00
#define SPECIAL2_OP 0x1C
#define SPECIAL3_OP 0x1F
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
//-----------------------------------------------------------------------------
// SPECIAL3 functions (Release 2)
//-----------------------------------------------------------------------------
#define EXT_FUNC    0x00
#define INS_FUNC    0x04
#define BSHFL_FUNC  0x20
#define WSBH_SA     0x02
#define SEB_SA      0x10
#define SEH_SA      0x18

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
    const uint32_t rs    = ((uint32_t) instruction >> 21) & 0x1F;
    const uint32_t rdf   = ((uint32_t) instruction >> 11) & 0x1F;   // EXT: size-1; INS: pos+size-1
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
    uint32_t mask;

    (void) program_counter;

    switch (op) {
        case SPECIAL_OP:
            switch (funct) {
                // Shifts: rd = rt shifted by sa, or by GPR[rs][4:0] for the variable forms
                case SLL_FUNC:  result = b << sa;                                 we = WRITE_GPR; break;
                // ROTR: SRL with the R bit (bit 21) set
                case SRL_FUNC:
                    result = (rs & 1u) ? ((b >> sa) | (sa ? (b << (32u - sa)) : 0u)) : (b >> sa);
                    we = WRITE_GPR;
                    break;
                case SRA_FUNC:  result = (uint32_t) ((int32_t) b >> sa);          we = WRITE_GPR; break;
                case SLLV_FUNC: result = b << (a & 0x1F);                         we = WRITE_GPR; break;
                // SRLV with sa = 0; ROTRV with sa = 1. Other sa values write nothing.
                case SRLV_FUNC:
                    if (sa == 0)      { result = b >> (a & 0x1F); we = WRITE_GPR; }
                    else if (sa == 1) {
                        result = (b >> (a & 0x1F)) | ((a & 0x1F) ? (b << (32u - (a & 0x1F))) : 0u);
                        we = WRITE_GPR;
                    }
                    break;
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
                // DIV and DIVU are executed by alu_divide in EX, not by the alu
                case DIV_FUNC:  break;
                case DIVU_FUNC: break;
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
        case SPECIAL3_OP:
            switch (funct) {
                case EXT_FUNC:      // rt = rs[sa+rdf : sa]
                    result = (a >> sa) & (0xFFFFFFFFu >> (31u - rdf));
                    we = WRITE_GPR;
                    break;
                case INS_FUNC:      // rt[rdf : sa] = rs[rdf-sa : 0]
                    mask   = (0xFFFFFFFFu >> (31u - rdf)) & (0xFFFFFFFFu << sa);
                    result = (b & ~mask) | ((a << sa) & mask);
                    we = WRITE_GPR;
                    break;
                case BSHFL_FUNC:
                    if (rs != 0) { known = 0; break; }
                    switch (sa) {
                        case WSBH_SA:
                            result = ((b & 0x00FF00FFu) << 8) | ((b >> 8) & 0x00FF00FFu);
                            we = WRITE_GPR;
                            break;
                        case SEB_SA: result = (uint32_t) (int32_t) (int8_t)  (b & 0xFF);   we = WRITE_GPR; break;
                        case SEH_SA: result = (uint32_t) (int32_t) (int16_t) (b & 0xFFFF); we = WRITE_GPR; break;
                        default: known = 0; break;
                    }
                    break;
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
