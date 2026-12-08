//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sony_spc700.sv
//  Module:      sony_spc700
//  Description:
//      Sony SPC700 CPU core (the S-SMP processor of the SNES APU): all 256 opcodes. One bus
//      access per i_ce cycle. Each instruction takes the documented cycle count; the core
//      performs its real reads and writes first and then idles for the rest, so dummy
//      reads and their order are not modelled. SLEEP and STOP halt until reset. i_dat is
//      sampled on the i_ce edge that ends a read; o_adr, o_dat, o_rd and o_wr hold for the
//      whole cycle, so a device acts when o_wr (or o_rd) is high on an i_ce edge.
//
//  Date:        2026-11-05
//---------------------------------------------------------------------------------------
`default_nettype none
module sony_spc700
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // Clock enable: one pulse per CPU cycle
    //------------------------------------------//---------------------------------------
    // Memory bus                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_dat,                // Read data
    output logic [15:0]   o_adr,                // Address
    output logic [7:0]    o_dat,                // Write data
    output logic          o_rd,                 // Read cycle
    output logic          o_wr                  // Write cycle
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] VEC_RESET = 16'hFFFE;
    localparam logic [15:0] VEC_TCALL = 16'hFFDE;       // TCALL 0 and BRK; TCALL n is 2n below
    localparam logic [7:0]  PAGE_STK  = 8'h01;
    localparam logic [3:0]  DIV_STEPS = 4'd9;
    localparam int          F_N = 7;
    localparam int          F_V = 6;
    localparam int          F_P = 5;
    localparam int          F_B = 4;
    localparam int          F_H = 3;
    localparam int          F_I = 2;
    localparam int          F_Z = 1;
    localparam int          F_C = 0;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_RST_LO, S_RST_HI, S_FETCH, S_OP1, S_OP2, S_PTR_LO, S_PTR_HI, S_RD, S_RD2, S_WR,
        S_WR2, S_EXEC, S_PUSH, S_POP, S_VEC_LO, S_VEC_HI, S_DIV, S_IDLE, S_STOP
    } state_t;

    typedef enum logic [3:0] {
        AM_NONE, AM_DP, AM_DPX, AM_DPY, AM_ABS, AM_ABSX, AM_ABSY, AM_IX, AM_DPXI, AM_DPIY,
        AM_ABSXI, AM_MEMBIT, AM_DPDP, AM_DPIMM, AM_XY
    } am_t;

    typedef enum logic [3:0] {
        K_IMP,      // Register or flag operation, no memory
        K_LOAD,     // reg = alu(reg, memory or immediate)
        K_STORE,    // memory = reg
        K_RMW,      // memory = f(memory)
        K_BIT,      // C = f(C, memory bit)
        K_MM,       // memory = alu(memory, memory or immediate)
        K_BR,       // Relative branch on a flag; BRA; DBNZ Y
        K_BBX,      // BBS, BBC
        K_CBNE,     // CBNE
        K_WRD,      // MOVW YA,d; ADDW; SUBW; CMPW
        K_WRMW,     // INCW, DECW
        K_WWR,      // MOVW d,YA
        K_PUSH,     // PUSH reg
        K_POP,      // POP reg
        K_CALL,     // CALL, PCALL, TCALL, BRK
        K_RET       // RET, RETI
    } kind_t;

    typedef enum logic [3:0] {
        ALU_NONE, ALU_OR, ALU_AND, ALU_EOR, ALU_CMP, ALU_ADC, ALU_SBC, ALU_PASS, ALU_ASL,
        ALU_ROL, ALU_LSR, ALU_ROR, ALU_DEC, ALU_INC
    } alu_t;

    typedef enum logic [2:0] {
        R_A, R_X, R_Y, R_SP, R_PSW
    } reg_t;

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t      r_state;                       // FSM state
    logic [7:0]  r_a;                           // Accumulator
    logic [7:0]  r_x;                           // X index
    logic [7:0]  r_y;                           // Y index
    logic [7:0]  r_sp;                          // Stack pointer (page 1)
    logic [7:0]  r_psw;                         // N V P B H I Z C
    logic [15:0] r_pc;                          // Program counter
    logic [7:0]  r_ir;                          // Current opcode
    logic [7:0]  r_op1;                         // First operand byte
    logic [7:0]  r_op2;                         // Second operand byte
    logic [15:0] r_ptr;                         // Pointer read from memory
    logic [7:0]  r_m;                           // First memory byte
    logic [7:0]  r_m2;                          // Second memory byte
    logic [3:0]  r_cyc;                         // Cycles finished in this instruction
    logic [3:0]  r_total;                       // Cycles this instruction takes
    logic [1:0]  r_cnt;                         // Push and pop byte counter
    logic [3:0]  r_div_cnt;                     // Divide step counter
    logic [16:0] r_div;                         // Divide working value

    // Combinational signals: decode
    logic [7:0]  c_ir;                          // Opcode, valid during S_FETCH too
    am_t         c_am;                          // Addressing mode
    kind_t       c_kind;                        // Instruction class
    alu_t        c_alu;                         // ALU operation
    reg_t        c_reg;                         // Register read or written
    reg_t        c_src;                         // Source of a register transfer
    logic [1:0]  c_len;                         // Instruction length in bytes
    logic [3:0]  c_cycles;                      // Instruction cycle count
    logic        c_jump;                        // JMP !a, JMP [!a+X]

    // Combinational signals: addresses
    logic [15:0] c_ea;                          // Address of a data access
    logic [15:0] c_ptr_adr;                     // Address of the pointer low byte
    logic [15:0] c_ptr_hi_adr;                  // Address of the pointer high byte
    logic [15:0] c_word_hi_adr;                 // Address of the high byte of a word
    state_t      c_after_opr;                   // State after the operand bytes
    state_t      c_finish;                      // State after the last real access

    // Combinational signals: data
    logic [7:0]  c_reg_val;                     // Value of c_reg
    logic [7:0]  c_src_val;                     // Value of c_src
    logic [7:0]  c_alu_a;                       // ALU first input
    logic [7:0]  c_alu_b;                       // ALU second input
    logic [7:0]  c_alu_y;                       // ALU result
    logic [7:0]  c_alu_flags;                   // PSW after the ALU operation
    logic [8:0]  c_sum;                         // Add or subtract with carry out
    /* verilator lint_off UNUSEDSIGNAL */
    logic [4:0]  c_half;                        // Low-nibble add; only the carry out is used
    logic [12:0] c_word_half;                   // Low 12 bits of the word sum; only the carry
    /* verilator lint_on UNUSEDSIGNAL */
    logic [7:0]  c_b_add;                       // Addend, inverted to subtract
    logic        c_cin;                         // Carry in of the add
    logic [7:0]  c_bit_mask;                    // Bit of a SET1, CLR1, NOT1 or MOV1
    logic [7:0]  c_rmw_y;                       // Read-modify-write result
    logic        c_bit_val;                     // Bit read from memory
    logic [7:0]  c_tset_sub;                    // A minus memory, for TSET1 and TCLR1
    logic [15:0] c_ya;                          // Y:A
    logic [15:0] c_word;                        // Word read from memory
    logic [16:0] c_word_sum;                    // YA plus or minus the word
    logic [15:0] c_word_rmw;                    // INCW and DECW result
    logic [15:0] c_mul;                         // Y x A
    logic [16:0] c_div_shift;                   // Divide step: shifted value
    logic [16:0] c_div_flip;                    // Divide step: quotient bit set
    logic [16:0] c_div_next;                    // Divide step: result
    logic [7:0]  c_daa;                         // Decimal adjust result
    logic        c_daa_c;                       // Decimal adjust carry
    logic [7:0]  c_push_dat;                    // Byte pushed by this S_PUSH
    logic        c_push_last;                   // Last byte of this push
    logic        c_pop_last;                    // Last byte of this pop
    logic        c_branch;                      // Branch condition of K_BR
    logic        c_bbx;                         // Branch condition of K_BBX
    logic [15:0] c_pc_rel_op1;                  // PC after r_pc's operand, plus i_dat
    logic [15:0] c_pc_rel_op2;                  // PC plus r_op2

    // Wire / connectivity signals
    wire  [7:0]  w_page;                        // Direct page, $00 or $01
    wire         w_cyc_done;                    // This is the instruction's last cycle
    wire  [15:0] w_pc_inc;                      // PC + 1
    wire  [15:0] w_vec;                         // TCALL or BRK vector
    wire  [15:0] w_mem_adr;                     // Address of a mem.bit operand
    wire  [2:0]  w_mem_bit;                     // Bit of a mem.bit operand
    wire         w_is_brk;                      // BRK
    wire         w_is_tcall;                    // TCALL n
    wire         w_is_pcall;                    // PCALL u
    wire         w_is_dbnz_y;                   // DBNZ Y,r
    wire         w_is_dbnz_d;                   // DBNZ d,r
    wire         w_is_reti;                     // RETI
    wire         w_post_inc;                    // MOV (X)+,A and MOV A,(X)+
    wire         w_flags_en;                    // c_alu changes PSW here

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_ir        = (r_state == S_FETCH) ? i_dat : r_ir;
    assign w_page      = {7'd0, r_psw[F_P]};
    assign w_cyc_done  = ({1'b0, r_cyc} + 5'd1 >= {1'b0, r_total});
    assign w_pc_inc    = r_pc + 16'd1;
    assign w_mem_adr   = {3'b000, r_op2[4:0], r_op1};
    assign w_mem_bit   = r_op2[7:5];
    assign w_is_brk    = (c_ir == 8'h0F);
    assign w_is_tcall  = (c_ir[3:0] == 4'h1);
    assign w_is_pcall  = (c_ir == 8'h4F);
    assign w_is_dbnz_y = (c_ir == 8'hFE);
    assign w_is_dbnz_d = (c_ir == 8'h6E);
    assign w_is_reti   = (c_ir == 8'h7F);
    assign w_post_inc  = (c_ir == 8'hAF) || (c_ir == 8'hBF);
    assign w_vec       = w_is_brk ? VEC_TCALL : (VEC_TCALL - {11'd0, c_ir[7:4], 1'b0});
    assign w_flags_en  = (c_alu != ALU_NONE) && !w_is_dbnz_d;
    assign c_ya        = {r_y, r_a};
    assign c_mul       = 16'(r_y * r_a);
    assign c_pc_rel_op1 = w_pc_inc + {{8{i_dat[7]}}, i_dat};
    assign c_pc_rel_op2 = r_pc + {{8{r_op2[7]}}, r_op2};

    always_comb begin : DECODE
        c_am     = AM_NONE;
        c_kind   = K_IMP;
        c_alu    = ALU_NONE;
        c_reg    = R_A;
        c_src    = R_A;
        c_len    = 2'd1;
        c_cycles = 4'd2;
        c_jump   = 1'b0;

        // The ALU block: opcode high nibbles $0-$B, low nibbles $4-$9
        if ((c_ir[7:4] <= 4'hB) && (c_ir[3:0] >= 4'h4) && (c_ir[3:0] <= 4'h9)) begin
            case (c_ir[7:5])
                3'd0:    c_alu = ALU_OR;
                3'd1:    c_alu = ALU_AND;
                3'd2:    c_alu = ALU_EOR;
                3'd3:    c_alu = ALU_CMP;
                3'd4:    c_alu = ALU_ADC;
                default: c_alu = ALU_SBC;
            endcase
            c_kind = K_LOAD;
            case ({c_ir[3:0], c_ir[4]})
                5'b0100_0: begin c_am = AM_DP;   c_len = 2'd2; c_cycles = 4'd3; end
                5'b0100_1: begin c_am = AM_DPX;  c_len = 2'd2; c_cycles = 4'd4; end
                5'b0101_0: begin c_am = AM_ABS;  c_len = 2'd3; c_cycles = 4'd4; end
                5'b0101_1: begin c_am = AM_ABSX; c_len = 2'd3; c_cycles = 4'd5; end
                5'b0110_0: begin c_am = AM_IX;   c_len = 2'd1; c_cycles = 4'd3; end
                5'b0110_1: begin c_am = AM_ABSY; c_len = 2'd3; c_cycles = 4'd5; end
                5'b0111_0: begin c_am = AM_DPXI; c_len = 2'd2; c_cycles = 4'd6; end
                5'b0111_1: begin c_am = AM_DPIY; c_len = 2'd2; c_cycles = 4'd6; end
                5'b1000_0: begin                 c_len = 2'd2; c_cycles = 4'd2; end
                5'b1000_1: begin
                    c_kind = K_MM; c_am = AM_DPIMM; c_len = 2'd3; c_cycles = 4'd5;
                end
                5'b1001_0: begin
                    c_kind = K_MM; c_am = AM_DPDP; c_len = 2'd3; c_cycles = 4'd6;
                end
                default: begin c_kind = K_MM; c_am = AM_XY; c_cycles = 4'd5; end
            endcase
        end
        else begin
            casez (c_ir)
                // Flags
                8'h00:   ;
                8'h20, 8'h40, 8'h60, 8'h80, 8'hE0: ;
                8'hA0, 8'hC0, 8'hED: c_cycles = 4'd3;
                // Branches
                8'b???1_0000, 8'h2F: begin
                    c_kind = K_BR; c_len = 2'd2; c_cycles = (c_ir == 8'h2F) ? 4'd4 : 4'd2;
                end
                8'hFE: begin c_kind = K_BR; c_len = 2'd2; c_cycles = 4'd4; end
                // TCALL, SET1/CLR1, BBS/BBC
                8'h?1:   begin c_kind = K_CALL; c_cycles = 4'd8; end
                8'h?2:   begin
                    c_kind = K_RMW; c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd4;
                end
                8'h?3:   begin
                    c_kind = K_BBX; c_am = AM_DP; c_len = 2'd3; c_cycles = 4'd5;
                end
                // MOV A,<mem> and MOV <mem>,A
                8'hC4:   begin c_kind = K_STORE; c_am = AM_DP;   c_len = 2'd2; c_cycles = 4'd4; end
                8'hD4:   begin c_kind = K_STORE; c_am = AM_DPX;  c_len = 2'd2; c_cycles = 4'd5; end
                8'hC5:   begin c_kind = K_STORE; c_am = AM_ABS;  c_len = 2'd3; c_cycles = 4'd5; end
                8'hD5:   begin c_kind = K_STORE; c_am = AM_ABSX; c_len = 2'd3; c_cycles = 4'd6; end
                8'hC6:   begin c_kind = K_STORE; c_am = AM_IX;   c_cycles = 4'd4; end
                8'hD6:   begin c_kind = K_STORE; c_am = AM_ABSY; c_len = 2'd3; c_cycles = 4'd6; end
                8'hC7:   begin c_kind = K_STORE; c_am = AM_DPXI; c_len = 2'd2; c_cycles = 4'd7; end
                8'hD7:   begin c_kind = K_STORE; c_am = AM_DPIY; c_len = 2'd2; c_cycles = 4'd7; end
                8'hAF:   begin c_kind = K_STORE; c_am = AM_IX;   c_cycles = 4'd4; end
                8'hE4:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_DP;   c_len = 2'd2; c_cycles = 4'd3; end
                8'hF4:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_DPX;  c_len = 2'd2; c_cycles = 4'd4; end
                8'hE5:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_ABS;  c_len = 2'd3; c_cycles = 4'd4; end
                8'hF5:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_ABSX; c_len = 2'd3; c_cycles = 4'd5; end
                8'hE6:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_IX;   c_cycles = 4'd3; end
                8'hF6:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_ABSY; c_len = 2'd3; c_cycles = 4'd5; end
                8'hE7:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_DPXI; c_len = 2'd2; c_cycles = 4'd6; end
                8'hF7:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_DPIY; c_len = 2'd2; c_cycles = 4'd6; end
                8'hBF:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_am = AM_IX;   c_cycles = 4'd4; end
                8'hE8:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_len = 2'd2; end
                // MOV with X and Y
                8'hCD:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_X; c_len = 2'd2; end
                8'h8D:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_Y; c_len = 2'd2; end
                8'hF8:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_X; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd3; end
                8'hF9:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_X; c_am = AM_DPY; c_len = 2'd2; c_cycles = 4'd4; end
                8'hE9:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_X; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd4; end
                8'hEB:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_Y; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd3; end
                8'hFB:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_Y; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd4; end
                8'hEC:   begin c_kind = K_LOAD; c_alu = ALU_PASS; c_reg = R_Y; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd4; end
                8'hD8:   begin c_kind = K_STORE; c_reg = R_X; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'hD9:   begin c_kind = K_STORE; c_reg = R_X; c_am = AM_DPY; c_len = 2'd2; c_cycles = 4'd5; end
                8'hC9:   begin c_kind = K_STORE; c_reg = R_X; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'hCB:   begin c_kind = K_STORE; c_reg = R_Y; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'hDB:   begin c_kind = K_STORE; c_reg = R_Y; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'hCC:   begin c_kind = K_STORE; c_reg = R_Y; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                // Memory to memory moves
                8'h8F:   begin c_kind = K_MM; c_alu = ALU_PASS; c_am = AM_DPIMM; c_len = 2'd3; c_cycles = 4'd5; end
                8'hFA:   begin c_kind = K_MM; c_alu = ALU_PASS; c_am = AM_DPDP;  c_len = 2'd3; c_cycles = 4'd5; end
                // Register compares
                8'hC8:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_X; c_len = 2'd2; end
                8'hAD:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_Y; c_len = 2'd2; end
                8'h3E:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_X; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd3; end
                8'h1E:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_X; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd4; end
                8'h7E:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_Y; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd3; end
                8'h5E:   begin c_kind = K_LOAD; c_alu = ALU_CMP; c_reg = R_Y; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd4; end
                // Bit operations on mem.bit
                8'h0A, 8'h2A, 8'h8A: begin c_kind = K_BIT; c_am = AM_MEMBIT; c_len = 2'd3; c_cycles = 4'd5; end
                8'h4A, 8'h6A, 8'hAA: begin c_kind = K_BIT; c_am = AM_MEMBIT; c_len = 2'd3; c_cycles = 4'd4; end
                8'hCA:   begin c_kind = K_RMW; c_am = AM_MEMBIT; c_len = 2'd3; c_cycles = 4'd6; end
                8'hEA:   begin c_kind = K_RMW; c_am = AM_MEMBIT; c_len = 2'd3; c_cycles = 4'd5; end
                8'h0E, 8'h4E: begin c_kind = K_RMW; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd6; end
                // Word operations
                8'h1A:   begin c_kind = K_WRMW; c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd6; end
                8'h3A:   begin c_kind = K_WRMW; c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd6; end
                8'h5A:   begin c_kind = K_WRD;  c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd4; end
                8'h7A, 8'h9A, 8'hBA: begin c_kind = K_WRD; c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd5; end
                8'hDA:   begin c_kind = K_WWR;  c_am = AM_DP; c_len = 2'd2; c_cycles = 4'd5; end
                // Shifts, rotates, increments and decrements of memory
                8'h0B:   begin c_kind = K_RMW; c_alu = ALU_ASL; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'h1B:   begin c_kind = K_RMW; c_alu = ALU_ASL; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'h2B:   begin c_kind = K_RMW; c_alu = ALU_ROL; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'h3B:   begin c_kind = K_RMW; c_alu = ALU_ROL; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'h4B:   begin c_kind = K_RMW; c_alu = ALU_LSR; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'h5B:   begin c_kind = K_RMW; c_alu = ALU_LSR; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'h6B:   begin c_kind = K_RMW; c_alu = ALU_ROR; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'h7B:   begin c_kind = K_RMW; c_alu = ALU_ROR; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'h8B:   begin c_kind = K_RMW; c_alu = ALU_DEC; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'h9B:   begin c_kind = K_RMW; c_alu = ALU_DEC; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'hAB:   begin c_kind = K_RMW; c_alu = ALU_INC; c_am = AM_DP;  c_len = 2'd2; c_cycles = 4'd4; end
                8'hBB:   begin c_kind = K_RMW; c_alu = ALU_INC; c_am = AM_DPX; c_len = 2'd2; c_cycles = 4'd5; end
                8'h0C:   begin c_kind = K_RMW; c_alu = ALU_ASL; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'h2C:   begin c_kind = K_RMW; c_alu = ALU_ROL; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'h4C:   begin c_kind = K_RMW; c_alu = ALU_LSR; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'h6C:   begin c_kind = K_RMW; c_alu = ALU_ROR; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'h8C:   begin c_kind = K_RMW; c_alu = ALU_DEC; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                8'hAC:   begin c_kind = K_RMW; c_alu = ALU_INC; c_am = AM_ABS; c_len = 2'd3; c_cycles = 4'd5; end
                // The same on registers
                8'h1C:   c_alu = ALU_ASL;
                8'h3C:   c_alu = ALU_ROL;
                8'h5C:   c_alu = ALU_LSR;
                8'h7C:   c_alu = ALU_ROR;
                8'h9C:   c_alu = ALU_DEC;
                8'hBC:   c_alu = ALU_INC;
                8'hDC:   begin c_alu = ALU_DEC; c_reg = R_Y; end
                8'hFC:   begin c_alu = ALU_INC; c_reg = R_Y; end
                8'h1D:   begin c_alu = ALU_DEC; c_reg = R_X; end
                8'h3D:   begin c_alu = ALU_INC; c_reg = R_X; end
                // Register transfers
                8'h5D:   begin c_alu = ALU_PASS; c_reg = R_X; c_src = R_A; end
                8'h7D:   begin c_alu = ALU_PASS; c_reg = R_A; c_src = R_X; end
                8'h9D:   begin c_alu = ALU_PASS; c_reg = R_X; c_src = R_SP; end
                8'hBD:   begin c_reg = R_SP; c_src = R_X; end
                8'hDD:   begin c_alu = ALU_PASS; c_reg = R_A; c_src = R_Y; end
                8'hFD:   begin c_alu = ALU_PASS; c_reg = R_Y; c_src = R_A; end
                // Stack
                8'h0D:   begin c_kind = K_PUSH; c_reg = R_PSW; c_cycles = 4'd4; end
                8'h2D:   begin c_kind = K_PUSH; c_reg = R_A;   c_cycles = 4'd4; end
                8'h4D:   begin c_kind = K_PUSH; c_reg = R_X;   c_cycles = 4'd4; end
                8'h6D:   begin c_kind = K_PUSH; c_reg = R_Y;   c_cycles = 4'd4; end
                8'h8E:   begin c_kind = K_POP;  c_reg = R_PSW; c_cycles = 4'd4; end
                8'hAE:   begin c_kind = K_POP;  c_reg = R_A;   c_cycles = 4'd4; end
                8'hCE:   begin c_kind = K_POP;  c_reg = R_X;   c_cycles = 4'd4; end
                8'hEE:   begin c_kind = K_POP;  c_reg = R_Y;   c_cycles = 4'd4; end
                // Compare or decrement and branch
                8'h2E:   begin c_kind = K_CBNE; c_am = AM_DP;  c_len = 2'd3; c_cycles = 4'd5; end
                8'hDE:   begin c_kind = K_CBNE; c_am = AM_DPX; c_len = 2'd3; c_cycles = 4'd6; end
                8'h6E:   begin c_kind = K_RMW; c_alu = ALU_DEC; c_am = AM_DP; c_len = 2'd3; c_cycles = 4'd5; end
                // Jumps and calls
                8'h0F:   begin c_kind = K_CALL; c_cycles = 4'd8; end
                8'h1F:   begin c_jump = 1'b1; c_am = AM_ABSXI; c_len = 2'd3; c_cycles = 4'd6; end
                8'h3F:   begin c_kind = K_CALL; c_len = 2'd3; c_cycles = 4'd8; end
                8'h4F:   begin c_kind = K_CALL; c_len = 2'd2; c_cycles = 4'd6; end
                8'h5F:   begin c_jump = 1'b1; c_len = 2'd3; c_cycles = 4'd3; end
                8'h6F:   begin c_kind = K_RET; c_cycles = 4'd5; end
                8'h7F:   begin c_kind = K_RET; c_cycles = 4'd6; end
                // Multiply, divide, decimal, nibble swap, halts
                8'h9F:   c_cycles = 4'd5;
                8'hCF:   c_cycles = 4'd9;
                8'h9E:   c_cycles = 4'd12;
                8'hBE, 8'hDF: c_cycles = 4'd3;
                8'hEF:   c_cycles = 4'd3;
                8'hFF:   c_cycles = 4'd2;
                default: ;
            endcase
        end
    end : DECODE

    always_comb begin : ADDRESSES
        case (c_am)
            AM_DPXI:  c_ptr_adr = {w_page, r_op1 + r_x};
            AM_DPIY:  c_ptr_adr = {w_page, r_op1};
            default:  c_ptr_adr = {r_op2, r_op1} + {8'd0, r_x};     // AM_ABSXI
        endcase
        case (c_am)
            AM_DPXI:  c_ptr_hi_adr = {w_page, r_op1 + r_x + 8'd1};
            AM_DPIY:  c_ptr_hi_adr = {w_page, r_op1 + 8'd1};
            default:  c_ptr_hi_adr = {r_op2, r_op1} + {8'd0, r_x} + 16'd1;
        endcase
        c_word_hi_adr = {w_page, r_op1 + 8'd1};
        case (c_am)
            AM_DP:     c_ea = {w_page, r_op1};
            AM_DPX:    c_ea = {w_page, r_op1 + r_x};
            AM_DPY:    c_ea = {w_page, r_op1 + r_y};
            AM_ABS:    c_ea = {r_op2, r_op1};
            AM_ABSX:   c_ea = {r_op2, r_op1} + {8'd0, r_x};
            AM_ABSY:   c_ea = {r_op2, r_op1} + {8'd0, r_y};
            AM_IX:     c_ea = {w_page, r_x};
            AM_DPXI:   c_ea = r_ptr;
            AM_DPIY:   c_ea = r_ptr + {8'd0, r_y};
            AM_MEMBIT: c_ea = w_mem_adr;
            // K_MM: the first read is the source, later accesses the destination
            AM_DPDP:   c_ea = (r_state == S_RD) ? {w_page, r_op1} : {w_page, r_op2};
            AM_DPIMM:  c_ea = {w_page, r_op2};
            AM_XY:     c_ea = (r_state == S_RD) ? {w_page, r_y} : {w_page, r_x};
            default:   c_ea = {w_page, r_op1};
        endcase

        c_after_opr = S_RD;
        if (c_jump && (c_am != AM_ABSXI)) c_after_opr = S_FETCH;
        else if ((c_am == AM_DPXI) || (c_am == AM_DPIY) || (c_am == AM_ABSXI))
            c_after_opr = S_PTR_LO;
        else begin
            case (c_kind)
                K_IMP:            c_after_opr = S_EXEC;
                K_STORE, K_WWR:   c_after_opr = S_WR;
                K_PUSH, K_CALL:   c_after_opr = S_PUSH;
                K_POP, K_RET:     c_after_opr = S_POP;
                default:          c_after_opr = S_RD;
            endcase
        end
        c_finish = w_cyc_done ? S_FETCH : S_IDLE;
    end : ADDRESSES

    always_comb begin : ALU
        case (c_reg)
            R_A:     c_reg_val = r_a;
            R_X:     c_reg_val = r_x;
            R_Y:     c_reg_val = r_y;
            R_SP:    c_reg_val = r_sp;
            default: c_reg_val = r_psw;
        endcase
        case (c_src)
            R_A:     c_src_val = r_a;
            R_X:     c_src_val = r_x;
            R_Y:     c_src_val = r_y;
            default: c_src_val = r_sp;
        endcase

        case (c_kind)
            K_RMW:   begin c_alu_a = r_m;       c_alu_b = 8'h00;     end
            K_MM:    begin c_alu_a = r_m2;      c_alu_b = r_m;       end
            K_LOAD:  begin c_alu_a = c_reg_val; c_alu_b = i_dat;     end
            default: begin c_alu_a = c_reg_val; c_alu_b = c_src_val; end
        endcase

        c_cin   = (c_alu == ALU_CMP) ? 1'b1 : r_psw[F_C];
        c_b_add = ((c_alu == ALU_SBC) || (c_alu == ALU_CMP)) ? ~c_alu_b : c_alu_b;
        c_sum   = {1'b0, c_alu_a} + {1'b0, c_b_add} + {8'd0, c_cin};
        c_half  = {1'b0, c_alu_a[3:0]} + {1'b0, c_b_add[3:0]} + {4'd0, c_cin};

        c_alu_y     = c_alu_a;
        c_alu_flags = r_psw;
        case (c_alu)
            ALU_OR:  c_alu_y = c_alu_a | c_alu_b;
            ALU_AND: c_alu_y = c_alu_a & c_alu_b;
            ALU_EOR: c_alu_y = c_alu_a ^ c_alu_b;
            ALU_PASS: c_alu_y = c_alu_b;
            ALU_CMP: begin
                c_alu_y          = c_sum[7:0];
                c_alu_flags[F_C] = c_sum[8];
            end
            ALU_ADC, ALU_SBC: begin
                c_alu_y          = c_sum[7:0];
                c_alu_flags[F_C] = c_sum[8];
                c_alu_flags[F_H] = c_half[4];
                c_alu_flags[F_V] = (c_alu_a[7] == c_b_add[7]) && (c_sum[7] != c_alu_a[7]);
            end
            ALU_ASL: begin
                c_alu_y          = {c_alu_a[6:0], 1'b0};
                c_alu_flags[F_C] = c_alu_a[7];
            end
            ALU_ROL: begin
                c_alu_y          = {c_alu_a[6:0], r_psw[F_C]};
                c_alu_flags[F_C] = c_alu_a[7];
            end
            ALU_LSR: begin
                c_alu_y          = {1'b0, c_alu_a[7:1]};
                c_alu_flags[F_C] = c_alu_a[0];
            end
            ALU_ROR: begin
                c_alu_y          = {r_psw[F_C], c_alu_a[7:1]};
                c_alu_flags[F_C] = c_alu_a[0];
            end
            ALU_DEC: c_alu_y = c_alu_a - 8'd1;
            ALU_INC: c_alu_y = c_alu_a + 8'd1;
            default: ;
        endcase
        c_alu_flags[F_N] = c_alu_y[7];
        c_alu_flags[F_Z] = (c_alu_y == 8'h00);
    end : ALU

    always_comb begin : BIT_AND_WORD
        // SET1/CLR1 take the bit from the opcode, mem.bit forms from the operand.
        c_bit_mask = 8'd1 << ((c_am == AM_MEMBIT) ? w_mem_bit : c_ir[7:5]);
        c_bit_val  = |(i_dat & c_bit_mask);
        c_tset_sub = r_a - r_m;
        case (c_ir)
            8'h0E:   c_rmw_y = r_m | r_a;
            8'h4E:   c_rmw_y = r_m & ~r_a;
            8'hCA:   c_rmw_y = r_psw[F_C] ? (r_m | c_bit_mask) : (r_m & ~c_bit_mask);
            8'hEA:   c_rmw_y = r_m ^ c_bit_mask;
            default: begin
                if (c_ir[3:0] == 4'h2)
                    c_rmw_y = c_ir[4] ? (r_m & ~c_bit_mask) : (r_m | c_bit_mask);
                else
                    c_rmw_y = c_alu_y;
            end
        endcase

        c_word     = {i_dat, r_m};
        if (c_ir == 8'h7A) begin
            c_word_sum  = {1'b0, c_ya} + {1'b0, c_word};
            c_word_half = {1'b0, c_ya[11:0]} + {1'b0, c_word[11:0]};
        end
        else begin
            c_word_sum  = {1'b0, c_ya} + {1'b0, ~c_word} + 17'd1;
            c_word_half = {1'b0, c_ya[11:0]} + {1'b0, ~c_word[11:0]} + 13'd1;
        end
        c_word_rmw = (c_ir == 8'h3A) ? ({r_m2, r_m} + 16'd1) : ({r_m2, r_m} - 16'd1);
    end : BIT_AND_WORD

    always_comb begin : DIVIDE_AND_DECIMAL
        // One non-restoring step per cycle; the top of r_div ends as the remainder.
        c_div_shift = r_div[16] ? {r_div[15:0], 1'b1} : {r_div[15:0], 1'b0};
        c_div_flip  = (c_div_shift >= {r_x, 9'd0}) ? (c_div_shift ^ 17'd1) : c_div_shift;
        c_div_next  = c_div_flip[0] ? (c_div_flip - {r_x, 9'd0}) : c_div_flip;

        c_daa   = r_a;
        c_daa_c = r_psw[F_C];
        if (c_ir == 8'hDF) begin
            if (r_psw[F_C] || (r_a > 8'h99)) begin
                c_daa   = c_daa + 8'h60;
                c_daa_c = 1'b1;
            end
            if (r_psw[F_H] || (r_a[3:0] > 4'h9)) c_daa = c_daa + 8'h06;
        end
        else begin
            if (!r_psw[F_C] || (r_a > 8'h99)) begin
                c_daa   = c_daa - 8'h60;
                c_daa_c = 1'b0;
            end
            if (!r_psw[F_H] || (r_a[3:0] > 4'h9)) c_daa = c_daa - 8'h06;
        end
    end : DIVIDE_AND_DECIMAL

    always_comb begin : STACK_AND_BRANCH
        c_push_dat = c_reg_val;
        if (c_kind == K_CALL) begin
            case (r_cnt)
                2'd0:    c_push_dat = r_pc[15:8];
                2'd1:    c_push_dat = r_pc[7:0];
                default: c_push_dat = r_psw;
            endcase
        end
        c_push_last = (c_kind != K_CALL) || (r_cnt == (w_is_brk ? 2'd2 : 2'd1));
        c_pop_last  = (c_kind != K_RET) || (r_cnt == (w_is_reti ? 2'd2 : 2'd1));

        case (c_ir[7:6])
            2'd0:    c_branch = (r_psw[F_N] == c_ir[5]);
            2'd1:    c_branch = (r_psw[F_V] == c_ir[5]);
            2'd2:    c_branch = (r_psw[F_C] == c_ir[5]);
            default: c_branch = (r_psw[F_Z] == c_ir[5]);
        endcase
        if (c_ir == 8'h2F) c_branch = 1'b1;
        if (w_is_dbnz_y)   c_branch = (r_y != 8'd1);
        c_bbx = (c_bit_val != c_ir[4]);
    end : STACK_AND_BRANCH

    always_comb begin : BUS_OUT
        o_adr = r_pc;
        o_dat = 8'h00;
        o_rd  = 1'b0;
        o_wr  = 1'b0;
        case (r_state)
            S_RST_LO:  begin o_adr = VEC_RESET;         o_rd = 1'b1; end
            S_RST_HI:  begin o_adr = VEC_RESET + 16'd1; o_rd = 1'b1; end
            S_FETCH, S_OP1, S_OP2: o_rd = 1'b1;
            S_PTR_LO:  begin o_adr = c_ptr_adr;    o_rd = 1'b1; end
            S_PTR_HI:  begin o_adr = c_ptr_hi_adr; o_rd = 1'b1; end
            S_RD:      begin o_adr = c_ea;         o_rd = 1'b1; end
            S_RD2: begin
                o_adr = (c_kind == K_MM) ? c_ea : c_word_hi_adr;
                o_rd  = 1'b1;
            end
            S_WR: begin
                o_adr = c_ea;
                o_wr  = 1'b1;
                case (c_kind)
                    K_RMW:   o_dat = c_rmw_y;
                    K_MM:    o_dat = c_alu_y;
                    K_WRMW:  o_dat = c_word_rmw[7:0];
                    K_WWR:   o_dat = r_a;
                    default: o_dat = c_reg_val;
                endcase
            end
            S_WR2: begin
                o_adr = c_word_hi_adr;
                o_wr  = 1'b1;
                o_dat = (c_kind == K_WRMW) ? c_word_rmw[15:8] : r_y;
            end
            S_PUSH: begin
                o_adr = {PAGE_STK, r_sp};
                o_dat = c_push_dat;
                o_wr  = 1'b1;
            end
            S_POP:     begin o_adr = {PAGE_STK, r_sp + 8'd1}; o_rd = 1'b1; end
            S_VEC_LO:  begin o_adr = w_vec;                   o_rd = 1'b1; end
            S_VEC_HI:  begin o_adr = w_vec + 16'd1;           o_rd = 1'b1; end
            default: ;
        endcase
    end : BUS_OUT

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n) begin
            r_state   <= S_RST_LO;
            r_a       <= 8'h00;
            r_x       <= 8'h00;
            r_y       <= 8'h00;
            r_sp      <= 8'hEF;
            r_psw     <= 8'h00;
            r_pc      <= 16'h0000;
            r_ir      <= 8'h00;
            r_op1     <= 8'h00;
            r_op2     <= 8'h00;
            r_ptr     <= 16'h0000;
            r_m       <= 8'h00;
            r_m2      <= 8'h00;
            r_cyc     <= 4'd0;
            r_total   <= 4'd1;
            r_cnt     <= 2'd0;
            r_div_cnt <= 4'd0;
            r_div     <= 17'd0;
        end
        else if (i_ce) begin
            r_cyc <= r_cyc + 4'd1;
            case (r_state)
                S_RST_LO: begin
                    r_pc[7:0] <= i_dat;
                    r_state   <= S_RST_HI;
                end
                S_RST_HI: begin
                    r_pc[15:8] <= i_dat;
                    r_state    <= S_FETCH;
                end
                S_FETCH: begin
                    r_ir    <= i_dat;
                    r_pc    <= w_pc_inc;
                    r_cyc   <= 4'd1;
                    r_total <= c_cycles;
                    r_cnt   <= 2'd0;
                    r_state <= (c_len != 2'd1) ? S_OP1 : c_after_opr;
                end
                S_OP1: begin
                    r_op1 <= i_dat;
                    r_pc  <= w_pc_inc;
                    if (c_len == 2'd3) begin
                        r_state <= S_OP2;
                    end
                    else if (c_kind == K_BR) begin
                        if (w_is_dbnz_y) r_y <= r_y - 8'd1;
                        if (c_branch) begin
                            r_pc    <= c_pc_rel_op1;
                            // BRA's table count already includes the taken cycles.
                            if (c_ir != 8'h2F) r_total <= r_total + 4'd2;
                            r_state <= S_IDLE;
                        end
                        else begin
                            r_state <= c_finish;
                        end
                    end
                    else if ((c_kind == K_LOAD) && (c_am == AM_NONE)) begin
                        // Immediate: i_dat is the operand.
                        if (c_alu != ALU_CMP) begin
                            case (c_reg)
                                R_X:     r_x <= c_alu_y;
                                R_Y:     r_y <= c_alu_y;
                                default: r_a <= c_alu_y;
                            endcase
                        end
                        r_psw   <= c_alu_flags;
                        r_state <= c_finish;
                    end
                    else begin
                        r_state <= c_after_opr;
                    end
                end
                S_OP2: begin
                    r_op2 <= i_dat;
                    r_pc  <= w_pc_inc;
                    if (c_jump && (c_am != AM_ABSXI)) begin
                        r_pc    <= {i_dat, r_op1};
                        r_state <= c_finish;
                    end
                    else if (c_am == AM_DPIMM) begin
                        r_m     <= r_op1;
                        r_state <= (c_alu == ALU_PASS) ? S_WR : S_RD2;
                    end
                    else begin
                        r_state <= c_after_opr;
                    end
                end
                S_PTR_LO: begin
                    r_ptr[7:0] <= i_dat;
                    r_state    <= S_PTR_HI;
                end
                S_PTR_HI: begin
                    r_ptr[15:8] <= i_dat;
                    if (c_jump) begin
                        r_pc    <= {i_dat, r_ptr[7:0]};
                        r_state <= c_finish;
                    end
                    else begin
                        r_state <= (c_kind == K_STORE) ? S_WR : S_RD;
                    end
                end
                S_RD: begin
                    r_m <= i_dat;
                    case (c_kind)
                        K_LOAD: begin
                            if (c_alu != ALU_CMP) begin
                                case (c_reg)
                                    R_X:     r_x <= c_alu_y;
                                    R_Y:     r_y <= c_alu_y;
                                    default: r_a <= c_alu_y;
                                endcase
                            end
                            r_psw <= c_alu_flags;
                            if (w_post_inc) r_x <= r_x + 8'd1;
                            r_state <= c_finish;
                        end
                        K_BIT: begin
                            case (c_ir)
                                8'h0A:   r_psw[F_C] <= r_psw[F_C] |  c_bit_val;
                                8'h2A:   r_psw[F_C] <= r_psw[F_C] | !c_bit_val;
                                8'h4A:   r_psw[F_C] <= r_psw[F_C] &  c_bit_val;
                                8'h6A:   r_psw[F_C] <= r_psw[F_C] & !c_bit_val;
                                8'h8A:   r_psw[F_C] <= r_psw[F_C] ^  c_bit_val;
                                default: r_psw[F_C] <= c_bit_val;
                            endcase
                            r_state <= c_finish;
                        end
                        K_BBX: begin
                            if (c_bbx) begin
                                r_pc    <= c_pc_rel_op2;
                                r_total <= r_total + 4'd2;
                                r_state <= S_IDLE;
                            end
                            else r_state <= c_finish;
                        end
                        K_CBNE: begin
                            if (r_a != i_dat) begin
                                r_pc    <= c_pc_rel_op2;
                                r_total <= r_total + 4'd2;
                                r_state <= S_IDLE;
                            end
                            else r_state <= c_finish;
                        end
                        K_MM:             r_state <= (c_alu == ALU_PASS) ? S_WR : S_RD2;
                        K_WRD, K_WRMW:    r_state <= S_RD2;
                        default:          r_state <= S_WR;      // K_RMW
                    endcase
                end
                S_RD2: begin
                    r_m2 <= i_dat;
                    case (c_kind)
                        K_MM:   r_state <= (c_alu == ALU_CMP) ? S_EXEC : S_WR;
                        K_WRMW: r_state <= S_WR;
                        default: begin                          // K_WRD
                            case (c_ir)
                                8'hBA: begin                    // MOVW YA,d
                                    r_a        <= r_m;
                                    r_y        <= i_dat;
                                    r_psw[F_N] <= i_dat[7];
                                    r_psw[F_Z] <= (c_word == 16'h0000);
                                end
                                8'h5A: begin                    // CMPW YA,d
                                    r_psw[F_N] <= c_word_sum[15];
                                    r_psw[F_Z] <= (c_word_sum[15:0] == 16'h0000);
                                    r_psw[F_C] <= c_word_sum[16];
                                end
                                default: begin                  // ADDW, SUBW
                                    r_a        <= c_word_sum[7:0];
                                    r_y        <= c_word_sum[15:8];
                                    r_psw[F_N] <= c_word_sum[15];
                                    r_psw[F_Z] <= (c_word_sum[15:0] == 16'h0000);
                                    r_psw[F_C] <= c_word_sum[16];
                                    r_psw[F_H] <= c_word_half[12];
                                    r_psw[F_V] <= (c_ya[15] == ((c_ir == 8'h7A) ? c_word[15] : !c_word[15]))
                                                  && (c_word_sum[15] != c_ya[15]);
                                end
                            endcase
                            r_state <= c_finish;
                        end
                    endcase
                end
                S_WR: begin
                    case (c_kind)
                        K_RMW: begin
                            if (w_is_dbnz_d) begin
                                if (c_alu_y != 8'h00) begin
                                    r_pc    <= c_pc_rel_op2;
                                    r_total <= r_total + 4'd2;
                                    r_state <= S_IDLE;
                                end
                                else r_state <= c_finish;
                            end
                            else begin
                                if (w_flags_en) r_psw <= c_alu_flags;
                                if ((c_ir == 8'h0E) || (c_ir == 8'h4E)) begin
                                    r_psw[F_N] <= c_tset_sub[7];
                                    r_psw[F_Z] <= (c_tset_sub == 8'h00);
                                end
                                r_state <= c_finish;
                            end
                        end
                        K_WRMW: begin
                            r_psw[F_N] <= c_word_rmw[15];
                            r_psw[F_Z] <= (c_word_rmw == 16'h0000);
                            r_state    <= S_WR2;
                        end
                        K_WWR:  r_state <= S_WR2;
                        K_MM: begin
                            if (c_alu != ALU_PASS) r_psw <= c_alu_flags;
                            r_state <= c_finish;
                        end
                        default: begin                          // K_STORE
                            if (w_post_inc) r_x <= r_x + 8'd1;
                            r_state <= c_finish;
                        end
                    endcase
                end
                S_WR2: r_state <= c_finish;
                S_EXEC: begin
                    r_state <= c_finish;
                    if (c_kind == K_MM) begin                   // CMP between memory bytes
                        r_psw <= c_alu_flags;
                    end
                    else if (c_alu != ALU_NONE) begin
                        case (c_reg)
                            R_X:     r_x <= c_alu_y;
                            R_Y:     r_y <= c_alu_y;
                            default: r_a <= c_alu_y;
                        endcase
                        r_psw <= c_alu_flags;
                    end
                    else begin
                        case (c_ir)
                            8'h20:   r_psw[F_P] <= 1'b0;
                            8'h40:   r_psw[F_P] <= 1'b1;
                            8'h60:   r_psw[F_C] <= 1'b0;
                            8'h80:   r_psw[F_C] <= 1'b1;
                            8'hA0:   r_psw[F_I] <= 1'b1;
                            8'hC0:   r_psw[F_I] <= 1'b0;
                            8'hE0: begin
                                r_psw[F_V] <= 1'b0;
                                r_psw[F_H] <= 1'b0;
                            end
                            8'hED:   r_psw[F_C] <= !r_psw[F_C];
                            8'hBD:   r_sp <= r_x;
                            8'h9F: begin                        // XCN
                                r_a        <= {r_a[3:0], r_a[7:4]};
                                r_psw[F_N] <= r_a[3];
                                r_psw[F_Z] <= (r_a == 8'h00);
                            end
                            8'hCF: begin                        // MUL YA
                                r_a        <= c_mul[7:0];
                                r_y        <= c_mul[15:8];
                                r_psw[F_N] <= c_mul[15];
                                r_psw[F_Z] <= (c_mul[15:8] == 8'h00);
                            end
                            8'h9E: begin                        // DIV YA,X
                                r_div      <= {1'b0, c_ya};
                                r_div_cnt  <= 4'd0;
                                r_psw[F_H] <= (r_y[3:0] >= r_x[3:0]);
                                r_state    <= S_DIV;
                            end
                            8'hBE, 8'hDF: begin                 // DAS, DAA
                                r_a        <= c_daa;
                                r_psw[F_C] <= c_daa_c;
                                r_psw[F_N] <= c_daa[7];
                                r_psw[F_Z] <= (c_daa == 8'h00);
                            end
                            8'hEF, 8'hFF: r_state <= S_STOP;    // SLEEP, STOP
                            default: ;
                        endcase
                    end
                end
                S_DIV: begin
                    r_div     <= c_div_next;
                    r_div_cnt <= r_div_cnt + 4'd1;
                    if (r_div_cnt == DIV_STEPS - 4'd1) begin
                        r_a        <= c_div_next[7:0];
                        r_y        <= c_div_next[16:9];
                        r_psw[F_V] <= c_div_next[8];
                        r_psw[F_N] <= c_div_next[7];
                        r_psw[F_Z] <= (c_div_next[7:0] == 8'h00);
                        r_state    <= c_finish;
                    end
                end
                S_PUSH: begin
                    r_sp  <= r_sp - 8'd1;
                    r_cnt <= r_cnt + 2'd1;
                    if (c_push_last) begin
                        if (c_kind != K_CALL) begin
                            r_state <= c_finish;
                        end
                        else if (w_is_brk || w_is_tcall) begin
                            if (w_is_brk) begin
                                r_psw[F_B] <= 1'b1;
                                r_psw[F_I] <= 1'b0;
                            end
                            r_state <= S_VEC_LO;
                        end
                        else begin
                            r_pc    <= w_is_pcall ? {8'hFF, r_op1} : {r_op2, r_op1};
                            r_state <= c_finish;
                        end
                    end
                end
                S_POP: begin
                    r_sp  <= r_sp + 8'd1;
                    r_cnt <= r_cnt + 2'd1;
                    if (c_kind == K_POP) begin
                        case (c_reg)
                            R_A:     r_a   <= i_dat;
                            R_X:     r_x   <= i_dat;
                            R_Y:     r_y   <= i_dat;
                            default: r_psw <= i_dat;
                        endcase
                    end
                    else if (w_is_reti && (r_cnt == 2'd0)) r_psw <= i_dat;
                    else if (!c_pop_last)                  r_pc[7:0] <= i_dat;
                    else                                   r_pc[15:8] <= i_dat;
                    if (c_pop_last) r_state <= c_finish;
                end
                S_VEC_LO: begin
                    r_pc[7:0] <= i_dat;
                    r_state   <= S_VEC_HI;
                end
                S_VEC_HI: begin
                    r_pc[15:8] <= i_dat;
                    r_state    <= c_finish;
                end
                S_IDLE: if (w_cyc_done) r_state <= S_FETCH;
                default: r_state <= S_STOP;
            endcase
        end
    end : CONTROL

endmodule : sony_spc700
`default_nettype wire
