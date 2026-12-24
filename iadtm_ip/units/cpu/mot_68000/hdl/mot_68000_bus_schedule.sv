//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_bus_schedule.sv
//  Module:      mot_68000_bus_schedule
//  Description:
//      Gate 14: where an instruction's data cycles fall among its program reads. The 68000
//      starts an instruction with two words of it read (the opcode and the word after) and
//      reads one more for each word it uses, at a place its microcode fixes. For the bus
//      cycles that means: before a given data cycle the program has been read exactly up to
//      a certain word, and it is read no further until that cycle has gone out.
//
//      This table gives that word as a gate, in words from the address of the next
//      instruction (NP): a gate of g lets the data cycle go once every word below NP + 2g
//      has been read. The first o_n1 data cycles wait for o_g1, the next o_n2 for o_g2,
//      and after the last one the program is read up to NP + 4 (gate 2), the next
//      instruction's own two words. The figures are the order of the bus cycles in the
//      SingleStepTests/m68000 vectors.
//        reads, and TAS, MOVEM, MOVEP, LINK, UNLK   1   (all this instruction's words, and one)
//        the write of a read-modify-write           2
//        MOVE's read                                1, less its destination's words
//        MOVE's write                               1; -(An) 2; (xxx).L from memory 0
//        PEA                                        2; (xxx).W/.L 1
//      o_hold: the gate stays at o_g1 until the instruction ends (a change of flow, a trap,
//      STOP, CHK, and the instructions that write SR or CCR). o_multi: it stays until the
//      last of a run of transfers (MOVEM, MOVEP). o_div: until the divisor is known not to
//      be zero. o_flush: the words after the instruction are read again when it ends (it
//      wrote SR or CCR). o_late: MOVE from memory reads its operand without waiting for the
//      destination's words, the last of (xxx).L being read only after it. o_priv: a privileged instruction in user state; it traps with
//      nothing after its opcode used.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_schedule
(   //------------------------------------------//---------------------------------------
    // Instruction                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         [15:0] i_opcode,        // Operation word
    input  wire                i_illegal,       // It is not an instruction
    input  wire                i_sr_s,          // Supervisor state
    //------------------------------------------//---------------------------------------
    // Schedule                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic signed [ 2:0] o_g1,            // Gate of the first data cycles (-1 to 2)
    output logic        [ 2:0] o_n1,            // ...and how many they are
    output logic signed [ 2:0] o_g2,            // Gate of the data cycles after them
    output logic        [ 1:0] o_n2,            // ...and how many they are
    output logic               o_hold,          // The gate stays until the instruction ends
    output logic               o_multi,         // ...until its last transfer goes out
    output logic               o_div,           // ...until the divisor is seen not to be 0
    output logic               o_flush,         // Its end reads the next words again
    output logic        [ 1:0] o_late,          // How many of its last words its first data cycle can do without
    output logic               o_priv           // Privilege violation
);

    logic [3:0] w_line;
    logic [2:0] w_mode, w_reg, w_dm, w_dr;
    logic       w_mem;                          // The EA field names memory
    logic       w_long;                         // Size field: long
    logic       w_sz3;                          // Size field: 11
    logic       w_abs;                          // The EA is (xxx).W or (xxx).L
    logic       w_mv_long;
    logic       w_dabsl;                        // MOVE's destination is (xxx).L
    logic       w_wb;                           // Read-modify-write: the operand is written back
    logic       w_imm_sr;                       // ORI/ANDI/EORI to CCR or SR

    assign w_line    = i_opcode[15:12];
    assign w_mode    = i_opcode[5:3];
    assign w_reg     = i_opcode[2:0];
    assign w_dm      = i_opcode[8:6];
    assign w_dr      = i_opcode[11:9];
    assign w_mem     = (w_mode[2:1] != 2'b00) && !((w_mode == 3'd7) && w_reg[2]);
    assign w_abs     = (w_mode == 3'd7) && (w_reg[2:1] == 2'b00);
    assign w_long    = (i_opcode[7:6] == 2'b10);
    assign w_sz3     = (i_opcode[7:6] == 2'b11);
    assign w_mv_long = (w_line == 4'h2);
    assign w_dabsl   = (w_dm == 3'd7) && (w_dr == 3'd1);
    assign w_imm_sr  = !i_opcode[8] && (i_opcode[5:0] == 6'h3C) && !i_opcode[7] &&
                       ((w_dr == 3'd0) || (w_dr == 3'd1) || (w_dr == 3'd5));

    always_comb begin : SCHEDULE
        o_g1    = 3'sd2;                        // No data cycles: read the next instruction's words
        o_n1    = 3'd0;
        o_g2    = 3'sd2;
        o_n2    = 2'd0;
        o_hold  = 1'b0;
        o_multi = 1'b0;
        o_div   = 1'b0;
        o_flush = 1'b0;
        o_late  = 2'd0;
        o_priv  = 1'b0;
        w_wb    = 1'b0;
        case (w_line)
            4'h0: begin                         // Immediates, bit operations, MOVEP
                if (i_opcode[8] && (w_mode == 3'd1)) begin
                    o_g1    = 3'sd1;
                    o_multi = 1'b1;
                end else if (w_imm_sr) begin
                    o_g1    = 3'sd1;
                    o_hold  = 1'b1;
                    o_flush = 1'b1;
                    o_priv  = i_opcode[6] && !i_sr_s;
                end else if (w_mem) begin
                    o_g1    = 3'sd1;            // A bit operation on memory is a byte
                    o_n1    = (w_long && !i_opcode[8] && (w_dr != 3'd4)) ? 3'd2 : 3'd1;
                    w_wb    = (i_opcode[8] || (w_dr == 3'd4)) ? (i_opcode[7:6] != 2'b00) : (w_dr != 3'd6);
                end
            end
            4'h1, 4'h2, 4'h3: begin             // MOVE, MOVEA
                if (w_mem) begin
                    o_g1 = w_dabsl                                        ? -3'sd1
                         : ((w_dm == 3'd5) || (w_dm == 3'd6) || (w_dm == 3'd7)) ? 3'sd0 : 3'sd1;
                    o_n1 = w_mv_long ? 3'd2 : 3'd1;
                    if (w_dm[2:1] != 2'b00) begin
                        o_g2   = (w_dm == 3'd4) ? 3'sd2 : w_dabsl ? 3'sd0 : 3'sd1;
                        o_n2   = w_mv_long ? 2'd2 : 2'd1;
                        o_late = w_dabsl ? 2'd2 : ((w_dm == 3'd5) || (w_dm == 3'd6) || (w_dm == 3'd7)) ? 2'd1 : 2'd0;
                    end
                end else if (w_dm[2:1] != 2'b00) begin
                    o_g1 = (w_dm == 3'd4) ? 3'sd2 : 3'sd1;
                    o_n1 = w_mv_long ? 3'd2 : 3'd1;
                end
            end
            4'h4: begin
                if (i_opcode[8]) begin          // CHK, LEA
                    if (w_dm == 3'd6) begin
                        o_g1   = 3'sd1;
                        o_hold = 1'b1;
                    end
                end else if ((i_opcode[11:6] == 6'h13) || (i_opcode[11:6] == 6'h1B)) begin
                    o_g1    = 3'sd1;            // MOVE to CCR, MOVE to SR
                    o_hold  = 1'b1;
                    o_flush = 1'b1;
                    o_priv  = i_opcode[9] && !i_sr_s;
                end else if (i_opcode[11:6] == 6'h21) begin
                    if (w_mem) begin            // PEA (else SWAP)
                        o_g1 = w_abs ? 3'sd1 : 3'sd2;
                        o_n1 = 3'd2;
                    end
                end else if ((i_opcode[11] && (i_opcode[9:7] == 3'b001)) && w_mem) begin
                    o_g1    = 3'sd1;            // MOVEM (else EXT)
                    o_multi = 1'b1;
                end else if (i_opcode[11:8] == 4'hE) begin
                    case (i_opcode[7:6])
                        2'b01: case (w_mode)
                            3'd0, 3'd1: begin   // TRAP
                                o_g1   = 3'sd1;
                                o_hold = 1'b1;
                            end
                            3'd2, 3'd3: begin   // LINK, UNLK
                                o_g1 = 3'sd1;
                                o_n1 = 3'd2;
                            end
                            3'd4, 3'd5: o_priv = !i_sr_s;        // MOVE USP
                            default: case (i_opcode[3:0])
                                4'h0: o_priv = !i_sr_s;          // RESET
                                4'h2: begin                      // STOP
                                    o_g1   = 3'sd0;
                                    o_hold = 1'b1;
                                    o_priv = !i_sr_s;
                                end
                                4'h3, 4'h5, 4'h7: begin          // RTE, RTS, RTR
                                    o_g1   = 3'sd1;
                                    o_hold = 1'b1;
                                    o_priv = (i_opcode[3:0] == 4'h3) && !i_sr_s;
                                end
                                4'h6: begin                      // TRAPV: its last read is made
                                    o_g1   = 3'sd1;              // after the trap is decided
                                    o_hold = 1'b1;
                                end
                                default: ;                       // NOP
                            endcase
                        endcase
                        2'b10, 2'b11: begin     // JSR, JMP
                            o_g1   = (w_mode == 3'd2) ? 3'sd1 : 3'sd0;
                            o_hold = 1'b1;
                        end
                        default: ;
                    endcase
                end else if (w_mem) begin       // One operand: TAS reads and writes in one cycle
                    o_g1 = 3'sd1;
                    o_n1 = ((i_opcode[11:6] == 6'h2B) || w_long) ? 3'd2 : 3'd1;
                    w_wb = (i_opcode[11:8] != 4'hA);     // Not TST or TAS
                end
            end
            4'h5: begin                         // ADDQ, SUBQ, Scc, DBcc
                if (w_sz3 && (w_mode == 3'd1)) begin
                    o_g1   = 3'sd0;
                    o_hold = 1'b1;
                end else if (w_mem) begin
                    o_g1 = 3'sd1;
                    o_n1 = w_long ? 3'd2 : 3'd1;
                    w_wb = 1'b1;
                end
            end
            4'h6: begin                         // Bcc, BRA, BSR
                o_g1   = (i_opcode[7:0] == 8'h00) ? 3'sd0 : 3'sd1;
                o_hold = 1'b1;
            end
            4'h7: ;                             // MOVEQ
            4'h8, 4'h9, 4'hB, 4'hC, 4'hD: begin
                if (i_opcode[8] && !w_sz3 && (w_mode[2:1] == 2'b00)) begin
                    // ADDX, SUBX, ABCD, SBCD, CMPM on memory; else a register form
                    if ((w_mode == 3'd1) && !(((w_line == 4'hC) || (w_line == 4'h8)) && (w_dm != 3'd4))) begin
                        o_g1 = 3'sd1;           // ADDX.L writes its low word before the last program read
                        o_n1 = !w_long ? 3'd2 : (w_line == 4'hB) ? 3'd4 : 3'd5;
                        o_n2 = (w_line == 4'hB) ? 2'd0 : 2'd1;
                    end
                end else if ((w_line == 4'h8) && w_sz3) begin
                    o_g1  = 3'sd1;              // DIVU, DIVS
                    o_div = 1'b1;
                end else if (w_mem) begin       // ADDA, SUBA, CMPA take their size from bit 8
                    o_g1 = 3'sd1;
                    o_n1 = (w_long || (w_sz3 && i_opcode[8] && (w_line != 4'hC))) ? 3'd2 : 3'd1;
                    w_wb = i_opcode[8] && !w_sz3;
                end
            end
            4'hE: if (w_sz3 && w_mem) begin     // Memory shifts
                o_g1 = 3'sd1;
                o_n1 = 3'd1;
                w_wb = 1'b1;
            end
            default: ;                          // Lines A and F, below
        endcase
        if (w_wb) o_n2 = o_n1[1:0];             // The result goes back, after both next words
        if (i_illegal || o_priv || (w_line == 4'hA) || (w_line == 4'hF)) begin
            o_g1    = 3'sd1;                    // One word used, the one after it read
            o_n1    = 3'd0;
            o_n2    = 2'd0;
            o_hold  = 1'b1;
            o_multi = 1'b0;
            o_div   = 1'b0;
            o_flush = 1'b0;
            o_late  = 2'd0;
        end
    end : SCHEDULE

    // Unread: bit 0 of the EA register.
    logic w_unused;
    assign w_unused = &{1'b0, w_reg[0]};

endmodule : mot_68000_bus_schedule
`default_nettype wire
