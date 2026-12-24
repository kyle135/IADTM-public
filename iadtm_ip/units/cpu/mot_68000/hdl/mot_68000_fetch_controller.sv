//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_fetch_controller.sv
//  Module:      mot_68000_fetch_controller
//  Description:
//      Gate 7 fetch-controller boundary. It is a self-contained bus-backed fetch engine:
//      once the opcode-first read completes, an internal peek decode of that raw opcode
//      (instruction family, EA mode/register, and the 0xFF long-branch check) feeds the
//      control-length unit so the fetch sequencer knows how many extension words to read,
//      all before the opcode is ever committed to a caller-visible instruction register.
//      The peek EA-extension-word lookup only needs the mode/register fields (the base
//      68000 has no variable-format extension words), so it is safe to run before any
//      extension word exists. Once the full prefix is read, it is committed atomically
//      and reported as opcode, extension words, instruction length, and next PC.
//
//      Gate 13: assembly can start before the engine wants the instruction (a start
//      pulse restarts it from any state). The finished prefix is held until the engine
//      has armed it (i_arm, or i_start_arm with the start) and i_gate allows delivery, and
//      only then is it committed; a bus error is held and delivered the same way, so an
//      assembly the engine abandons never raises one. o_asm_v/o_asm_pc say what is being
//      assembled, so the engine can tell whether an early start was for the right PC.
//
//      Gate 14: once the opcode is here (o_op_v) its bus schedule is given too
//      (mot_68000_bus_schedule), with the address its gates count from (o_end_adr, the next
//      instruction's) and the opcode itself. An opcode that will trap as illegal or
//      privileged has its extension words left unread. A MOVE from memory is delivered
//      without its destination's words, which arrive later (o_late_*, o_now_ext*).
//
//  Date:        2026-09-06
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_fetch_controller
#(  parameter integer READ_AHEAD = 1            // 0: deliver every instruction whole
)  (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ce,
    input  wire        i_start,
    input  wire        i_start_arm,
    input  wire        i_arm,
    input  wire        i_gate,
    input  wire [31:0] i_pc,
    input  wire        i_sr_s,
    output wire        o_bus_req,
    output wire [23:0] o_bus_adr,
    output wire        o_cancel,
    output wire        o_asm_v,
    output wire [31:0] o_asm_pc,
    output wire        o_op_v,
    output wire [15:0] o_op,
    output wire [23:0] o_end_adr,
    output wire signed [2:0] o_g1,
    output wire [2:0]  o_n1,
    output wire signed [2:0] o_g2,
    output wire [1:0]  o_n2,
    output wire        o_hold,
    output wire        o_multi,
    output wire        o_div,
    output wire        o_flush,
    output wire [1:0]  o_late,
    output wire        o_late_any,
    output wire        o_late_wait,
    output wire        o_late_all,
    output wire        o_late_bad,
    output wire [1:0]  o_extra,
    output wire [15:0] o_now_ext1,
    output wire [15:0] o_now_ext2,
    output wire [15:0] o_now_ext3,
    output wire [15:0] o_now_ext4,
    input  wire        i_bus_done,
    input  wire        i_bus_err,
    input  wire [15:0] i_bus_rdat,
    output wire        o_busy,
    output wire        o_valid,
    output wire        o_opcode_valid,
    output wire        o_err,
    output wire [15:0] o_opcode,
    output wire [15:0] o_ext1,
    output wire [15:0] o_ext2,
    output wire [15:0] o_ext3,
    output wire [15:0] o_ext4,
    output wire [2:0]  o_instruction_words,
    output wire [31:0] o_next_pc,
    output wire        o_length_illegal
);

    wire [2:0] w_ext_words;
    wire [2:0] w_length_words;
    wire       w_length_illegal;
    wire       w_fetch_valid;
    wire       w_fetch_err;
    wire [15:0] w_fetch_opcode;
    wire [15:0] w_fetch_ext1;
    wire [15:0] w_fetch_ext2;
    wire [15:0] w_fetch_ext3;
    wire [15:0] w_fetch_ext4;
    wire [2:0]  w_fetch_instruction_words;
    wire [31:0] w_fetch_next_pc;

    // Pre-commit peek decode of the just-fetched raw opcode word. w_fetch_opcode is a
    // registered output of u_fetch (valid the same cycle o_opcode_valid pulses), so this
    // combinational decode is ready in time to drive control_length's i_ext_words_valid
    // handshake with the fetch sequencer on that same cycle.
    wire [2:0] w_peek_ea_mode;
    wire [2:0] w_peek_ea_reg;
    wire       w_peek_is_bra;
    wire       w_peek_is_bsr;
    wire       w_peek_is_bcc;
    wire       w_peek_is_dbcc;
    wire       w_peek_is_jmp;
    wire       w_peek_is_jsr;
    wire       w_peek_is_lea;
    wire [1:0] w_peek_ea_ext_words;
    wire       w_peek_branch_illegal;
    wire       w_peek_is_btst;
    wire       w_peek_is_bchg;
    wire       w_peek_is_bclr;
    wire       w_peek_is_bset;
    wire       w_peek_bit_dynamic;
    wire       w_peek_is_static_bitop;
    wire       w_peek_is_chk;
    wire       w_peek_is_ori_sr;
    wire       w_peek_is_andi_sr;
    wire       w_peek_is_eori_sr;
    wire       w_peek_is_move;
    wire       w_peek_is_movea;
    wire [1:0] w_peek_move_size;
    wire [2:0] w_peek_move_dst_mode;
    wire [2:0] w_peek_move_dst_reg;
    wire       w_peek_is_add, w_peek_is_sub, w_peek_is_and, w_peek_is_or, w_peek_is_cmp,
               w_peek_is_eor, w_peek_is_adda, w_peek_is_suba, w_peek_is_cmpa,
               w_peek_is_addq, w_peek_is_subq, w_peek_is_neg, w_peek_is_negx,
               w_peek_is_not, w_peek_is_clr, w_peek_is_tst,
               w_peek_is_addi, w_peek_is_subi, w_peek_is_andi, w_peek_is_ori,
               w_peek_is_eori, w_peek_is_cmpi,
               w_peek_is_ori_ccr, w_peek_is_andi_ccr, w_peek_is_eori_ccr;
    wire       w_peek_is_ea_alu;
    wire       w_peek_shift_mem, w_peek_is_as, w_peek_is_ls, w_peek_is_rox, w_peek_is_ro;
    wire       w_peek_is_move_from_sr, w_peek_is_move_to_ccr, w_peek_is_move_to_sr,
               w_peek_is_scc, w_peek_is_tas;
    wire       w_peek_is_pea, w_peek_is_link, w_peek_is_movem;
    wire       w_peek_is_mulu, w_peek_is_muls, w_peek_is_divu, w_peek_is_divs;
    wire       w_peek_is_nbcd;
    wire       w_peek_is_stop;
    wire       w_peek_illegal, w_peek_is_illegal_instr;
    wire       w_priv, w_trap1;                 // Privilege violation; no words but the opcode are read
    wire [1:0] w_late;                          // Words that come after the instruction is delivered
    wire [2:0] w_before;
    wire [2:0] w_ext_count;                     // Extension words to read
    wire       w_peek_is_movep;
    wire       w_peek_is_ea_imm;
    wire [1:0] w_peek_ea_size;

    // Both peek instances leave the outputs the length count doesn't need open.
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000_decoder u_peek_decoder (
        .i_opcode      ( w_fetch_opcode      ),
        .o_ea_mode     ( w_peek_ea_mode      ),
        .o_ea_reg      ( w_peek_ea_reg       ),
        .o_is_bra      ( w_peek_is_bra       ),
        .o_is_bsr      ( w_peek_is_bsr       ),
        .o_is_bcc      ( w_peek_is_bcc       ),
        .o_is_dbcc     ( w_peek_is_dbcc      ),
        .o_is_jmp      ( w_peek_is_jmp       ),
        .o_is_jsr      ( w_peek_is_jsr       ),
        .o_is_lea      ( w_peek_is_lea       ),
        .o_is_btst     ( w_peek_is_btst      ),
        .o_is_bchg     ( w_peek_is_bchg      ),
        .o_is_bclr     ( w_peek_is_bclr      ),
        .o_is_bset     ( w_peek_is_bset      ),
        .o_bit_dynamic ( w_peek_bit_dynamic  ),
        .o_is_chk      ( w_peek_is_chk       ),
        .o_is_ori_sr   ( w_peek_is_ori_sr    ),
        .o_is_andi_sr  ( w_peek_is_andi_sr   ),
        .o_is_eori_sr  ( w_peek_is_eori_sr   ),
        .o_is_move        ( w_peek_is_move       ),
        .o_is_movea       ( w_peek_is_movea      ),
        .o_move_size      ( w_peek_move_size     ),
        .o_move_dest_mode ( w_peek_move_dst_mode ),
        .o_move_dest_reg  ( w_peek_move_dst_reg  ),
        .o_is_add      ( w_peek_is_add       ),
        .o_is_sub      ( w_peek_is_sub       ),
        .o_is_and      ( w_peek_is_and       ),
        .o_is_or       ( w_peek_is_or        ),
        .o_is_cmp      ( w_peek_is_cmp       ),
        .o_is_eor      ( w_peek_is_eor       ),
        .o_is_adda     ( w_peek_is_adda      ),
        .o_is_suba     ( w_peek_is_suba      ),
        .o_is_cmpa     ( w_peek_is_cmpa      ),
        .o_is_addq     ( w_peek_is_addq      ),
        .o_is_subq     ( w_peek_is_subq      ),
        .o_is_neg      ( w_peek_is_neg       ),
        .o_is_negx     ( w_peek_is_negx      ),
        .o_is_not      ( w_peek_is_not       ),
        .o_is_clr      ( w_peek_is_clr       ),
        .o_is_tst      ( w_peek_is_tst       ),
        .o_is_addi     ( w_peek_is_addi      ),
        .o_is_subi     ( w_peek_is_subi      ),
        .o_is_andi     ( w_peek_is_andi      ),
        .o_is_ori      ( w_peek_is_ori       ),
        .o_is_eori     ( w_peek_is_eori      ),
        .o_is_cmpi     ( w_peek_is_cmpi      ),
        .o_is_ori_ccr  ( w_peek_is_ori_ccr   ),
        .o_is_andi_ccr ( w_peek_is_andi_ccr  ),
        .o_is_eori_ccr ( w_peek_is_eori_ccr  ),
        .o_shift_mem   ( w_peek_shift_mem    ),
        .o_is_as       ( w_peek_is_as        ),
        .o_is_ls       ( w_peek_is_ls        ),
        .o_is_rox      ( w_peek_is_rox       ),
        .o_is_ro       ( w_peek_is_ro        ),
        .o_is_move_from_sr ( w_peek_is_move_from_sr ),
        .o_is_move_to_ccr  ( w_peek_is_move_to_ccr  ),
        .o_is_move_to_sr   ( w_peek_is_move_to_sr   ),
        .o_is_scc          ( w_peek_is_scc          ),
        .o_is_tas          ( w_peek_is_tas          ),
        .o_is_pea          ( w_peek_is_pea          ),
        .o_is_link         ( w_peek_is_link         ),
        .o_is_movem        ( w_peek_is_movem        ),
        .o_is_mulu         ( w_peek_is_mulu         ),
        .o_is_muls         ( w_peek_is_muls         ),
        .o_is_divu         ( w_peek_is_divu         ),
        .o_is_divs         ( w_peek_is_divs         ),
        .o_is_nbcd         ( w_peek_is_nbcd         ),
        .o_is_stop         ( w_peek_is_stop         ),
        .o_is_movep        ( w_peek_is_movep        ),
        // Not needed to count extension words:
        .o_line             ( ),
        .o_reg9             ( ),
        .o_opmode           ( ),
        .o_cond             ( ),
        .o_disp8            ( ),
        .o_is_sbcd          ( ),
        .o_is_subx          ( ),
        .o_is_addx          ( ),
        .o_is_abcd          ( ),
        .o_is_exg_dd        ( ),
        .o_is_exg_aa        ( ),
        .o_is_exg_da        ( ),
        .o_is_cmpm          ( ),
        .o_shift_ir         ( ),
        .o_is_illegal_instr ( w_peek_is_illegal_instr ),
        .o_is_swap          ( ),
        .o_is_ext           ( ),
        .o_is_extb          ( ),
        .o_is_trap          ( ),
        .o_is_unlk          ( ),
        .o_is_move_usp      ( ),
        .o_is_reset         ( ),
        .o_is_nop           ( ),
        .o_is_rte           ( ),
        .o_is_rts           ( ),
        .o_is_trapv         ( ),
        .o_is_rtr           ( ),
        .o_is_moveq         ( ),
        .o_moveq_data       ( ),
        .o_illegal          ( w_peek_illegal    )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    mot_68000_bus_schedule u_schedule (
        .i_opcode  ( w_fetch_opcode ),
        .i_illegal ( w_peek_illegal || w_peek_is_illegal_instr ),
        .i_sr_s    ( i_sr_s         ),
        .o_g1      ( o_g1           ),
        .o_n1      ( o_n1           ),
        .o_g2      ( o_g2           ),
        .o_n2      ( o_n2           ),
        .o_hold    ( o_hold         ),
        .o_multi   ( o_multi        ),
        .o_div     ( o_div          ),
        .o_flush   ( o_flush        ),
        .o_late    ( w_late         ),
        .o_priv    ( w_priv         )
    );
    assign o_late      = (READ_AHEAD != 0) ? w_late : 2'd0;
    // Words read before it is delivered, beyond the two the 68000 starts it with
    assign w_before    = w_ext_count - {1'b0, o_late};
    assign o_extra     = (o_op_v && (w_before > 3'd1)) ? 2'(w_before - 3'd1) : 2'd0;
    assign o_now_ext1  = w_fetch_ext1;          // The words as they come in, not held with the instruction
    assign o_now_ext2  = w_fetch_ext2;
    assign o_now_ext3  = w_fetch_ext3;
    assign o_now_ext4  = w_fetch_ext4;
    assign w_trap1     = w_priv || w_peek_illegal || w_peek_is_illegal_instr;
    assign w_ext_count = w_trap1 ? 3'd0 : w_ext_words;
    assign o_op        = w_fetch_opcode;

    // ALU family / immediates: the EA is opcode[5:0], sized by opcode[7:6] -- except
    // ADDA/SUBA/CMPA (opcode[7:6] = 11), which are word or long by opcode[8].
    assign w_peek_is_ea_alu = w_peek_is_add || w_peek_is_sub || w_peek_is_and || w_peek_is_or ||
                              w_peek_is_cmp || w_peek_is_eor || w_peek_is_adda || w_peek_is_suba ||
                              w_peek_is_cmpa || w_peek_is_addq || w_peek_is_subq || w_peek_is_neg ||
                              w_peek_is_negx || w_peek_is_not || w_peek_is_clr || w_peek_is_tst;
    assign w_peek_is_ea_imm = w_peek_is_addi || w_peek_is_subi || w_peek_is_andi || w_peek_is_ori ||
                              w_peek_is_eori || w_peek_is_cmpi;
    assign w_peek_ea_size   = (w_fetch_opcode[7:6] == 2'b11) ? (w_fetch_opcode[8] ? 2'b10 : 2'b01)
                                                             : w_fetch_opcode[7:6];

    // The static (non-dynamic) bit-number form of BTST/BCHG/BCLR/BSET reads its bit
    // number from an extension word that has nothing to do with the EA -- the
    // destination is always Dn (ea_mode 000), which the EA unit itself reports as
    // needing zero extension words.
    assign w_peek_is_static_bitop = (w_peek_is_btst || w_peek_is_bchg ||
                                     w_peek_is_bclr || w_peek_is_bset) &&
                                    !w_peek_bit_dynamic;

    // Only the extension-word count is needed here; the base 68000 has no
    // variable-length extension format, so this needs mode/register alone.
    wire [31:0] w_peek_zero_d [0:7];
    wire [31:0] w_peek_zero_a [0:6];
    // Element by element: Icarus 11 rejects an assignment pattern, and XST 14.7 the
    // localparam sv2v puts in a generate loop.
    assign w_peek_zero_d[0] = 32'd0;
    assign w_peek_zero_d[1] = 32'd0;
    assign w_peek_zero_d[2] = 32'd0;
    assign w_peek_zero_d[3] = 32'd0;
    assign w_peek_zero_d[4] = 32'd0;
    assign w_peek_zero_d[5] = 32'd0;
    assign w_peek_zero_d[6] = 32'd0;
    assign w_peek_zero_d[7] = 32'd0;
    assign w_peek_zero_a[0] = 32'd0;
    assign w_peek_zero_a[1] = 32'd0;
    assign w_peek_zero_a[2] = 32'd0;
    assign w_peek_zero_a[3] = 32'd0;
    assign w_peek_zero_a[4] = 32'd0;
    assign w_peek_zero_a[5] = 32'd0;
    assign w_peek_zero_a[6] = 32'd0;

    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000_ea_unit #(.D(32)) u_peek_ea (
        .i_ea_mode        ( w_peek_ea_mode       ),
        .i_ea_reg         ( w_peek_ea_reg        ),
        .i_size           ( 2'b10                ),
        .i_reg_d          ( w_peek_zero_d        ), // The count needs mode/register only
        .i_reg_a          ( w_peek_zero_a        ),
        .i_a7             ( 32'd0                ),
        .i_pc             ( 32'd0                ),
        .i_ext1           ( 16'd0                ),
        .i_ext2           ( 16'd0                ),
        .o_is_dn_direct   (                      ),
        .o_is_an_direct   (                      ),
        .o_is_memory      (                      ),
        .o_is_immediate   (                      ),
        .o_ea             (                      ),
        .o_predec         (                      ),
        .o_postinc        (                      ),
        .o_adjust         (                      ),
        .o_num_ext_words  ( w_peek_ea_ext_words  ),
        .o_illegal        (                      )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    // A 0xFF displacement byte is the 68020's 32-bit form; on the 68000 it is -1, a
    // one-word branch like any other byte displacement.
    assign w_peek_branch_illegal = 1'b0;

    mot_68000_control_length_unit u_control_length (
        .i_opcode            ( w_fetch_opcode        ),
        .i_is_bra            ( w_peek_is_bra         ),
        .i_is_bsr            ( w_peek_is_bsr         ),
        .i_is_bcc            ( w_peek_is_bcc         ),
        .i_is_dbcc           ( w_peek_is_dbcc        ),
        .i_is_jmp            ( w_peek_is_jmp         ),
        .i_is_jsr            ( w_peek_is_jsr         ),
        .i_is_lea            ( w_peek_is_lea         ),
        .i_is_static_bitop   ( w_peek_is_static_bitop ),
        .i_is_chk            ( w_peek_is_chk         ),
        .i_is_imm_sr         ( w_peek_is_ori_sr || w_peek_is_andi_sr || w_peek_is_eori_sr ||
                               w_peek_is_ori_ccr || w_peek_is_andi_ccr || w_peek_is_eori_ccr ||
                               w_peek_is_stop ),
        .i_is_ea_alu         ( w_peek_is_ea_alu      ),
        .i_is_ea_imm         ( w_peek_is_ea_imm      ),
        .i_ea_size           ( w_peek_ea_size        ),
        .i_is_dyn_bitop      ( (w_peek_is_btst || w_peek_is_bchg || w_peek_is_bclr || w_peek_is_bset) &&
                               w_peek_bit_dynamic ),
        .i_is_shift_mem      ( w_peek_shift_mem && (w_peek_is_as || w_peek_is_ls ||
                                                    w_peek_is_rox || w_peek_is_ro) ),
        .i_is_ea_word        ( w_peek_is_move_from_sr || w_peek_is_move_to_ccr ||
                               w_peek_is_move_to_sr || w_peek_is_mulu || w_peek_is_muls ||
                               w_peek_is_divu || w_peek_is_divs ),
        .i_is_ea_byte        ( w_peek_is_scc || w_peek_is_tas || w_peek_is_nbcd ),
        .i_is_pea            ( w_peek_is_pea         ),
        .i_is_link           ( w_peek_is_link        ),
        .i_is_movem          ( w_peek_is_movem       ),
        .i_is_movep          ( w_peek_is_movep       ),
        .i_is_move           ( w_peek_is_move || w_peek_is_movea ),
        .i_move_size         ( w_peek_move_size      ),
        .i_move_dst_mode     ( w_peek_move_dst_mode  ),
        .i_move_dst_reg      ( w_peek_move_dst_reg   ),
        .i_branch_illegal    ( w_peek_branch_illegal ),
        .i_ea_ext_words      ( w_peek_ea_ext_words   ),
        .o_ext_words         ( w_ext_words           ),
        .o_instruction_words ( w_length_words        ),
        .o_illegal           ( w_length_illegal       )
    );

    mot_68000_fetch_sequencer u_fetch (
        .i_clk               ( i_clk              ),
        .i_rst_n             ( i_rst_n            ),
        .i_ce                ( i_ce               ),
        .i_start             ( i_start            ),
        .i_pc                ( i_pc               ),
        .i_ext_words         ( w_ext_count        ),
        .i_ext_words_valid   ( o_opcode_valid     ),
        .i_late              ( o_late             ),
        .o_late_any          ( o_late_any         ),
        .o_late_wait         ( o_late_wait        ),
        .o_all               ( o_late_all         ),
        .o_late_bad          ( o_late_bad         ),
        .o_bus_req           ( o_bus_req           ),
        .o_bus_adr          ( o_bus_adr          ),
        .o_cancel            ( o_cancel            ),
        .i_bus_done          ( i_bus_done          ),
        .i_bus_err         ( i_bus_err         ),
        .i_bus_rdat         ( i_bus_rdat         ),
        .o_busy              ( o_busy              ),
        .o_valid             ( w_fetch_valid       ),
        .o_opcode_valid      ( o_opcode_valid      ),
        .o_err             ( w_fetch_err       ),
        .o_opcode            ( w_fetch_opcode      ),
        .o_ext1              ( w_fetch_ext1        ),
        .o_ext2              ( w_fetch_ext2        ),
        .o_ext3              ( w_fetch_ext3        ),
        .o_ext4              ( w_fetch_ext4        ),
        .o_instruction_words ( w_fetch_instruction_words ),
        .o_next_pc           ( w_fetch_next_pc     )
    );

    assign o_length_illegal = w_length_illegal;

    // An assembled prefix (or its bus error) waits here until armed and the gate opens.
    logic        r_asm_v, r_arm, r_rdy, r_rdy_err;
    logic [31:0] r_asm_pc;
    logic        w_have, w_have_err, w_deliver;

    assign o_asm_v     = r_asm_v;
    assign o_asm_pc    = r_asm_pc;
    assign w_have      = w_fetch_valid || r_rdy;

    // The opcode of the instruction being assembled, or last assembled, is known: held from
    // its arrival to the next start.
    logic r_op_seen;
    always_ff @(posedge i_clk or negedge i_rst_n) begin : OPCODE_SEEN
        if (!i_rst_n)               r_op_seen <= 1'b0;
        else if (i_ce) begin
            if (i_start)           r_op_seen <= 1'b0;
            else if (o_opcode_valid)    r_op_seen <= 1'b1;
        end
    end : OPCODE_SEEN
    assign o_end_adr   = r_asm_pc[23:0] + {20'd0, w_ext_count + 3'd1, 1'b0};
    assign o_op_v      = r_op_seen || o_opcode_valid;
    assign w_have_err  = w_fetch_err || r_rdy_err;
    assign w_deliver   = (w_have || w_have_err) && (r_arm || i_arm) && i_gate && !i_start;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : DELIVERY
        if (!i_rst_n) begin
            r_asm_v   <= 1'b0;
            r_arm     <= 1'b0;
            r_rdy     <= 1'b0;
            r_rdy_err <= 1'b0;
            r_asm_pc  <= 32'd0;
        end else if (i_ce) begin
            if (i_start) begin
                r_asm_v   <= 1'b1;
                r_arm     <= i_start_arm;
                r_rdy     <= 1'b0;
                r_rdy_err <= 1'b0;
                r_asm_pc  <= i_pc;
            end else begin
                if (i_arm)         r_arm     <= 1'b1;
                if (w_fetch_valid) r_rdy     <= 1'b1;
                if (w_fetch_err)   r_rdy_err <= 1'b1;
                if (w_deliver) begin
                    r_asm_v   <= 1'b0;
                    r_arm     <= 1'b0;
                    r_rdy     <= 1'b0;
                    r_rdy_err <= 1'b0;
                end
            end
        end
    end : DELIVERY

    mot_68000_instruction_prefix u_prefix (
        .i_clk               ( i_clk                    ),
        .i_rst_n             ( i_rst_n                  ),
        .i_ce                ( i_ce                     ),
        .i_valid             ( w_deliver && w_have      ),
        .i_err             ( w_deliver && w_have_err   ),
        .i_opcode            ( w_fetch_opcode            ),
        .i_ext1              ( w_fetch_ext1              ),
        .i_ext2              ( w_fetch_ext2              ),
        .i_ext3              ( w_fetch_ext3              ),
        .i_ext4              ( w_fetch_ext4              ),
        .i_instruction_words ( w_fetch_instruction_words ),
        .i_next_pc           ( w_fetch_next_pc           ),
        .o_valid             ( o_valid                   ),
        .o_err             ( o_err                   ),
        .o_opcode            ( o_opcode                  ),
        .o_ext1              ( o_ext1                    ),
        .o_ext2              ( o_ext2                    ),
        .o_ext3              ( o_ext3                    ),
        .o_ext4              ( o_ext4                    ),
        .o_instruction_words ( o_instruction_words       ),
        .o_next_pc           ( o_next_pc                 )
    );

    // Unread: the instruction length in words (the extension-word count is used).
    logic w_unused;
    assign w_unused = &{1'b0, w_length_words};

endmodule : mot_68000_fetch_controller
`default_nettype wire
