// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        z80_alu.sv
//  Module:      z80_alu
//  Description:
//      Phase-1 ALU/flag helper for Z80 scaffold execution classes.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_alu
(   //--------------------------------------//-------------------------------------------
    // Execution context inputs             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire  [ 7:0] i_exec,             // Current execution class
    input  wire  [ 7:0] i_a,                // Current A register value (for ALU operations)
    input  wire  [ 7:0] i_src,              // Current source operand value (for ALU operations with register or immediate source)
    input  wire  [ 7:0] i_dst,              // Current destination operand value (for ALU operations with register destination, and for flag calculations in INC/DEC)
    input  wire  [ 7:0] i_f,                // Current F register value (for flag calculations in certain operations like INC/DEC where some flags are preserved)
    //--------------------------------------//-------------------------------------------
    // 16-bit operands for 16-bit operations// Descriptions
    //--------------------------------------//------------------------------------------
    input  wire         i_iff2,             // IFF2, copied to P/V by LD A,I and LD A,R
    input  wire  [15:0] i_hl,               // Current HL value for 16-bit ops
    input  wire  [15:0] i_ix,               // Current IX value
    input  wire  [15:0] i_iy,               // Current IY value
    input  wire  [15:0] i_rr,               // 16-bit register pair (BC/DE/HL/SP source)
    output logic [ 7:0] o_result,           // 8-bit ALU result (for operations that write to A or 8-bit registers)
    output logic [15:0] o_result_16,        // 16-bit result
    output logic [ 7:0] o_flags,            // ALU flags result
    output logic        o_write_a,          // Flag indicating A register write enable
    output logic        o_write_flags,      // Flag indicating flags register write enable
    output logic        o_write_16          // Flag indicating 16-bit result valid
);


    //-----------------------------------------------------------------------------------
    // Tasks and Functions
    //-----------------------------------------------------------------------------------
    function automatic logic f_parity_even(input logic [7:0] value);
        f_parity_even = ~^value;
    endfunction

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [ 8:0] v_sum;                     // 9-bit value to capture carry out for addition
    logic [ 8:0] v_sub;                     // 9-bit value to capture carry out for subtraction 
    logic [ 7:0] v_n;                       // CPI/CPD: A - (HL) - H, for flag bits 5 and 3
    logic [16:0] v_sum_16;                  // 17-bit value to capture carry out for 16-bit addition
    logic [16:0] v_sub_16;                  // 17-bit value to capture carry out for 16-bit subtraction
    logic [ 7:0] v_daa;                     // DAA correction

    //-----------------------------------------------------------------------------------
    // Contiuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        v_sum = 9'h000;
        v_sub = 9'h000;
        v_sum_16 = 17'h00000;
        v_sub_16 = 17'h00000;
        v_daa = 8'h00;

        o_result = i_a;
        o_result_16 = 16'h0000;
        o_flags = i_f;
        o_write_a = 1'b0;
        o_write_flags = 1'b0;
        o_write_16 = 1'b0;

        case (i_exec)
            X_ADD_A_R, X_ADD_A_IMM8: begin
                v_sum = {1'b0, i_a} + {1'b0, i_src};
                o_result = v_sum[7:0];
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (({1'b0, i_a[3:0]} + {1'b0, i_src[3:0]}) > 5'h0F);
                o_flags[3] = o_result[3];
                o_flags[2] = (~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b0;
                o_flags[0] = v_sum[8];
            end

            X_SUB_R, X_CP_R, X_SUB_IMM8, X_CP_IMM8: begin
                v_sub = {1'b0, i_a} - {1'b0, i_src};
                o_result = v_sub[7:0];
                o_write_a = (i_exec == X_SUB_R) || (i_exec == X_SUB_IMM8);
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                // Bits 5 and 3: the result's, but CP takes them from the operand.
                o_flags[5] = (i_exec == X_CP_R || i_exec == X_CP_IMM8) ? i_src[5] : o_result[5];
                o_flags[4] = (i_a[3:0] < i_src[3:0]);
                o_flags[3] = (i_exec == X_CP_R || i_exec == X_CP_IMM8) ? i_src[3] : o_result[3];
                o_flags[2] = ((i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b1;
                o_flags[0] = v_sub[8];
            end

            X_AND_R, X_XOR_R, X_OR_R, X_AND_IMM8, X_XOR_IMM8, X_OR_IMM8: begin
                if ((i_exec == X_AND_R) || (i_exec == X_AND_IMM8))
                    o_result = i_a & i_src;
                else if ((i_exec == X_XOR_R) || (i_exec == X_XOR_IMM8))
                    o_result = i_a ^ i_src;
                else
                    o_result = i_a | i_src;

                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (i_exec == X_AND_R) || (i_exec == X_AND_IMM8);
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = 1'b0;
            end

            X_INC_R, X_DEC_R, X_INC_MEM_HL, X_DEC_MEM_HL,
            X_INC_IDX_D, X_DEC_IDX_D: begin
                o_result = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL) ||
                            (i_exec == X_INC_IDX_D)) ? (i_dst + 8'd1) : (i_dst - 8'd1);
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL) || (i_exec == X_INC_IDX_D))
                                 ? (i_dst[3:0] == 4'hF) : (i_dst[3:0] == 4'h0);
                o_flags[3] = o_result[3];
                o_flags[2] = ((i_exec == X_INC_R) || (i_exec == X_INC_MEM_HL) || (i_exec == X_INC_IDX_D))
                                 ? (i_dst == 8'h7F) : (i_dst == 8'h80);
                o_flags[1] = (i_exec == X_DEC_R) || (i_exec == X_DEC_MEM_HL) || (i_exec == X_DEC_IDX_D);
                // Carry preserved on INC/DEC.
                o_flags[0] = i_f[0];
            end

            // 16-bit register operations
            X_INC_RR: begin
                // 16-bit increment: rr += 1
                o_result_16 = i_rr + 16'd1;
                o_write_16 = 1'b1;
                o_write_flags = 1'b0;  // INC rr doesn't affect flags in real Z80
            end

            X_DEC_RR: begin
                // 16-bit decrement: rr -= 1
                o_result_16 = i_rr - 16'd1;
                o_write_16 = 1'b1;
                o_write_flags = 1'b0;  // DEC rr doesn't affect flags in real Z80
            end

            X_ADD_HL_RR: begin
                // 16-bit addition: HL += rr
                v_sum_16 = {1'b0, i_hl} + {1'b0, i_rr};
                o_result_16 = v_sum_16[15:0];
                o_write_16 = 1'b1;
                o_write_flags = 1'b1;
                // Z80 ADD HL only updates: C (carry), H (half-carry at bit 11), N=0
                o_flags[1] = 1'b0;      // N flag (subtract) = 0 for ADD
                o_flags[0] = v_sum_16[16];  // C flag = carry out from bit 15
                o_flags[4] = (({1'b0, i_hl[11:0]} + {1'b0, i_rr[11:0]}) > 13'h0FFF);  // H flag = half-carry at bit 11
                // Preserve other flags
                o_flags[7] = i_f[7];    // S flag preserved
                o_flags[6] = i_f[6];    // Z flag preserved
                o_flags[5] = v_sum_16[13];  // undocumented: bit 13 of the result
                o_flags[3] = v_sum_16[11];  // undocumented: bit 11 of the result
                o_flags[2] = i_f[2];    // P/V flag preserved
            end

            X_LD_RR_IMM16: begin
                // LD rr, nn: Just pass through for writeback to handle
                o_write_16 = 1'b1;
                o_result_16 = {i_src, i_dst};  // Combine high/low bytes (simplified)
            end

            X_LD_SP_HL: begin
                // LD SP, HL: Load SP from HL
                o_result_16 = i_hl;
                o_write_16 = 1'b1;
            end

            // Stack and control operations (handled in writeback/pc_control)
            X_PUSH_RR, X_POP_RR, X_CALL, X_RET: begin
                o_result = i_a;
                o_write_a = 1'b0;
                o_write_flags = 1'b0;
            end

            // Accumulator rotates: S, Z and P/V are preserved.
            X_RLCA, X_RRCA, X_RLA, X_RRA: begin
                unique case (i_exec)
                    X_RLCA:  o_result = {i_a[6:0], i_a[7]};
                    X_RRCA:  o_result = {i_a[0], i_a[7:1]};
                    X_RLA:   o_result = {i_a[6:0], i_f[0]};
                    default: o_result = {i_f[0], i_a[7:1]};
                endcase
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[1] = 1'b0;
                o_flags[0] = ((i_exec == X_RLCA) || (i_exec == X_RLA)) ? i_a[7] : i_a[0];
            end

            X_DAA: begin
                // Correct A after BCD addition or subtraction; N selects which.
                if (i_f[4] || (i_a[3:0] > 4'h9))
                    v_daa[3:0] = 4'h6;
                if (i_f[0] || (i_a > 8'h99))
                    v_daa[7:4] = 4'h6;
                o_result = i_f[1] ? (i_a - v_daa) : (i_a + v_daa);
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = i_f[1] ? (i_f[4] && (i_a[3:0] < 4'h6)) : (i_a[3:0] > 4'h9);
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[0] = i_f[0] || (i_a > 8'h99);
            end

            X_CPL: begin
                o_result = ~i_a;
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b1;
                o_flags[3] = o_result[3];
                o_flags[1] = 1'b1;
            end

            X_SCF, X_CCF: begin
                o_write_flags = 1'b1;
                o_flags[5] = i_a[5];
                o_flags[4] = (i_exec == X_CCF) && i_f[0];
                o_flags[3] = i_a[3];
                o_flags[1] = 1'b0;
                o_flags[0] = (i_exec == X_SCF) || !i_f[0];
            end

            X_RLD, X_RRD: begin
                // The caller drives i_dst with (HL); the memory byte is formed in z80.sv.
                o_result = (i_exec == X_RLD) ? {i_a[7:4], i_dst[7:4]} : {i_a[7:4], i_dst[3:0]};
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
            end

            X_CPI, X_CPD, X_CPIR, X_CPDR: begin
                // Compares A with (HL). The writeback unit sets P/V from BC; C is preserved.
                v_sub = {1'b0, i_a} - {1'b0, i_src};
                o_result = v_sub[7:0];
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[4] = (i_a[3:0] < i_src[3:0]);
                // Undocumented: bits 5 and 3 are bits 1 and 3 of A - (HL) - H.
                v_n        = o_result - {7'b0, o_flags[4]};
                o_flags[5] = v_n[1];
                o_flags[3] = v_n[3];
                o_flags[1] = 1'b1;
            end

            // CB-prefix rotate operations on registers
            X_RLC_R: begin
                // Rotate Left Circular: bit7 -> carry, bit0 <- bit7
                o_result = {i_dst[6:0], i_dst[7]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];           // S flag = result bit 7
                o_flags[6] = (o_result == 8'h00);   // Z flag
                o_flags[5] = o_result[5];           // Undocumented
                o_flags[4] = 1'b0;                  // H flag = 0
                o_flags[3] = o_result[3];           // Undocumented
                o_flags[2] = f_parity_even(o_result); // P/V flag
                o_flags[1] = 1'b0;                  // N flag = 0
                o_flags[0] = i_dst[7];              // C flag = old bit 7
            end

            X_RRC_R: begin
                // Rotate Right Circular: bit0 -> carry, bit7 <- bit0
                o_result = {i_dst[0], i_dst[7:1]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[0];              // C flag = old bit 0
            end

            X_RL_R: begin
                // Rotate Left through Carry: bit7 -> carry, carry -> bit0
                o_result = {i_dst[6:0], i_f[0]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[7];              // C flag = old bit 7
            end

            X_RR_R: begin
                // Rotate Right through Carry: bit0 -> carry, carry -> bit7
                o_result = {i_f[0], i_dst[7:1]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[0];              // C flag = old bit 0
            end

            X_SLA_R, X_SLA: begin
                // Shift Left Arithmetic: bit0 <- 0, bit7 -> carry
                o_result = {i_dst[6:0], 1'b0};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[7];              // C flag = old bit 7
            end

            X_SLL_R: begin
                // Shift Left Logical (undocumented): bit0 <- 1, bit7 -> carry
                o_result = {i_dst[6:0], 1'b1};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = 1'b0;                  // result always has bit 0 set
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[7];              // C flag = old bit 7
            end

            X_SRA_R, X_SRA: begin
                // Shift Right Arithmetic: bit7 unchanged, bit0 -> carry
                o_result = {i_dst[7], i_dst[7:1]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[0];              // C flag = old bit 0
            end

            X_SRL_R, X_SRL: begin
                // Shift Right Logical: bit7 <- 0, bit0 -> carry
                o_result = {1'b0, i_dst[7:1]};
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = 1'b0;
                o_flags[3] = o_result[3];
                o_flags[2] = f_parity_even(o_result);
                o_flags[1] = 1'b0;
                o_flags[0] = i_dst[0];              // C flag = old bit 0
            end

            X_BIT: begin
                // Test bit: Z = NOT(bit), H = 1, N = 0, C preserved.
                o_result = i_a;                    // Result not used
                o_write_a = 1'b0;
                o_write_flags = 1'b1;
                o_flags[6] = ~i_dst[i_src[2:0]];  // Z flag = NOT(tested bit)
                o_flags[5] = i_dst[5];             // Undocumented
                o_flags[4] = 1'b1;                 // H flag = 1 (set for BIT)
                o_flags[3] = i_dst[3];             // Undocumented
                o_flags[2] = ~i_dst[i_src[2:0]];  // P/V flag = NOT(tested bit) [simplified]
                o_flags[1] = 1'b0;                 // N flag = 0
                // S follows bit 7 when bit 7 is tested; C preserved
                o_flags[7] = (i_src[2:0] == 3'd7) && i_dst[7];
                o_flags[0] = i_f[0];
            end

            X_SET: begin
                // Set bit: result[bit_pos] = 1
                o_result = i_dst | (8'd1 << i_src[2:0]);
                o_write_a = 1'b0;
                o_write_flags = 1'b0;              // SET doesn't affect flags
            end

            X_RES: begin
                // Reset bit: result[bit_pos] = 0
                o_result = i_dst & ~(8'd1 << i_src[2:0]);
                o_write_a = 1'b0;
                o_write_flags = 1'b0;              // RES doesn't affect flags
            end

            // Register exchange and other ops (stubs)
            X_EX_DE_HL, X_EXX, X_EX_AF, X_RST, X_IN, X_OUT: begin
                o_result = i_a;
                o_write_a = 1'b0;
                o_write_flags = 1'b0;
            end

            // -----------------------------------------------------------------------
            // ED prefix operations
            // -----------------------------------------------------------------------
            X_NEG: begin
                // NEG: A = 0 - A
                v_sub = 9'h00 - {1'b0, i_a};
                o_result = v_sub[7:0];
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result[7];
                o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (4'h0 < i_a[3:0]);       // H: borrow from bit 4
                o_flags[3] = o_result[3];
                o_flags[2] = (i_a == 8'h80);           // V: overflow if was 0x80
                o_flags[1] = 1'b1;                     // N: always set
                o_flags[0] = (i_a != 8'h00);           // C: set unless A was 0
            end

            X_ADC_HL_RR: begin
                // ADC HL, rr: HL = HL + rr + C
                v_sum_16 = {1'b0, i_hl} + {1'b0, i_rr} + {16'h0000, i_f[0]};
                o_result_16 = v_sum_16[15:0];
                o_write_16 = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result_16[15];
                o_flags[6] = (o_result_16 == 16'h0000);
                o_flags[5] = o_result_16[13];          // Undocumented
                o_flags[4] = (({1'b0, i_hl[11:0]} + {1'b0, i_rr[11:0]} + {12'h000, i_f[0]}) > 13'h0FFF);
                o_flags[3] = o_result_16[11];          // Undocumented
                o_flags[2] = (~(i_hl[15] ^ i_rr[15]) & (i_hl[15] ^ o_result_16[15]));
                o_flags[1] = 1'b0;
                o_flags[0] = v_sum_16[16];
            end

            X_SBC_HL_RR: begin
                // SBC HL, rr: HL = HL - rr - C
                v_sub_16 = {1'b0, i_hl} - {1'b0, i_rr} - {16'h0000, i_f[0]};
                o_result_16 = v_sub_16[15:0];
                o_write_16 = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = o_result_16[15];
                o_flags[6] = (o_result_16 == 16'h0000);
                o_flags[5] = o_result_16[13];          // Undocumented
                o_flags[4] = ({1'b0, i_hl[11:0]} < ({1'b0, i_rr[11:0]} + {12'h000, i_f[0]}));
                o_flags[3] = o_result_16[11];          // Undocumented
                o_flags[2] = ((i_hl[15] ^ i_rr[15]) & (i_hl[15] ^ o_result_16[15]));
                o_flags[1] = 1'b1;
                o_flags[0] = v_sub_16[16];
            end

            X_LD_A_I, X_LD_A_R: begin
                // LD A,I / LD A,R: A = I or R, flags updated
                o_result = i_src;  // i_src carries I or R value
                o_write_a = 1'b1;
                o_write_flags = 1'b1;
                o_flags[7] = i_src[7];
                o_flags[6] = (i_src == 8'h00);
                o_flags[5] = i_src[5];
                o_flags[4] = 1'b0;
                o_flags[3] = i_src[3];
                o_flags[2] = i_iff2;
                o_flags[1] = 1'b0;
                o_flags[0] = i_f[0];  // C preserved
            end

            // -----------------------------------------------------------------------
            // DD/FD IX/IY 16-bit operations
            // -----------------------------------------------------------------------
            X_INC_IX: begin o_result_16 = i_ix + 16'd1; o_write_16 = 1'b1; end
            X_DEC_IX: begin o_result_16 = i_ix - 16'd1; o_write_16 = 1'b1; end
            X_INC_IY: begin o_result_16 = i_iy + 16'd1; o_write_16 = 1'b1; end
            X_DEC_IY: begin o_result_16 = i_iy - 16'd1; o_write_16 = 1'b1; end

            X_ADD_IX_RR: begin
                v_sum_16 = {1'b0, i_ix} + {1'b0, i_rr};
                o_result_16 = v_sum_16[15:0];
                o_write_16 = 1'b1;
                o_write_flags = 1'b1;
                o_flags[1] = 1'b0;
                o_flags[0] = v_sum_16[16];
                o_flags[4] = (({1'b0, i_ix[11:0]} + {1'b0, i_rr[11:0]}) > 13'h0FFF);
                o_flags[7] = i_f[7]; o_flags[6] = i_f[6]; o_flags[2] = i_f[2];
                o_flags[5] = v_sum_16[13]; o_flags[3] = v_sum_16[11];   // bits 13, 11 of the result
            end

            X_ADD_IY_RR: begin
                v_sum_16 = {1'b0, i_iy} + {1'b0, i_rr};
                o_result_16 = v_sum_16[15:0];
                o_write_16 = 1'b1;
                o_write_flags = 1'b1;
                o_flags[1] = 1'b0;
                o_flags[0] = v_sum_16[16];
                o_flags[4] = (({1'b0, i_iy[11:0]} + {1'b0, i_rr[11:0]}) > 13'h0FFF);
                o_flags[7] = i_f[7]; o_flags[6] = i_f[6]; o_flags[2] = i_f[2];
                o_flags[5] = v_sum_16[13]; o_flags[3] = v_sum_16[11];   // bits 13, 11 of the result
            end

            X_LD_SP_IX: begin o_result_16 = i_ix; o_write_16 = 1'b1; end
            X_LD_SP_IY: begin o_result_16 = i_iy; o_write_16 = 1'b1; end

            // -----------------------------------------------------------------------
            // Indexed (IX/IY+d) ALU operations: same as register variants
            // i_src carries the byte read from (IX/IY+d) via S_MEM_RD path
            // -----------------------------------------------------------------------
            X_ADD_A_IDX_D: begin
                v_sum = {1'b0, i_a} + {1'b0, i_src};
                o_result = v_sum[7:0];
                o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7] = o_result[7]; o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (({1'b0, i_a[3:0]} + {1'b0, i_src[3:0]}) > 5'h0F);
                o_flags[3] = o_result[3];
                o_flags[2] = (~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b0; o_flags[0] = v_sum[8];
            end

            X_ADC_A_IDX_D, X_ADC_R, X_ADC_IMM8: begin
                v_sum = {1'b0, i_a} + {1'b0, i_src} + {8'h00, i_f[0]};
                o_result = v_sum[7:0];
                o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7] = o_result[7]; o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = (({1'b0, i_a[3:0]} + {1'b0, i_src[3:0]} + {4'h0, i_f[0]}) > 5'h0F);
                o_flags[3] = o_result[3];
                o_flags[2] = (~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b0; o_flags[0] = v_sum[8];
            end

            X_SUB_IDX_D: begin
                v_sub = {1'b0, i_a} - {1'b0, i_src};
                o_result = v_sub[7:0];
                o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7] = o_result[7]; o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5]; o_flags[4] = (i_a[3:0] < i_src[3:0]);
                o_flags[3] = o_result[3];
                o_flags[2] = ((i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b1; o_flags[0] = v_sub[8];
            end

            X_SBC_A_IDX_D, X_SBC_R, X_SBC_IMM8: begin
                v_sub = {1'b0, i_a} - {1'b0, i_src} - {8'h00, i_f[0]};
                o_result = v_sub[7:0];
                o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7] = o_result[7]; o_flags[6] = (o_result == 8'h00);
                o_flags[5] = o_result[5];
                o_flags[4] = ({1'b0, i_a[3:0]} < ({1'b0, i_src[3:0]} + {4'h0, i_f[0]}));
                o_flags[3] = o_result[3];
                o_flags[2] = ((i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]));
                o_flags[1] = 1'b1; o_flags[0] = v_sub[8];
            end

            X_AND_IDX_D: begin
                o_result = i_a & i_src; o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7]=o_result[7]; o_flags[6]=(o_result==8'h00); o_flags[5]=o_result[5];
                o_flags[4]=1'b1; o_flags[3]=o_result[3]; o_flags[2]=f_parity_even(o_result);
                o_flags[1]=1'b0; o_flags[0]=1'b0;
            end
            X_XOR_IDX_D: begin
                o_result = i_a ^ i_src; o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7]=o_result[7]; o_flags[6]=(o_result==8'h00); o_flags[5]=o_result[5];
                o_flags[4]=1'b0; o_flags[3]=o_result[3]; o_flags[2]=f_parity_even(o_result);
                o_flags[1]=1'b0; o_flags[0]=1'b0;
            end
            X_OR_IDX_D: begin
                o_result = i_a | i_src; o_write_a = 1'b1; o_write_flags = 1'b1;
                o_flags[7]=o_result[7]; o_flags[6]=(o_result==8'h00); o_flags[5]=o_result[5];
                o_flags[4]=1'b0; o_flags[3]=o_result[3]; o_flags[2]=f_parity_even(o_result);
                o_flags[1]=1'b0; o_flags[0]=1'b0;
            end
            X_CP_IDX_D: begin
                v_sub = {1'b0, i_a} - {1'b0, i_src};
                o_result = v_sub[7:0]; o_write_a = 1'b0; o_write_flags = 1'b1;
                o_flags[7]=o_result[7]; o_flags[6]=(o_result==8'h00); o_flags[5]=i_src[5];  // CP: bits 5, 3
                o_flags[4]=(i_a[3:0] < i_src[3:0]); o_flags[3]=i_src[3];                    // from the operand
                o_flags[2]=((i_a[7]^i_src[7])&(i_a[7]^o_result[7]));
                o_flags[1]=1'b1; o_flags[0]=v_sub[8];
            end

            default: begin
            end
        endcase
    end

endmodule : z80_alu
`default_nettype wire
`default_nettype wire
