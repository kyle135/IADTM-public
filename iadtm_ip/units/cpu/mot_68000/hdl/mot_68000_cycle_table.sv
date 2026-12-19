//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_cycle_table.sv
//  Module:      mot_68000_cycle_table
//  Description:
//      Gate 13: the MC68000 instruction execution times (M68000 User's Manual, section 8),
//      in CPU clocks, from the opcode and the few run-time values some instructions depend
//      on. A time is the whole instruction, from its own fetch through the fetch of the
//      next instruction's first word, so base time plus effective-address time as the
//      manual's tables add them. Where the manual gives a maximum, the exact data-
//      dependent time is computed: shifts and rotates by their count, MULU/MULS by the
//      multiplier's bits and DIVU/DIVS by the quotient bits (both counted by
//      mot_68000_muldiv, J. Cwik's cycle-exact analysis as used by WinUAE and Musashi,
//      and passed in as i_md_clocks), BCHG/BCLR/BSET by whether the bit is in the upper
//      word of a data register, MOVEM by the register count.
//
//      o_clocks is the time of the instruction when it completes normally. Exceptions
//      have their own times (o_exc_clocks, by vector); an instruction that raises one
//      (TRAP, TRAPV, CHK, divide by zero, privilege violation, an illegal opcode) is timed
//      by that instead, and the top level selects.
//
//  Date:        2026-10-09
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_cycle_table
(   //------------------------------------------//---------------------------------------
    // Instruction                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0] i_opcode,               // The instruction's opcode word
    input  wire  [15:0] i_ext1,                 // First extension word (the MOVEM mask)
    input  wire         i_cc_true,              // Bcc/Scc/DBcc condition result
    input  wire         i_db_expired,           // DBcc: the counter word is 0 before the decrement
    input  wire  [ 5:0] i_shift_count,          // Register-count shift/rotate: Dn modulo 64
    input  wire         i_bit_hi,               // Bit number is 16-31 (dynamic: Dn[4]; static: the extension word's bit 4)
    input  wire  [ 8:0] i_md_clocks,            // MULx/DIVx: clocks of the multiply/divide itself
    //------------------------------------------//---------------------------------------
    // Time                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 8:0] o_clocks,               // The instruction's time in clocks
    input  wire  [ 7:0] i_exc_vector,           // Exception being processed
    input  wire         i_chk_neg,              // CHK trapped on Dn < 0, after passing the bound
    input  wire         i_ae_operand,           // Address error on an operand or a JMP/JSR target
    input  wire         i_ae_second,            // ...MOVE's destination, or the second of two operands
    output logic [ 8:0] o_exc_clocks            // Its time in clocks
);

    // Effective address kinds
    localparam logic [3:0] K_DN = 4'd0, K_AN = 4'd1, K_IND = 4'd2, K_POST = 4'd3, K_PRE = 4'd4,
                           K_D16 = 4'd5, K_D8 = 4'd6, K_ABSW = 4'd7, K_ABSL = 4'd8,
                           K_PCD16 = 4'd9, K_PCD8 = 4'd10, K_IMM = 4'd11, K_BAD = 4'd15;

    function automatic logic [3:0] ea_kind(input logic [2:0] mode, input logic [2:0] reg_n);
        case (mode)
            3'b000: ea_kind = K_DN;
            3'b001: ea_kind = K_AN;
            3'b010: ea_kind = K_IND;
            3'b011: ea_kind = K_POST;
            3'b100: ea_kind = K_PRE;
            3'b101: ea_kind = K_D16;
            3'b110: ea_kind = K_D8;
            default: case (reg_n)
                3'b000:  ea_kind = K_ABSW;
                3'b001:  ea_kind = K_ABSL;
                3'b010:  ea_kind = K_PCD16;
                3'b011:  ea_kind = K_PCD8;
                3'b100:  ea_kind = K_IMM;
                default: ea_kind = K_BAD;
            endcase
        endcase
    endfunction

    // Effective address calculation, including the operand read: byte/word and long.
    function automatic logic [4:0] ea_bw(input logic [3:0] k);
        case (k)
            K_IND, K_POST, K_IMM: ea_bw = 5'd4;
            K_PRE:                ea_bw = 5'd6;
            K_D16, K_ABSW, K_PCD16: ea_bw = 5'd8;
            K_D8, K_PCD8:         ea_bw = 5'd10;
            K_ABSL:               ea_bw = 5'd12;
            default:              ea_bw = 5'd0;
        endcase
    endfunction

    function automatic logic [4:0] ea_l(input logic [3:0] k);
        case (k)
            K_IND, K_POST, K_IMM: ea_l = 5'd8;
            K_PRE:                ea_l = 5'd10;
            K_D16, K_ABSW, K_PCD16: ea_l = 5'd12;
            K_D8, K_PCD8:         ea_l = 5'd14;
            K_ABSL:               ea_l = 5'd16;
            default:              ea_l = 5'd0;
        endcase
    endfunction

    // MOVE: what the source costs, and what the destination adds.
    function automatic logic [4:0] move_src(input logic [3:0] k, input logic is_long);
        case (k)
            K_DN, K_AN:             move_src = 5'd4;
            K_IND, K_POST:          move_src = is_long ? 5'd12 : 5'd8;
            K_PRE:                  move_src = is_long ? 5'd14 : 5'd10;
            K_D16, K_ABSW, K_PCD16: move_src = is_long ? 5'd16 : 5'd12;
            K_D8, K_PCD8:           move_src = is_long ? 5'd18 : 5'd14;
            K_ABSL:                 move_src = is_long ? 5'd20 : 5'd16;
            default:                move_src = is_long ? 5'd12 : 5'd8;      // #<data>
        endcase
    endfunction

    function automatic logic [4:0] move_dst(input logic [3:0] k, input logic is_long);
        case (k)
            K_IND, K_POST, K_PRE:   move_dst = is_long ? 5'd8 : 5'd4;
            K_D16, K_ABSW:          move_dst = is_long ? 5'd12 : 5'd8;
            K_D8:                   move_dst = is_long ? 5'd14 : 5'd10;
            K_ABSL:                 move_dst = is_long ? 5'd16 : 5'd12;
            default:                move_dst = 5'd0;
        endcase
    endfunction

    function automatic logic [4:0] jmp_t(input logic [3:0] k);
        case (k)
            K_IND: jmp_t = 5'd8;  K_D16, K_ABSW, K_PCD16: jmp_t = 5'd10;
            K_D8, K_PCD8: jmp_t = 5'd14;  K_ABSL: jmp_t = 5'd12;
            default: jmp_t = 5'd8;
        endcase
    endfunction

    function automatic logic [4:0] jsr_t(input logic [3:0] k);
        case (k)
            K_IND: jsr_t = 5'd16;  K_D16, K_ABSW, K_PCD16: jsr_t = 5'd18;
            K_D8, K_PCD8: jsr_t = 5'd22;  K_ABSL: jsr_t = 5'd20;
            default: jsr_t = 5'd16;
        endcase
    endfunction

    function automatic logic [4:0] lea_t(input logic [3:0] k);
        case (k)
            K_IND: lea_t = 5'd4;  K_D16, K_ABSW, K_PCD16: lea_t = 5'd8;
            K_D8, K_PCD8, K_ABSL: lea_t = 5'd12;
            default: lea_t = 5'd4;
        endcase
    endfunction

    function automatic logic [4:0] pea_t(input logic [3:0] k);
        case (k)
            K_IND: pea_t = 5'd12;  K_D16, K_ABSW, K_PCD16: pea_t = 5'd16;
            K_D8, K_PCD8, K_ABSL: pea_t = 5'd20;
            default: pea_t = 5'd12;
        endcase
    endfunction

    // MOVEM: the base time for the effective address (the register transfers add 4 or 8
    // clocks each).
    function automatic logic [4:0] movem_base(input logic [3:0] k, input logic to_reg);
        case (k)
            K_IND, K_POST, K_PRE: movem_base = to_reg ? 5'd12 : 5'd8;
            K_D16, K_ABSW, K_PCD16: movem_base = to_reg ? 5'd16 : 5'd12;
            K_D8, K_PCD8:         movem_base = to_reg ? 5'd18 : 5'd14;
            K_ABSL:               movem_base = to_reg ? 5'd20 : 5'd16;
            default:              movem_base = 5'd12;
        endcase
    endfunction

    function automatic logic [4:0] popcount16(input logic [15:0] v);
        logic [4:0] n;
        n = 5'd0;
        for (int i = 0; i < 16; i++) n = n + {4'd0, v[i]};
        return n;
    endfunction

    logic [15:0] op;
    logic [ 3:0] ek, dk;                        // Source/destination EA kind
    logic [ 4:0] eb, el;                        // EA time for byte/word and long
    logic        is_long;
    logic        hi_bit;                        // Bit number in the upper word
    logic [ 5:0] cnt;
    logic [ 4:0] n_reg;
    logic [ 8:0] t;
    logic        reg_or_imm;

    assign op = i_opcode;

    always_comb begin : TABLE
        ek      = ea_kind(op[5:3], op[2:0]);
        dk      = ea_kind(op[8:6], op[11:9]);
        eb      = ea_bw(ek);
        el      = ea_l(ek);
        is_long = (op[7:6] == 2'b10);
        hi_bit  = i_bit_hi;
        cnt     = 6'd0;
        n_reg   = popcount16(i_ext1);
        reg_or_imm = (ek == K_DN) || (ek == K_AN) || (ek == K_IMM);
        t       = 9'd4;
        case (op[15:12])
            4'h0: begin
                if (op[8]) begin
                    if (op[5:3] == 3'b001) begin                              // MOVEP
                        t = op[6] ? 9'd24 : 9'd16;
                    end else if (ek == K_DN) begin                            // dynamic bit op, register
                        case (op[7:6])
                            2'b00:   t = 9'd6;
                            2'b10:   t = hi_bit ? 9'd10 : 9'd8;
                            default: t = hi_bit ? 9'd8 : 9'd6;
                        endcase
                    end else begin                                            // dynamic bit op, memory
                        t = (op[7:6] == 2'b00 ? 9'd4 : 9'd8) + {4'd0, eb};
                    end
                end else begin
                    case (op[11:9])
                        3'b100: begin                                         // static bit op
                            if (ek == K_DN) begin
                                case (op[7:6])
                                    2'b00:   t = 9'd10;
                                    2'b10:   t = hi_bit ? 9'd14 : 9'd12;
                                    default: t = hi_bit ? 9'd12 : 9'd10;
                                endcase
                            end else begin
                                t = (op[7:6] == 2'b00 ? 9'd8 : 9'd12) + {4'd0, eb};
                            end
                        end
                        default: begin                                        // ORI/ANDI/SUBI/ADDI/EORI/CMPI
                            if (op[5:0] == 6'b111100 && op[11:9] != 3'b010 && op[11:9] != 3'b011 && op[11:9] != 3'b110) begin
                                t = 9'd20;                                    // ... to CCR / SR
                            end else if (ek == K_DN) begin
                                t = is_long ? ((op[11:9] == 3'b110) ? 9'd14 : 9'd16) : 9'd8;
                            end else if (op[11:9] == 3'b110) begin            // CMPI
                                t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                            end else begin
                                t = (is_long ? 9'd20 : 9'd12) + {4'd0, is_long ? el : eb};
                            end
                        end
                    endcase
                end
            end
            4'h1, 4'h2, 4'h3: begin                                           // MOVE, MOVEA
                is_long = (op[15:12] == 4'h2);
                t = {4'd0, move_src(ek, is_long)} + {4'd0, move_dst(dk, is_long)};
            end
            4'h4: begin
                if (op[11:6] == 6'b101011 && op[5:0] == 6'b111100) begin
                    t = 9'd34;                                                // ILLEGAL
                end else if (op[11:8] == 4'hE && op[7:6] == 2'b01) begin      // 4E4x-4E7x
                    case (op[5:3])
                        3'b000, 3'b001: t = 9'd34;                            // TRAP #n
                        3'b010: t = 9'd16;                                    // LINK
                        3'b011: t = 9'd12;                                    // UNLK
                        3'b100, 3'b101: t = 9'd4;                             // MOVE USP
                        default: case (op[2:0])
                            3'b000: t = 9'd132;                               // RESET
                            3'b001: t = 9'd4;                                 // NOP
                            3'b010: t = 9'd4;                                 // STOP
                            3'b011: t = 9'd20;                                // RTE
                            3'b101: t = 9'd16;                                // RTS
                            3'b110: t = 9'd4;                                 // TRAPV (no trap)
                            3'b111: t = 9'd20;                                // RTR
                            default: t = 9'd4;
                        endcase
                    endcase
                end else if (op[11:6] == 6'b111010) begin
                    t = {4'd0, jsr_t(ek)};                                    // JSR
                end else if (op[11:6] == 6'b111011) begin
                    t = {4'd0, jmp_t(ek)};                                    // JMP
                end else if (op[8:6] == 3'b110) begin
                    t = 9'd10 + {4'd0, eb};                                   // CHK (no trap)
                end else if (op[8:6] == 3'b111) begin
                    t = {4'd0, lea_t(ek)};                                    // LEA
                end else if (op[11:7] == 5'b10001 && op[5:3] == 3'b000) begin
                    t = 9'd4;                                                 // EXT
                end else if (op[11] && op[9:7] == 3'b001) begin               // MOVEM (0100 1d00 1s)
                    t = {4'd0, movem_base(ek, op[10])} + (op[6] ? {1'b0, n_reg, 3'b000} : {2'b00, n_reg, 2'b00});
                end else if (op[11:6] == 6'b100001 && op[5:3] == 3'b000) begin
                    t = 9'd4;                                                 // SWAP
                end else if (op[11:6] == 6'b100001) begin
                    t = {4'd0, pea_t(ek)};                                    // PEA
                end else if (op[11:6] == 6'b100000) begin
                    t = (ek == K_DN) ? 9'd6 : 9'd8 + {4'd0, eb};              // NBCD
                end else if (op[11:6] == 6'b000011) begin
                    t = (ek == K_DN) ? 9'd6 : 9'd8 + {4'd0, eb};              // MOVE from SR
                end else if (op[11:6] == 6'b010011 || op[11:6] == 6'b011011) begin
                    t = 9'd12 + {4'd0, eb};                                   // MOVE to CCR / SR
                end else if (op[11:6] == 6'b101011) begin
                    t = (ek == K_DN) ? 9'd4 : 9'd10 + {4'd0, eb};             // TAS
                end else if (op[11:8] == 4'hA) begin
                    t = 9'd4 + ((ek == K_DN) ? 9'd0 : {4'd0, is_long ? el : eb});   // TST
                end else begin                                                // NEGX, CLR, NEG, NOT
                    if (ek == K_DN) t = is_long ? 9'd6 : 9'd4;
                    else            t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                end
            end
            4'h5: begin
                if (op[7:6] == 2'b11) begin
                    if (op[5:3] == 3'b001) begin                              // DBcc
                        t = i_cc_true ? 9'd12 : (i_db_expired ? 9'd14 : 9'd10);
                    end else begin                                            // Scc
                        t = (ek == K_DN) ? (i_cc_true ? 9'd6 : 9'd4) : 9'd8 + {4'd0, eb};
                    end
                end else if (ek == K_DN) begin                                // ADDQ/SUBQ
                    t = is_long ? 9'd8 : 9'd4;
                end else if (ek == K_AN) begin
                    t = 9'd8;
                end else begin
                    t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                end
            end
            4'h6: begin                                                       // BRA, BSR, Bcc
                if (op[11:8] == 4'h0)      t = 9'd10;
                else if (op[11:8] == 4'h1) t = 9'd18;
                else if (i_cc_true)        t = 9'd10;
                else                       t = (op[7:0] == 8'd0) ? 9'd12 : 9'd8;
            end
            4'h7: t = 9'd4;                                                   // MOVEQ
            4'h8, 4'hC: begin                                                 // OR/DIV/SBCD, AND/MUL/ABCD/EXG
                if (op[8:6] == 3'b011 || op[8:6] == 3'b111) begin
                    t = {4'd0, eb} + i_md_clocks;                             // MULU/MULS, DIVU/DIVS
                end else if (op[8:4] == 5'b10000) begin                       // SBCD / ABCD
                    t = op[3] ? 9'd18 : 9'd6;
                end else if (op[15:12] == 4'hC && op[8] && (op[7:4] == 4'b0100 || op[7:3] == 5'b10001)) begin
                    t = 9'd6;                                                 // EXG
                end else if (op[8]) begin                                     // Dn,<ea>
                    t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                end else begin                                                // <ea>,Dn
                    t = is_long ? ((reg_or_imm ? 9'd8 : 9'd6) + {4'd0, el}) : (9'd4 + {4'd0, eb});
                end
            end
            4'h9, 4'hD: begin                                                 // SUB/SUBA/SUBX, ADD/ADDA/ADDX
                if (op[7:6] == 2'b11) begin                                   // SUBA/ADDA
                    if (!op[8]) t = 9'd8 + {4'd0, eb};
                    else        t = (reg_or_imm ? 9'd8 : 9'd6) + {4'd0, el};
                end else if (op[8] && op[5:4] == 2'b00) begin                 // SUBX/ADDX
                    if (op[3]) t = is_long ? 9'd30 : 9'd18;
                    else       t = is_long ? 9'd8 : 9'd4;
                end else if (op[8]) begin                                     // Dn,<ea>
                    t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                end else begin                                                // <ea>,Dn
                    t = is_long ? ((reg_or_imm ? 9'd8 : 9'd6) + {4'd0, el}) : (9'd4 + {4'd0, eb});
                end
            end
            4'hB: begin                                                       // CMP/CMPA/CMPM/EOR
                if (op[7:6] == 2'b11) begin                                   // CMPA
                    t = 9'd6 + {4'd0, op[8] ? el : eb};
                end else if (op[8] && op[5:3] == 3'b001) begin                // CMPM
                    t = is_long ? 9'd20 : 9'd12;
                end else if (op[8]) begin                                     // EOR Dn,<ea>
                    if (ek == K_DN) t = is_long ? 9'd8 : 9'd4;
                    else            t = (is_long ? 9'd12 : 9'd8) + {4'd0, is_long ? el : eb};
                end else begin                                                // CMP <ea>,Dn
                    t = is_long ? (9'd6 + {4'd0, el}) : (9'd4 + {4'd0, eb});
                end
            end
            4'hE: begin                                                       // shifts and rotates
                if (op[7:6] == 2'b11) begin                                   // memory, by one
                    t = 9'd8 + {4'd0, eb};
                end else begin
                    if (op[5]) cnt = i_shift_count;
                    else       cnt = (op[11:9] == 3'd0) ? 6'd8 : {3'd0, op[11:9]};
                    t = (is_long ? 9'd8 : 9'd6) + {2'd0, cnt, 1'b0};
                end
            end
            default: t = 9'd34;                                               // Line A, line F
        endcase
        o_clocks = t;
    end : TABLE

    // The part of an instruction that runs before an operand's odd address faults; the
    // manual's 50 clocks of address error processing follow. From the address errors of
    // SingleStepTests/m68000 (MAME's microcoded core).
    logic [8:0] ae_t;

    always_comb begin : ADDRESS_ERROR_TABLE
        ae_t = 9'd4 + {4'd0, eb};                                             // A read of the operand
        case (op[15:12])
            4'h0: ae_t = (is_long ? 9'd12 : 9'd8) + {4'd0, eb};               // The immediate comes first
            4'h1, 4'h2, 4'h3: if (i_ae_second)                                // MOVE's write: all of it
                ae_t = {4'd0, move_src(ek, op[15:12] == 4'h2)} + {4'd0, move_dst(dk, 1'b0)} +
                       ((dk == K_PRE) ? 9'd4 : 9'd0) -
                       // From memory to (xxx).L the write comes before the last word is fetched
                       ((dk == K_ABSL && !reg_or_imm) ? 9'd4 : 9'd0);
            4'h4: begin
                if (op[11:7] == 5'b11101)                                     // JMP, JSR
                    ae_t = {4'd0, jmp_t(ek)};
                else if (op[11:3] == 9'b111001011)                            // UNLK
                    ae_t = 9'd8;
                else if (op[11] && op[9:7] == 3'b001)                         // MOVEM
                    ae_t = 9'd8 + ((ek == K_PRE) ? 9'd4 : {4'd0, eb});
            end
            4'h9, 4'hD: if (op[8] && op[7:6] != 2'b11 && op[5:3] == 3'b001)   // SUBX, ADDX
                ae_t = !i_ae_second ? 9'd10 : is_long ? 9'd18 : 9'd14;
            4'hB: if (op[8] && op[7:6] != 2'b11 && op[5:3] == 3'b001)         // CMPM
                ae_t = !i_ae_second ? 9'd8 : is_long ? 9'd16 : 9'd12;
            default: ;
        endcase
    end : ADDRESS_ERROR_TABLE

    // Exception processing times (User's Manual table 8-14); an interrupt includes a
    // four-clock acknowledge cycle. Zero divide and CHK add their operand's EA time. TRAP,
    // TRAPV, CHK, lines A and F and the privilege violation are as in SingleStepTests/m68000
    // (MAME's microcoded core); zero divide is the manual's (the vectors have none).
    always_comb begin : EXCEPTION_TABLE
        case (i_exc_vector)
            8'd2:         o_exc_clocks = 9'd50;                               // Bus error
            8'd3:         o_exc_clocks = 9'd50 + (i_ae_operand ? ae_t : 9'd0); // Address error
            8'd4:         o_exc_clocks = 9'd34;                               // Illegal instruction
            8'd5:         o_exc_clocks = 9'd38 + {4'd0, eb};                  // Zero divide
            8'd6:         o_exc_clocks = (i_chk_neg ? 9'd40 : 9'd38) + {4'd0, eb}; // CHK
            8'd7:         o_exc_clocks = 9'd34;                               // TRAPV
            8'd8:         o_exc_clocks = 9'd34;                               // Privilege violation
            8'd9:         o_exc_clocks = 9'd34;                               // Trace
            8'd10, 8'd11: o_exc_clocks = 9'd34;                               // Line A, line F
            8'd0, 8'd1:   o_exc_clocks = 9'd40;                               // Reset
            default: begin
                if (i_exc_vector >= 8'd32 && i_exc_vector < 8'd48) o_exc_clocks = 9'd34;   // TRAP #n
                else                                                o_exc_clocks = 9'd44;   // Interrupts
            end
        endcase
    end : EXCEPTION_TABLE

endmodule : mot_68000_cycle_table
`default_nettype wire
