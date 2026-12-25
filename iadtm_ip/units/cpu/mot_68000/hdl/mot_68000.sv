//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000.sv
//  Module:      mot_68000
//  Description:
//      Top-level for the Motorola 68000, a 16/32-bit CISC microprocessor: 32-bit data
//      and address registers with a 16-bit external data bus and a 24-bit (16 MB)
//      address space exposed as word-address lines A1-A23 plus the /UDS and /LDS byte
//      strobes. The external interface defines the asynchronous bus handshake (/AS,
//      R/W, /UDS, /LDS, /DTACK), the FC0-FC2 function codes, the /IPL0-2 interrupt
//      inputs, the /BR/BG/BGACK arbitration group, the /BERR + /HALT exception pins,
//      and the M6800 synchronous peripheral bus (E, /VMA, /VPA). Clocking (Gate 9):
//      i_clk runs at twice the CPU clock, one period per bus state (S0-S7); o_clk is
//      the derived CPU clock. i_ce is a clock enable: the core changes state only on
//      i_clk edges where it is high, so a bus state is one enabled clock and a faster
//      system clock can carry the CPU (the Mega Drive raises it twice every 7 master
//      clocks, 3 and 4 apart). Tie it high to run a bus state per clock. Every
//      register in the core loads only when i_ce is high, so register-to-register
//      paths may take a multicycle constraint as long as the gap between enables.
//      Inputs are sampled on enabled edges only. The core has no tri-state outputs apart from the data
//      bus and /HALT: o_bus_oe_n goes high whenever the address, FC, /AS, /UDS, /LDS
//      and R/W outputs must float (bus granted to another master, a /BERR+/HALT rerun
//      wait, halted by /HALT, or halted by a double bus fault), and the pads or board
//      wrapper tri-state them. /HALT needs an external pull-up, as on the chip. The
//      chip's bidirectional /RESET is split in two: i_rst_n resets the core, and
//      o_rst_n goes low for 124 CPU clocks while the RESET instruction resets external
//      devices; the pads drive /RESET open-drain from it, and o_rst_n must not reach
//      i_rst_n (the RESET instruction doesn't reset the processor). Gate 1
//      adds the architectural state: the D0-D7/A0-A6 register file with banked
//      USP/SSP, the 32-bit PC, and the SR/CCR. Gate 2 adds the instruction register
//      and decode front end (the full opcode map is now decoded or flagged illegal).
//      Gate 3 adds the effective-address unit, computing the memory address (or
//      classifying the operand as register-direct/immediate) for all 14 addressing
//      modes; its extension-word inputs still come from the compatibility fetch
//      inputs pending top-level fetch-controller migration. The microsequencer that
//      will drive fetch and register write strobes is added incrementally by later gates.
//
//  Date:        2026-07-21
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 24,                   // Address space width in bits (16 MB)
    parameter integer D = 16,                   // External data bus width in bits
    parameter integer READ_AHEAD = 1,           // 0: no instruction read-ahead (a bench that writes each
                                                // instruction into memory just ahead of the fetch)
    parameter integer HALT_INPUT = 1            // 1: /HALT is read from t_halt_n (another device may halt
                                                // the CPU). 0: only the CPU's own double fault halts it, for
                                                // an FPGA system where nothing else drives /HALT: Vivado
                                                // builds an internal pulled-up (tri1) net as a constant 0
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] System clock
    input  wire          i_rst_n,                // [/RESET] Active-low reset (bidir on chip)
    input  wire          i_ce,                   // [CE] Clock enable: state changes only when high
    output logic         o_rst_n,               // [/RESET] Driven low by the RESET instruction
    //------------------------------------------//---------------------------------------
    // Asynchronous bus control                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_as_n,                // [/AS] Address strobe (active-low)
    output logic         o_rd_wr_n,             // [R/W] Read (1) / write (0)
    output logic         o_uds_n,               // [/UDS] Upper data strobe (D8-D15)
    output logic         o_lds_n,               // [/LDS] Lower data strobe (D0-D7)
    input  wire          i_dtack_n,             // [/DTACK] Data transfer acknowledge
    //------------------------------------------//---------------------------------------
    // Address and data bus                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:1] o_adr,                 // [A1-A23] Word address (byte via UDS/LDS)
    inout  wire  [D-1:0] t_dat,                 // [D0-D15] Bidirectional data bus
    //------------------------------------------//---------------------------------------
    // Processor status                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [  2:0] o_fc,                  // [FC0-FC2] Function code (address space)
    //------------------------------------------//---------------------------------------
    // Interrupt control                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  2:0] i_ipl_n,               // [/IPL0-2] Interrupt priority level
    //------------------------------------------//---------------------------------------
    // System control                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_berr_n,              // [/BERR] Bus error
    inout  wire          t_halt_n,              // [/HALT] Halt (bidir; out on 2x bus fault)
    //------------------------------------------//---------------------------------------
    // Bus arbitration                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_br_n,                // [/BR] Bus request
    output logic         o_bg_n,                // [/BG] Bus grant
    input  wire          i_bgack_n,             // [/BGACK] Bus grant acknowledge
    //------------------------------------------//---------------------------------------
    // M6800 synchronous peripheral bus         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_e,                   // [E] Enable (6800 clock, CLK/10)
    output logic         o_vma_n,               // [/VMA] Valid memory address
    input  wire          i_vpa_n,               // [/VPA] Valid peripheral address
    //------------------------------------------//---------------------------------------
    // Implementation (no chip pin)             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_clk,                 // Derived CPU clock (i_clk / 2)
    output logic         o_bus_oe_n,            // High: float A, FC, /AS, /UDS, /LDS, R/W
    output logic         o_adr_oe_n,            // High: float A alone (also high with o_bus_oe_n)
    output logic         o_halted               // High: halted by a double bus fault (t_halt_n driven low)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic w_unused;                             // Sink for not-yet-consumed inputs (skeleton)
    logic        w_fetch_pulse;                 // Fetch-controller commit pulse (IR load)
    logic        r_retire;                      // Decode settled one cycle after commit
    logic        r_booted;                      // Deasserted for exactly one cycle post-reset
    // Bus-backed fetch controller (Gate 7 integration) -- replaces the old injected-fetch
    // contract. w_fc_* mirror mot_68000_fetch_controller's own output names.
    logic        w_fetch_start;                 // One-cycle i_start pulse to the fetch engine
    logic        w_fc_busy;
    logic        w_fc_opcode_valid;
    // Gate 14 prefetch queue (mot_68000_prefetch_queue): w_fcraw_* are fetch_controller's
    // own raw commit outputs (its push side); w_fc_* below are the queue's head outputs,
    // what the rest of this file actually reads -- same names/semantics as the old direct
    // wiring, just routed through the queue so a later gate can let fetch run ahead.
    logic        w_fcraw_valid;
    logic        w_fcraw_err;
    logic [15:0] w_fcraw_opcode;
    logic [15:0] w_fcraw_ext1;
    logic [15:0] w_fcraw_ext2;
    logic [15:0] w_fcraw_ext3;
    logic [15:0] w_fcraw_ext4;
    logic [ 2:0] w_fcraw_instruction_words;
    logic [31:0] w_fcraw_next_pc;
    logic        w_fcraw_length_illegal;
    logic        w_pfq_pop;                     // Advance the queue
    logic        w_pfq_full;
    logic        w_pfq_flush;                   // Discard queued entries
    logic        w_fc_valid;
    logic        w_fc_err;
    logic [15:0] w_fc_opcode;
    logic [15:0] w_fc_ext1;
    logic [15:0] w_fc_ext2;
    logic [15:0] w_fc_ext3;
    logic [15:0] w_fc_ext4;
    // MOVE/MOVEA memory and immediate forms: operand unit, destination EA, sequencer
    logic        w_mv;                          // MOVE or MOVEA
    logic        w_mv_dst_reg;                  // Destination is Dn (MOVE) or An (MOVEA)
    logic        w_mv_illegal;                  // Source or destination EA not allowed
    logic        w_mv_ok;                       // Legal MOVE/MOVEA
    logic        w_mv_seq;                      // Needs bus cycles (a memory operand)
    logic [31:0] w_imm_val;                     // #<data> (first extension words), sized by w_ea_size
    logic [31:0] w_mv_src_now;                  // Register or immediate source value
    logic [31:0] w_mv_value;                    // The value being moved, whatever its source
    logic        w_src_misaligned;              // Word/long EA operand at an odd address
    logic        w_mv_dst_misaligned;           // Word/long destination at an odd address
    typedef enum logic [3:0] {X_IDLE, X_SRC, X_DST, X_MM, X_MD, X_SRC2, X_RST, X_MP, X_LATE, X_DB} xs_t;
    xs_t         r_xs;                          // Execute sequencer: reading source / writing destination
    logic [31:0] r_xdata;                       // Value being written
    logic        r_xs_trace;                    // The sequenced instruction began with T=1
    logic        w_xs_start;                    // Retire of a sequenced MOVE
    logic        w_xs_rd_start;                 // Start the source read
    logic        w_xs_wr_start;                 // Start the destination write
    logic        w_xs_rd_done;                  // Source read completed
    logic        w_xs_wr_done;                  // Destination write completed
    logic        w_xs_done;                     // Sequenced instruction finished
    logic        w_opaddr_err;                  // Operand address error (odd word/long)
    logic        w_opaddr_rd;                   // ...on the source read (else the write)
    logic [31:0] w_opaddr_adr;                  // ...its address
    logic        w_opu_bus_req, w_opu_bus_wr, w_opu_bus_byte, w_opu_bus_program;
    logic [23:0] w_opu_bus_adr;
    logic [15:0] w_opu_bus_wdat;
    logic        w_opu_busy, w_opu_done, w_opu_err;
    logic [31:0] w_opu_rdat;
    logic        w_data_req;                    // Stack or operand unit bus request
    logic        w_data_wr;
    logic [23:0] w_data_adr;
    logic [15:0] w_data_wdat;
    logic [ 2:0] w_data_fc;
    logic        w_data_byte;
    logic        w_data_rmw;                    // TAS's read: its write is in the same bus cycle
    logic [15:0] w_dst_ext1, w_dst_ext2;        // Destination EA's extension words
    logic        w_dst_ea_is_memory;
    logic [31:0] w_dst_ea_adr;
    logic        w_dst_ea_predec, w_dst_ea_postinc;
    logic [31:0] w_dst_ea_adjust;
    logic        w_dst_ea_illegal;
    logic [ 1:0] w_dst_ea_num_ext_words;         // MOVE destination's extension words
    logic [31:0] w_ea_pc_base;                   // PC-relative base: the EA's own extension word
    // ALU family with any EA (memory-operand slice 2)
    logic [ 1:0] w_ea_size;                     // Operand size for the EA field (opcode[5:0])
    logic [15:0] w_ea_ext1, w_ea_ext2;          // That EA's extension words (after any #<data>)
    logic        w_ae_r;                        // ADD/SUB/AND/OR/CMP <ea>,Dn
    logic        w_ae_a;                        // ADDA/SUBA/CMPA <ea>,An
    logic        w_ae_mdn;                      // ADD/SUB/AND/OR/EOR Dn,<ea>
    logic        w_ae_imm;                      // ADDI/SUBI/ANDI/ORI/EORI/CMPI #<data>,<ea>
    logic        w_ae_q;                        // ADDQ/SUBQ #<data>,<ea>
    logic        w_ae_un;                       // NEG/NEGX/NOT/CLR <ea>
    logic        w_ae_tst;                      // TST <ea>
    logic        w_ae;                          // Any of the above
    logic        w_ae_cmp;                      // Flags only: CMP/CMPA/CMPI/TST
    logic        w_ae_illegal;                  // EA not allowed for the instruction
    logic        w_ae_ok;                       // Legal
    logic        w_ae_old;                      // Handled by the register-direct paths
    logic        w_ae_now;                      // Execute at retire (register/immediate EA)
    logic        w_ae_seq;                      // Memory EA: through the execute sequencer
    logic        w_ae_wb;                       // Memory EA written back (read-modify-write)
    logic        w_ae_exec;                     // ALU result valid this cycle
    logic        w_ae_wr_reg;                   // ...and written to a register
    logic        w_ae_flags;                    // ...and sets the CCR
    logic [31:0] w_ae_ea_val;                   // The EA operand: register, #<data>, or memory
    logic [31:0] w_ae_ea_sx;                    // Same, word sign-extended (ADDA/SUBA/CMPA.W)
    logic [31:0] r_xadr;                        // Read address, reused by a read-modify-write
    // Memory shifts and bit operations (memory-operand slice 3)
    logic        w_sm;                          // ASx/LSx/ROx/ROXx <ea>: word, by one
    logic        w_bo;                          // BTST/BCHG/BCLR/BSET on a non-Dn EA: byte
    logic        w_bo_static;                   // ...with the bit number in an extension word
    logic        w_sb;                          // Either
    logic        w_sb_illegal;
    logic        w_sb_ok;
    logic        w_sb_now;                      // BTST Dn,#<data>: at retire
    logic        w_sb_seq;                      // Memory EA: through the execute sequencer
    logic        w_sb_wb;                       // ...written back (all but BTST)
    logic        w_sb_exec;                     // Result valid this cycle
    logic [31:0] w_sb_val;                      // The operand: #<data> or the value read
    // MOVE to/from SR/CCR, Scc and TAS with a memory or #<data> EA (slice 4)
    logic        w_sx_mfsr, w_sx_mtccr, w_sx_mtsr, w_sx_scc, w_sx_tas;
    logic        w_sx;                          // Any of them on a non-Dn EA
    logic        w_sx_wr;                       // Writes its EA (MOVE from SR, Scc, TAS)
    logic        w_sx_illegal;
    logic        w_sx_ok;
    logic        w_sx_now;                      // MOVE #<data>,SR/CCR: at retire
    logic        w_sx_seq;                      // Memory EA: through the execute sequencer
    logic        w_sx_wb;                       // ...written back
    logic        w_sx_exec;                     // Operand available this cycle
    logic [31:0] w_sx_val;                      // The operand: #<data> or the value read
    logic [31:0] w_sx_wdat;                     // Value written back
    // PEA, LINK, UNLK, MOVEM (slice 5)
    logic        w_xs_gen;                      // Retire of a single-operand sequenced form
    logic        w_pe_ok, w_pe_illegal;         // PEA with a control EA
    logic [31:0] w_sp_new;                      // SP - 4 (PEA/LINK push address)
    logic [31:0] w_lk_val;                      // Value LINK pushes (An; A7 before the decrement)
    logic        w_stk_push;                    // PEA/LINK retire
    logic        w_stk_wr_start;                // ...push write started
    logic        w_ul_pop;                      // UNLK retire
    logic        w_ul_rd_start;                 // ...pop read started
    logic        w_op_rd_start, w_op_wr_start;  // Any single read / write started
    logic        w_mm, w_mm_load, w_mm_illegal, w_mm_ok, w_mm_go;
    logic [ 1:0] w_mm_size;
    logic [15:0] w_mm_src;                      // Mask bits still to transfer
    logic [ 3:0] w_mm_bit;                      // Lowest of them
    logic        w_mm_more;                     // Another transfer after the one in flight
    logic        w_mm_first, w_mm_next, w_mm_xfer, w_mm_done, w_mm_wb;
    logic [31:0] w_mm_xadr;                     // Address of the transfer being started
    logic [31:0] w_mm_step;                     // 2 or 4
    logic [31:0] w_mm_regval;                   // Register the transfer being started stores
    logic [31:0] w_mm_ldval;                    // Value loaded (word sign-extended)
    logic [31:0] w_mm_an_final;                 // -(An)/(An)+ register after the transfers
    logic [15:0] r_mm_rem;
    logic        w_mm_xx;                       // The transfer starting is a load's extra read
    logic        r_mm_x;                        // ...and is running
    logic [31:0] r_mm_adr;                      // Next transfer's address
    logic [31:0] r_mm_last;                     // In-flight transfer's address
    logic [ 3:0] r_mm_cur;                      // In-flight transfer's register {is_a, num}
    // MULU/MULS/DIVU/DIVS (slice 6)
    logic        w_md, w_md_div, w_md_illegal, w_md_ok, w_md_seq;
    logic [15:0] w_md_src;                      // Source word: #<data>, Dn, or memory
    logic        w_md_ready;                    // Source known this cycle
    logic        w_md_zdiv;                     // Divide by zero: vector 5
    logic        w_md_start;
    logic        w_md_busy, w_md_done, w_md_ovf, w_md_n, w_md_z;
    logic [31:0] w_md_result;
    logic        w_md_fin;                      // Result valid (X_MD and the unit done)
    // MOVEP (d16,Ay) <-> Dx: one byte transfer per byte of Dx, at every other address
    logic        w_mp;                          // MOVEP
    logic        w_mp_store;                    // Dx to memory (opmode 11x), else memory to Dx
    logic [ 1:0] w_mp_top;                      // Byte index of the first transfer: 3 (.L) or 1 (.W)
    logic [31:0] w_mp_base;                     // Ay + d16
    logic        w_mp_go;                       // Retire: the first transfer starts
    logic        w_db_go;                       // Retire: an expired DBcc reads its destination
    logic        w_mp_fin;                      // A transfer completed (X_MP)
    logic        w_mp_done;                     // ...and it was the last one
    logic        w_mp_xfer;                     // A transfer starts
    logic [ 1:0] w_mp_idx;                      // ...its byte index in Dx (3 = bits 31:24)
    logic [31:0] w_mp_xadr;                     // ...its address
    logic [ 7:0] w_mp_wbyte;                    // ...and, storing, its byte of Dx
    logic        w_mp_wb;                       // Load: merge the byte just read into Dx
    logic [31:0] w_mp_ldval;                    // Dx with that byte merged in
    logic [ 1:0] r_mp_idx;                      // Next transfer's byte index
    logic [ 1:0] r_mp_cur;                      // In-flight transfer's byte index
    logic [31:0] r_mp_adr;                      // Next transfer's address
    // ADDX/SUBX/ABCD/SBCD -(Ay),-(Ax), CMPM (Ay)+,(Ax)+, and the BCD instructions (slice 7)
    logic        w_xy_addx, w_xy_subx, w_xy_abcd, w_xy_sbcd, w_xy_cmpm, w_xy, w_xy_bcd;
    logic [ 1:0] w_xy_size;
    logic [31:0] w_xy_stepy, w_xy_stepx;        // (An) step for Ay / Ax (A7 byte: 2)
    logic [31:0] w_xy_adr_y, w_xy_adr_x;        // Source / destination operand address
    logic        w_xy_go;                       // Retire
    logic        w_xy_rd1, w_xy_rd2;            // Source read / destination read started
    logic        w_xy_ae1, w_xy_ae2;            // ... or its address error (odd word/long address)
    logic        w_xy_exec;                     // Both operands in: compute
    logic        w_xy_wr_start;                 // Write-back started (all but CMPM)
    logic [31:0] r_xsrc;                        // Source operand (first read)
    logic        w_sx_nbcd;                     // NBCD <ea> on memory
    logic        w_bcd_rr;                      // ABCD/SBCD Dy,Dx at retire
    logic        w_nbcd_d;                      // NBCD Dn at retire
    logic        w_bcd_flags;                   // A BCD result this cycle
    logic [ 1:0] w_bcd_op;
    logic [ 7:0] w_bcd_dst, w_bcd_src, w_bcd_res;
    logic        w_bcd_c, w_bcd_v, w_bcd_n;
    logic        w_exec_imm_ccr;                // ANDI/ORI/EORI #<data>,CCR
    logic        w_dec_is_imm_ccr;
    logic [ 7:0] w_imm_ccr_wdat;
    logic [31:0] w_src_an_next;                 // Source An after its (An)+/-(An) step
    logic [31:0] w_dst_an_next;                 // Destination An after its step
    logic        w_src_an_step;                 // Apply w_src_an_next this cycle
    logic        w_dst_an_step;                 // Apply w_dst_an_next this cycle
    logic [ 2:0] w_fc_instruction_words;
    logic [31:0] w_fc_next_pc;
    logic        w_fc_length_illegal;
    logic        w_fetch_bus_req;
    logic [23:0] w_fetch_bus_adr;
    logic        w_fetch_bus_busy;
    logic        w_fetch_bus_done;
    logic        w_fetch_bus_err;
    logic [15:0] w_fetch_bus_rdat;
    logic        w_pf_bus_req;                  // Read-ahead unit's request to the arbiter
    logic        w_pf_rq_held;                  // ...and whether one is held (registered)
    logic [23:0] w_pf_bus_adr;
    logic [ 2:0] w_pf_bus_fc;
    logic        w_pf_grant;
    logic        w_pf_done, w_pf_err;           // The arbiter's completion of a read-ahead cycle
    logic [15:0] w_pf_rdat;
    logic        w_mv_wr_go;                    // MOVE's destination step
    logic        w_pf_stop;                     // No read-ahead at all (RESET, STOP)
    logic        w_rst_wait;                    // A bus cycle is running or pending: /RESET stays high
    logic        w_opu_last;                    // Operand unit: final cycle requested or running
    logic        w_fc_start, w_fc_start_arm, w_fc_arm, w_fc_gate;   // Fetch controller control
    logic [31:0] w_fc_pc;                       // ...and the PC it starts at
    logic        w_fc_cancel;                   // Fetch controller restarted: drop the pending word
    logic        w_fc_asm_v;                    // A prefix is being assembled or waits to be delivered
    logic        w_early_ok;                    // ...it raises nothing at retire that stops that
    logic        w_bnd_start;                   // A boundary that may take a trace or interrupt: fetch on
    logic        r_bsr_go;                      // BSR's last push has gone out: fetch its destination
    logic        w_fc_flush;                    // The fetch starting reads its words again
    // Bus schedule (Gate 14): the assembled instruction's, from the fetch controller
    logic        w_op_v;                        // Its opcode is known
    logic [15:0] w_op;                          // ...and this is it
    logic [23:0] w_sch_end;                     // The address after its last word
    logic signed [2:0] w_sch_g1, w_sch_g2;      // See mot_68000_bus_schedule
    logic [ 2:0] w_sch_n1;
    logic [ 1:0] w_sch_n2;
    logic        w_sch_hold, w_sch_multi, w_sch_div, w_sch_flush;
    logic [ 1:0] w_sch_late;
    logic [23:0] w_sch_lim;                     // Its first program limit
    // ...and the running one's
    logic [23:0] r_lim;                         // Program words are read below this address
    logic [23:0] r_np;                          // The next instruction's address
    logic signed [2:0] r_g2;
    logic [ 2:0] r_n1;                          // Data cycles still to go out at each gate
    logic [ 1:0] r_n2;
    logic        r_hold, r_multi, r_div, r_flush;
    logic        r_exc;                         // An exception is being taken: the limit stands
    logic        r_nxt;                         // The next instruction's assembly has started
    logic        r_free;                        // ...and the running one has ended
    logic        w_ret_go, w_ret_now, w_ret_s;  // A return has its destination
    logic [31:0] w_ret_pc;
    logic [ 2:0] r_fetch_fc;
    logic        w_trapv_taken;                 // TRAPV traps
    logic        w_sch_done;                    // All its data cycles have gone out
    logic [ 1:0] r_bsr_n;                       // BSR's pushes still to go out
    logic        r_bnd_flush, w_bnd_flush;      // The boundary's next words must be read again
    logic        w_data_grant;                  // A data cycle goes out
    logic        w_data_ok;                     // The program reads due before one have gone out
    logic        w_multi_last, r_multi_last;    // MOVEM, MOVEP: the last transfer
    logic        r_late;                        // MOVE from memory: its destination's words come after it
    logic        r_late_here;                   // ...they are all here
    logic        w_late_any, w_late_wait;       // One of them, the last one, is being waited for
    logic        w_late_all, w_late_bad;        // They are all here; one ended in /BERR
    logic        w_late_ok;                     // The last one arrives
    logic        w_late_err;                    // Take the bus error of one
    logic        w_late_hold;                   // ...and let no data cycle out until then
    logic        w_late_start;                  // Now the next instruction can be assembled
    logic        w_pf_done_now, w_pf_err_now;
    logic [15:0] w_now_ext1, w_now_ext2, w_now_ext3, w_now_ext4;
    logic [ 1:0] w_sch_extra;                   // Words the 68000 reads in the instruction's own time, read before it here
    logic        w_data_ending;                 // A data cycle will complete, two states from now
    logic        w_pf_data_ok;
    logic [31:0] w_fc_asm_pc;                   // ...started at this PC
    logic        w_early_start;                 // A sequenced instruction retires: assemble the next one now
    logic        w_arm_hit;                     // The assembly in progress is for the PC that follows
    logic        w_retire_redirect;             // Retire resolved a taken control transfer
    logic [31:0] w_retire_redirect_target;       // Its target address
    logic [31:0] w_next_fetch_pc;               // Resolved address for the next fetch/PC write
    logic [31:0] w_branch_base_pc;              // Address of the word after the opcode
    logic        w_exec_moveq;                  // Retire decoded MOVEQ at a fetch boundary
    logic        w_exec_swap;                   // Retire decoded SWAP at a fetch boundary
    logic        w_exec_addq_d;                 // Retire ADDQ #n,Dn at a fetch boundary
    logic        w_exec_subq_d;                 // Retire SUBQ #n,Dn at a fetch boundary
    logic        w_exec_addq_a;                 // Retire ADDQ #n,An at a fetch boundary
    logic        w_exec_subq_a;                 // Retire SUBQ #n,An at a fetch boundary
    logic        w_exec_alu_dn;                 // Retire ADD/SUB/AND/OR/CMP <Dn>,Dn
    logic        w_exec_eor_dn;                 // Retire EOR Dn,Dn at a fetch boundary
    logic        w_exec_alu_an;                 // Retire ADDA/SUBA/CMPA <Rn>,An
    logic        w_exec_addx_d;                 // Retire ADDX Dy,Dx at a fetch boundary
    logic        w_exec_subx_d;                 // Retire SUBX Dy,Dx at a fetch boundary
    logic        w_exec_negx_d;                 // Retire NEGX Dn at a fetch boundary
    logic        w_exec_ext_d;                  // Retire EXT.W/EXT.L Dn at a fetch boundary
    logic        w_exec_shift_d;                // Retire register-form shift/rotate Dn
    logic        w_exec_bit_d;                  // Retire dynamic bit-op Dn,Dn form
    logic        w_exec_tas_d;                  // Retire TAS Dn at a fetch boundary
    logic        w_exec_scc_d;                  // Retire Scc Dn at a fetch boundary
    logic        w_exec_branch_b;               // Retire BRA/Bcc without stack cycles
    logic        w_exec_bsr;                    // Start BSR stack push
    logic        w_exec_jsr;                    // Start JSR stack push
    logic        w_exec_rts;                    // Start RTS stack pop
    logic        w_exec_rtr;                    // Start RTR stack pop
    logic        w_exec_jmp;                    // Retire JMP <ea> at a fetch boundary
    logic        w_exec_dbcc;                   // Retire DBcc at a fetch boundary
    logic        w_exec_dbcc_decrement;         // DBcc condition false: decrement Dn low word
    logic        w_exec_dbcc_branch;            // DBcc condition false and counter not exhausted
    logic [31:0] w_alu_an_src;                  // ADDA/SUBA/CMPA source, sign-extended
    logic [31:0] w_ext_value;                   // EXT sign-extended operand
    logic        w_alu_writes_reg;              // ALU op has a register destination
    logic        w_alu_affects_x;               // ALU op latches X (ADD/SUB/NEG/ADDX/SUBX/NEGX)
    logic        w_alu_sticky_z;                // ADDX/SUBX/NEGX only ever clear Z
    logic        w_exec_clr_d;                  // Retire CLR Dn at a fetch boundary
    logic        w_exec_neg_d;                  // Retire NEG Dn at a fetch boundary
    logic        w_exec_not_d;                  // Retire NOT Dn at a fetch boundary
    logic        w_exec_tst_d;                  // Retire TST Dn at a fetch boundary
    logic        w_exec_move_reg;               // Retire register-direct MOVE at a fetch boundary
    logic        w_exec_movea_reg;              // Retire register-direct MOVEA at a fetch boundary
    logic        w_exec_exg;                    // Retire EXG at a fetch boundary
    logic        w_exec_move_from_sr;           // Retire MOVE SR,Dn at a fetch boundary
    logic        w_exec_move_to_ccr;            // Retire MOVE Dn,CCR at a fetch boundary
    logic        w_exec_move_to_sr;             // Retire MOVE Dn,SR at a fetch boundary
    logic        w_exec_move_usp;               // Retire MOVE An,USP / MOVE USP,An
    logic        w_exec_lea;                    // Retire LEA <ea>,An at a fetch boundary
    logic [31:0] w_moveq_value;                 // Sign-extended MOVEQ immediate value
    logic [31:0] w_move_data;                   // MOVEQ, SWAP, or MOVE source operand
    logic [31:0] w_move_reg_wdat;              // Size-merged MOVE writeback for Dn
    logic [31:0] w_movea_wdat;                 // Size-correct MOVEA writeback for An
    logic [31:0] w_sel_d_ea;                    // Dn selected by the source-EA register field
    logic [31:0] w_sel_a_ea;                    // An selected by the source-EA register field
    logic [31:0] w_sel_d_reg9;                  // Dn selected by opcode bits 11-9
    logic [31:0] w_sel_a_reg9;                  // An selected by opcode bits 11-9
    logic [31:0] w_quick_data;                  // ADDQ/SUBQ immediate value (1-8)
    logic [31:0] w_exg_rx;                      // EXG operand named by opcode bits 11-9
    logic [31:0] w_exg_ry;                      // EXG operand named by opcode bits 2-0
    logic [31:0] w_rf_wdat;                    // Register-file port-A writeback value
    logic [31:0] w_scc_wdat;                   // Scc low-byte merged Dn writeback
    logic [31:0] w_tas_wdat;                   // TAS low-byte merged Dn writeback
    logic [31:0] w_dbcc_wdat;                  // DBcc low-word decrement writeback
    logic [15:0] w_dbcc_next_word;              // DBcc decremented low-word counter
    logic [ 7:0] w_rf_wr_d;                     // Register-file port-A Dn write strobes
    logic [ 6:0] w_rf_wr_a;                     // Register-file port-A An write strobes (A0-A6)
    logic        w_rf_wr_a7;                    // Register-file port-A A7 write strobe
    logic        w_rf_wr_usp;                   // Register-file direct USP write strobe
    logic [31:0] w_rf_wdat_b;                  // Register-file port-B writeback value (EXG)
    logic [ 7:0] w_rf_wr_d_b;                   // Register-file port-B Dn write strobes (EXG)
    logic [ 6:0] w_rf_wr_a_b;                   // Register-file port-B An write strobes (EXG)
    logic        w_rf_wr_a7_b;                  // Register-file port-B A7 write strobe (EXG)
    logic        w_ccr_load;                    // CCR-byte write strobe
    logic [ 7:0] w_ccr_wdat;                   // CCR-byte write value
    logic        w_sr_load;                     // Whole-SR write strobe (privileged)
    logic [15:0] w_sr_wdat;                    // Whole-SR write value
    // Architectural-state outputs (Gate 1) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    wire  [31:0] w_reg_d  [0:7];                // D0-D7
    wire  [31:0] w_reg_a  [0:6];                // A0-A6
    wire  [31:0] w_reg_usp;                     // User stack pointer
    wire  [31:0] w_reg_ssp;                     // Supervisor stack pointer
    wire  [31:0] w_reg_a7;                      // Banked A7
    logic [31:0] w_pc;                          // Program counter
    logic [15:0] w_sr;                          // Full status register
    logic        w_sr_t;                        // Trace bit
    logic        w_sr_s;                        // Supervisor bit
    logic [ 2:0] w_sr_ipl_mask;                 // Interrupt priority mask I2-I0
    logic        w_sr_x, w_sr_n, w_sr_z, w_sr_v, w_sr_c; // CCR flags
    logic [ 7:0] w_sr_ccr;                      // CCR byte
    logic [31:0] w_pc_wdat;                    // Next PC load value
    logic        w_pc_write;                    // Fetch or stack-completion PC write
    logic        w_stack_start;                 // One-cycle stack operation request
    logic [ 2:0] w_stack_op;                   // See mot_68000_stack_unit's OP_* encoding
    logic        w_stack_busy;
    logic        w_stack_done;
    logic        w_stack_err;
    logic [31:0] w_stack_sp;
    logic [31:0] w_stack_pc;
    logic [ 7:0] w_stack_ccr;
    logic [15:0] w_stack_sr;
    logic        w_stack_req;
    logic        w_stack_wr;
    logic [23:0] w_stack_adr;
    logic [15:0] w_stack_wdat;
    logic        w_stack_bus_busy;
    logic        w_stack_bus_done;
    logic        w_stack_bus_err;
    logic [15:0] w_stack_bus_rdat;
    logic        w_bus_as_n;
    logic        w_bus_adr_oe;                  // The address lines are driven (S1-S7)
    logic        w_bus_rd_wr_n;
    logic        w_bus_uds_n;
    logic        w_bus_lds_n;
    logic [23:1] w_bus_adr;
    logic [15:0] w_bus_drive_dat;
    logic        w_stack_restore_ccr;
    logic        r_stack_is_rtr;
    logic        w_stack_restore_sr;
    logic        r_stack_is_rte;
    logic        w_exec_rte;                    // Retire RTE at a fetch boundary
    // Exception entry (Gate 8)
    logic        w_exc_trigger;                 // Retire hit a trapping condition
    logic [ 7:0] w_exc_vector;                  // Vector-table index for this trap
    logic        w_exc_priv;                    // A privileged form was attempted outside S=1
    logic        w_exc_addr_err;                // JMP/JSR target has an odd (LSB=1) address
    logic        w_exc_buserr;                  // A fetch or stack bus cycle ended in /BERR
    logic signed [15:0] w_chk_dn;               // CHK: the checked register (Dn, word, signed)
    logic signed [15:0] w_chk_bound;            // CHK: the upper bound (source <ea>, word, signed)
    logic        w_chk_eval;                    // CHK's source operand is available this cycle
    logic        w_exc_chk;                     // CHK <ea>,Dn bounds violated: Dn<0 or Dn><ea>
    logic        w_chk_flags;                   // CHK in bounds: N, Z, V, C cleared
    logic        w_exec_chk_mem;                // Start CHK's memory-operand read (stack_unit READ)
    logic        r_stack_is_chk;                // The stack op in flight is CHK's operand read
    logic        w_ea_pc_rel;                   // EA is (d16,PC) or (d8,PC,Xn): program space
    logic        w_dec_is_imm_sr;               // ANDI/ORI/EORI #data,SR
    logic        w_exec_imm_sr;                 // Retire ANDI/ORI/EORI to SR (supervisor only)
    logic [15:0] w_imm_sr_wdat;                 // SR op #data
    logic [15:0] w_exc_old_sr;                  // SR as pushed on exception entry (CHK updates N first)
    logic        w_exc_group0;                  // Bus/address error: long (14-byte) frame
    logic        w_exc_pc_is_cur;               // Stack w_pc (not w_fc_next_pc) as the frame PC
    logic [31:0] w_ae_pc;                       // Frame PC of an operand address error
    logic        w_mv_wr_ae;                    // MOVE's destination write faults (odd address)
    logic        w_exc_ir_next;                 // The frame carries the next opcode instead
    logic [15:0] w_exc_ir;                      // IR in the group-0 frame (and the status word's bits 15-5)
    logic [31:0] w_ae_access;                   // Access address in an operand address error's frame
    logic [15:0] w_mv_ae_sr;                    // SR a MOVE's write fault stacks
    logic [31:0] r_bnd_pc;                      // Executing instruction's address + 2 (odd-PC address error frame)
    logic [15:0] w_exc_status;                  // Group-0 status word: R/W, I/N, FC
    logic [31:0] w_exc_access;                  // Group-0 faulting access address
    // Function codes and bus-fault capture
    logic [ 2:0] w_fetch_fc;                    // Program space, current S
    logic [ 1:0] w_stack_space;                 // stack_unit: 00 data, 01 program, 10 CPU
    logic [ 2:0] w_stack_fc;
    logic [ 2:0] w_bus_fc;                      // Function code of the current/last bus cycle
    logic        w_stack_bus_vpa;               // Stack-owned IACK ended in /VPA
    logic        w_stack_proc_exc;              // stack_unit op is exception processing
    logic [23:0] w_fault_adr;                   // Last /BERR cycle's byte address
    logic        w_fault_rd;                    // Last /BERR cycle was a read
    logic [ 2:0] w_fault_fc;                    // Last /BERR cycle's function code
    // Bus control (Gate 9)
    logic        w_bus_hold;                    // Bus granted away: start no new cycle
    logic        w_bus_release;                 // Bus granted away and our cycle finished
    logic        w_bus_dat_oe;                  // Write data on the data bus
    logic        w_bus_cycle_act;               // Our bus cycle is in progress
    logic        w_bus_wait;                    // ...and it is in a wait clock
    logic        w_bus_float;                   // Rerun wait, or halted by /HALT
    logic        r_stack_fatal;                 // Stack op is group-0 entry or the reset load
    logic        w_double_fault;                // Bus error during either of those, or w_exc_halt
    logic        w_exc_halt;                    // An exception with SSP odd: its frame can't be stacked
    logic        w_call_bsr, w_call_jsr;        // BSR and JSR, whatever SP is
    logic        w_sp_err;                      // A call or return with SP odd
    logic [31:0] r_ae_pc;                       // w_ae_pc of the access in progress: a bus error's frame PC
    logic        r_double_fault;                // Halted by a double bus fault
    // Interrupts, trace, and the instruction boundary
    logic [ 2:0] r_ipl_s1, r_ipl_s2;            // /IPL2-0 synchroniser (inverted: level)
    logic [ 2:0] r_ipl_level;                   // Level seen on two consecutive samples
    logic        r_nmi_pending;                 // Level-7 transition not yet serviced
    logic [ 2:0] w_int_level;                   // Level to acknowledge
    logic        w_int_pending;                 // An interrupt should be taken now
    logic        w_int_could_take;              // An interrupt request could be taken at this boundary
    logic        w_boundary;                    // An instruction (or stack op) just finished
    logic        w_trace_arm_now;               // That instruction began with T=1
    logic        w_boundary_defer;              // Settle state for a cycle before deciding
    logic        r_boundary_hold;               // Deferred instruction-boundary cycle
    logic        r_trace_armed;                 // Trace owed at the deferred boundary
    logic        r_stack_trace;                 // In-flight stack op's instruction began with T=1
    logic        w_take_trace;                  // Take the trace exception (vector 9) now
    logic        w_take_int;                    // Take an interrupt now
    logic        w_next_pc_odd;                 // The next fetch would be from an odd address
    logic        r_pc_odd;                      // ...seen at the deferred boundary
    logic        r_flow;                        // The last instruction, not a BSR, went elsewhere than the next
    logic        w_fc_err_g1;
    logic        w_sp_odd_jsr;                  // JSR has read its destination and SP is odd
    logic [ 7:0] w_stack_vector;                // The vector of the last exception
    logic        r_odd_bsr, r_odd_dbcc;         // ...and the instruction that jumped there was BSR / DBcc
    logic        w_take_adr_err;                // Take that address error now (vector 3)
    logic        w_chk_illegal;                 // CHK with An or a reserved-mode source
    logic        w_exc_trap_traced;             // A traced trap: trace follows its entry
    logic        w_exec_stop;                   // Retire STOP (supervisor only)
    logic        w_stop_enter;                  // STOP's boundary: stop instead of fetching
    logic        r_stop_bnd;                    // STOP's boundary was deferred a cycle
    logic        r_stopped;                     // Stopped: waiting for an interrupt
    logic        w_exec_reset;                  // Retire RESET (supervisor only)
    logic [ 7:0] r_rst_cnt;                     // i_clk periods of /RESET left
    logic        w_boot_trigger;                // One-shot: load SSP/PC from reset vectors 0/1
    // Gate 13 timing governor: the instruction (or exception) window, in i_clk states
    logic [ 9:0] r_win_cnt;                     // States since the window began (saturating)
    logic        r_win_ok;                      // The window has run its datasheet time
    logic        r_win_go;                      // ...and the reads the next instruction's delivery waits for have had theirs
    logic        r_win_exc;                     // The window is an exception's
    logic [ 7:0] r_win_vec;                     // ...and that exception's vector
    logic        r_win_bnd;                     // ...taken at an instruction boundary
    logic        w_win_at_bnd;                  // This exception is being taken at a boundary
    logic        r_win_ae2;                     // ...an address error on the second operand
    logic [ 9:0] w_win_carry;                   // What the next window's count starts at
    logic [10:0] w_win_states;                  // The window's time in states
    logic        w_win_restart;                 // An exception entry begins a new window
    logic signed [11:0] r_win_over;             // States the window has run past its time, if it ended now
    logic        r_win_void;                    // The window was stalled from outside: carry nothing
    logic        w_win_stall;                   // ...it is now
    logic [ 8:0] w_ct_clocks;                   // Cycle table: the instruction's clocks
    logic [ 8:0] w_ct_exc_clocks;               // Cycle table: the exception's clocks
    logic [ 8:0] w_win_clocks;                  // The window's length in CPU clocks
    logic        r_t_cc, r_t_dbx;               // Condition / DBcc counter expired, at retire
    logic [ 5:0] r_t_cnt;                       // Shift count, at retire
    logic        r_t_bit;                       // Bit number 16-31, at retire
    logic        r_t_chk;                       // CHK trap: the 40-clock path, when it trapped
    logic        w_chk_below;                   // CHK: bound - Dn, in 16 bits, is negative
    logic        w_t_cc, w_t_dbx;
    logic [ 5:0] w_t_cnt;
    logic        w_t_bit;
    logic [ 8:0] w_md_clocks;                   // Clocks of the last multiply/divide
    // Fetch/decode outputs (Gate 2) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic [15:0] w_ir_opcode;                   // Latched operation word
    logic [ 3:0] w_dec_line;                    // Instruction line: opcode[15:12]
    logic [ 2:0] w_dec_ea_mode;                 // Single-EA mode field
    logic [ 2:0] w_dec_ea_reg;                  // Single-EA register field
    logic [ 2:0] w_dec_reg9;                    // Register/opmode field: opcode[11:9]
    logic [ 2:0] w_dec_opmode;                  // Opmode/dest-mode field: opcode[8:6]
    logic [ 3:0] w_dec_cond;                    // Condition-code field: opcode[11:8]
    logic [ 7:0] w_dec_disp8;                   // Low byte: opcode[7:0]
    logic        w_dec_is_bra;                  // BRA
    logic        w_dec_is_bsr;                  // BSR
    logic        w_dec_is_bcc;                  // Bcc
    logic        w_dec_is_addq;                 // ADDQ
    logic        w_dec_is_subq;                 // SUBQ
    logic        w_dec_is_scc;                  // Scc
    logic        w_dec_is_dbcc;                 // DBcc
    logic        w_dec_is_or;                   // OR
    logic        w_dec_is_divu;                 // DIVU
    logic        w_dec_is_divs;                 // DIVS
    logic        w_dec_is_sbcd;                 // SBCD
    logic        w_dec_is_sub;                  // SUB
    logic        w_dec_is_suba;                 // SUBA
    logic        w_dec_is_subx;                 // SUBX
    logic        w_dec_is_add;                  // ADD
    logic        w_dec_is_adda;                 // ADDA
    logic        w_dec_is_addx;                 // ADDX
    logic        w_dec_is_and;                  // AND
    logic        w_dec_is_mulu;                 // MULU
    logic        w_dec_is_muls;                 // MULS
    logic        w_dec_is_abcd;                 // ABCD
    logic        w_dec_is_exg_dd;               // EXG Dx,Dy
    logic        w_dec_is_exg_aa;               // EXG Ax,Ay
    logic        w_dec_is_exg_da;               // EXG Dx,Ay
    logic        w_dec_is_cmp;                  // CMP
    logic        w_dec_is_cmpa;                 // CMPA
    logic        w_dec_is_eor;                  // EOR
    logic        w_dec_is_cmpm;                 // CMPM
    logic        w_dec_is_as;                   // ASL/ASR
    logic        w_dec_is_ls;                   // LSL/LSR
    logic        w_dec_is_rox;                  // ROXL/ROXR
    logic        w_dec_is_ro;                   // ROL/ROR
    logic        w_dec_shift_mem;               // Shift/rotate memory vs register form
    logic        w_dec_shift_ir;                // Shift/rotate immediate vs register count
    logic        w_dec_is_negx;                 // NEGX
    logic        w_dec_is_clr;                  // CLR
    logic        w_dec_is_neg;                  // NEG
    logic        w_dec_is_not;                  // NOT
    logic        w_dec_is_move_from_sr;         // MOVE from SR
    logic        w_dec_is_move_to_ccr;          // MOVE to CCR
    logic        w_dec_is_move_to_sr;           // MOVE to SR
    logic        w_dec_is_tst;                  // TST
    logic        w_dec_is_tas;                  // TAS
    logic        w_dec_is_illegal_instr;        // ILLEGAL ($4AFC)
    logic        w_dec_is_nbcd;                 // NBCD
    logic        w_dec_is_swap;                 // SWAP
    logic        w_dec_is_pea;                  // PEA
    logic        w_dec_is_ext;                  // EXT
    logic        w_dec_is_extb;                 // EXTB
    logic        w_dec_is_movem;                // MOVEM
    logic        w_dec_is_chk;                  // CHK
    logic        w_dec_is_lea;                  // LEA
    logic        w_dec_is_trap;                 // TRAP
    logic        w_dec_is_link;                 // LINK
    logic        w_dec_is_unlk;                 // UNLK
    logic        w_dec_is_move_usp;             // MOVE USP
    logic        w_dec_is_reset;                // RESET
    logic        w_dec_is_nop;                  // NOP
    logic        w_dec_is_stop;                 // STOP
    logic        w_dec_is_rte;                  // RTE
    logic        w_dec_is_rts;                  // RTS
    logic        w_dec_is_trapv;                // TRAPV
    logic        w_dec_is_rtr;                  // RTR
    logic        w_dec_is_jsr;                  // JSR
    logic        w_dec_is_jmp;                  // JMP
    logic        w_dec_is_ori;                  // ORI
    logic        w_dec_is_ori_ccr;              // ORI to CCR
    logic        w_dec_is_ori_sr;               // ORI to SR
    logic        w_dec_is_andi;                 // ANDI
    logic        w_dec_is_andi_ccr;             // ANDI to CCR
    logic        w_dec_is_andi_sr;              // ANDI to SR
    logic        w_dec_is_subi;                 // SUBI
    logic        w_dec_is_addi;                 // ADDI
    logic        w_dec_is_eori;                 // EORI
    logic        w_dec_is_eori_ccr;             // EORI to CCR
    logic        w_dec_is_eori_sr;              // EORI to SR
    logic        w_dec_is_cmpi;                 // CMPI
    logic        w_dec_is_btst;                 // BTST
    logic        w_dec_is_bchg;                 // BCHG
    logic        w_dec_is_bclr;                 // BCLR
    logic        w_dec_is_bset;                 // BSET
    logic        w_dec_bit_dynamic;             // Bit-op bit# source: Dn vs extension
    logic        w_dec_is_movep;                // MOVEP
    logic        w_dec_is_move;                 // MOVE
    logic        w_dec_is_movea;                // MOVEA
    logic [ 1:0] w_dec_move_size;                // MOVE size
    logic [ 2:0] w_dec_move_dest_mode;           // MOVE destination EA mode
    logic [ 2:0] w_dec_move_dest_reg;            // MOVE destination EA register
    logic        w_dec_is_moveq;                // MOVEQ
    logic [ 7:0] w_dec_moveq_data;               // MOVEQ immediate data
    logic        w_dec_illegal;                  // Architecturally undefined opcode
    // Effective-address outputs (Gate 3) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic        w_ea_is_dn_direct;             // Operand is Dn
    logic        w_ea_is_an_direct;             // Operand is An
    logic        w_ea_is_memory;                // Operand lives at w_ea_adr
    logic        w_ea_is_immediate;             // Operand is the extension-word literal
    logic [31:0] w_ea_adr;                     // Computed effective address
    logic        w_ea_predec;                   // -(An): decrement An before the access
    logic        w_ea_postinc;                  // (An)+: increment An after the access
    logic [31:0] w_ea_adjust;                   // Signed byte count to add/subtract at An
    logic [ 1:0] w_ea_num_ext_words;            // Extension words this mode consumes
    logic        w_ea_illegal;                  // EA mode/register is not a valid EA
    // MOVEM register-list outputs (Gate 4) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic        w_movem_active;               // Current mask bit is set
    logic        w_movem_is_a;                 // Selected register is An
    logic [ 2:0] w_movem_reg_num;               // Selected register number
    // MOVE/SWAP outputs (Gate 4) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic        w_move_n;                     // MOVE/MOVEQ N flag
    logic        w_move_z;                     // MOVE/MOVEQ Z flag
    logic        w_move_v;                     // MOVE/MOVEQ V flag (always 0)
    logic        w_move_c;                     // MOVE/MOVEQ C flag (always 0)
    logic [31:0] w_move_swap_result;           // SWAP result
    // ALU outputs (Gate 5) -- not yet consumed by any control/datapath sub-module, so
    // they are sunk below alongside the skeleton's other unused nets.
    logic [31:0] w_alu_result;                  // ALU result
    logic [31:0] w_alu_wdat;                   // Size-merged ALU writeback value for Dn
    logic [31:0] w_alu_a;                       // ALU destination operand
    logic [31:0] w_alu_b;                       // ALU source operand
    logic [ 3:0] w_alu_op;                      // ALU operation select
    logic [ 1:0] w_alu_size;                    // ALU operand size
    logic        w_alu_n;                       // N flag
    logic        w_alu_z;                       // Z flag
    logic        w_alu_v;                       // V flag
    logic        w_alu_c;                       // C flag
    logic        w_alu_x;                       // X flag
    // Shift/rotate outputs (Gate 6) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic [31:0] w_shift_result;                // Result
    logic [31:0] w_shift_wdat;                 // Size-merged shift writeback value for Dn
    logic [ 5:0] w_shift_count;                 // Register-form shift/rotate count
    logic [ 1:0] w_shift_op;                    // Shift/rotate operation select
    logic        w_shift_affects_x;             // Shift/rotate latches X
    logic        w_shift_n;                     // N flag
    logic        w_shift_z;                     // Z flag
    logic        w_shift_v;                     // V flag
    logic        w_shift_c;                     // C flag
    logic        w_shift_x;                     // X flag
    // Bit-unit outputs (Gate 6) -- not yet consumed by any control/datapath sub-module,
    // so they are sunk below alongside the skeleton's other unused nets.
    logic [31:0] w_bit_result;                  // Result
    logic [ 2:0] w_bit_op;                      // Bit-unit operation select
    logic [ 4:0] w_bit_num;                     // Bit number from source Dn
    logic        w_bit_n;                       // N flag (TAS only)
    logic        w_bit_z;                       // Z flag
    logic        w_bit_v;                       // V flag (always 0)
    logic        w_bit_c;                       // C flag (always 0)
    // Condition-unit output (Gate 7) -- not yet consumed by any control/datapath
    // sub-module, so it is sunk below alongside the skeleton's other unused nets.
    logic        w_cond_true;                  // Selected condition's truth value
    // Branch-unit outputs (Gate 7) -- not yet consumed by any control/datapath
    // sub-module, so they are sunk below alongside the skeleton's other unused nets.
    logic [31:0] w_branch_target;                // Computed branch target
    logic        w_branch_uses_ext_word;         // 1 if the word displacement was used
    logic        w_branch_illegal;               // 68020-only long displacement form

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] ALU_OP_ADD  = 4'h0;
    localparam logic [3:0] ALU_OP_SUB  = 4'h1;
    localparam logic [3:0] ALU_OP_CMP  = 4'h2;
    localparam logic [3:0] ALU_OP_ADDX = 4'h3;
    localparam logic [3:0] ALU_OP_SUBX = 4'h4;
    localparam logic [3:0] ALU_OP_AND  = 4'h5;
    localparam logic [3:0] ALU_OP_OR   = 4'h6;
    localparam logic [3:0] ALU_OP_EOR  = 4'h7;
    localparam logic [3:0] ALU_OP_NOT  = 4'h8;
    localparam logic [3:0] ALU_OP_NEG  = 4'h9;
    localparam logic [3:0] ALU_OP_NEGX = 4'hA;
    localparam logic [3:0] ALU_OP_CLR  = 4'hB;
    localparam logic [3:0] ALU_OP_TST  = 4'hC;

    // Bus-backed fetch/retire/PC sequencing (Gate 7 integration).
    //
    // The fetch controller commits a full opcode+extension prefix atomically on
    // w_fetch_pulse (its o_valid): the instruction register loads that cycle, but the
    // decoder needs one more cycle to settle before any exec_* condition below can
    // safely read it. r_retire is that one-cycle-delayed "decode is now valid" pulse,
    // and it replaces the old two-pulse injected-fetch retirement convention outright.
    //
    // Because retirement (and therefore branch/DBcc resolution) happens a full cycle
    // after commit, the next fetch is never started speculatively: it only launches
    // once retire has resolved whether this instruction redirects the PC, so a taken
    // branch/JMP/DBcc never fetches (let alone retires) the sequentially-next opcode.
    // w_pc itself only updates at retire/stack-done, so it is one instruction stale
    // during the retire cycle that needs it; anything computed *at* retire (the
    // stack unit's return address, the branch/EA units' PC-relative base) reads
    // w_fc_next_pc instead -- fetch_controller's own committed "address after this
    // instruction, extensions included", held stable from commit through retire --
    // with no extra "+2 per extension word" bookkeeping required.
    assign w_retire_redirect = r_retire && (w_exec_branch_b || w_exec_jmp || w_exec_dbcc_branch);
    assign w_retire_redirect_target = w_exec_jmp ? w_ea_adr : w_branch_target;
    // branch_unit's i_base_pc must be the address of the word right after the opcode --
    // i.e. where a displacement extension word would live -- never the address after the
    // full instruction. w_fc_next_pc only equals that when no extension word was actually
    // consumed; DBcc and the word-displacement Bcc/BRA/BSR form (disp8==0) both consume
    // exactly one, so back it out for those two cases (mirrors branch_unit's own
    // c_word_form test, computed independently here to avoid a port ordering dependency).
    assign w_branch_base_pc = (w_dec_is_dbcc || (w_dec_disp8 == 8'h00))
                            ? (w_fc_next_pc - 32'd2) : w_fc_next_pc;
    assign w_next_fetch_pc = w_stack_done       ? w_stack_pc
                           : w_retire_redirect  ? w_retire_redirect_target
                           : r_retire           ? w_fc_next_pc
                                                 : w_pc; // idle/boot: hold

    assign w_pc_write  = r_retire || w_stack_done;
    assign w_pc_wdat  = w_next_fetch_pc;

    // Instruction boundary. An instruction finishes either at retire (when it starts
    // no stack op) or when its stack op completes; exception entry and the reset
    // vector load also end at w_stack_done. Normally the next fetch starts right
    // there. Trace and interrupts are taken at a boundary instead, but that same
    // cycle is still writing the finished instruction's results (SR, SP, PC), so the
    // decision is deferred one cycle (r_boundary_hold) whenever one could apply and
    // is made against the settled state -- e.g. an interrupt unmasked by the MOVE to
    // SR or RTE that just finished, or an SSP the instruction just changed. An
    // interrupt could apply when it is an NMI, when its level is above the current
    // mask, or when the SR this cycle writes has a mask it is above (w_int_could_take).
    // A request the mask holds off defers nothing: with no trace armed and no
    // interrupt that could be taken, timing is unchanged, as on the 68000, where a
    // masked request costs no time. (Until 2026-12-09 any request deferred the
    // boundary, which made each instruction several clocks slower while a masked
    // interrupt was pending: on the Neo Geo, a 22-clock tst.w d16(sp) / bne.s loop
    // took 31 clocks under the pending level-3 reset interrupt.)
    // A stack op whose completion starts another one (CHK trapping on the operand it
    // just read) is not a boundary either; the exception entry that follows ends it.
    // A sequenced instruction (MOVE with a memory operand) ends when its last bus
    // transfer does (w_xs_done), not at retire.
    // An odd next PC -- a Bcc/BRA/BSR/DBcc target, a PC pulled by RTS/RTR/RTE, or an
    // exception vector -- can't be fetched: the prefetch there is an address error.
    // It is taken at the deferred boundary (ahead of trace and interrupts, group 0),
    // once SP and SR have settled (e.g. RTS has popped, RTE has restored SR), with the
    // odd PC as both the access address and the stacked PC. BSR has pushed its return
    // address by then. JMP/JSR catch an odd target at retire instead (w_exc_addr_err).
    assign w_boundary       = ((r_retire && !w_xs_start) || w_stack_done || w_xs_done) &&
                              !w_stack_start;
    assign w_trace_arm_now  = (r_retire && !w_stack_start && !w_xs_start) ? w_sr_t
                            : (w_stack_done && !w_stack_start) ? r_stack_trace
                            : w_xs_done                        ? r_xs_trace : 1'b0;
    assign w_next_pc_odd    = w_next_fetch_pc[0];
    assign w_boundary_defer = w_trace_arm_now || w_int_could_take || w_next_pc_odd;
    assign w_take_adr_err   = r_boundary_hold && r_win_ok && r_pc_odd;
    assign w_take_trace     = r_boundary_hold && r_win_ok && r_trace_armed && !r_pc_odd;
    assign w_take_int       = (r_boundary_hold && r_win_ok && !r_trace_armed && !r_pc_odd && w_int_pending) ||
                              (r_stopped && w_int_pending);
    assign w_fetch_start    = ((w_boundary && !w_boundary_defer) ||
                               (r_boundary_hold && r_win_ok && !w_take_trace && !w_take_int && !w_take_adr_err)) &&
                              !w_stop_enter;

    // STOP loads SR from its immediate word at retire (supervisor only; see
    // w_exc_priv), and then, at its boundary, stops instead of fetching the next
    // instruction. A trace owed by STOP (T set when it began) or an interrupt already
    // above the new mask is taken at that boundary as usual, stacking the address of
    // the next instruction. Otherwise the processor waits with no bus activity until
    // an interrupt above the mask (or a level-7 transition) arrives, and takes it from
    // the stopped state. Reset also ends it.
    assign w_exec_stop  = r_retire && w_dec_is_stop && w_sr_s;
    assign w_stop_enter = (w_boundary && w_exec_stop) || (r_boundary_hold && r_win_ok && r_stop_bnd);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : STOP_STATE
        if (!i_rst_n) begin
            r_stop_bnd <= 1'b0;
            r_stopped  <= 1'b0;
        end else if (i_ce) begin
            r_stop_bnd <= (w_boundary && w_boundary_defer && w_exec_stop) ||
                          (r_stop_bnd && r_boundary_hold && !r_win_ok);
            // Exception entry (the waking interrupt, or a trace or interrupt taken at
            // STOP's deferred boundary) ends or pre-empts the stopped state.
            if (w_exc_trigger)
                r_stopped <= 1'b0;
            else if ((w_boundary && !w_boundary_defer && w_exec_stop) ||
                     (r_boundary_hold && r_win_ok && r_stop_bnd))
                r_stopped <= 1'b1;
        end
    end : STOP_STATE
    // The first "instruction" after reset is the vector-0/1 load itself.
    assign w_boot_trigger   = !r_booted;

    // Interrupt level: /IPL2-0 are active-low; a level is accepted once it reads the
    // same on two consecutive synchronised samples. Levels 1-6 are taken while
    // level > I2-I0. Level 7 is non-maskable: each transition into 7 latches a
    // request that is taken even with I2-I0 = 7 (and, like any level, it is also
    // taken whenever it exceeds the mask).
    assign w_int_level   = r_nmi_pending ? 3'd7 : r_ipl_level;
    assign w_int_pending = (r_ipl_level > w_sr_ipl_mask) || r_nmi_pending;
    assign w_int_could_take = r_nmi_pending || (r_ipl_level > w_sr_ipl_mask) ||
                              (w_sr_load && (r_ipl_level > w_sr_wdat[10:8]));

    always_ff @(posedge i_clk or negedge i_rst_n) begin : INTERRUPT_INPUT
        if (!i_rst_n) begin
            r_ipl_s1      <= 3'd0;
            r_ipl_s2      <= 3'd0;
            r_ipl_level   <= 3'd0;
            r_nmi_pending <= 1'b0;
        end else if (i_ce) begin
            r_ipl_s1 <= ~i_ipl_n;
            r_ipl_s2 <= r_ipl_s1;
            if (r_ipl_s1 == r_ipl_s2)
                r_ipl_level <= r_ipl_s2;
            if (w_take_int && (w_int_level == 3'd7))
                r_nmi_pending <= 1'b0;
            else if ((r_ipl_s1 == r_ipl_s2) && (r_ipl_s2 == 3'd7) && (r_ipl_level != 3'd7))
                r_nmi_pending <= 1'b1;
        end
    end : INTERRUPT_INPUT

    always_ff @(posedge i_clk or negedge i_rst_n) begin : BOUNDARY
        if (!i_rst_n) begin
            r_boundary_hold <= 1'b0;
            r_trace_armed   <= 1'b0;
            r_stack_trace   <= 1'b0;
            r_pc_odd        <= 1'b0;
            r_flow          <= 1'b0;
            r_odd_bsr       <= 1'b0;
            r_odd_dbcc      <= 1'b0;
            r_bnd_pc        <= 32'd0;
        end else if (i_ce) begin
            r_boundary_hold <= (w_boundary && w_boundary_defer) || (r_boundary_hold && !r_win_ok);
            if (w_boundary) begin
                r_pc_odd   <= w_next_pc_odd;
                r_flow     <= (w_pc_wdat != w_fc_next_pc) && (w_ir_opcode[15:8] != 8'h61);
                r_odd_bsr  <= (w_ir_opcode[15:8] == 8'h61);
                r_odd_dbcc <= (w_ir_opcode[15:12] == 4'h5) && (w_ir_opcode[7:3] == 5'b11001);
            end
            // The address of the instruction now executing, latched as its prefix commits:
            // an odd-PC address error (taken at the following boundary) stacks it + 2.
            if (w_fetch_pulse)
                r_bnd_pc <= w_fc_asm_pc + 32'd2;
            if (w_boundary)
                r_trace_armed <= w_trace_arm_now;
            // A BSR/JSR/RTS/RTR/RTE that began with T=1 is traced once its stack
            // op completes. Exception/interrupt entry and the reset load are not --
            // except the entry of a trap a traced instruction raised (TRAP, TRAPV,
            // CHK, divide by zero): its trace follows the entry, before the handler's
            // first instruction, as on the 68000.
            if (w_stack_start)
                r_stack_trace <= w_sr_t && (!w_exc_trigger || w_exc_trap_traced) && !w_boot_trigger;
            else if (w_stack_done)
                r_stack_trace <= 1'b0;
        end
    end : BOUNDARY
    assign w_fetch_pulse = w_fc_valid;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : RETIRE_PULSE
        if (!i_rst_n) r_retire <= 1'b0;
        else if (i_ce) begin
            r_retire <= w_fetch_pulse;
        end
    end : RETIRE_PULSE

    always_ff @(posedge i_clk or negedge i_rst_n) begin : BOOT_PULSE
        if (!i_rst_n) r_booted <= 1'b0;
        else if (i_ce) begin
            r_booted <= 1'b1;
        end
    end : BOOT_PULSE

    always_ff @(posedge i_clk or negedge i_rst_n) begin : STACK_OP
        if (!i_rst_n) begin
            r_stack_is_rtr <= 1'b0;
            r_stack_is_rte <= 1'b0;
            r_stack_is_chk <= 1'b0;
            r_stack_fatal  <= 1'b0;
            r_double_fault <= 1'b0;
        end else if (i_ce) begin
            if (w_double_fault) r_double_fault <= 1'b1;
            if (w_stack_start)
                r_stack_fatal <= (w_stack_op == 3'b100) || (w_stack_op == 3'b110);
            if (w_stack_start) begin
                r_stack_is_rtr <= w_exec_rtr;
                r_stack_is_rte <= w_exec_rte;
                r_stack_is_chk <= w_exec_chk_mem && !w_exc_trigger;
            end else if (w_stack_done) begin
                r_stack_is_rtr <= 1'b0;
                r_stack_is_rte <= 1'b0;
                r_stack_is_chk <= 1'b0;
            end
        end
    end : STACK_OP

    // Gate 4's first executable instruction: MOVEQ #<data>,Dn. The decoder holds
    // the opcode captured by the preceding fetch, so retire it on the next fetch
    // input's rising edge. w_fetch_latched makes this a one-shot for held inputs.
    assign w_exec_moveq  = r_retire && w_dec_is_moveq;
    assign w_exec_swap   = r_retire && w_dec_is_swap;
    assign w_exec_addq_d = r_retire && w_dec_is_addq &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_subq_d = r_retire && w_dec_is_subq &&
                           (w_dec_ea_mode == 3'b000);

    // ADDQ/SUBQ on an address register ignore the size field, update the whole An, and
    // leave the CCR alone. Byte is not a legal size for the An form.
    assign w_exec_addq_a = r_retire && w_dec_is_addq &&
                           (w_dec_ea_mode == 3'b001) && (w_dec_opmode[1:0] != 2'b00);
    assign w_exec_subq_a = r_retire && w_dec_is_subq &&
                           (w_dec_ea_mode == 3'b001) && (w_dec_opmode[1:0] != 2'b00);

    // ADD/SUB/AND/OR/CMP in their <ea>,Dn direction with a Dn source. The decoder has
    // already carved the opmode[2]=1 Dn/An-direct slots out of these (they are
    // ADDX/SUBX/ABCD/SBCD/EXG), so direction 0 is the only register-direct form.
    assign w_exec_alu_dn = r_retire && (w_dec_ea_mode == 3'b000) &&
                           !w_dec_opmode[2] &&
                           (w_dec_is_add || w_dec_is_sub || w_dec_is_and ||
                            w_dec_is_or  || w_dec_is_cmp);

    // EOR only exists as Dn,<ea>, so its register-direct form writes the EA register.
    assign w_exec_eor_dn = r_retire && w_dec_is_eor &&
                           (w_dec_ea_mode == 3'b000);

    // ADDA/SUBA/CMPA take either register file as the source and always work on the
    // whole An, so opmode[2] selects only how wide the source is before extension.
    assign w_exec_alu_an = r_retire && (w_dec_ea_mode <= 3'b001) &&
                           (w_dec_is_adda || w_dec_is_suba || w_dec_is_cmpa);

    // ADDX/SUBX select their operand pair with the R/M bit in ea_mode[0]: 0 is the Dy,Dx
    // register form retired here, 1 is the -(Ay),-(Ax) memory form that needs the bus.
    assign w_exec_addx_d = r_retire && w_dec_is_addx &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_subx_d = r_retire && w_dec_is_subx &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_negx_d = r_retire && w_dec_is_negx &&
                           (w_dec_ea_mode == 3'b000);

    // EXT is always Dn-direct; opmode[0] picks byte->word or word->long.
    assign w_exec_ext_d = r_retire && w_dec_is_ext;

    // Register-form shifts/rotates operate on Dn; the memory form waits for the bus.
    assign w_exec_shift_d = r_retire && !w_dec_shift_mem &&
                            (w_dec_is_as || w_dec_is_ls || w_dec_is_rox || w_dec_is_ro);
    assign w_exec_bit_d   = r_retire && (w_dec_ea_mode == 3'b000) &&
                            (w_dec_is_btst || w_dec_is_bchg || w_dec_is_bclr || w_dec_is_bset);
    assign w_exec_scc_d   = r_retire && w_dec_is_scc &&
                            (w_dec_ea_mode == 3'b000);

    // TAS is a byte read-modify-write; only the Dn form retires without the bus.
    assign w_exec_tas_d   = r_retire && w_dec_is_tas &&
                            (w_dec_ea_mode == 3'b000);

    // BRA/Bcc retires without stack cycles; word displacements arrive through w_fc_ext1.
    assign w_exec_branch_b = r_retire && !w_branch_illegal &&
                             (w_dec_is_bra || (w_dec_is_bcc && w_cond_true));
    // A call or return on an odd SP is an address error at its first stack access
    // (w_sp_err), and doesn't execute.
    assign w_call_bsr      = r_retire && w_dec_is_bsr &&
                             !w_branch_illegal && !w_stack_busy;
    assign w_exec_bsr      = w_call_bsr && !w_reg_a7[0];
    // Address error (Gate 8): a word/long target with LSB=1 is architecturally
    // invalid. JMP/JSR only actually redirect when the computed target is even;
    // an odd target instead reaches w_exc_addr_err (vector 3) below and traps
    // rather than executing.
    assign w_call_jsr      = r_retire && w_dec_is_jsr &&
                             w_ea_is_memory && !w_ea_predec && !w_ea_postinc &&
                             !w_ea_illegal && !w_stack_busy && !w_ea_adr[0];
    assign w_exec_jsr      = w_call_jsr;            // (it reads its destination first: w_sp_odd_jsr)
    assign w_exec_rts      = r_retire && w_dec_is_rts && !w_stack_busy && !w_reg_a7[0];
    assign w_exec_rtr      = r_retire && w_dec_is_rtr && !w_stack_busy && !w_reg_a7[0];
    assign w_sp_err        = w_reg_a7[0] &&
                             (w_call_bsr || w_sp_odd_jsr ||
                              (r_retire && !w_stack_busy &&
                               (w_dec_is_rts || w_dec_is_rtr || (w_dec_is_rte && w_sr_s))));
    // RTE is privileged (see w_exc_priv above); outside supervisor mode it traps
    // instead. At the stack_unit level RTE reuses OP_RTR unchanged (identical
    // word-then-long-PC pull) -- only which output the top level reads differs
    // (w_stack_sr, the full pulled word, instead of w_stack_ccr's low byte).
    assign w_exec_rte      = r_retire && w_dec_is_rte && w_sr_s && !w_stack_busy && !w_reg_a7[0];
    assign w_stack_start   = w_exec_bsr || w_exec_jsr || w_exec_rts || w_exec_rtr ||
                             w_exec_rte || w_exec_chk_mem || (w_exc_trigger && !w_exc_halt) || w_boot_trigger;
    assign w_stack_op      = w_boot_trigger       ? 3'b110              // RESET_BOOT
                            : w_take_int          ? 3'b101              // INTERRUPT
                            : w_exc_trigger       ? (w_exc_group0 ? 3'b100 : 3'b011)
                            : w_exec_chk_mem      ? 3'b111              // READ
                            : (w_exec_rts)        ? 3'b001
                            : (w_exec_rtr || w_exec_rte) ? 3'b010 : 3'b000;
    assign w_stack_restore_ccr = w_stack_done && r_stack_is_rtr;
    assign w_stack_restore_sr  = w_stack_done && r_stack_is_rte;
    assign w_exec_jmp      = r_retire && w_dec_is_jmp &&
                             w_ea_is_memory && !w_ea_predec && !w_ea_postinc && !w_ea_illegal &&
                             !w_ea_adr[0];
    assign w_exec_dbcc     = r_retire && w_dec_is_dbcc;
    assign w_exec_dbcc_decrement = w_exec_dbcc && !w_cond_true;
    // When the count runs out the 68000 has started at the destination already: it reads one
    // word there, drops it, and goes on to the next instruction (the manual's 14(3/0), Gate
    // 16). An odd destination is not read here.
    assign w_db_go         = w_exec_dbcc_decrement && (w_dbcc_next_word == 16'hFFFF) &&
                             !w_branch_target[0];
    assign w_exec_dbcc_branch    = w_exec_dbcc_decrement && (w_dbcc_next_word != 16'hFFFF);

    assign w_ext_value = w_dec_opmode[0] ? {{16{w_sel_d_ea[15]}}, w_sel_d_ea[15:0]}
                                         : {{24{w_sel_d_ea[ 7]}}, w_sel_d_ea[ 7:0]};
    assign w_exec_clr_d  = r_retire && w_dec_is_clr &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_neg_d  = r_retire && w_dec_is_neg &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_not_d  = r_retire && w_dec_is_not &&
                           (w_dec_ea_mode == 3'b000);
    assign w_exec_tst_d  = r_retire && w_dec_is_tst &&
                           (w_dec_ea_mode == 3'b000);

    // MOVE/MOVEA. The source is any EA (Dn, An, #<data>, or memory); the destination
    // is Dn, An (MOVEA), or a data-alterable memory EA. MOVE.B from An, a PC-relative
    // or immediate destination, and invalid EAs are illegal instructions. With no
    // memory operand the move completes at retire; otherwise the execute sequencer
    // (EXECUTE_SEQUENCER below) reads the source and/or writes the destination
    // through the operand unit, and the register write-back happens when the source
    // read completes.
    assign w_mv           = w_dec_is_move || w_dec_is_movea;
    assign w_mv_dst_reg   = w_dec_is_movea || (w_dec_move_dest_mode == 3'b000);
    assign w_mv_illegal   = w_mv && (w_ea_illegal ||
                                     ((w_dec_move_size == 2'b00) && w_ea_is_an_direct) ||
                                     (!w_mv_dst_reg &&
                                      (w_dst_ea_illegal || !w_dst_ea_is_memory ||
                                       ((w_dec_move_dest_mode == 3'b111) &&
                                        (w_dec_move_dest_reg[2:1] == 2'b01)))));
    assign w_mv_ok        = w_mv && !w_mv_illegal;
    assign w_mv_seq       = w_mv_ok && (w_ea_is_memory || !w_mv_dst_reg);
    assign w_mv_src_now   = w_ea_is_dn_direct ? w_sel_d_ea
                          : w_ea_is_an_direct ? w_sel_a_ea : w_imm_val;
    assign w_mv_value     = ((r_xs == X_SRC) || (r_xs == X_LATE)) ? w_opu_rdat
                          : (r_xs == X_DST) ? r_xdata : w_mv_src_now;
    assign w_exec_move_reg   = (r_retire && w_mv_ok && !w_mv_seq && w_dec_is_move) ||
                               (w_xs_rd_done && w_mv_dst_reg && w_dec_is_move);
    assign w_exec_movea_reg  = (r_retire && w_mv_ok && !w_mv_seq && w_dec_is_movea) ||
                               (w_xs_rd_done && w_dec_is_movea);

    // Execute sequencer. Retire starts the read of a memory EA operand (MOVE's source,
    // or the ALU family's operand) -- or, for a MOVE with a register/immediate source,
    // the destination write. When the read completes:
    //   MOVE to a register, and ALU forms with a register result or none (CMP, CMPI,
    //   TST): the result is written back and the instruction ends;
    //   MOVE to memory: the destination EA is formed then -- after the source's
    //   (An)+/-(An) update, as on the 68000 -- and its write started;
    //   ALU read-modify-write forms: the result is written back to the address just
    //   read (r_xadr), whatever (An)+/-(An) did to An.
    // A word or long operand at an odd address is an address error instead of a bus
    // cycle; /BERR on either transfer is a bus error (via w_opu_err).
    // RESET (supervisor only; see w_exc_priv) holds the sequencer in X_RST, driving
    // o_rst_n low for 124 CPU clocks (248 i_clk periods), and ends when it rises. No
    // processor state changes.
    assign w_exec_reset = r_retire && w_dec_is_reset && w_sr_s;
    assign w_src_misaligned    = (w_ea_size != 2'b00) && w_ea_adr[0];
    assign w_mv_dst_misaligned = (w_dec_move_size != 2'b00) && w_dst_ea_adr[0];
    assign w_xs_gen       = r_retire && (w_mv_seq || w_ae_seq || w_sb_seq || w_sx_seq || w_md_seq);
    assign w_xs_start     = w_xs_gen || w_stk_push || w_ul_pop || w_mm_go || (r_retire && w_md_ok) || w_xy_go ||
                            w_exec_reset || w_mp_go || w_db_go;
    assign w_xs_rd_done   = (r_xs == X_SRC) && w_opu_done;
    // A last write ends the instruction as soon as it can't fail, two states before it
    // completes: the next one's first data cycle can then follow it with no idle clock.
    assign w_xs_wr_done   = (r_xs == X_DST) && (w_opu_done || (w_data_ending && w_opu_last));
    // When a MOVE takes its destination step: at retire, or when its source has been read --
    // from memory to a destination with words of its own, when those are here too (X_LATE,
    // Gate 14): the 68000 reads the last word of an (xxx).L after the source.
    assign w_mv_wr_go     = (w_xs_gen && !w_ea_is_memory) ||
                            (r_late ? ((r_xs == X_LATE) && (w_late_ok || r_late_here))
                                    : (w_xs_rd_done && !w_mv_dst_reg));
    assign w_xs_rd_start  = w_xs_gen && w_ea_is_memory && !w_src_misaligned;
    assign w_xs_wr_start  = (w_mv && w_mv_wr_go &&
                             !w_mv_dst_misaligned) ||
                            (w_xs_rd_done && (w_ae_wb || w_sb_wb || w_sx_wb));
    assign w_xs_done      = (w_xs_rd_done && !w_md && !w_xy && (w_mv ? w_mv_dst_reg : !(w_ae_wb || w_sb_wb || w_sx_wb))) ||
                            w_xs_wr_done || w_mm_done || w_md_fin || (w_xy_exec && w_xy_cmpm) ||
                            ((r_xs == X_RST) && (r_rst_cnt == 8'd1) && !w_rst_wait) || w_mp_done ||
                            ((r_xs == X_DB) && w_opu_done);
    assign w_op_rd_start  = w_xs_rd_start || w_ul_rd_start || w_xy_rd1;
    assign w_op_wr_start  = w_xs_wr_start || w_stk_wr_start;
    assign w_opaddr_err   = (w_xs_gen && w_ea_is_memory && w_src_misaligned) ||
                            (w_mv && w_mv_wr_go &&
                             w_mv_dst_misaligned) ||
                            (w_stk_push && w_reg_a7[0]) || (w_ul_pop && w_sel_a_ea[0]) ||
                            (w_mm_go && w_ea_adr[0]) ||
                            (w_xy_go && (w_xy_size != 2'b00) && w_xy_adr_y[0]) ||
                            ((r_xs == X_SRC) && w_opu_done && w_xy && (w_xy_size != 2'b00) && w_xy_adr_x[0]);
    // The PC an operand address error stacks is where the 68000's microcode has its PC
    // when the access faults, not the next instruction (SingleStepTests/m68000):
    //  - a source read, after any words ahead of the EA's own (an immediate, MOVE's
    //    destination words come after): the EA's extension words are not counted,
    //    except that (xxx).W and (xxx).L have moved it on by theirs; -(An) adds 2 for a
    //    byte or word;
    //  - MOVE's destination write: the next instruction, plus 2 when the destination
    //    has no extension words, minus 2 for (xxx).L from a memory source;
    //  - MOVEM, UNLK and ADDX/SUBX/CMPM: the next instruction plus 2.
    // CHK's odd operand (w_exc_addr_err) follows the source-read rule; JMP to an odd
    // address stacks the instruction + 2, JSR the next instruction. A long
    // -(An) that faults in ADDX/SUBX, MOVEM or MOVE's destination reports An + 2 (it
    // accesses the low word first). A MOVE's write fault stacks the SR with the flags
    // MOVE has set by then (w_mv_ae_sr). A MOVE.W to -(An) has already loaded the
    // next opcode into IR on the 68000, which its frame and status word carry (w_exc_ir_next):
    // the next instruction's assembly is started as usual, and the frame's first push waits
    // for the words due before the write.
    // With an odd SP (w_stk_push, w_sp_err) PEA and LINK stack the next instruction plus 2, JSR
    // and the returns the next instruction, and BSR its own address plus 2 (sw/golden).
    // A data cycle that ends in /BERR stops the 68000 at the same point as an odd address
    // would have, so its frame has the same PC, kept in r_ae_pc from the access's start.
    // The write of a read-modify-write follows the next instruction's prefetch, as MOVE's to
    // -(An) does: the next instruction plus 2. (sw/golden has all of these, from MAME. MOVEP
    // stacks its own address plus 2; a byte or word MOVE to -(An) the next opcode as IR.)
    // The first word at a branch, jump or return's destination that ends in /BERR stacks the
    // PC an odd destination would have; at an exception's handler, the vector's address.
    always_ff @(posedge i_clk or negedge i_rst_n) begin : ACCESS_PC
        if (!i_rst_n) r_ae_pc <= 32'd0;
        else if (i_ce && (r_retire || w_mv_wr_go || w_xs_rd_done)) r_ae_pc <= w_ae_pc;
    end : ACCESS_PC
    always_comb begin
        logic [31:0] src_base;
        src_base = w_fc_next_pc - {29'd0, w_ea_num_ext_words, 1'b0}
                 - (w_mv ? {29'd0, w_dst_ea_num_ext_words, 1'b0} : 32'd0);
        if ((w_xs_gen && w_ea_is_memory) || w_dec_is_chk)
            w_ae_pc = src_base
                    + ((w_dec_ea_mode == 3'd7 && w_dec_ea_reg == 3'd0) ? 32'd2
                    :  (w_dec_ea_mode == 3'd7 && w_dec_ea_reg == 3'd1) ? 32'd4
                    :  (w_ea_predec && (w_ea_size != 2'b10))           ? 32'd2 : 32'd0);
        else if (w_dec_is_jmp)                              // JMP: the instruction + 2
            w_ae_pc = src_base;
        else if (w_dec_is_bra || w_dec_is_bcc || w_dec_is_bsr || w_dec_is_movep)
            w_ae_pc = r_bnd_pc;                             // The instruction + 2
        else if (w_dec_is_jsr || w_dec_is_rts || w_dec_is_rtr || w_dec_is_rte || w_dec_is_dbcc)
            w_ae_pc = w_fc_next_pc;
        else if (w_mv)                                      // (xxx).L from memory: 2 short of it
            w_ae_pc = w_fc_next_pc + ((w_dst_ea_num_ext_words == 2'd0) ? 32'd2 : 32'd0)
                    - (((w_dst_ea_num_ext_words == 2'd2) && w_ea_is_memory) ? 32'd2 : 32'd0);
        else
            w_ae_pc = w_fc_next_pc + 32'd2;                 // PEA, LINK, UNLK, MOVEM, ADDX/SUBX/CMPM
    end
    assign w_mv_wr_ae = w_mv && w_mv_wr_go &&
                        w_mv_dst_misaligned && !(w_xs_gen && w_ea_is_memory && w_src_misaligned);
    assign w_ae_access = w_opaddr_adr +
                         ((((w_xy_go || w_xy) && !w_xy_cmpm && (w_xy_size == 2'b10)) ||
                           (w_mm_go && w_ea_predec && (w_mm_size == 2'b10)) ||
                           (w_mv_wr_ae && w_dst_ea_predec && (w_dec_move_size == 2'b10))) ? 32'd2 : 32'd0);
    assign w_exc_ir    = (w_opu_err && (r_xs == X_DST) && w_dst_ea_predec &&
                          (w_dec_move_size != 2'b10)) ? w_op : w_ir_opcode;
    assign w_exc_ir_next = w_mv_wr_ae && w_dst_ea_predec && (w_dec_move_size == 2'b01) && !w_exc_buserr;
    // The flags a MOVE has set when its write faults, as the 68000's microcode leaves
    // them (SingleStepTests/m68000): N and Z of the value with V and C clear, except
    // that a long MOVE has done less by then. To (An), (An)+ or (xxx).L from a
    // register or immediate it has set nothing (except (xxx).L from a register: all of
    // it); from memory to (An)/(An)+/(xxx).L, N and Z of the low word only; to
    // (d16,An)/(d8,An,Xn) from a register or immediate, N and Z with V and C kept.
    always_comb begin
        logic [2:0] dm, dr;
        logic       src_rimm, lo_n, lo_z, full_n, full_z;
        dm       = w_ir_opcode[8:6];
        dr       = w_ir_opcode[11:9];
        src_rimm = w_ea_is_dn_direct || w_ea_is_an_direct ||
                   ((w_dec_ea_mode == 3'd7) && (w_dec_ea_reg == 3'd4));
        lo_n     = w_mv_value[15];
        lo_z     = (w_mv_value[15:0] == 16'd0);
        full_n   = (w_dec_move_size == 2'b10) ? w_mv_value[31] : (w_dec_move_size == 2'b01) ? w_mv_value[15] : w_mv_value[7];
        full_z   = (w_dec_move_size == 2'b10) ? (w_mv_value == 32'd0)
                 : (w_dec_move_size == 2'b01) ? (w_mv_value[15:0] == 16'd0) : (w_mv_value[7:0] == 8'd0);
        w_mv_ae_sr = {w_sr[15:4], full_n, full_z, 2'b00};
        if (w_dec_move_size == 2'b10) begin
            if ((dm == 3'd2) || (dm == 3'd3) || ((dm == 3'd7) && (dr == 3'd1))) begin
                if (src_rimm && (dm != 3'd7))  w_mv_ae_sr = w_sr;
                else if (!src_rimm)            w_mv_ae_sr = {w_sr[15:4], lo_n, lo_z, 2'b00};
            end else if ((dm == 3'd5) || (dm == 3'd6)) begin
                if (src_rimm)                  w_mv_ae_sr = {w_sr[15:4], full_n, full_z, w_sr[1:0]};
            end
        end
    end
    assign w_opaddr_rd    = (w_xs_gen && w_ea_is_memory) || w_ul_pop || (w_mm_go && w_mm_load) || w_xy;
    assign w_opaddr_adr   = w_xy_go ? w_xy_adr_y : w_xy ? w_xy_adr_x
                          : w_stk_push ? w_sp_new : w_ul_pop ? w_sel_a_ea
                          : (w_opaddr_rd || w_mm_go) ? w_ea_adr : w_dst_ea_adr;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : EXECUTE_SEQUENCER
        if (!i_rst_n) begin
            r_xs       <= X_IDLE;
            r_xdata    <= 32'd0;
            r_xs_trace <= 1'b0;
            r_xadr     <= 32'd0;
            r_mm_rem   <= 16'd0;
            r_mm_adr   <= 32'd0;
            r_mm_last  <= 32'd0;
            r_mm_cur   <= 4'd0;
            r_mm_x     <= 1'b0;
            r_xsrc     <= 32'd0;
            r_rst_cnt  <= 8'd0;
            r_mp_idx   <= 2'd0;
            r_mp_cur   <= 2'd0;
            r_mp_adr   <= 32'd0;
        end else if (i_ce) begin
            if (w_mp_xfer) begin
                r_mp_cur <= w_mp_idx;
                r_mp_idx <= w_mp_idx - 2'd1;
                r_mp_adr <= w_mp_xadr + 32'd2;
            end
            if (w_exec_reset)          r_rst_cnt <= 8'd248;
            else if (r_xs == X_RST && !w_rst_wait) r_rst_cnt <= r_rst_cnt - 8'd1;
            if (w_xy_rd2) begin
                r_xsrc <= w_opu_rdat;
                r_xadr <= w_xy_adr_x;
            end
            if (w_mm_xfer) begin
                r_mm_rem  <= w_mm_src & ~(16'd1 << w_mm_bit);
                r_mm_last <= w_mm_xadr;
                r_mm_adr  <= w_mm_xx ? w_mm_xadr : w_ea_predec ? w_mm_xadr - w_mm_step : w_mm_xadr + w_mm_step;
                r_mm_x    <= w_mm_xx;
                r_mm_cur  <= {w_movem_is_a, w_movem_reg_num};
            end
            if (w_xs_start) r_xs_trace <= w_sr_t;
            if (w_xs_rd_start) r_xadr <= w_ea_adr;
            if (w_xs_wr_start) r_xdata <= w_mv_value;
            case (r_xs)
                X_IDLE: if (w_op_rd_start)      r_xs <= X_SRC;
                        else if (w_op_wr_start) r_xs <= X_DST;
                        else if (w_mm_first)    r_xs <= X_MM;
                        else if (w_md_start)    r_xs <= X_MD;
                        else if (w_exec_reset)  r_xs <= X_RST;
                        else if (w_mp_go)       r_xs <= X_MP;
                        else if (w_db_go)       r_xs <= X_DB;
                X_SRC:  if (w_opu_err || w_late_err) r_xs <= X_IDLE;
                        else if (w_opu_done)    r_xs <= w_xy_rd2 ? X_SRC2 : r_late ? X_LATE : w_xs_wr_start ? X_DST
                                                      : w_md_start ? X_MD : X_IDLE;
                X_SRC2: if (w_opu_err)          r_xs <= X_IDLE;
                        else if (w_opu_done)    r_xs <= w_xy_wr_start ? X_DST : X_IDLE;
                X_DST:  if (w_opu_err || w_xs_wr_done) r_xs <= X_IDLE;
                X_MM:   if (w_opu_err || w_mm_done)  r_xs <= X_IDLE;
                X_MD:   if (w_md_done)               r_xs <= X_IDLE;
                X_RST:  if (r_rst_cnt == 8'd1 && !w_rst_wait) r_xs <= X_IDLE;
                X_MP:   if (w_opu_err || w_mp_done)  r_xs <= X_IDLE;
                X_DB:   if (w_opu_err || w_opu_done) r_xs <= X_IDLE;
                X_LATE: if (w_late_err)              r_xs <= X_IDLE;
                        else if (w_mv_wr_go)         r_xs <= w_xs_wr_start ? X_DST : X_IDLE;
                default: r_xs <= X_IDLE;
            endcase
        end
    end : EXECUTE_SEQUENCER

    // ALU family with any EA (memory-operand slice 2). The EA field (opcode[5:0]) is
    // the source for <ea>,Dn / <ea>,An and the destination -- read, and for all but
    // CMPI/TST written back -- for Dn,<ea>, #<data>,<ea>, ADDQ/SUBQ, and the unary
    // ops. Register-direct forms keep their original paths (w_exec_alu_dn etc.);
    // this path adds An sources, #<data> operands, and memory EAs. EAs the 68000
    // doesn't allow are illegal instructions.
    assign w_ae_r   = (w_dec_is_add || w_dec_is_sub || w_dec_is_and || w_dec_is_or || w_dec_is_cmp) &&
                      !w_dec_opmode[2];
    assign w_ae_a   = w_dec_is_adda || w_dec_is_suba || w_dec_is_cmpa;
    assign w_ae_mdn = ((w_dec_is_add || w_dec_is_sub || w_dec_is_and || w_dec_is_or) && w_dec_opmode[2]) ||
                      w_dec_is_eor;
    assign w_ae_imm = w_dec_is_addi || w_dec_is_subi || w_dec_is_andi || w_dec_is_ori ||
                      w_dec_is_eori || w_dec_is_cmpi;
    assign w_ae_q   = w_dec_is_addq || w_dec_is_subq;
    assign w_ae_un  = w_dec_is_neg || w_dec_is_negx || w_dec_is_not || w_dec_is_clr;
    assign w_ae_tst = w_dec_is_tst;
    assign w_ae     = w_ae_r || w_ae_a || w_ae_mdn || w_ae_imm || w_ae_q || w_ae_un || w_ae_tst;
    assign w_ae_cmp = (w_ae_r && w_dec_is_cmp) || w_dec_is_cmpa || w_dec_is_cmpi || w_ae_tst;
    assign w_ae_illegal = w_ae &&
        (w_ea_illegal ||
         (w_ae_r && w_ea_is_an_direct && ((w_ea_size == 2'b00) || w_dec_is_and || w_dec_is_or)) ||
         ((w_ae_mdn || w_ae_imm || w_ae_q || w_ae_un || w_ae_tst) &&
          (w_ea_pc_rel || w_ea_is_immediate)) ||
         ((w_ae_imm || w_ae_un || w_ae_tst) && w_ea_is_an_direct) ||
         (w_ae_q && w_ea_is_an_direct && (w_ea_size == 2'b00)));
    assign w_ae_ok  = w_ae && !w_ae_illegal;
    assign w_ae_old = ((w_ae_r || w_dec_is_eor || w_ae_q || w_ae_un || w_ae_tst) && w_ea_is_dn_direct) ||
                      (w_ae_a && (w_ea_is_dn_direct || w_ea_is_an_direct)) ||
                      (w_ae_q && w_ea_is_an_direct);
    assign w_ae_now = r_retire && w_ae_ok && !w_ea_is_memory && !w_ae_old;
    assign w_ae_seq = w_ae_ok && w_ea_is_memory;
    assign w_ae_wb  = w_ae_seq && (w_ae_mdn || (w_ae_imm && !w_dec_is_cmpi) || w_ae_q || w_ae_un);
    assign w_ae_exec   = w_ae_now || (w_xs_rd_done && w_ae_seq);
    assign w_ae_wr_reg = w_ae_exec && !w_ae_cmp && (!w_ea_is_memory || w_ae_r || w_ae_a);
    assign w_ae_flags  = w_ae_exec && !(w_dec_is_adda || w_dec_is_suba);
    assign w_ae_ea_val = w_ea_is_dn_direct ? w_sel_d_ea
                       : w_ea_is_an_direct ? w_sel_a_ea
                       : w_ea_is_immediate ? w_imm_val : w_opu_rdat;
    assign w_ae_ea_sx  = w_dec_opmode[2] ? w_ae_ea_val : {{16{w_ae_ea_val[15]}}, w_ae_ea_val[15:0]};

    // Operand size of the EA field, and the EA's own extension words: for the
    // #<data>,<ea> instructions they follow the data (one word, two for .L).
    assign w_ea_size = w_mv   ? w_dec_move_size
                     : w_mm   ? w_mm_size
                     : w_sm   ? 2'b01
                     : w_bo   ? 2'b00
                     : w_sx   ? ((w_sx_scc || w_sx_tas || w_sx_nbcd) ? 2'b00 : 2'b01)
                     : w_md   ? 2'b01
                     : w_ae_a ? (w_dec_opmode[2] ? 2'b10 : 2'b01)
                     : w_ae   ? w_dec_opmode[1:0] : 2'b01;
    assign w_imm_val = (w_ea_size == 2'b00) ? {24'd0, w_fc_ext1[7:0]}
                     : (w_ea_size == 2'b01) ? {16'd0, w_fc_ext1}
                                            : {w_fc_ext1, w_fc_ext2};
    assign w_ea_ext1 = (w_bo_static || w_mm) ? w_fc_ext2
                     : !w_ae_imm   ? w_fc_ext1 : (w_ea_size == 2'b10) ? w_fc_ext3 : w_fc_ext2;
    assign w_ea_ext2 = (w_bo_static || w_mm) ? w_fc_ext3
                     : !w_ae_imm   ? w_fc_ext2 : (w_ea_size == 2'b10) ? w_fc_ext4 : w_fc_ext3;

    // Memory shifts (word, by one bit) and bit operations on a memory or #<data> EA
    // (byte; bit number modulo 8), memory-operand slice 3. BTST only reads (and
    // BTST Dn,#<data> needs no bus cycle at all); the rest write back to the address
    // read, like the ALU read-modify-write forms. The static bit number is the first
    // extension word, so the EA's own extension words follow it.
    assign w_sm          = w_dec_shift_mem && (w_dec_is_as || w_dec_is_ls || w_dec_is_rox || w_dec_is_ro);
    assign w_bo          = (w_dec_is_btst || w_dec_is_bchg || w_dec_is_bclr || w_dec_is_bset) &&
                           !w_ea_is_dn_direct;
    assign w_bo_static   = w_bo && !w_dec_bit_dynamic;
    assign w_sb          = w_sm || w_bo;
    assign w_sb_illegal  = w_sb && (w_ea_illegal || w_ea_is_an_direct ||
                                    ((w_sm || !w_dec_is_btst) && (w_ea_pc_rel || w_ea_is_immediate)) ||
                                    (w_bo_static && w_ea_is_immediate));
    assign w_sb_ok       = w_sb && !w_sb_illegal;
    assign w_sb_now      = r_retire && w_sb_ok && w_ea_is_immediate;
    assign w_sb_seq      = w_sb_ok && w_ea_is_memory;
    assign w_sb_wb       = w_sb_seq && !w_dec_is_btst;
    assign w_sb_exec     = w_sb_now || (w_xs_rd_done && w_sb_seq);
    assign w_sb_val      = w_ea_is_immediate ? w_imm_val : w_opu_rdat;

    // MOVE to CCR/SR from memory or #<data>, MOVE from SR to memory, Scc and TAS on
    // memory (slice 4). The writers read their EA first, as the 68000 does (it is a
    // read-modify-write for all three), then write back to the address read; the
    // MOVE-to forms only read. MOVE to SR stays privileged (w_exc_priv). TAS's read
    // and write are one indivisible bus cycle (w_data_rmw, mot_68000_bus_cycle_unit).
    assign w_sx_mfsr    = w_dec_is_move_from_sr && !w_ea_is_dn_direct;
    assign w_sx_mtccr   = w_dec_is_move_to_ccr  && !w_ea_is_dn_direct;
    assign w_sx_mtsr    = w_dec_is_move_to_sr   && !w_ea_is_dn_direct;
    assign w_sx_scc     = w_dec_is_scc          && !w_ea_is_dn_direct;
    assign w_sx_tas     = w_dec_is_tas          && !w_ea_is_dn_direct;
    assign w_sx         = w_sx_mfsr || w_sx_mtccr || w_sx_mtsr || w_sx_scc || w_sx_tas || w_sx_nbcd;
    assign w_sx_wr      = w_sx_mfsr || w_sx_scc || w_sx_tas || w_sx_nbcd;
    assign w_sx_illegal = w_sx && (w_ea_illegal || w_ea_is_an_direct ||
                                   (w_sx_wr && (w_ea_pc_rel || w_ea_is_immediate)));
    assign w_sx_ok      = w_sx && !w_sx_illegal && !(w_sx_mtsr && !w_sr_s);
    assign w_sx_now     = r_retire && w_sx_ok && w_ea_is_immediate;
    assign w_sx_seq     = w_sx_ok && w_ea_is_memory;
    assign w_sx_wb      = w_sx_seq && w_sx_wr;
    assign w_sx_exec    = w_sx_now || (w_xs_rd_done && w_sx_seq);
    assign w_sx_val     = w_ea_is_immediate ? w_imm_val : w_opu_rdat;
    assign w_sx_wdat    = w_sx_mfsr ? {16'd0, w_sr}
                        : w_sx_scc  ? {24'd0, {8{w_cond_true}}}
                        : w_sx_nbcd ? {24'd0, w_bcd_res}
                                    : w_bit_result;                   // TAS: byte | $80

    // PEA, LINK, UNLK, MOVEM (slice 5).
    //   PEA <ea> / LINK An,#d: one long write to SP-4 at retire, SP <- SP-4 then (LINK:
    //     An <- SP-4 on port B; when the write completes SP <- SP + d). LINK A7 pushes
    //     SP as it was before the decrement, as the 68000 does (MAME's microcoded core
    //     and the SingleStepTests vectors), not the Programmer's Reference Manual's
    //     decremented value.
    //   UNLK An: one long read at An; when it completes An <- (An) and SP <- An+4 (port
    //     B; for UNLK A7 the popped value wins).
    //   MOVEM: one transfer per set mask bit (X_MM), word or long, at increasing
    //     addresses -- or, for -(An), decreasing with the mask reversed
    //     (mot_68000_movem_unit). Word loads sign-extend to 32 bits. -(An)/(An)+ update
    //     An once, after the last transfer (port B), so a stored An is its original
    //     value and a loaded An is overwritten by the updated address, as on the 68000.
    //     The mask is the first extension word; the EA's own words follow it. A load ends
    //     with one word more read, at the address after the last register's, and dropped
    //     (w_mm_xx, r_mm_x), as on the 68000.
    assign w_pe_ok      = w_dec_is_pea && w_ea_is_memory && !w_ea_illegal && !w_ea_predec && !w_ea_postinc;
    assign w_pe_illegal = w_dec_is_pea && !w_pe_ok;
    assign w_sp_new     = w_reg_a7 - 32'd4;
    assign w_lk_val     = (w_dec_ea_reg == 3'b111) ? w_reg_a7 : w_sel_a_ea;
    assign w_stk_push   = r_retire && (w_pe_ok || w_dec_is_link);
    assign w_stk_wr_start = w_stk_push && !w_reg_a7[0];
    assign w_ul_pop     = r_retire && w_dec_is_unlk;
    assign w_ul_rd_start = w_ul_pop && !w_sel_a_ea[0];

    assign w_mm         = w_dec_is_movem;
    assign w_mm_load    = w_ir_opcode[10];
    assign w_mm_size    = w_ir_opcode[6] ? 2'b10 : 2'b01;
    assign w_mm_illegal = w_mm && (w_ea_illegal || !w_ea_is_memory ||
                                   (w_mm_load ? w_ea_predec : (w_ea_postinc || w_ea_pc_rel)));
    assign w_mm_ok      = w_mm && !w_mm_illegal;
    assign w_mm_go      = r_retire && w_mm_ok && (w_mm_load || (w_fc_ext1 != 16'd0));
    assign w_mm_src     = (r_xs == X_MM) ? r_mm_rem : w_fc_ext1;
    always_comb begin : MOVEM_LOWEST_BIT
        w_mm_bit = 4'd0;
        for (int b = 15; b >= 0; b--) if (w_mm_src[b]) w_mm_bit = 4'(b);
    end : MOVEM_LOWEST_BIT
    assign w_mm_more    = (r_mm_rem != 16'd0) || (w_mm_load && !r_mm_x);
    assign w_mm_xx      = w_mm_load && (w_mm_src == 16'd0);
    assign w_mm_first   = w_mm_go && !w_ea_adr[0];
    assign w_mm_next    = (r_xs == X_MM) && w_opu_done && w_mm_more;
    assign w_mm_xfer    = w_mm_first || w_mm_next;
    assign w_mm_done    = (r_xs == X_MM) && w_opu_done && !w_mm_more;
    assign w_mm_wb      = (r_xs == X_MM) && w_opu_done && w_mm_load && !r_mm_x;
    assign w_mm_xadr    = (r_xs == X_MM) ? r_mm_adr : w_ea_adr;
    assign w_mm_step    = (w_mm_size == 2'b10) ? 32'd4 : 32'd2;
    assign w_mm_regval  = !w_movem_is_a            ? w_reg_d[w_movem_reg_num]
                        : (w_movem_reg_num == 3'd7) ? w_reg_a7 : w_reg_a[w_movem_reg_num];
    assign w_mm_ldval   = (w_mm_size == 2'b10) ? w_opu_rdat : {{16{w_opu_rdat[15]}}, w_opu_rdat[15:0]};
    assign w_mm_an_final = w_ea_predec ? r_mm_last : r_mm_adr;

    // MOVEP Dx,(d16,Ay) / MOVEP (d16,Ay),Dx: Dx's bytes, most significant first, go to
    // or come from Ay+d16, +2, +4, +6 (two bytes for .W, four for .L) -- one byte-lane
    // cycle each, so any address is fine and the bytes between are never touched.
    // The sequencer runs the transfers in X_MP, like MOVEM. A load merges each byte
    // into Dx as it arrives (.W leaves Dx[31:16] alone). Flags are unaffected. The EA
    // field reads as An-direct (mode 001), so the address is formed here, not by the
    // EA unit; d16 is the extension word.
    assign w_mp       = w_dec_is_movep;
    assign w_mp_store = w_ir_opcode[7];
    assign w_mp_top   = w_ir_opcode[6] ? 2'd3 : 2'd1;
    assign w_mp_base  = w_sel_a_ea + {{16{w_fc_ext1[15]}}, w_fc_ext1};
    assign w_mp_go    = r_retire && w_mp;
    assign w_mp_fin   = (r_xs == X_MP) && w_opu_done;
    assign w_mp_done  = w_mp_fin && (r_mp_cur == 2'd0);
    assign w_mp_xfer  = w_mp_go || (w_mp_fin && (r_mp_cur != 2'd0));
    assign w_mp_idx   = (r_xs == X_MP) ? r_mp_idx : w_mp_top;
    assign w_mp_xadr  = (r_xs == X_MP) ? r_mp_adr : w_mp_base;
    assign w_mp_wbyte = 8'(w_sel_d_reg9 >> {w_mp_idx, 3'b000});
    assign w_mp_wb    = w_mp_fin && !w_mp_store;
    assign w_mp_ldval = (w_sel_d_reg9 & ~(32'h0000_00FF << {r_mp_cur, 3'b000})) |
                        ({24'd0, w_opu_rdat[7:0]} << {r_mp_cur, 3'b000});

    // MULU/MULS/DIVU/DIVS <ea>,Dn (slice 6): word source (Dn, #<data> or memory, read
    // first through the sequencer), result in Dn -- the 32-bit product, or
    // {remainder, quotient}. mot_68000_muldiv takes one cycle to multiply and 16 to
    // divide (X_MD waits for it). A zero divisor traps to vector 5 instead (the next
    // instruction's PC is stacked, and C is cleared first); on divide overflow Dn is
    // left unchanged and V is set.
    assign w_md         = w_dec_is_mulu || w_dec_is_muls || w_dec_is_divu || w_dec_is_divs;
    assign w_md_div     = w_dec_is_divu || w_dec_is_divs;
    assign w_md_illegal = w_md && (w_ea_illegal || w_ea_is_an_direct);
    assign w_md_ok      = w_md && !w_md_illegal;
    assign w_md_seq     = w_md_ok && w_ea_is_memory;
    assign w_md_src     = w_ea_is_immediate ? w_imm_val[15:0]
                        : w_ea_is_dn_direct ? w_sel_d_ea[15:0] : w_opu_rdat[15:0];
    assign w_md_ready   = (r_retire && w_md_ok && !w_ea_is_memory) || (w_xs_rd_done && w_md_seq);
    assign w_md_zdiv    = w_md_ready && w_md_div && (w_md_src == 16'd0);
    assign w_md_start   = w_md_ready && !w_md_zdiv;
    assign w_md_fin     = (r_xs == X_MD) && w_md_done;

    // ADDX/SUBX/ABCD/SBCD -(Ay),-(Ax) and CMPM (Ay)+,(Ax)+ (slice 7): the source is
    // read first (Ay stepped as that read starts), then the destination (Ax stepped,
    // from the already-updated registers, so Ax = Ay works), then the result is
    // written back to the destination address -- except for CMPM, which only sets
    // flags. A byte step on A7 is 2. The BCD instructions use mot_68000_bcd: ABCD/SBCD
    // Dy,Dx and NBCD Dn at retire, the memory forms through the sequencer (NBCD <ea>
    // as a single-operand read-modify-write, like the w_sx_* family).
    assign w_xy_addx  = w_dec_is_addx && w_dec_ea_mode[0];
    assign w_xy_subx  = w_dec_is_subx && w_dec_ea_mode[0];
    assign w_xy_abcd  = w_dec_is_abcd && w_dec_ea_mode[0];
    assign w_xy_sbcd  = w_dec_is_sbcd && w_dec_ea_mode[0];
    assign w_xy_cmpm  = w_dec_is_cmpm;
    assign w_xy       = w_xy_addx || w_xy_subx || w_xy_abcd || w_xy_sbcd || w_xy_cmpm;
    assign w_xy_bcd   = w_xy_abcd || w_xy_sbcd;
    assign w_xy_size  = w_xy_bcd ? 2'b00 : w_dec_opmode[1:0];
    assign w_xy_stepy = (w_xy_size == 2'b10) ? 32'd4 : (w_xy_size == 2'b01) ? 32'd2
                      : (w_dec_ea_reg == 3'b111) ? 32'd2 : 32'd1;
    assign w_xy_stepx = (w_xy_size == 2'b10) ? 32'd4 : (w_xy_size == 2'b01) ? 32'd2
                      : (w_dec_reg9 == 3'b111) ? 32'd2 : 32'd1;
    assign w_xy_adr_y = w_xy_cmpm ? w_sel_a_ea   : w_sel_a_ea   - w_xy_stepy;
    assign w_xy_adr_x = w_xy_cmpm ? w_sel_a_reg9 : w_sel_a_reg9 - w_xy_stepx;
    assign w_xy_go    = r_retire && w_xy;
    assign w_xy_rd1   = w_xy_go && !((w_xy_size != 2'b00) && w_xy_adr_y[0]);
    assign w_xy_rd2   = (r_xs == X_SRC) && w_opu_done && w_xy &&
                        !((w_xy_size != 2'b00) && w_xy_adr_x[0]);
    // ADDX/SUBX.L's -(Ay) faults with Ay unchanged (the word forms and CMPM step it)
    assign w_xy_ae1   = w_xy_go && (w_xy_size != 2'b00) && w_xy_adr_y[0] && (w_xy_cmpm || (w_xy_size != 2'b10));
    assign w_xy_ae2   = (r_xs == X_SRC) && w_opu_done && w_xy && (w_xy_size != 2'b00) && w_xy_adr_x[0];
    assign w_xy_exec  = (r_xs == X_SRC2) && w_opu_done;
    assign w_xy_wr_start = w_xy_exec && !w_xy_cmpm;

    assign w_sx_nbcd  = w_dec_is_nbcd && !w_ea_is_dn_direct;
    assign w_bcd_rr   = r_retire && (w_dec_is_abcd || w_dec_is_sbcd) && !w_dec_ea_mode[0];
    assign w_nbcd_d   = r_retire && w_dec_is_nbcd && w_ea_is_dn_direct;
    assign w_bcd_flags = (w_xy_exec && w_xy_bcd) || w_bcd_rr || w_nbcd_d || (w_sx_exec && w_sx_nbcd);
    assign w_bcd_op   = w_dec_is_nbcd ? 2'b10 : w_dec_is_sbcd ? 2'b01 : 2'b00;
    assign w_bcd_dst  = w_bcd_rr ? w_sel_d_reg9[7:0] : w_nbcd_d ? w_sel_d_ea[7:0] : w_opu_rdat[7:0];
    assign w_bcd_src  = w_bcd_rr ? w_sel_d_ea[7:0] : r_xsrc[7:0];

    // ANDI/ORI/EORI #<data>,CCR (not privileged).
    assign w_dec_is_imm_ccr = w_dec_is_ori_ccr || w_dec_is_andi_ccr || w_dec_is_eori_ccr;
    assign w_exec_imm_ccr   = r_retire && w_dec_is_imm_ccr;
    assign w_imm_ccr_wdat   = w_dec_is_andi_ccr ? (w_sr_ccr & w_fc_ext1[7:0])
                            : w_dec_is_ori_ccr  ? (w_sr_ccr | w_fc_ext1[7:0])
                                                : (w_sr_ccr ^ w_fc_ext1[7:0]);

    // The stack unit and the operand unit share the arbiter's second client port;
    // they never run at the same time.
    assign w_data_req  = w_stack_req || w_opu_bus_req;
    assign w_data_wr   = w_opu_bus_req ? w_opu_bus_wr   : w_stack_wr;
    assign w_data_adr  = w_opu_bus_req ? w_opu_bus_adr  : w_stack_adr;
    assign w_data_wdat = w_opu_bus_req ? w_opu_bus_wdat : w_stack_wdat;
    assign w_data_fc   = w_opu_bus_req ? {w_sr_s, w_opu_bus_program ? 2'b10 : 2'b01} : w_stack_fc;
    assign w_data_byte = w_opu_bus_req && w_opu_bus_byte;
    assign w_data_rmw  = w_opu_bus_req && !w_opu_bus_wr && w_sx_tas && w_sx_seq;

    // (An)+/-(An) register updates: the source's when its read starts (MOVE) or at
    // retire (CHK), the destination's when its write starts. An moves by the operand
    // size (the EA unit's adjust: 1, or 2 for a byte on A7; 2; 4).
    assign w_src_an_next = w_ea_predec ? w_ea_adr : w_ea_adr + w_ea_adjust;
    assign w_dst_an_next = w_dst_ea_predec ? w_dst_ea_adr : w_dst_ea_adr + w_dst_ea_adjust;
    // An odd address still updates An: the 68000 has stepped the register before the
    // address error is taken -- except a long (An)+, which faults with An unchanged
    // (SingleStepTests/m68000).
    assign w_src_an_step = (w_exec_chk_mem || w_xs_rd_start ||
                            (w_xs_gen && w_ea_is_memory && (w_ea_predec || (w_ea_size == 2'b01))) ||
                            (r_retire && w_dec_is_chk && w_ea_is_memory && !w_ea_illegal &&
                             !w_stack_busy && w_ea_adr[0])) &&
                           (w_ea_predec || w_ea_postinc);
    assign w_dst_an_step = (w_xs_wr_start ||
                            (w_mv && w_mv_wr_go &&
                             w_mv_dst_misaligned && w_dst_ea_predec && (w_dec_move_size == 2'b01))) &&
                           w_mv && (w_dst_ea_predec || w_dst_ea_postinc);

    // The destination EA's extension words follow the source EA's.
    // A PC-relative EA's base is the address of its own extension word. Its words
    // come last in every instruction except MOVE, where the destination's follow them
    // (e.g. MOVE.B d8(PC,Xn),(xxx).W).
    assign w_ea_pc_base = w_fc_next_pc - 32'd2 - (w_mv ? {29'd0, w_dst_ea_num_ext_words, 1'b0} : 32'd0);
    assign w_dst_ext1 = (w_ea_num_ext_words == 2'd0) ? (r_late ? w_now_ext1 : w_fc_ext1)
                      : (w_ea_num_ext_words == 2'd1) ? (r_late ? w_now_ext2 : w_fc_ext2)
                                                     : (r_late ? w_now_ext3 : w_fc_ext3);
    assign w_dst_ext2 = (r_late && !r_late_here)     ? w_fetch_bus_rdat     // Arriving now
                      : (w_ea_num_ext_words == 2'd0) ? (r_late ? w_now_ext2 : w_fc_ext2)
                      : (w_ea_num_ext_words == 2'd1) ? (r_late ? w_now_ext3 : w_fc_ext3)
                                                     : (r_late ? w_now_ext4 : w_fc_ext4);

    // EXG is always register-direct, so every form retires at the fetch boundary.
    assign w_exec_exg = r_retire &&
                        (w_dec_is_exg_dd || w_dec_is_exg_aa || w_dec_is_exg_da);

    // MOVE SR,<ea> / MOVE <ea>,CCR / MOVE <ea>,SR only retire here for the Dn-direct EA;
    // the memory-referencing forms wait on the sequencer and bus (Gate 9).
    assign w_exec_move_from_sr = r_retire && w_dec_is_move_from_sr &&
                                 (w_dec_ea_mode == 3'b000);
    assign w_exec_move_to_ccr  = r_retire && w_dec_is_move_to_ccr &&
                                 (w_dec_ea_mode == 3'b000);

    // Privileged forms are suppressed outside supervisor state; w_exc_priv (below)
    // raises the privilege-violation trap a real 68000 takes instead.
    assign w_exec_move_to_sr = r_retire && w_dec_is_move_to_sr &&
                               (w_dec_ea_mode == 3'b000) && w_sr_s;
    assign w_exec_move_usp   = r_retire && w_dec_is_move_usp && w_sr_s;
    assign w_exec_lea        = r_retire && w_dec_is_lea &&
                               w_ea_is_memory && !w_ea_predec && !w_ea_postinc && !w_ea_illegal;

    assign w_moveq_value = {{24{w_dec_moveq_data[7]}}, w_dec_moveq_data};
    assign w_quick_data  = (w_dec_reg9 == 3'b000) ? 32'd8 : {29'd0, w_dec_reg9};

    // Register reads named by the two opcode register fields. A7 reads the banked stack
    // pointer, so index 7 of the address file is taken from the register file's o_a7.
    always_comb begin : REG_SELECT
        w_sel_d_ea   = w_reg_d[w_dec_ea_reg];
        w_sel_d_reg9 = w_reg_d[w_dec_reg9];
        w_sel_a_ea   = (w_dec_ea_reg == 3'b111) ? w_reg_a7 : w_reg_a[w_dec_ea_reg];
        w_sel_a_reg9 = (w_dec_reg9   == 3'b111) ? w_reg_a7 : w_reg_a[w_dec_reg9];
    end : REG_SELECT

    // EXG Dx,Dy exchanges two data registers, EXG Ax,Ay two address registers, and
    // EXG Dx,Ay a data register with an address register.
    assign w_exg_rx = w_dec_is_exg_aa ? w_sel_a_reg9 : w_sel_d_reg9;
    assign w_exg_ry = w_dec_is_exg_dd ? w_sel_d_ea   : w_sel_a_ea;

    always_comb begin : MOVE_DATA_MUX
        w_move_data = w_moveq_value;
        if (w_dec_is_swap) begin
            w_move_data = w_sel_d_ea;
        end else if (w_exec_move_reg || w_exec_movea_reg || (w_xs_wr_done && w_mv)) begin
            w_move_data = w_mv_value;
        end
    end : MOVE_DATA_MUX

    assign w_move_reg_wdat = (w_dec_move_size == 2'b00) ? {w_sel_d_reg9[31:8], w_move_data[7:0]}
                            : (w_dec_move_size == 2'b01) ? {w_sel_d_reg9[31:16], w_move_data[15:0]}
                                                          : w_move_data;
    assign w_movea_wdat    = (w_dec_move_size == 2'b01) ? {{16{w_move_data[15]}}, w_move_data[15:0]}
                                                          : w_move_data;

    assign w_alu_an_src = w_dec_opmode[2]
                        ? ((w_dec_ea_mode == 3'b000) ? w_sel_d_ea : w_sel_a_ea)
                        : {{16{((w_dec_ea_mode == 3'b000) ? w_sel_d_ea[15] : w_sel_a_ea[15])}},
                           ((w_dec_ea_mode == 3'b000) ? w_sel_d_ea[15:0] : w_sel_a_ea[15:0])};

    // ALU operand routing. Two-operand ops present the destination on i_a and the source
    // on i_b; the single-operand ops read i_b only. The An quick forms use the whole
    // address register regardless of the encoded size and never post flags.
    always_comb begin : ALU_CONTROL
        w_alu_op         = ALU_OP_ADD;
        w_alu_size       = w_dec_opmode[1:0];
        w_alu_a          = w_sel_d_ea;
        w_alu_b          = w_quick_data;
        w_alu_writes_reg = 1'b0;
        w_alu_affects_x  = 1'b0;
        w_alu_sticky_z   = 1'b0;

        if (w_xy_exec && !w_xy_bcd) begin
            // ADDX/SUBX -(Ay),-(Ax) and CMPM: destination (second read) op source (first)
            w_alu_size       = w_xy_size;
            w_alu_a          = w_opu_rdat;
            w_alu_b          = r_xsrc;
            w_alu_affects_x  = !w_xy_cmpm;
            w_alu_sticky_z   = !w_xy_cmpm;
            w_alu_op         = w_xy_addx ? ALU_OP_ADDX : w_xy_subx ? ALU_OP_SUBX : ALU_OP_CMP;
        end
        else if (w_ae_exec) begin
            // ALU family with an An, #<data> or memory EA (see w_ae_* above). a is the
            // destination operand, b the source; unary ops and TST use b.
            w_alu_size       = w_ea_size;
            w_alu_writes_reg = w_ae_wr_reg;
            if (w_ae_r) begin
                w_alu_a         = w_sel_d_reg9;
                w_alu_b         = w_ae_ea_val;
                w_alu_affects_x = w_dec_is_add || w_dec_is_sub;
                if      (w_dec_is_add) w_alu_op = ALU_OP_ADD;
                else if (w_dec_is_sub) w_alu_op = ALU_OP_SUB;
                else if (w_dec_is_and) w_alu_op = ALU_OP_AND;
                else if (w_dec_is_or ) w_alu_op = ALU_OP_OR;
                else                   w_alu_op = ALU_OP_CMP;
            end else if (w_ae_a) begin
                w_alu_size = 2'b10;
                w_alu_a    = w_sel_a_reg9;
                w_alu_b    = w_ae_ea_sx;
                if      (w_dec_is_adda) w_alu_op = ALU_OP_ADD;
                else if (w_dec_is_suba) w_alu_op = ALU_OP_SUB;
                else                    w_alu_op = ALU_OP_CMP;
            end else if (w_ae_mdn) begin
                w_alu_a         = w_ae_ea_val;
                w_alu_b         = w_sel_d_reg9;
                w_alu_affects_x = w_dec_is_add || w_dec_is_sub;
                if      (w_dec_is_add) w_alu_op = ALU_OP_ADD;
                else if (w_dec_is_sub) w_alu_op = ALU_OP_SUB;
                else if (w_dec_is_and) w_alu_op = ALU_OP_AND;
                else if (w_dec_is_or ) w_alu_op = ALU_OP_OR;
                else                   w_alu_op = ALU_OP_EOR;
            end else if (w_ae_imm) begin
                w_alu_a         = w_ae_ea_val;
                w_alu_b         = w_imm_val;
                w_alu_affects_x = w_dec_is_addi || w_dec_is_subi;
                if      (w_dec_is_addi) w_alu_op = ALU_OP_ADD;
                else if (w_dec_is_subi) w_alu_op = ALU_OP_SUB;
                else if (w_dec_is_andi) w_alu_op = ALU_OP_AND;
                else if (w_dec_is_ori ) w_alu_op = ALU_OP_OR;
                else if (w_dec_is_eori) w_alu_op = ALU_OP_EOR;
                else                    w_alu_op = ALU_OP_CMP;
            end else if (w_ae_q) begin
                w_alu_a         = w_ae_ea_val;
                w_alu_b         = w_quick_data;
                w_alu_affects_x = 1'b1;
                w_alu_op        = w_dec_is_subq ? ALU_OP_SUB : ALU_OP_ADD;
            end else begin                      // NEG/NEGX/NOT/CLR/TST
                w_alu_a         = w_ae_ea_val;
                w_alu_b         = w_ae_ea_val;
                w_alu_affects_x = w_dec_is_neg || w_dec_is_negx;
                w_alu_sticky_z  = w_dec_is_negx;
                if      (w_dec_is_neg ) w_alu_op = ALU_OP_NEG;
                else if (w_dec_is_negx) w_alu_op = ALU_OP_NEGX;
                else if (w_dec_is_not ) w_alu_op = ALU_OP_NOT;
                else if (w_dec_is_clr ) w_alu_op = ALU_OP_CLR;
                else                    w_alu_op = ALU_OP_TST;
            end
        end
        else if (w_exec_addq_d || w_exec_subq_d) begin
            w_alu_op         = w_exec_subq_d ? ALU_OP_SUB : ALU_OP_ADD;
            w_alu_writes_reg = 1'b1;
            w_alu_affects_x  = 1'b1;
        end
        else if (w_exec_addq_a || w_exec_subq_a) begin
            w_alu_op         = w_exec_subq_a ? ALU_OP_SUB : ALU_OP_ADD;
            w_alu_size       = 2'b10;
            w_alu_a          = w_sel_a_ea;
            w_alu_writes_reg = 1'b1;
        end
        else if (w_exec_clr_d || w_exec_neg_d || w_exec_not_d || w_exec_tst_d) begin
            w_alu_b          = w_sel_d_ea;
            w_alu_writes_reg = !w_exec_tst_d;
            w_alu_affects_x  = w_exec_neg_d;
            if      (w_exec_clr_d) w_alu_op = ALU_OP_CLR;
            else if (w_exec_neg_d) w_alu_op = ALU_OP_NEG;
            else if (w_exec_not_d) w_alu_op = ALU_OP_NOT;
            else                   w_alu_op = ALU_OP_TST;
        end
        else if (w_exec_alu_dn) begin
            w_alu_a          = w_sel_d_reg9;
            w_alu_b          = w_sel_d_ea;
            w_alu_writes_reg = !w_dec_is_cmp;
            w_alu_affects_x  = w_dec_is_add || w_dec_is_sub;
            if      (w_dec_is_add) w_alu_op = ALU_OP_ADD;
            else if (w_dec_is_sub) w_alu_op = ALU_OP_SUB;
            else if (w_dec_is_and) w_alu_op = ALU_OP_AND;
            else if (w_dec_is_or ) w_alu_op = ALU_OP_OR;
            else                   w_alu_op = ALU_OP_CMP;
        end
        else if (w_exec_eor_dn) begin
            w_alu_op         = ALU_OP_EOR;
            w_alu_b          = w_sel_d_reg9;
            w_alu_writes_reg = 1'b1;
        end
        else if (w_exec_alu_an) begin
            w_alu_size       = 2'b10;
            w_alu_a          = w_sel_a_reg9;
            w_alu_b          = w_alu_an_src;
            w_alu_writes_reg = !w_dec_is_cmpa;
            if      (w_dec_is_adda) w_alu_op = ALU_OP_ADD;
            else if (w_dec_is_suba) w_alu_op = ALU_OP_SUB;
            else                    w_alu_op = ALU_OP_CMP;
        end
        else if (w_exec_addx_d || w_exec_subx_d) begin
            w_alu_op         = w_exec_subx_d ? ALU_OP_SUBX : ALU_OP_ADDX;
            w_alu_a          = w_sel_d_reg9;
            w_alu_b          = w_sel_d_ea;
            w_alu_writes_reg = 1'b1;
            w_alu_affects_x  = 1'b1;
            w_alu_sticky_z   = 1'b1;
        end
        else if (w_exec_negx_d) begin
            w_alu_op         = ALU_OP_NEGX;
            w_alu_b          = w_sel_d_ea;
            w_alu_writes_reg = 1'b1;
            w_alu_affects_x  = 1'b1;
            w_alu_sticky_z   = 1'b1;
        end
        else if (w_exec_ext_d) begin
            // TST reports N/Z for the already-extended value at the destination size.
            w_alu_op         = ALU_OP_TST;
            w_alu_size       = w_dec_opmode[0] ? 2'b10 : 2'b01;
            w_alu_b          = w_ext_value;
            w_alu_writes_reg = 1'b1;
        end
    end : ALU_CONTROL

    assign w_alu_wdat = (w_alu_size == 2'b00) ? {w_alu_a[31:8], w_alu_result[7:0]}
                       : (w_alu_size == 2'b01) ? {w_alu_a[31:16], w_alu_result[15:0]}
                                                 : w_alu_result;

    assign w_shift_op    = w_dec_is_ls  ? 2'b01
                         : w_dec_is_rox ? 2'b10
                         : w_dec_is_ro  ? 2'b11 : 2'b00;
    assign w_shift_count = w_sm           ? 6'd1                // memory form: by one
                         : w_dec_shift_ir ? w_sel_d_reg9[5:0]
                         : (w_dec_reg9 == 3'b000) ? 6'd8 : {3'b000, w_dec_reg9};
    assign w_shift_wdat = (w_dec_opmode[1:0] == 2'b00) ? {w_sel_d_ea[31:8], w_shift_result[7:0]}
                         : (w_dec_opmode[1:0] == 2'b01) ? {w_sel_d_ea[31:16], w_shift_result[15:0]}
                                                           : w_shift_result;
    assign w_bit_op      = w_dec_is_tas  ? 3'b100
                         : w_dec_is_bchg ? 3'b001
                         : w_dec_is_bclr ? 3'b010
                         : w_dec_is_bset ? 3'b011 : 3'b000;
    assign w_bit_num     = w_dec_bit_dynamic ? w_sel_d_reg9[4:0] : w_fc_ext1[4:0];
    assign w_tas_wdat   = {w_sel_d_ea[31:8], w_bit_result[7:0]};
    assign w_scc_wdat   = {w_sel_d_ea[31:8], {8{w_cond_true}}};
    assign w_dbcc_next_word = w_sel_d_ea[15:0] - 16'd1;
    assign w_dbcc_wdat  = {w_sel_d_ea[31:16], w_dbcc_next_word};

    // Rotates never touch X, and a zero count leaves it alone even for AS/LS/ROX, which
    // otherwise track C. Only the Dn-sourced count can be zero: the immediate form
    // encodes 1-8.
    assign w_shift_affects_x = !w_dec_is_ro && (w_shift_count != 6'd0);

    always_comb begin : RF_WRITE_PORT_A
        w_rf_wr_d   = 8'h00;
        w_rf_wr_a   = 7'h00;
        w_rf_wr_a7  = 1'b0;
        w_rf_wr_usp = 1'b0;
        w_rf_wdat  = w_move_data;

        if (w_stack_done && !r_stack_is_chk) begin
            w_rf_wr_a7 = 1'b1;
            w_rf_wdat = w_stack_sp;
        end
        else if (w_stk_wr_start) begin
            // PEA/LINK: SP <- SP - 4 as the push starts
            w_rf_wr_a7 = 1'b1;
            w_rf_wdat  = w_sp_new;
        end
        else if (w_xs_wr_done && w_dec_is_link) begin
            // LINK: SP <- SP + d once the push is done
            w_rf_wr_a7 = 1'b1;
            w_rf_wdat  = w_reg_a7 + {{16{w_fc_ext1[15]}}, w_fc_ext1};
        end
        else if (w_xs_rd_done && w_dec_is_unlk) begin
            // UNLK: An <- (An)
            w_rf_wdat = w_opu_rdat;
            if (w_dec_ea_reg == 3'b111) w_rf_wr_a7 = 1'b1;
            else                        w_rf_wr_a  = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_xy_rd1 || w_xy_ae1) begin
            // -(Ay)/(Ay)+ as the source read starts, or as it faults on an odd address
            // (CMPM's (Ay)+ then has moved by 2 whatever the size)
            w_rf_wdat = !w_xy_cmpm ? w_xy_adr_y
                      : w_sel_a_ea + (w_xy_ae1 ? 32'd2 : w_xy_stepy);
            if (w_dec_ea_reg == 3'b111) w_rf_wr_a7 = 1'b1;
            else                        w_rf_wr_a  = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_xy_rd2 || (w_xy_ae2 && !w_xy_cmpm && (w_xy_size != 2'b10))) begin
            // -(Ax)/(Ax)+ as the destination read starts, or as it faults
            w_rf_wdat = !w_xy_cmpm ? w_xy_adr_x : w_sel_a_reg9 + w_xy_stepx;
            // (CMPM's (Ax)+ and ADDX/SUBX.L's -(Ax) fault unstepped)
            if (w_dec_reg9 == 3'b111) w_rf_wr_a7 = 1'b1;
            else                      w_rf_wr_a  = 7'b000_0001 << w_dec_reg9;
        end
        else if (w_bcd_rr) begin
            // ABCD/SBCD Dy,Dx: Dx low byte
            w_rf_wdat = {w_sel_d_reg9[31:8], w_bcd_res};
            w_rf_wr_d = 8'b0000_0001 << w_dec_reg9;
        end
        else if (w_nbcd_d) begin
            // NBCD Dn: Dn low byte
            w_rf_wdat = {w_sel_d_ea[31:8], w_bcd_res};
            w_rf_wr_d = 8'b0000_0001 << w_dec_ea_reg;
        end
        else if (w_md_fin && !w_md_ovf) begin
            // MULU/MULS/DIVU/DIVS: Dn <- product or {remainder, quotient}
            w_rf_wdat = w_md_result;
            w_rf_wr_d = 8'b0000_0001 << w_dec_reg9;
        end
        else if (w_mp_wb) begin
            // MOVEP load: Dx with the byte just read merged in
            w_rf_wdat = w_mp_ldval;
            w_rf_wr_d = 8'b0000_0001 << w_dec_reg9;
        end
        else if (w_mm_wb) begin
            // MOVEM load: the register of the transfer just completed
            w_rf_wdat = w_mm_ldval;
            if (!r_mm_cur[3])                w_rf_wr_d  = 8'b0000_0001 << r_mm_cur[2:0];
            else if (r_mm_cur[2:0] == 3'd7)  w_rf_wr_a7 = 1'b1;
            else                             w_rf_wr_a  = 7'b000_0001 << r_mm_cur[2:0];
        end
        else if (w_ae_wr_reg) begin
            // ALU family result: Dn/An named by opcode[11:9] for <ea>,Dn / <ea>,An,
            // else the Dn EA itself (#<data>,Dn).
            w_rf_wdat = w_alu_wdat;
            if (w_ae_a) begin
                if (w_dec_reg9 == 3'b111) w_rf_wr_a7 = 1'b1;
                else                      w_rf_wr_a  = 7'b000_0001 << w_dec_reg9;
            end
            else if (w_ae_r) w_rf_wr_d = 8'b0000_0001 << w_dec_reg9;
            else             w_rf_wr_d = 8'b0000_0001 << w_dec_ea_reg;
        end
        else if (w_src_an_step) begin
            // Source (An)+/-(An) (CHK, MOVE)
            w_rf_wdat = w_src_an_next;
            if (w_dec_ea_reg == 3'b111) w_rf_wr_a7 = 1'b1;
            else                        w_rf_wr_a  = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_dst_an_step) begin
            // MOVE destination (An)+/-(An)
            w_rf_wdat = w_dst_an_next;
            if (w_dec_move_dest_reg == 3'b111) w_rf_wr_a7 = 1'b1;
            else                               w_rf_wr_a  = 7'b000_0001 << w_dec_move_dest_reg;
        end
        else if (w_exec_moveq) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_reg9;
        end
        else if (w_exec_swap) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_move_swap_result;
        end
        else if (w_exec_addq_d || w_exec_subq_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_clr_d || w_exec_neg_d || w_exec_not_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_addq_a || w_exec_subq_a) begin
            w_rf_wdat = w_alu_wdat;
            if (w_dec_ea_reg == 3'b111) w_rf_wr_a7 = 1'b1;
            else                        w_rf_wr_a  = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_exec_alu_dn && w_alu_writes_reg) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_reg9;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_eor_dn) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_alu_an && w_alu_writes_reg) begin
            w_rf_wdat = w_alu_wdat;
            if (w_dec_reg9 == 3'b111) w_rf_wr_a7 = 1'b1;
            else                      w_rf_wr_a  = 7'b000_0001 << w_dec_reg9;
        end
        else if (w_exec_addx_d || w_exec_subx_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_reg9;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_negx_d || w_exec_ext_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_alu_wdat;
        end
        else if (w_exec_shift_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_shift_wdat;
        end
        else if (w_exec_bit_d && !w_dec_is_btst) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_bit_result;
        end
        else if (w_exec_tas_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_tas_wdat;
        end
        else if (w_exec_scc_d) begin
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_scc_wdat;
        end
        else if (w_exec_dbcc_decrement && !(w_exec_dbcc_branch && w_branch_target[0])) begin
            // A DBcc whose branch goes to an odd address faults before it writes Dn.
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = w_dbcc_wdat;
        end
        else if (w_exec_move_reg || w_exec_movea_reg) begin
            w_rf_wdat = w_exec_movea_reg ? w_movea_wdat : w_move_reg_wdat;
            if      (w_dec_move_dest_mode == 3'b000) w_rf_wr_d  = 8'b0000_0001 << w_dec_move_dest_reg;
            else if (w_dec_move_dest_reg  == 3'b111) w_rf_wr_a7 = 1'b1;
            else                                     w_rf_wr_a  = 7'b000_0001 << w_dec_move_dest_reg;
        end
        else if (w_exec_exg) begin
            // Rx (opcode bits 11-9) receives Ry; port B handles the opposite direction.
            w_rf_wdat = w_exg_ry;
            if (!w_dec_is_exg_aa)             w_rf_wr_d  = 8'b0000_0001 << w_dec_reg9;
            else if (w_dec_reg9 == 3'b111)    w_rf_wr_a7 = 1'b1;
            else                              w_rf_wr_a  = 7'b000_0001 << w_dec_reg9;
        end
        else if (w_exec_move_from_sr) begin
            // MOVE SR,Dn is a word operation: the upper half of Dn is left alone.
            w_rf_wr_d  = 8'b0000_0001 << w_dec_ea_reg;
            w_rf_wdat = {w_sel_d_ea[31:16], w_sr};
        end
        else if (w_exec_move_usp) begin
            if (w_dec_ea_mode[0]) begin                 // opcode[3]=1: MOVE USP,An
                w_rf_wdat = w_reg_usp;
                if (w_dec_ea_reg == 3'b111) w_rf_wr_a7 = 1'b1;
                else                        w_rf_wr_a  = 7'b000_0001 << w_dec_ea_reg;
            end
            else begin                                  // opcode[3]=0: MOVE An,USP
                w_rf_wdat  = w_sel_a_ea;
                w_rf_wr_usp = 1'b1;
            end
        end
        else if (w_exec_lea) begin
            w_rf_wdat = w_ea_adr;
            if (w_dec_reg9 == 3'b111) w_rf_wr_a7 = 1'b1;
            else                      w_rf_wr_a  = 7'b000_0001 << w_dec_reg9;
        end
    end : RF_WRITE_PORT_A

    always_comb begin : RF_WRITE_PORT_B
        w_rf_wr_d_b  = 8'h00;
        w_rf_wr_a_b  = 7'h00;
        w_rf_wr_a7_b = 1'b0;
        w_rf_wdat_b = w_exg_rx;                        // Ry (opcode bits 2-0) receives Rx

        if (w_exec_exg) begin
            if      (w_dec_is_exg_dd)        w_rf_wr_d_b  = 8'b0000_0001 << w_dec_ea_reg;
            else if (w_dec_ea_reg == 3'b111) w_rf_wr_a7_b = 1'b1;
            else                             w_rf_wr_a_b  = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_stk_wr_start && w_dec_is_link && (w_dec_ea_reg != 3'b111)) begin
            // LINK: An <- SP - 4 (the frame pointer)
            w_rf_wdat_b = w_sp_new;
            w_rf_wr_a_b = 7'b000_0001 << w_dec_ea_reg;
        end
        else if (w_xs_rd_done && w_dec_is_unlk && (w_dec_ea_reg != 3'b111)) begin
            // UNLK: SP <- An + 4
            w_rf_wdat_b  = w_sel_a_ea + 32'd4;
            w_rf_wr_a7_b = 1'b1;
        end
        else if (w_mm_done && (w_ea_predec || w_ea_postinc)) begin
            // MOVEM -(An)/(An)+: An after the transfers (wins over a same-cycle load of An)
            w_rf_wdat_b = w_mm_an_final;
            if (w_dec_ea_reg == 3'b111) w_rf_wr_a7_b = 1'b1;
            else                        w_rf_wr_a_b  = 7'b000_0001 << w_dec_ea_reg;
        end
    end : RF_WRITE_PORT_B

    // MOVE (not MOVEA), MOVEQ, SWAP and the flag-setting ALU ops post size-qualified
    // flags; MOVE <ea>,CCR loads the CCR byte verbatim. EXG, MOVEA, MOVE SR,Dn, MOVE USP
    // and the ADDQ/SUBQ An forms leave the flags alone.
    assign w_ccr_load = w_stack_restore_ccr || w_exec_moveq || w_exec_swap || w_exec_addq_d || w_exec_subq_d ||
                        w_exec_clr_d || w_exec_neg_d || w_exec_not_d || w_exec_tst_d ||
                        w_exec_alu_dn || w_exec_eor_dn ||
                        w_exec_addx_d || w_exec_subx_d || w_exec_negx_d || w_exec_ext_d ||
                        w_exec_shift_d || w_exec_bit_d || w_exec_tas_d ||
                        (w_exec_alu_an && w_dec_is_cmpa) ||
                        w_exec_move_reg || w_exec_move_to_ccr || (w_xs_wr_done && w_mv) ||
                        w_ae_flags || w_exec_imm_ccr || w_sb_exec ||
                        (w_sx_exec && (w_sx_mtccr || w_sx_tas || w_sx_nbcd)) || w_md_fin ||
                        (w_xy_exec && !w_xy_bcd) || w_bcd_flags || w_chk_flags;

    always_comb begin : CCR_WDATA_MUX
        if (w_stack_restore_ccr)
            w_ccr_wdat = w_stack_ccr;
        else if (w_exec_move_to_ccr)
            w_ccr_wdat = w_sel_d_ea[7:0];
        else if (w_exec_imm_ccr)
            w_ccr_wdat = w_imm_ccr_wdat;
        else if (w_md_fin)
            // N/Z from the product/quotient, V = overflow, C = 0. On a divide overflow the
            // manual leaves N and Z undefined; the 68000 sets N and clears Z (MAME's
            // microcoded core; SingleStepTests).
            w_ccr_wdat = {3'b000, w_sr_x, w_md_ovf ? 1'b1 : w_md_n, w_md_ovf ? 1'b0 : w_md_z,
                          w_md_ovf, 1'b0};
        else if (w_sx_exec && w_sx_mtccr)
            w_ccr_wdat = w_sx_val[7:0];
        else if (w_chk_flags)
            // CHK within bounds: N is cleared, and the undefined Z, V and C too (the
            // 68000, as MAME's microcoded core and the SingleStepTests vectors have it).
            w_ccr_wdat = {3'b000, w_sr_x, 4'b0000};
        else if (w_bcd_flags)
            // BCD: C = X = decimal carry/borrow, Z cleared if nonzero (else unchanged)
            w_ccr_wdat = {3'b000, w_bcd_c, w_bcd_n, w_sr_z && (w_bcd_res == 8'd0), w_bcd_v, w_bcd_c};
        else if ((w_xy_exec && !w_xy_bcd) || w_ae_flags || w_exec_addq_d || w_exec_subq_d || w_exec_clr_d || w_exec_neg_d ||
                 w_exec_not_d  || w_exec_tst_d  || w_exec_alu_dn || w_exec_eor_dn ||
                 w_exec_alu_an || w_exec_addx_d || w_exec_subx_d || w_exec_negx_d ||
                 w_exec_ext_d)
            // ADDX/SUBX/NEGX only ever clear Z, so a zero result leaves a clear Z clear.
            w_ccr_wdat = {3'b000, w_alu_affects_x ? w_alu_x : w_sr_x,
                           w_alu_n, w_alu_sticky_z ? (w_alu_z && w_sr_z) : w_alu_z,
                           w_alu_v, w_alu_c};
        else if (w_exec_shift_d || (w_sb_exec && w_sm))
            w_ccr_wdat = {3'b000, w_shift_affects_x ? w_shift_x : w_sr_x,
                           w_shift_n, w_shift_z, w_shift_v, w_shift_c};
        else if (w_exec_bit_d || (w_sb_exec && w_bo))
            w_ccr_wdat = {3'b000, w_sr_x, w_sr_n, w_bit_z, w_sr_v, w_sr_c};
        else if (w_exec_tas_d || (w_sx_exec && w_sx_tas))
            // N/Z describe the byte as it was read, before the high bit is set.
            w_ccr_wdat = {3'b000, w_sr_x, w_bit_n, w_bit_z, 1'b0, 1'b0};
        else if (w_exec_swap)
            w_ccr_wdat = {3'b000, w_sr_x, w_move_swap_result[31],
                           (w_move_swap_result == '0), w_move_v, w_move_c};
        else
            w_ccr_wdat = {3'b000, w_sr_x, w_move_n, w_move_z, w_move_v, w_move_c};
    end : CCR_WDATA_MUX

    // Gate 8 exception sources and the frame each one stacks.
    //
    // Group 2 (stacked PC = next instruction):
    //   TRAP #n (vector 32+n), TRAPV when V=1 (7), and CHK (6). CHK <ea>,Dn compares
    //   Dn's low word, signed, against 0..<ea>. Dm and #<data> sources are checked at
    //   retire; a memory source is first read by the stack unit's READ op (after the
    //   (An)+/-(An) update), and checked when that read completes -- a trap then
    //   starts straight from that completion. CHK sets N as part of the instruction
    //   (Dn's sign bit in either trapping case) before exception processing, so the
    //   stacked SR carries the new N (w_exc_old_sr). Z/V/C are undefined in the manual;
    //   the 68000 clears them (as MAME's microcoded core does; SingleStepTests). A CHK
    //   that doesn't trap clears N, Z, V and C (w_chk_flags).
    // Group 1 (stacked PC = the faulting instruction itself -- which is what lets a
    // Line-A/Line-F handler read the opcode it is emulating):
    //   illegal instruction ($4AFC and every other undefined encoding, vector 4),
    //   Line A (10), Line F (11), and privilege violation (8) for MOVE to SR, MOVE USP
    //   RTE and ANDI/ORI/EORI to SR outside supervisor state.
    // Group 1, taken at an instruction boundary (stacked PC = next instruction):
    //   trace (9) when the finished instruction began with T=1, and interrupts (see
    //   INTERRUPT_INPUT/BOUNDARY above; the vector comes from the IACK cycle). Trace
    //   has priority; a pending interrupt is then taken before the trace handler's
    //   first instruction, at the boundary that entry itself ends on.
    // Group 0 (long 14-byte frame, see mot_68000_stack_unit):
    //   bus error (2) -- a fetch or stack-owned bus cycle ended in /BERR. Not gated by
    //   retire; it fires when the errored cycle completes. The frame records the
    //   faulting cycle's address, direction and function code as the arbiter latched
    //   them; I/N is 1 when the fault hit exception processing itself. Stacked PC is
    //   r_ae_pc for a data cycle, else w_pc (the instruction being fetched).
    //   address error (3) -- a JMP/JSR whose target is odd, or a CHK whose memory
    //   operand is at an odd address. None of them redirect or read in that case;
    //   the frame records the odd address as a read in program space (JMP/JSR, and
    //   PC-relative CHK) or data space. Stacked PC is the next instruction. Odd
    //   Bcc/BSR/DBcc targets and odd RTS/RTR-pulled PCs are not detected yet.
    // Entry forces S=1 and T=0 (interrupts also set I2-I0 to the level taken); RTE
    // restores the stacked SR unforced.
    assign w_ea_pc_rel    = (w_dec_ea_mode == 3'b111) && (w_dec_ea_reg[2:1] == 2'b01);
    assign w_chk_dn       = w_sel_d_reg9[15:0];
    assign w_chk_bound    = w_ea_is_immediate ? w_fc_ext1
                          : w_ea_is_dn_direct ? w_sel_d_ea[15:0]
                                              : w_stack_sr;           // READ's word
    assign w_exec_chk_mem = r_retire && w_dec_is_chk && w_ea_is_memory && !w_ea_illegal &&
                            !w_stack_busy && !w_ea_adr[0];
    assign w_chk_eval     = w_dec_is_chk &&
                            ((r_retire && (w_ea_is_dn_direct || w_ea_is_immediate)) ||
                             (w_stack_done && r_stack_is_chk));
    assign w_exc_chk      = w_chk_eval && ((w_chk_dn < 16'sd0) || (w_chk_dn > w_chk_bound));
    assign w_chk_flags    = w_chk_eval && !w_exc_chk;
    assign w_dec_is_imm_sr = w_dec_is_ori_sr || w_dec_is_andi_sr || w_dec_is_eori_sr;
    // CHK takes a data-mode source: An direct, or a reserved mode, is an illegal
    // instruction (vector 4, stacking CHK's own address).
    assign w_chk_illegal  = w_dec_is_chk && (w_ea_is_an_direct || w_ea_illegal);
    // A group-2 trap raised by the instruction itself (not a fault, trace or interrupt
    // arriving at the same time).
    assign w_exc_trap_traced = ((r_retire && (w_dec_is_trap || (w_dec_is_trapv && w_sr_v))) ||
                                w_exc_chk || w_md_zdiv) &&
                               !w_exc_buserr && !w_opaddr_err && !w_take_trace && !w_take_int &&
                               !w_take_adr_err;
    assign w_exc_priv     = !w_sr_s && (w_dec_is_move_to_sr || w_dec_is_move_usp || w_dec_is_rte ||
                                        w_dec_is_imm_sr || w_dec_is_stop || w_dec_is_reset);
    assign w_exc_addr_err = (w_dec_is_jmp && w_ea_is_memory && !w_ea_predec && !w_ea_postinc &&
                             !w_ea_illegal && w_ea_adr[0]) ||
                            (w_dec_is_jsr && w_ea_is_memory && !w_ea_predec && !w_ea_postinc &&
                             !w_ea_illegal && !w_stack_busy && w_ea_adr[0]) ||
                            (w_dec_is_chk && w_ea_is_memory && !w_ea_illegal &&
                             !w_stack_busy && w_ea_adr[0]);
    // A bus error while a group-0 frame is being stacked (or its vector fetched), or
    // during the reset vector load, is a double bus fault: the processor halts, drives
    // /HALT low, and floats the bus until reset -- no exception is taken.
    // So is an exception taken with SSP odd: its first push is an address error, whose own
    // frame meets the same SSP. No cycle of either reaches the bus.
    assign w_exc_halt     = w_exc_trigger && w_reg_ssp[0];
    assign w_double_fault = (w_stack_err && r_stack_fatal) || w_exc_halt;
    assign w_exc_buserr   = w_fc_err || (w_stack_err && !r_stack_fatal) || w_opu_err || w_late_err;
    // w_exc_chk carries its own timing (retire, or its operand read completing).
    assign w_exc_trigger  = (r_retire && (w_dec_is_illegal_instr || w_dec_illegal || w_mv_illegal || w_ae_illegal || w_sb_illegal ||
                                          w_sx_illegal || w_pe_illegal || w_mm_illegal || w_md_illegal ||
                                          w_chk_illegal ||
                                          w_exc_priv || w_dec_is_trap || (w_dec_is_trapv && w_sr_v) ||
                                          w_exc_addr_err)) ||
                            w_exc_chk || w_md_zdiv || w_opaddr_err || w_sp_err || w_exc_buserr || w_take_trace || w_take_int ||
                            w_take_adr_err;
    assign w_exc_group0   = w_exc_buserr || w_opaddr_err || w_sp_err || (r_retire && w_exc_addr_err) || w_take_adr_err;
    assign w_exc_pc_is_cur = w_exc_buserr || w_take_trace || w_take_int || w_take_adr_err ||
                             (r_retire && (w_dec_is_illegal_instr || w_dec_illegal || w_mv_illegal ||
                                           w_ae_illegal || w_sb_illegal || w_sx_illegal ||
                                           w_pe_illegal || w_mm_illegal || w_md_illegal || w_chk_illegal ||
                                           w_exc_priv));
    // Group-0 status word: {R/W (1=read), I/N (1=not an instruction), FC2-FC0}.
    // Bits 15-5 are undefined on the 68000; it leaves the instruction register's bits
    // there (as MAME's microcoded core does), so they are IR[15:5].
    assign w_exc_status   = w_exc_buserr
                            ? {w_exc_ir[15:5], w_fault_rd, (w_stack_err && w_stack_proc_exc) || w_fc_err_g1, w_fault_fc}
                            : w_take_adr_err                     // A prefetch: program read
                            ? {w_exc_ir[15:5], 1'b1, 1'b0, w_sr_s, 2'b10}
                            : w_sp_err
                            ? {w_exc_ir[15:5], !(w_dec_is_bsr || w_dec_is_jsr), 1'b0, w_sr_s, 2'b01}
                            : w_opaddr_err
                            ? {w_exc_ir[15:5], w_opaddr_rd, 1'b0, w_sr_s,
                               (w_opaddr_rd && w_ea_pc_rel) ? 2'b10 : 2'b01}
                            : {w_exc_ir[15:5], 1'b1, 1'b0, w_sr_s,
                               (w_dec_is_chk && !w_ea_pc_rel) ? 2'b01 : 2'b10};
    // The handler's first word failing is still inside a group 1 exception or an interrupt (I/N = 1),
    // but not inside a trap, CHK, TRAPV or divide by zero (sw/golden).
    assign w_fc_err_g1    = w_fc_err && r_win_exc &&
                            !((w_stack_vector >= 8'd5) && (w_stack_vector <= 8'd7)) && (w_stack_vector[7:4] != 4'h2);
    assign w_exc_access   = w_exc_buserr ? {8'd0, w_fault_adr}
                          : w_take_adr_err ? w_pc
                          : w_sp_err ? ((w_dec_is_bsr || w_dec_is_jsr) ? w_reg_a7 - 32'd4 : w_reg_a7)
                          : w_opaddr_err ? w_ae_access : w_ea_adr;
    // The SR as it stands when exception processing begins: w_sr, except that CHK
    // updates N first. Gated by !w_exc_buserr since a bus error can arrive on the
    // same cycle a CHK happens to be retiring.
    assign w_exc_old_sr   = (w_exc_chk && !w_exc_buserr)  ? {w_sr[15:4], w_chk_dn[15], 3'b000}
                          : (w_md_zdiv && !w_exc_buserr) ? {w_sr[15:4], 1'b0, w_dec_is_divs, 2'b00} // DIVx: Z = DIVS
                          : (w_opaddr_err && w_mv_wr_ae && !w_exc_buserr) ? w_mv_ae_sr
                                                         : w_sr;
    // Bus error and trace are checked before the decode-based sources: those decode
    // flags stay asserted after their instruction retires, so they must only win on
    // their own retire cycle. w_dec_is_trapv doesn't re-check w_sr_v: decoder flags
    // are mutually exclusive per opcode, so reaching it means TRAPV's own term fired.
    // Interrupt entry ignores this mux (the vector comes from the IACK cycle).
    assign w_exc_vector  = w_exc_buserr         ? 8'd2
                          : w_take_adr_err      ? 8'd3
                          : w_take_trace        ? 8'd9
                          : (w_exc_addr_err || w_opaddr_err || w_sp_err) ? 8'd3
                          : w_exc_chk           ? 8'd6
                          : w_md_zdiv           ? 8'd5
                          : w_exc_priv          ? 8'd8
                          : w_dec_is_trap        ? (8'd32 + {4'd0, w_dec_disp8[3:0]})
                          : w_dec_is_trapv       ? 8'd7
                          : (w_dec_line == 4'hA) ? 8'd10
                          : (w_dec_line == 4'hF) ? 8'd11 : 8'd4;

    // ANDI/ORI/EORI #data,SR (supervisor only; see w_exc_priv). The status register
    // itself forces the reserved bits back to 0.
    assign w_exec_imm_sr = r_retire && w_dec_is_imm_sr && w_sr_s;
    assign w_imm_sr_wdat = w_dec_is_andi_sr ? (w_sr & w_fc_ext1)
                         : w_dec_is_ori_sr  ? (w_sr | w_fc_ext1)
                                            : (w_sr ^ w_fc_ext1);

    // RTE restores the whole SR exactly as pushed (no forcing, unlike entry).
    assign w_sr_load  = w_exec_move_to_sr || w_exec_imm_sr || w_exc_trigger || w_stack_restore_sr ||
                        (w_sx_exec && w_sx_mtsr) || w_exec_stop;
    assign w_sr_wdat = w_take_int           ? {1'b0, w_sr[14], 1'b1, w_sr[12:11], w_int_level, w_sr[7:0]}
                     : w_exc_trigger        ? {1'b0, w_exc_old_sr[14], 1'b1, w_exc_old_sr[12:0]}
                     : w_stack_restore_sr   ? w_stack_sr
                     : w_exec_imm_sr        ? w_imm_sr_wdat
                     : w_exec_stop          ? w_fc_ext1
                     : w_sx_mtsr            ? w_sx_val[15:0]
                                             : w_sel_d_ea[15:0];

    // Function codes: program space for fetches, data space for stack/vector
    // traffic, CPU space (111) for interrupt acknowledge; bit 2 is S. The reset
    // vector load uses supervisor program space.
    // Instruction fetch control. An instruction with bus work of its own (a sequenced
    // one) always falls through to the next word, so the next prefix is assembled while
    // it runs, and armed at its boundary. An assembly for the right PC is armed; anything
    // else is restarted (armed) at the PC the boundary resolved. (A MOVE whose own last words
    // are still to be read starts it when they are here; one that writes SR or CCR does
    // not, since the words after it are read again.)
    // A call knows its destination at retire. JSR's prefix is assembled at once: its first
    // word is read before the return address is pushed. BSR reads there after its pushes.
    assign w_early_ok     = (!w_exc_trigger && !w_opaddr_err && !r_late && !r_flush) || w_exc_ir_next;
    assign w_early_start  = (r_retire && (w_xs_start || w_exec_jsr) && !w_exec_reset && w_early_ok) ||
                            w_late_start || r_bsr_go || w_ret_go;
    assign w_arm_hit      = w_fc_asm_v && (w_fc_asm_pc == w_pc_wdat) && !r_exc;
    // Where a trace or an interrupt may be taken, the 68000 has read the next instruction's
    // two words by then, at a jump's destination too: their assembly is started all the same,
    // and armed if nothing is taken.
    assign w_bnd_start    = w_boundary && w_boundary_defer && !w_next_pc_odd && !w_exec_stop && !w_arm_hit;
    assign w_fc_start     = w_early_start || w_bnd_start || (w_fetch_start && !w_arm_hit);
    assign w_fc_start_arm = !w_early_start && !w_bnd_start;
    assign w_fc_arm       = w_fetch_start && w_arm_hit;
    assign w_fc_pc        = !w_early_start ? w_pc_wdat
                          : w_exec_jsr     ? w_ea_adr
                          : r_bsr_go       ? w_branch_target
                          : w_ret_go       ? w_ret_pc
                                           : w_fc_next_pc;
    // After a change of flow, even one to the next word, everything is read afresh.
    always_ff @(posedge i_clk or negedge i_rst_n) begin : FETCH_FC
        if (!i_rst_n)   r_fetch_fc <= 3'b110;
        else if (i_ce)  r_fetch_fc <= w_fetch_fc;
    end : FETCH_FC
    assign w_bnd_flush    = w_retire_redirect || (w_stack_done && !r_stack_is_chk) || r_flush;
    assign w_fc_flush     = w_early_start ? (w_exec_jsr || r_bsr_go || w_ret_go)
                                          : (w_boundary ? w_bnd_flush : r_bnd_flush);

    // Gate 14: the program limit. The words of the program are read in sequence up to r_lim
    // and no further, and a data cycle goes out only when all of them have (w_data_ok), so
    // the two together fix the order of the bus cycles. A committed instruction brings its
    // schedule; each data cycle that goes out counts it on, and after the last one the next
    // instruction's two words are read. The next instruction's own limit applies as soon as
    // its opcode is known, if nothing can come between the two: its further words are read in
    // its own time on the 68000, after everything this one does.
    // An exception leaves the limit as it is: the words due before the access that failed
    // are read, then the frame is pushed.
    assign w_sch_lim    = w_sch_end + {{20{w_sch_g1[2]}}, w_sch_g1, 1'b0};
    assign w_sch_done   = !r_hold && !r_multi && !r_div && (r_n1 == 3'd0) && (r_n2 == 2'd0) && !r_exc;
    // TRAPV reads its last word whether it traps or not, in supervisor state if it does.
    assign w_trapv_taken = r_retire && w_dec_is_trapv && w_sr_v;
    assign w_multi_last = w_mm_xfer ? (w_mm_xx || (!w_mm_load && ((w_mm_src & (w_mm_src - 16'd1)) == 16'd0)))
                        : w_mp_xfer ? (w_mp_idx == 2'd0) : r_multi_last;
    // A return starts reading at its destination in the state it has the address.
    assign w_ret_go     = w_ret_now && !w_ret_pc[0];
    assign w_late_ok    = w_late_wait && w_pf_done_now && !w_pf_err_now;
    assign w_late_start = r_late && r_late_here && !r_nxt && !r_exc && (r_xs != X_IDLE);
    assign w_late_err   = r_late && w_late_bad && !r_exc && ((r_xs == X_SRC) || (r_xs == X_LATE));
    assign w_late_hold  = (w_late_any && w_pf_done_now && w_pf_err_now) || (r_late && w_late_bad && !r_exc);
    assign w_data_ok    = w_pf_data_ok && !w_late_hold;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : BUS_SCHEDULE
        if (!i_rst_n) begin
            r_lim        <= 24'd0;
            r_np         <= 24'd0;
            r_g2         <= 3'sd0;
            r_n1         <= 3'd0;
            r_n2         <= 2'd0;
            r_hold       <= 1'b0;
            r_multi      <= 1'b0;
            r_div        <= 1'b0;
            r_flush      <= 1'b0;
            r_exc        <= 1'b0;
            r_nxt        <= 1'b0;
            r_free       <= 1'b0;
            r_bsr_n      <= 2'd0;
            r_bsr_go     <= 1'b0;
            r_bnd_flush  <= 1'b0;
            r_multi_last <= 1'b0;
            r_late       <= 1'b0;
            r_late_here  <= 1'b0;
        end else if (i_ce) begin
            r_multi_last <= w_multi_last;
            if (w_late_ok) r_late_here <= 1'b1;
            if (w_boundary) r_bnd_flush <= w_bnd_flush;
            if (w_exec_bsr && !w_branch_target[0])   r_bsr_n <= 2'd2;
            else if (w_stack_bus_err)                r_bsr_n <= 2'd0;
            else if (w_data_grant && (r_bsr_n != 2'd0)) r_bsr_n <= r_bsr_n - 2'd1;
            r_bsr_go <= (r_bsr_n == 2'd1) && w_data_grant;

            if (w_fc_valid) begin
                r_lim   <= w_sch_lim;
                r_np    <= w_sch_end;
                r_g2    <= w_sch_g2;
                r_n1    <= w_sch_n1;
                r_n2    <= w_sch_n2;
                r_hold  <= w_sch_hold;
                r_multi <= w_sch_multi;
                r_div   <= w_sch_div;
                r_flush <= w_sch_flush;
                r_late  <= (w_sch_late != 2'd0);
                r_late_here <= w_late_ok || (w_late_all && !w_late_bad);
                r_exc   <= 1'b0;
                r_nxt   <= 1'b0;
                r_free  <= 1'b0;
            end else if (w_fc_start && (!w_early_start || w_exec_jsr || r_bsr_go || w_ret_go)) begin
                // The next instruction is there: its two words, or for JSR one, then its
                // two pushes, then the other
                r_np    <= w_fc_pc[23:0];
                r_lim   <= w_fc_pc[23:0] + (w_exec_jsr ? 24'd2 : 24'd4);
                r_n1    <= w_exec_jsr ? 3'd2 : 3'd0;
                r_n2    <= 2'd0;
                r_hold  <= 1'b0;
                r_multi <= 1'b0;
                r_div   <= 1'b0;
                r_flush <= 1'b0;
                r_exc   <= 1'b0;
                r_nxt   <= 1'b1;
                r_free  <= w_fc_start_arm;
            end else begin
                if (w_early_start) r_nxt  <= 1'b1;
                if (w_fc_arm)      r_free <= 1'b1;
                if (w_stack_start && (w_exc_trigger || w_boot_trigger)) r_exc <= 1'b1;
                if (w_trapv_taken) r_lim <= r_np + 24'd4;
                if (w_fc_arm && !w_sch_done) begin
                    // It ended with fewer data cycles than its schedule has
                    r_lim   <= r_np + 24'd4;
                    r_n1    <= 3'd0;
                    r_n2    <= 2'd0;
                    r_hold  <= 1'b0;
                    r_multi <= 1'b0;
                    r_div   <= 1'b0;
                end else if (r_nxt && w_op_v && w_sch_done &&
                             (r_free || (!w_sr_t && !w_int_could_take && !w_exc_trigger && !r_boundary_hold))) begin
                    r_lim <= w_sch_lim;
                end else if (r_div && w_md_start) begin
                    r_div <= 1'b0;
                    r_lim <= r_np + 24'd4;
                end else if (w_data_grant && !r_exc && !r_hold) begin
                    if (r_multi) begin
                        if (w_multi_last && w_opu_last) begin
                            r_multi <= 1'b0;
                            r_lim   <= r_np + 24'd4;
                        end
                    end else if (r_n1 != 3'd0) begin
                        r_n1 <= r_n1 - 3'd1;
                        if (r_n1 == 3'd1)
                            r_lim <= r_np + ((r_n2 == 2'd0) ? 24'd4 : {{20{r_g2[2]}}, r_g2, 1'b0});
                    end else if (r_n2 != 2'd0) begin
                        r_n2 <= r_n2 - 2'd1;
                        if (r_n2 == 2'd1) r_lim <= r_np + 24'd4;
                    end
                end
            end
        end
    end : BUS_SCHEDULE
    // Gate 13 timing governor. Each instruction owns a window that begins when its prefix
    // is committed and ends when the next one is, and the cycle table says how long it is
    // on the real chip. The bus cycles themselves run as fast as the engine allows; the
    // governor holds the next instruction's delivery (and any trace or interrupt taken at
    // the boundary) until the window has run its time, so the instruction takes exactly
    // the datasheet's clocks. An instruction that takes longer is not shortened, but the next
    // ones are, until the time is made up: the chip starts an instruction with two words of
    // it read and reads the rest in the instruction's own time, while this core starts it
    // with the whole prefix, so after a change of flow the prefix's third and later words
    // are read in the window before. Its delivery waits for those reads' four clocks each too
    // (w_sch_extra), so that it is as late as they make it and no less: every instruction's
    // bus cycles fall where the chip has them. r_win_over holds the overrun and starts the next
    // window's count. Time the bus was granted away or halted, or spent in STOP or RESET, is
    // real and is not made up (wait clocks never enter the count).
    // An exception has a window of its own: it begins at the entry when it is taken at a
    // boundary (interrupt, trace, address error, bus error, reset), and is the
    // instruction's own when the instruction raises it (TRAP, CHK, privilege, illegal).
    // The values the table reads from the registers are captured at retire, before the
    // instruction changes them.
`ifdef GOV_OFF
    localparam int WIN_K = 1000;
`else
    localparam int WIN_K = 3;                   // Calibration: states of pipeline between the
`endif
                                                // gate and the commit it releases
    assign w_t_cc    = r_retire ? w_cond_true             : r_t_cc;
    assign w_t_dbx   = r_retire ? (w_sel_d_ea[15:0] == 16'd0) : r_t_dbx;
    assign w_t_cnt   = r_retire ? w_sel_d_reg9[5:0]       : r_t_cnt;
    assign w_t_bit   = r_retire ? w_bit_num[4]            : r_t_bit;
    assign w_win_restart = w_stack_start && (w_boot_trigger || w_take_int || w_take_trace ||
                                             w_take_adr_err || w_exc_buserr);
    // CHK's microcode tests bound - Dn first, by its sign alone, and traps sooner if it is
    // negative; a negative Dn that passes is found two clocks later.
    assign w_chk_below   = (w_chk_bound - w_chk_dn) < 16'sd0;
    assign w_win_clocks  = r_win_exc ? w_ct_exc_clocks : w_ct_clocks;
    // An exception taken at a boundary is entered a state before the commit that would have
    // ended the window there: its own window is that state longer.
    assign w_win_states  = {1'b0, w_win_clocks, r_win_exc && r_win_bnd};
    assign w_win_at_bnd  = w_boot_trigger || w_take_int || w_take_trace || w_take_adr_err;

    localparam logic signed [11:0] WIN_CARRY_MAX = 12'sd63;
    // A bus error's 50 clocks run from the end of the cycle that failed to the handler's
    // first instruction. These are the states gone by when its window opens: two for an
    // operand or stack cycle, but a fetch's error is held until the program reaches the word,
    // so it is counted (up to 15: one read ahead long before is not made up).
    localparam logic [9:0] BERR_LAG_DATA  = 10'd2;
    logic [3:0] r_ferr_age;
    logic [9:0] w_berr_lag;
    assign w_berr_lag    = w_fc_err ? {6'd0, r_ferr_age} + 10'd1 : BERR_LAG_DATA;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : FETCH_ERROR_AGE
        if (!i_rst_n) begin
            r_ferr_age <= 4'd0;
        end else if (i_ce) begin
            if (w_fc_cancel || w_win_restart || (w_pf_done && !w_pf_err)) r_ferr_age <= 4'd0;
            else if (((w_pf_done && w_pf_err) || (r_ferr_age != 4'd0)) && (r_ferr_age != 4'd15))
                r_ferr_age <= r_ferr_age + 4'd1;
        end
    end : FETCH_ERROR_AGE
    assign w_win_stall   = w_bus_hold || w_bus_release || w_bus_float || r_stopped || (r_xs == X_RST);

    assign w_win_carry   = (r_win_void || w_win_stall || (r_win_over <= 12'sd0)) ? 10'd0
                         : (r_win_over > WIN_CARRY_MAX) ? WIN_CARRY_MAX[9:0] : r_win_over[9:0];

    always_ff @(posedge i_clk or negedge i_rst_n) begin : WINDOW
        if (!i_rst_n) begin
            r_win_cnt <= 10'd0;
            r_win_ok  <= 1'b0;
            r_win_go  <= 1'b0;
            r_win_exc <= 1'b0;
            r_win_vec <= 8'd0;
            r_win_bnd <= 1'b0;
            r_win_ae2 <= 1'b0;
            r_win_over <= 12'sd0;
            r_win_void <= 1'b0;
            r_t_cc    <= 1'b0;
            r_t_dbx   <= 1'b0;
            r_t_cnt   <= 6'd0;
            r_t_bit   <= 1'b0;
            r_t_chk   <= 1'b0;
        end else if (i_ce) begin
            if (r_retire) begin
                r_t_cc  <= w_cond_true;
                r_t_dbx <= (w_sel_d_ea[15:0] == 16'd0);
                r_t_cnt <= w_sel_d_reg9[5:0];
                r_t_bit <= w_bit_num[4];
            end
            if (w_exc_chk)
                r_t_chk <= w_chk_dn[15] && !w_chk_below;
            if (w_win_restart)
                r_win_cnt <= w_win_at_bnd ? w_win_carry : w_berr_lag;
            else if (w_fc_valid)
                r_win_cnt <= w_win_carry;
            else if (r_win_cnt != 10'h3FF && !w_bus_wait)       // /DTACK wait clocks add to the time
                r_win_cnt <= r_win_cnt + 10'd1;
            // The count reaches 2 x clocks - 1 in the state an exact window ends; this is
            // registered, so it is worked out a state early.
            r_win_over <= $signed({2'b00, r_win_cnt}) + (w_bus_wait ? 12'sd1 : 12'sd2)
                        - $signed({1'b0, w_win_states});
            r_win_void <= !w_fc_valid && !w_win_restart && (r_win_void || w_win_stall);
            // A multiply or divide has no time until it is done (the table still holds the last one's).
            r_win_ok <= !w_fc_valid && !w_win_restart && !(w_md && (r_xs != X_IDLE)) &&
                        (({1'b0, r_win_cnt} + 11'(WIN_K)) >= w_win_states);
            r_win_go <= !w_fc_valid && !w_win_restart && !(w_md && (r_xs != X_IDLE)) &&
                        (({1'b0, r_win_cnt} + 11'(WIN_K)) >= (w_win_states + {6'd0, w_sch_extra, 3'b000}));
            if (w_stack_start && (w_exc_trigger || w_boot_trigger)) begin
                r_win_exc <= 1'b1;
                r_win_vec <= w_boot_trigger ? 8'd0 : w_take_int ? 8'd25 : w_exc_vector;
                r_win_bnd <= w_win_at_bnd;
                r_win_ae2 <= w_mv_wr_ae || (r_xs != X_IDLE);
            end else if (w_fc_valid) begin
                r_win_exc <= 1'b0;
            end
        end
    end : WINDOW
    // JSR reads its destination's first word before it pushes the return address (the stack
    // unit's i_call_wait). If that read ends in /BERR the push is dropped and the error is
    // delivered at once: like the chip, the core takes it in the middle of the JSR, not at
    // the end of the JSR's datasheet time, so the governor's gate does not hold it.
    logic r_call_wait, r_call_berr;
    always_ff @(posedge i_clk or negedge i_rst_n) begin : JSR_DESTINATION
        if (!i_rst_n) begin
            r_call_wait <= 1'b0;
            r_call_berr <= 1'b0;
        end else if (i_ce) begin
            if (w_exec_jsr)                               r_call_wait <= 1'b1;
            else if (w_fetch_bus_done || w_stack_done)    r_call_wait <= 1'b0;
            if (r_call_wait && w_fetch_bus_done && w_fetch_bus_err) r_call_berr <= 1'b1;
            else if (w_fc_err || w_win_restart)                     r_call_berr <= 1'b0;
        end
    end : JSR_DESTINATION
    assign w_fc_gate      = r_win_go || r_call_berr;
`ifdef GOV_DEBUG
    always @(posedge i_clk) if (i_ce) begin
        if (w_fc_valid) $display("%0t COMMIT ir=%h prevT=%0d cnt=%0d ok=%b exc=%b", $time, w_ir_opcode, w_win_clocks, r_win_cnt, r_win_ok, r_win_exc);
        if (w_boundary) $display("%0t   BOUNDARY cnt=%0d ok=%b defer=%b", $time, r_win_cnt, r_win_ok, w_boundary_defer);
        if (w_fetch_start) $display("%0t   FETCH_START arm_hit=%b", $time, w_arm_hit);
        if (r_retire) $display("%0t   RETIRE T=%0d", $time, w_win_clocks);
    end
`endif

    // A fetch is requested in the state its start is decided, which can be the state an
    // SR write (MOVE to SR, RTE) is also made in: it takes its function code from the S
    // bit as it will stand after that write.
    // An instruction that faults as it starts the next one's assembly has not changed S yet.
    // The words after the first keep its function code.
    assign w_fetch_fc = !w_fc_start ? r_fetch_fc
                      : (w_ret_go && r_stack_is_rte) ? {w_ret_s, 2'b10}
                      : {(w_sr_load && !w_early_start) ? w_sr_wdat[13] : w_sr_s, 2'b10};
    // Read-ahead stops altogether during RESET and STOP.
    assign w_pf_stop  = (r_xs == X_RST) || r_stopped;
    // /RESET waits for a read-ahead cycle that is running or requested.
    assign w_rst_wait = w_bus_cycle_act || w_pf_rq_held;
    assign w_stack_fc = (w_stack_space == 2'b10) ? 3'b111
                      : {w_sr_s, (w_stack_space == 2'b01) ? 2'b10 : 2'b01};

    // TODO: replace these skeleton tie-offs once the datapath and control sub-modules
    //       drive the external bus. The values below hold the interface in its safe
    //       post-reset idle state (all strobes deasserted, data bus and /HALT released).
    assign o_as_n     = w_bus_as_n;
    assign o_rd_wr_n  = w_bus_rd_wr_n;
    assign o_uds_n    = w_bus_uds_n;
    assign o_lds_n    = w_bus_lds_n;
    assign o_adr      = w_bus_adr;
    assign o_bus_oe_n = w_bus_release || w_bus_float || r_double_fault;
    assign o_adr_oe_n = o_bus_oe_n || !w_bus_adr_oe;
    assign t_dat      = (w_bus_dat_oe && !o_bus_oe_n) ? w_bus_drive_dat : {D{1'bz}};
    assign o_fc       = w_bus_fc;               // Function code of the current/last cycle
    assign t_halt_n   = r_double_fault ? 1'b0 : 1'bz; // Open drain: low once double-faulted
    assign o_halted   = r_double_fault;         // The same, as a plain signal: an FPGA has no tri1
    assign o_rst_n    = (r_xs != X_RST) || w_rst_wait; // RESET instruction: 124 CPU clocks low

    // Sink driven-but-unread inputs and not-yet-consumed architectural-state outputs to
    // silence UNUSED lint (no functional effect; removed as later gates wire them up).
    assign w_unused   = &{1'b0, i_dtack_n, i_ipl_n, i_berr_n, i_vpa_n, w_opu_busy, w_md_busy, w_sx_val[31:16],
                          t_dat, t_halt_n, w_reg_d[0], w_reg_d[1], w_reg_d[2], w_reg_d[3],
                          w_reg_d[4], w_reg_d[5], w_reg_d[6], w_reg_d[7], w_reg_a[0],
                          w_reg_a[1], w_reg_a[2], w_reg_a[3], w_reg_a[4], w_reg_a[5],
                          w_reg_a[6], w_reg_usp, w_reg_ssp, w_reg_a7, w_pc, w_sr, w_sr_t,
                          w_sr_ipl_mask, w_sr_x, w_sr_n, w_sr_z, w_sr_v, w_sr_c, w_sr_ccr,
                          w_ir_opcode, w_dec_line, w_dec_ea_mode, w_dec_ea_reg, w_dec_reg9,
                          w_dec_opmode, w_dec_cond, w_dec_disp8, w_dec_is_bra, w_dec_is_bsr,
                          w_dec_is_bcc, w_dec_is_addq, w_dec_is_subq, w_dec_is_scc,
                          w_dec_is_dbcc, w_dec_is_or, w_dec_is_divu, w_dec_is_divs,
                          w_dec_is_sbcd, w_dec_is_sub, w_dec_is_suba, w_dec_is_subx,
                          w_dec_is_add, w_dec_is_adda, w_dec_is_addx,
                          w_dec_is_and, w_dec_is_mulu, w_dec_is_muls, w_dec_is_abcd,
                          w_dec_is_exg_dd, w_dec_is_exg_aa, w_dec_is_exg_da,
                          w_dec_is_cmp, w_dec_is_cmpa, w_dec_is_eor, w_dec_is_cmpm,
                          w_dec_is_as, w_dec_is_ls, w_dec_is_rox, w_dec_is_ro,
                          w_dec_shift_mem, w_dec_shift_ir,
                          w_dec_is_negx, w_dec_is_clr, w_dec_is_neg, w_dec_is_not,
                          w_dec_is_move_from_sr, w_dec_is_move_to_ccr, w_dec_is_move_to_sr,
                          w_dec_is_tst, w_dec_is_tas, w_dec_is_illegal_instr,
                          w_dec_is_nbcd, w_dec_is_swap, w_dec_is_pea, w_dec_is_ext,
                          w_dec_is_extb, w_dec_is_movem, w_dec_is_chk, w_dec_is_lea,
                          w_dec_is_trap, w_dec_is_link, w_dec_is_unlk, w_dec_is_move_usp,
                          w_dec_is_reset, w_dec_is_nop, w_dec_is_stop, w_dec_is_rte,
                          w_dec_is_rts, w_dec_is_trapv, w_dec_is_rtr, w_dec_is_jsr,
                          w_dec_is_jmp,
                          w_dec_is_ori, w_dec_is_ori_ccr, w_dec_is_ori_sr,
                          w_dec_is_andi, w_dec_is_andi_ccr, w_dec_is_andi_sr, w_dec_is_subi,
                          w_dec_is_addi, w_dec_is_eori, w_dec_is_eori_ccr, w_dec_is_eori_sr,
                          w_dec_is_cmpi, w_dec_is_btst, w_dec_is_bchg, w_dec_is_bclr,
                          w_dec_is_bset, w_dec_bit_dynamic, w_dec_is_movep,
                          w_dec_is_move, w_dec_is_movea,
                          w_dec_move_size, w_dec_is_moveq, w_dec_moveq_data, w_dec_illegal,
                          w_ea_is_dn_direct, w_ea_is_an_direct, w_ea_is_memory,
                          w_ea_is_immediate, w_ea_adr, w_ea_predec, w_ea_postinc,
                          w_ea_adjust, w_ea_num_ext_words, w_ea_illegal,
                          w_movem_active, w_movem_is_a, w_movem_reg_num,
                          w_move_n, w_move_z, w_move_v, w_move_c, w_move_swap_result,
                          w_alu_result, w_alu_n, w_alu_z, w_alu_v, w_alu_c, w_alu_x,
                          w_shift_result, w_shift_n, w_shift_z, w_shift_v, w_shift_c,
                          w_shift_x, w_bit_result, w_bit_n, w_bit_z, w_bit_v, w_bit_c,
                          w_cond_true, w_branch_target, w_branch_uses_ext_word,
                          w_branch_illegal, w_fc_busy, w_fc_opcode_valid, w_fc_err,
                          w_fc_instruction_words, w_fc_length_illegal, w_fetch_bus_busy,
                          w_pfq_full};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // TODO: instantiate the microcoded control unit, the instruction fetch/decode front
    //       end, the effective-address generator, the 16-bit ALU datapath, the
    //       exception/interrupt sequencer, and the asynchronous bus interface (including
    //       the M6800 synchronous-bus path) as they are implemented. Their write strobes
    //       will replace the tie-offs below on the register file, PC, and SR.
    mot_68000_bus_arbiter
    #(  .A                   ( A                     ),
        .D                   ( D                     ))
    u_bus_arbiter
    (   .i_clk               ( i_clk                 ),
        .i_rst_n             ( i_rst_n               ),
        .i_ce                ( i_ce                  ),
        .i_fetch_req        ( w_pf_bus_req          ),
        .i_fetch_wr         ( 1'b0                  ),
        .i_fetch_adr        ( w_pf_bus_adr          ),
        .i_fetch_wdat       ( {D{1'b0}}             ),
        .i_fetch_fc         ( w_pf_bus_fc           ),
        .o_fetch_busy       ( w_fetch_bus_busy      ),
        .o_fetch_grant      ( w_pf_grant            ),
        .o_fetch_done       ( w_pf_done             ),
        .o_fetch_err        ( w_pf_err              ),
        .o_fetch_rdat       ( w_pf_rdat             ),
        .i_stack_req        ( w_data_req             ),
        .i_stack_wr         ( w_data_wr              ),
        .i_stack_adr        ( w_data_adr             ),
        .i_stack_wdat       ( w_data_wdat            ),
        .i_stack_fc         ( w_data_fc              ),
        .i_stack_byte       ( w_data_byte            ),
        .i_stack_rmw        ( w_data_rmw             ),
        .i_stack_ok          ( w_data_ok              ),
        .i_stack_drop        ( w_late_err             ),
        .o_stack_ending      ( w_data_ending          ),
        .o_stack_grant       ( w_data_grant           ),
        .o_stack_busy       ( w_stack_bus_busy      ),
        .o_stack_done       ( w_stack_bus_done      ),
        .o_stack_err        ( w_stack_bus_err     ),
        .o_stack_vpa        ( w_stack_bus_vpa        ),
        .o_stack_rdat       ( w_stack_bus_rdat     ),
        .o_fault_adr        ( w_fault_adr            ),
        .o_fault_rd         ( w_fault_rd             ),
        .o_fault_fc         ( w_fault_fc             ),
        .i_dtack_n          ( i_dtack_n              ),
        .i_berr_n           ( i_berr_n               ),
        .i_vpa_n            ( i_vpa_n                ),
        .i_halt_n           ( (HALT_INPUT != 0) ? t_halt_n : !r_double_fault ),
        .i_hold             ( w_bus_hold             ),
        .t_dat              ( t_dat                  ),
        .o_as_n             ( w_bus_as_n             ),
        .o_rd_wr_n          ( w_bus_rd_wr_n          ),
        .o_uds_n            ( w_bus_uds_n            ),
        .o_lds_n            ( w_bus_lds_n            ),
        .o_adr              ( w_bus_adr              ),
        .o_fc               ( w_bus_fc               ),
        .o_wdat             ( w_bus_drive_dat       ),
        .o_dat_oe           ( w_bus_dat_oe           ),
        .o_adr_oe           ( w_bus_adr_oe           ),
        .o_vma_n            ( o_vma_n                ),
        .o_e                ( o_e                    ),
        .o_clk              ( o_clk                  ),
        .o_cycle_act        ( w_bus_cycle_act        ),
        .o_wait             ( w_bus_wait             ),
        .o_float            ( w_bus_float            ));

    mot_68000_bus_grant
    u_bus_grant
    (   .i_clk               ( i_clk                 ),
        .i_rst_n             ( i_rst_n               ),
        .i_ce                ( i_ce                  ),
        .i_br_n              ( i_br_n                ),
        .i_bgack_n           ( i_bgack_n             ),
        .o_bg_n              ( o_bg_n                ),
        .i_cycle_act         ( w_bus_cycle_act       ),
        .o_hold              ( w_bus_hold            ),
        .o_release           ( w_bus_release         ));

    mot_68000_prefetch
    #(  .READ_AHEAD          ( READ_AHEAD              ))
    u_prefetch
    (   .i_clk               ( i_clk                   ),
        .i_rst_n             ( i_rst_n                 ),
        .i_ce                ( i_ce                    ),
        .i_req               ( w_fetch_bus_req         ),
        .i_flush             ( w_fc_flush && w_fc_start ),
        .i_cancel            ( w_fc_cancel             ),
        .i_adr               ( w_fetch_bus_adr         ),
        .i_fc                ( w_fetch_fc              ),
        .o_done              ( w_fetch_bus_done        ),
        .o_err               ( w_fetch_bus_err         ),
        .o_rdat              ( w_fetch_bus_rdat        ),
        .o_done_now          ( w_pf_done_now           ),
        .o_err_now           ( w_pf_err_now            ),
        .o_bus_req           ( w_pf_bus_req            ),
        .o_rq_held           ( w_pf_rq_held            ),
        .o_bus_adr           ( w_pf_bus_adr            ),
        .o_bus_fc            ( w_pf_bus_fc             ),
        .i_bus_grant         ( w_pf_grant              ),
        .i_bus_done          ( w_pf_done               ),
        .i_bus_err           ( w_pf_err                ),
        .i_bus_rdat          ( w_pf_rdat               ),
        .i_stop              ( w_pf_stop               ),
        .i_sup               ( w_trapv_taken           ),
        .i_kill              ( w_stack_bus_err         ),
        .i_lim_adr           ( r_lim                   ),
        .o_data_ok           ( w_pf_data_ok            ));

    mot_68000_fetch_controller
    #(  .READ_AHEAD          ( READ_AHEAD              ))
    u_fetch_controller
    (   .i_clk               ( i_clk                   ),
        .i_rst_n             ( i_rst_n                 ),
        .i_ce                ( i_ce                    ),
        .i_start             ( w_fc_start              ),
        .i_start_arm         ( w_fc_start_arm          ),
        .i_arm               ( w_fc_arm                ),
        .i_gate              ( w_fc_gate               ),
        .i_pc                ( w_fc_pc                 ),
        .o_bus_req           ( w_fetch_bus_req         ),
        .o_bus_adr          ( w_fetch_bus_adr        ),
        .o_cancel            ( w_fc_cancel             ),
        .o_asm_v             ( w_fc_asm_v              ),
        .o_asm_pc            ( w_fc_asm_pc             ),
        .i_sr_s              ( w_sr_s                  ),
        .o_op_v              ( w_op_v                  ),
        .o_op                ( w_op                    ),
        .o_end_adr           ( w_sch_end               ),
        .o_g1                ( w_sch_g1                ),
        .o_n1                ( w_sch_n1                ),
        .o_g2                ( w_sch_g2                ),
        .o_n2                ( w_sch_n2                ),
        .o_hold              ( w_sch_hold              ),
        .o_multi             ( w_sch_multi             ),
        .o_div               ( w_sch_div               ),
        .o_flush             ( w_sch_flush             ),
        .o_late              ( w_sch_late              ),
        .o_late_any          ( w_late_any              ),
        .o_late_wait         ( w_late_wait             ),
        .o_late_all          ( w_late_all              ),
        .o_late_bad          ( w_late_bad              ),
        .o_extra             ( w_sch_extra             ),
        .o_now_ext1          ( w_now_ext1              ),
        .o_now_ext2          ( w_now_ext2              ),
        .o_now_ext3          ( w_now_ext3              ),
        .o_now_ext4          ( w_now_ext4              ),
        .i_bus_done          ( w_fetch_bus_done        ),
        .i_bus_err           ( w_fetch_bus_err         ),
        .i_bus_rdat          ( w_fetch_bus_rdat        ),
        .o_busy              ( w_fc_busy               ),
        .o_valid             ( w_fcraw_valid           ),
        .o_opcode_valid      ( w_fc_opcode_valid       ),
        .o_err               ( w_fcraw_err             ),
        .o_opcode            ( w_fcraw_opcode          ),
        .o_ext1              ( w_fcraw_ext1            ),
        .o_ext2              ( w_fcraw_ext2            ),
        .o_ext3              ( w_fcraw_ext3            ),
        .o_ext4              ( w_fcraw_ext4            ),
        .o_instruction_words ( w_fcraw_instruction_words ),
        .o_next_pc           ( w_fcraw_next_pc         ),
        .o_length_illegal    ( w_fcraw_length_illegal  ));

    // Gate 14 step 1: the queue is a pass-through. Popping every cycle takes its bypass
    // path, so each commit reaches the core in the cycle it arrives. Nothing is speculated.
    assign w_pfq_pop   = 1'b1;
    assign w_pfq_flush = 1'b0;

    mot_68000_prefetch_queue
    u_prefetch_queue
    (   .i_clk                     ( i_clk                      ),
        .i_rst_n                   ( i_rst_n                    ),
        .i_ce                      ( i_ce                       ),
        .i_flush                   ( w_pfq_flush                ),
        .i_push_valid              ( w_fcraw_valid              ),
        .i_push_err                ( w_fcraw_err                ),
        .i_push_opcode             ( w_fcraw_opcode             ),
        .i_push_ext1               ( w_fcraw_ext1               ),
        .i_push_ext2               ( w_fcraw_ext2               ),
        .i_push_ext3               ( w_fcraw_ext3               ),
        .i_push_ext4               ( w_fcraw_ext4               ),
        .i_push_instruction_words  ( w_fcraw_instruction_words  ),
        .i_push_next_pc            ( w_fcraw_next_pc            ),
        .i_push_length_illegal     ( w_fcraw_length_illegal     ),
        .i_pop                     ( w_pfq_pop                  ),
        .o_full                    ( w_pfq_full                 ),
        .o_valid                   ( w_fc_valid                 ),
        .o_err                     ( w_fc_err                   ),
        .o_opcode                  ( w_fc_opcode                ),
        .o_ext1                    ( w_fc_ext1                  ),
        .o_ext2                    ( w_fc_ext2                  ),
        .o_ext3                    ( w_fc_ext3                  ),
        .o_ext4                    ( w_fc_ext4                  ),
        .o_instruction_words       ( w_fc_instruction_words     ),
        .o_next_pc                 ( w_fc_next_pc               ),
        .o_length_illegal          ( w_fc_length_illegal        ));

    mot_68000_stack_unit
    u_stack_unit
    (   .i_clk               ( i_clk                 ),
        .i_rst_n             ( i_rst_n               ),
        .i_ce                ( i_ce                  ),
        .i_start             ( w_stack_start         ),
        .i_op                ( w_stack_op            ),
        // Exceptions always push onto the supervisor stack, even if the trap occurred
        // in user mode (before S is forced to 1) -- read SSP directly rather than the
        // S-banked w_reg_a7, which would still read USP this same cycle.
        .i_sp                ( w_exc_trigger ? w_reg_ssp : w_reg_a7 ),
        // Frame PC: the current instruction (w_pc) for group 0/1 sources and at an
        // instruction boundary, else the next instruction (see w_exc_pc_is_cur).
        .i_return_pc         ( w_take_adr_err ? (r_odd_bsr ? w_pc : r_odd_dbcc ? r_bnd_pc + 32'd2 : r_bnd_pc)
                               : (w_fc_err && r_win_exc)                 ? {22'd0, w_stack_vector, 2'b00}
                               : (w_fc_err && (r_call_berr || r_flow))   ? r_ae_pc
                               : (w_exc_buserr && !w_fc_err && !(w_stack_err && w_stack_proc_exc)) ? r_ae_pc
                               : w_exc_pc_is_cur ? w_pc
                                 : (w_opaddr_err || w_exc_addr_err || w_sp_err) ? w_ae_pc : w_fc_next_pc ),
        .i_target_pc         ( (w_exec_jsr || w_exec_chk_mem) ? w_ea_adr : w_branch_target ),
        .i_exc_sr            ( w_exc_old_sr          ),
        .i_exc_vector        ( w_exc_vector          ),
        .i_exc_status        ( w_exc_status          ),
        .i_exc_access        ( w_exc_access          ),
        .i_exc_ir            ( w_exc_ir              ),
        .i_exc_ir_next       ( w_exc_ir_next         ),
        .i_next_ir           ( w_op                  ),
        .o_ret_now           ( w_ret_now             ),
        .o_ret_pc            ( w_ret_pc              ),
        .o_ret_s             ( w_ret_s               ),
        .i_int_level         ( w_int_level           ),
        .i_read_program      ( w_ea_pc_rel           ),
        .i_call_wait         ( w_exec_jsr            ),
        .i_call_go           ( w_fetch_bus_done && !w_fetch_bus_err ),
        .i_call_abort        ( w_fetch_bus_done &&  w_fetch_bus_err ),
        .o_bus_req           ( w_stack_req             ),
        .o_bus_wr         ( w_stack_wr           ),
        .o_bus_adr          ( w_stack_adr            ),
        .o_bus_wdat         ( w_stack_wdat           ),
        .o_bus_space         ( w_stack_space         ),
        .i_bus_busy          ( w_stack_bus_busy      ),
        .i_bus_done          ( w_stack_bus_done      ),
        .i_bus_err         ( w_stack_bus_err     ),
        .i_bus_vpa           ( w_stack_bus_vpa       ),
        .i_bus_rdat         ( w_stack_bus_rdat     ),
        .o_busy              ( w_stack_busy          ),
        .o_done              ( w_stack_done          ),
        .o_err             ( w_stack_err         ),
        .o_proc_exc          ( w_stack_proc_exc      ),
        .o_call_odd          ( w_sp_odd_jsr          ),
        .o_vector            ( w_stack_vector        ),
        .o_sp                ( w_stack_sp            ),
        .o_pc                ( w_stack_pc            ),
        .o_ccr               ( w_stack_ccr            ),
        .o_sr                ( w_stack_sr             ));

    mot_68000_register_file
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                   ( 32                    )) // Register width in bits
    u_register_file                                     //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk               ( i_clk                 ), // [I][1]  System clock
        .i_rst_n             ( i_rst_n               ), // [I][1]  Active-low sync reset
        .i_ce                ( i_ce                  ), // [I][1] Clock enable
        //----------------------------------------------//-------------------------------
        // Mode                                         // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_s                ( w_sr_s                 ), // [I][1]  Supervisor mode (SR[S])
        //----------------------------------------------//-------------------------------
        // Write port A (MOVEQ/SWAP/MOVE/EXG/MOVE USP)  // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_wr_d             ( w_rf_wr_d              ), // [I][8]  D0-D7 write-enable
        .i_wr_a             ( w_rf_wr_a              ), // [I][7]  A0-A6 write-enable
        .i_wr_a7            ( w_rf_wr_a7            ), // [I][1]  Banked A7 write-enable
        .i_wr_usp           ( w_rf_wr_usp            ), // [I][1]  Direct USP write-enable
        .i_wr_ssp           ( 1'b0                   ), // [I][1]  Direct SSP write-enable
        .i_wdat            ( w_rf_wdat              ), // [I][32] Port-A writeback
        //----------------------------------------------//-------------------------------
        // Write port B (EXG register exchange)         // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_wr_d_b           ( w_rf_wr_d_b            ), // [I][8]  D0-D7 write-enable
        .i_wr_a_b           ( w_rf_wr_a_b            ), // [I][7]  A0-A6 write-enable
        .i_wr_a7_b          ( w_rf_wr_a7_b           ), // [I][1]  Banked A7 write-enable
        .i_wdat_b          ( w_rf_wdat_b           ), // [I][32] Port-B writeback
        //----------------------------------------------//-------------------------------
        // Read ports                                   // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_d                ( w_reg_d                ), // [32] D0-D7
        .o_a                ( w_reg_a                ), // [32] A0-A6
        .o_usp              ( w_reg_usp              ), // [32] User stack pointer
        .o_ssp              ( w_reg_ssp              ), // [32] Supervisor stack pointer
        .o_a7               ( w_reg_a7               ));// [32] Banked A7

    mot_68000_program_counter
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Program-counter width in bits
    u_program_counter                                   //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [I][1]  System clock
        .i_rst_n             ( i_rst_n                 ), // [I][1]  Active-low sync reset
        .i_ce                ( i_ce                    ), // [I][1] Clock enable
        //----------------------------------------------//-------------------------------
        // Load port (retire/stack-completion PC write) // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_wr               ( w_pc_write             ), // [I][1]  Fetch or completed control transfer
        .i_wdat            ( w_pc_wdat             ), // [I][32] PC after fetch/branch
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_pc               ( w_pc                   ));// [32] Current program counter

    mot_68000_status_register
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 16                     )) // Status-register width in bits
    u_status_register                                   //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [ 1] System clock
        .i_rst_n            ( i_rst_n                ), // [ 1] Active-low sync reset
        .i_ce               ( i_ce                   ), // [ 1] Clock enable
        //----------------------------------------------//-------------------------------
        // Write ports (Gate 4 data movement)           // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_wr_sr            ( w_sr_load              ), // [ 1] Load whole SR
        .i_sr_wdat         ( w_sr_wdat             ), // [16] Whole-SR load value
        .i_wr_ccr           ( w_ccr_load             ), // [ 1] Load CCR byte only
        .i_ccr_wdat        ( w_ccr_wdat             ), // [ 8] CCR-byte load value
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_sr               ( w_sr                   ), // [16] Full SR
        .o_t                ( w_sr_t                 ), // [ 1] Trace bit
        .o_s                ( w_sr_s                 ), // [ 1] Supervisor bit
        .o_ipl_mask         ( w_sr_ipl_mask          ), // [ 3] Interrupt priority mask
        .o_x                ( w_sr_x                 ), // [ 1] Extend flag
        .o_n                ( w_sr_n                 ), // [ 1] Negative flag
        .o_z                ( w_sr_z                 ), // [ 1] Zero flag
        .o_v                ( w_sr_v                 ), // [ 1] Overflow flag
        .o_c                ( w_sr_c                 ), // [ 1] Carry flag
        .o_ccr              ( w_sr_ccr               ));// [ 8] CCR byte

    mot_68000_instruction_register
    u_instruction_register                              //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [ 1] System clock
        .i_rst_n            ( i_rst_n                ), // [ 1] Active-low sync reset
        .i_ce               ( i_ce                   ), // [ 1] Clock enable
        //----------------------------------------------//-------------------------------
        // Load port (fetch-controller commit pulse)    // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_wr               ( w_fetch_pulse          ), // [ 1] Load on one-shot fetch pulse
        .i_data             ( w_fc_opcode            ), // [16] Fetched operation word
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_opcode           ( w_ir_opcode            ));// [16] Latched operation word

    mot_68000_decoder
    u_decoder                                           //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs                                       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_opcode           ( w_ir_opcode            ), // [16] Operation word to decode
        //----------------------------------------------//-------------------------------
        // Generic field positions                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_line             ( w_dec_line             ), // [4] Instruction line
        .o_ea_mode          ( w_dec_ea_mode          ), // [3] Single-EA mode field
        .o_ea_reg           ( w_dec_ea_reg           ), // [3] Single-EA register field
        .o_reg9             ( w_dec_reg9             ), // [3] Register/opmode field
        .o_opmode           ( w_dec_opmode           ), // [3] Opmode/dest-mode field
        .o_cond             ( w_dec_cond             ), // [4] Condition-code field
        .o_disp8            ( w_dec_disp8            ), // [8] Low byte: opcode[7:0]
        //----------------------------------------------//-------------------------------
        // Bcc / BSR / BRA (line 6)                     // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_bra           ( w_dec_is_bra           ), // [1] BRA
        .o_is_bsr           ( w_dec_is_bsr           ), // [1] BSR
        .o_is_bcc           ( w_dec_is_bcc           ), // [1] Bcc
        //----------------------------------------------//-------------------------------
        // ADDQ / SUBQ / Scc / DBcc (line 5)             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_addq          ( w_dec_is_addq          ), // [1] ADDQ
        .o_is_subq          ( w_dec_is_subq          ), // [1] SUBQ
        .o_is_scc           ( w_dec_is_scc           ), // [1] Scc
        .o_is_dbcc          ( w_dec_is_dbcc          ), // [1] DBcc
        //----------------------------------------------//-------------------------------
        // OR / DIVU / DIVS / SBCD (line 8)             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_or            ( w_dec_is_or            ), // [1] OR
        .o_is_divu          ( w_dec_is_divu          ), // [1] DIVU
        .o_is_divs          ( w_dec_is_divs          ), // [1] DIVS
        .o_is_sbcd          ( w_dec_is_sbcd          ), // [1] SBCD
        //----------------------------------------------//-------------------------------
        // SUB / SUBA / SUBX (line 9)                   // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_sub           ( w_dec_is_sub           ), // [1] SUB
        .o_is_suba          ( w_dec_is_suba          ), // [1] SUBA
        .o_is_subx          ( w_dec_is_subx          ), // [1] SUBX
        //----------------------------------------------//-------------------------------
        // ADD / ADDA / ADDX (line D)                   // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_add           ( w_dec_is_add           ), // [1] ADD
        .o_is_adda          ( w_dec_is_adda          ), // [1] ADDA
        .o_is_addx          ( w_dec_is_addx          ), // [1] ADDX
        //----------------------------------------------//-------------------------------
        // AND / MULU / MULS / ABCD / EXG (line C)      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_and           ( w_dec_is_and           ), // [1] AND
        .o_is_mulu          ( w_dec_is_mulu          ), // [1] MULU
        .o_is_muls          ( w_dec_is_muls          ), // [1] MULS
        .o_is_abcd          ( w_dec_is_abcd          ), // [1] ABCD
        .o_is_exg_dd        ( w_dec_is_exg_dd        ), // [1] EXG Dx,Dy
        .o_is_exg_aa        ( w_dec_is_exg_aa        ), // [1] EXG Ax,Ay
        .o_is_exg_da        ( w_dec_is_exg_da        ), // [1] EXG Dx,Ay
        //----------------------------------------------//-------------------------------
        // CMP / CMPA / EOR / CMPM (line B)             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_cmp           ( w_dec_is_cmp           ), // [1] CMP
        .o_is_cmpa          ( w_dec_is_cmpa          ), // [1] CMPA
        .o_is_eor           ( w_dec_is_eor           ), // [1] EOR
        .o_is_cmpm          ( w_dec_is_cmpm          ), // [1] CMPM
        //----------------------------------------------//-------------------------------
        // ASx / LSx / ROXx / ROx (line E)              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_as            ( w_dec_is_as            ), // [1] ASL/ASR
        .o_is_ls            ( w_dec_is_ls            ), // [1] LSL/LSR
        .o_is_rox           ( w_dec_is_rox           ), // [1] ROXL/ROXR
        .o_is_ro            ( w_dec_is_ro            ), // [1] ROL/ROR
        .o_shift_mem        ( w_dec_shift_mem        ), // [1] Memory vs register form
        .o_shift_ir         ( w_dec_shift_ir         ), // [1] Immediate vs register count
        //----------------------------------------------//-------------------------------
        // Miscellaneous (line 4)                       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_negx          ( w_dec_is_negx          ), // [1] NEGX
        .o_is_clr           ( w_dec_is_clr           ), // [1] CLR
        .o_is_neg           ( w_dec_is_neg           ), // [1] NEG
        .o_is_not           ( w_dec_is_not           ), // [1] NOT
        .o_is_move_from_sr  ( w_dec_is_move_from_sr  ), // [1] MOVE from SR
        .o_is_move_to_ccr   ( w_dec_is_move_to_ccr   ), // [1] MOVE to CCR
        .o_is_move_to_sr    ( w_dec_is_move_to_sr    ), // [1] MOVE to SR
        .o_is_tst           ( w_dec_is_tst           ), // [1] TST
        .o_is_tas           ( w_dec_is_tas           ), // [1] TAS
        .o_is_illegal_instr ( w_dec_is_illegal_instr ), // [1] ILLEGAL ($4AFC)
        .o_is_nbcd          ( w_dec_is_nbcd          ), // [1] NBCD
        .o_is_swap          ( w_dec_is_swap          ), // [1] SWAP
        .o_is_pea           ( w_dec_is_pea           ), // [1] PEA
        .o_is_ext           ( w_dec_is_ext           ), // [1] EXT
        .o_is_extb          ( w_dec_is_extb          ), // [1] EXTB
        .o_is_movem         ( w_dec_is_movem         ), // [1] MOVEM
        .o_is_chk           ( w_dec_is_chk           ), // [1] CHK
        .o_is_lea           ( w_dec_is_lea           ), // [1] LEA
        .o_is_trap          ( w_dec_is_trap          ), // [1] TRAP
        .o_is_link          ( w_dec_is_link          ), // [1] LINK
        .o_is_unlk          ( w_dec_is_unlk          ), // [1] UNLK
        .o_is_move_usp      ( w_dec_is_move_usp      ), // [1] MOVE USP
        .o_is_reset         ( w_dec_is_reset         ), // [1] RESET
        .o_is_nop           ( w_dec_is_nop           ), // [1] NOP
        .o_is_stop          ( w_dec_is_stop          ), // [1] STOP
        .o_is_rte           ( w_dec_is_rte           ), // [1] RTE
        .o_is_rts           ( w_dec_is_rts           ), // [1] RTS
        .o_is_trapv         ( w_dec_is_trapv         ), // [1] TRAPV
        .o_is_rtr           ( w_dec_is_rtr           ), // [1] RTR
        .o_is_jsr           ( w_dec_is_jsr           ), // [1] JSR
        .o_is_jmp           ( w_dec_is_jmp           ), // [1] JMP
        //----------------------------------------------//-------------------------------
        // Bit Manipulation / MOVEP / Immediate (line 0) // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_ori           ( w_dec_is_ori           ), // [1] ORI
        .o_is_ori_ccr       ( w_dec_is_ori_ccr       ), // [1] ORI to CCR
        .o_is_ori_sr        ( w_dec_is_ori_sr        ), // [1] ORI to SR
        .o_is_andi          ( w_dec_is_andi          ), // [1] ANDI
        .o_is_andi_ccr      ( w_dec_is_andi_ccr      ), // [1] ANDI to CCR
        .o_is_andi_sr       ( w_dec_is_andi_sr       ), // [1] ANDI to SR
        .o_is_subi          ( w_dec_is_subi          ), // [1] SUBI
        .o_is_addi          ( w_dec_is_addi          ), // [1] ADDI
        .o_is_eori          ( w_dec_is_eori          ), // [1] EORI
        .o_is_eori_ccr      ( w_dec_is_eori_ccr      ), // [1] EORI to CCR
        .o_is_eori_sr       ( w_dec_is_eori_sr       ), // [1] EORI to SR
        .o_is_cmpi          ( w_dec_is_cmpi          ), // [1] CMPI
        .o_is_btst          ( w_dec_is_btst          ), // [1] BTST
        .o_is_bchg          ( w_dec_is_bchg          ), // [1] BCHG
        .o_is_bclr          ( w_dec_is_bclr          ), // [1] BCLR
        .o_is_bset          ( w_dec_is_bset          ), // [1] BSET
        .o_bit_dynamic      ( w_dec_bit_dynamic      ), // [1] Bit# source: Dn/ext word
        .o_is_movep         ( w_dec_is_movep         ), // [1] MOVEP
        //----------------------------------------------//-------------------------------
        // MOVE / MOVEA (lines 1-3)                     // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_move          ( w_dec_is_move          ), // [1] MOVE
        .o_is_movea         ( w_dec_is_movea         ), // [1] MOVEA
        .o_move_size        ( w_dec_move_size        ), // [2] MOVE size
        .o_move_dest_mode   ( w_dec_move_dest_mode   ), // [3] MOVE destination EA mode
        .o_move_dest_reg    ( w_dec_move_dest_reg    ), // [3] MOVE destination EA register
        //----------------------------------------------//-------------------------------
        // MOVEQ (line 7)                                // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_moveq         ( w_dec_is_moveq         ), // [1] MOVEQ
        .o_moveq_data       ( w_dec_moveq_data       ), // [8] MOVEQ immediate data
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_illegal          ( w_dec_illegal          ));// [1] Architecturally undefined

    mot_68000_ea_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Register / address width in bits
    u_ea_unit                                           //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Decoded fields                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ea_mode          ( w_dec_ea_mode          ), // [3] Single-EA mode field
        .i_ea_reg           ( w_dec_ea_reg           ), // [3] Single-EA register field
        .i_size             ( w_ea_size              ), // [2] Operand size (see w_ea_size)
        //----------------------------------------------//-------------------------------
        // Register file / PC                           // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_reg_d            ( w_reg_d                ), // [32] D0-D7
        .i_reg_a            ( w_reg_a                ), // [32] A0-A6
        .i_a7               ( w_reg_a7               ), // [32] Banked A7
        .i_pc               ( w_ea_pc_base           ), // [32] PC of the EA's extension word
        //----------------------------------------------//-------------------------------
        // Extension words (from fetch sequencer)       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ext1             ( w_ea_ext1              ), // [16] EA's first extension word
        .i_ext2             ( w_ea_ext2              ), // [16] EA's second extension word
        //----------------------------------------------//-------------------------------
        // Operand location                             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_is_dn_direct     ( w_ea_is_dn_direct      ), // [1] Operand is Dn
        .o_is_an_direct     ( w_ea_is_an_direct      ), // [1] Operand is An
        .o_is_memory        ( w_ea_is_memory         ), // [1] Operand lives at o_ea
        .o_is_immediate     ( w_ea_is_immediate      ), // [1] Operand is ext-word literal
        //----------------------------------------------//-------------------------------
        // Memory effective address                     // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_ea               ( w_ea_adr              ), // [32] Computed effective address
        //----------------------------------------------//-------------------------------
        // Autoincrement/decrement                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_predec           ( w_ea_predec            ), // [1] -(An)
        .o_postinc          ( w_ea_postinc           ), // [1] (An)+
        .o_adjust           ( w_ea_adjust            ), // [32] Signed byte count
        //----------------------------------------------//-------------------------------
        // Sequencing hints                             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_num_ext_words    ( w_ea_num_ext_words     ), // [2] Extension words consumed
        .o_illegal          ( w_ea_illegal           ));// [1] Not a valid EA

    // MOVE's destination EA (register field opcode[11:9], mode opcode[8:6]); its
    // extension words follow the source EA's.
    // The destination EA only needs the address and its (An)+/-(An) adjustment.
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000_ea_unit #(.D(32))
    u_dst_ea_unit
    (   .i_ea_mode          ( w_dec_move_dest_mode   ),
        .i_ea_reg           ( w_dec_move_dest_reg    ),
        .i_size             ( w_dec_move_size        ),
        .i_reg_d            ( w_reg_d                ),
        .i_reg_a            ( w_reg_a                ),
        .i_a7               ( w_reg_a7               ),
        .i_pc               ( w_fc_next_pc           ), // Unused: a PC-relative destination is illegal
        .i_ext1             ( w_dst_ext1             ),
        .i_ext2             ( w_dst_ext2             ),
        .o_is_dn_direct     (                        ),
        .o_is_an_direct     (                        ),
        .o_is_memory        ( w_dst_ea_is_memory     ),
        .o_is_immediate     (                        ),
        .o_ea               ( w_dst_ea_adr           ),
        .o_predec           ( w_dst_ea_predec        ),
        .o_postinc          ( w_dst_ea_postinc       ),
        .o_adjust           ( w_dst_ea_adjust        ),
        .o_num_ext_words    ( w_dst_ea_num_ext_words ),
        .o_illegal          ( w_dst_ea_illegal       ));
    /* verilator lint_on PINCONNECTEMPTY */

    mot_68000_bcd
    u_bcd
    (   .i_op               ( w_bcd_op               ),
        .i_dst              ( w_bcd_dst              ),
        .i_src              ( w_bcd_src              ),
        .i_x                ( w_sr_x                 ),
        .o_res              ( w_bcd_res              ),
        .o_c                ( w_bcd_c                ),
        .o_v                ( w_bcd_v                ),
        .o_n                ( w_bcd_n                ));

    mot_68000_muldiv
    u_muldiv
    (   .i_clk              ( i_clk                  ),
        .i_rst_n            ( i_rst_n                ),
        .i_ce               ( i_ce                   ),
        .i_start            ( w_md_start             ),
        .i_op               ( {w_md_div, w_dec_is_muls || w_dec_is_divs} ),
        .i_src              ( w_md_src               ),
        .i_dst              ( w_sel_d_reg9           ),
        .o_busy             ( w_md_busy              ),
        .o_done             ( w_md_done              ),
        .o_result           ( w_md_result            ),
        .o_overflow         ( w_md_ovf               ),
        .o_n                ( w_md_n                 ),
        .o_z                ( w_md_z                 ),
        .o_clocks           ( w_md_clocks            ));

    mot_68000_cycle_table
    u_cycle_table
    (   .i_opcode           ( w_ir_opcode            ),
        .i_ext1             ( w_fc_ext1              ),
        .i_cc_true          ( w_t_cc                 ),
        .i_db_expired       ( w_t_dbx                ),
        .i_shift_count      ( w_t_cnt                ),
        .i_bit_hi           ( w_t_bit                ),
        .i_md_clocks        ( w_md_clocks            ),
        .o_clocks           ( w_ct_clocks            ),
        .i_exc_vector       ( r_win_vec              ),
        .i_chk_neg          ( r_t_chk                ),
        .i_ae_operand       ( !r_win_bnd             ),
        .i_ae_second        ( r_win_ae2              ),
        .o_exc_clocks       ( w_ct_exc_clocks        ));

    mot_68000_operand_unit
    u_operand_unit
    (   .i_clk              ( i_clk                  ),
        .i_rst_n            ( i_rst_n                ),
        .i_ce               ( i_ce                   ),
        .i_start            ( w_op_rd_start || w_op_wr_start || w_mm_xfer || w_xy_rd2 || w_xy_wr_start ||
                              w_mp_xfer || w_db_go ),
        .i_wr               ( w_op_wr_start || (w_mm_xfer && !w_mm_load) || w_xy_wr_start ||
                              (w_mp_xfer && w_mp_store) ),
        .i_size             ( w_mp ? 2'b00 : (w_stk_push || w_ul_pop) ? 2'b10 : w_xy ? w_xy_size
                            : ((w_mm_xfer && w_mm_xx) || w_db_go) ? 2'b01 : w_ea_size ),
        // A long goes low word first in ADDX, SUBX, to -(An) in MOVE and MOVEM, and when a
        // read-modify-write form writes its result
        .i_low_first        ( (w_xy && !w_xy_cmpm) || (w_mm_xfer && w_ea_predec) ||
                              (w_xs_wr_start && (w_mv ? w_dst_ea_predec : 1'b1)) ),
        .i_adr              ( w_db_go ? w_branch_target : w_mp_xfer ? w_mp_xadr : w_xy_rd1 ? w_xy_adr_y : w_xy_rd2 ? w_xy_adr_x : w_xy_wr_start ? r_xadr
                            : w_stk_wr_start ? w_sp_new : w_ul_rd_start ? w_sel_a_ea
                            : w_mm_xfer ? w_mm_xadr
                            : w_xs_rd_start ? w_ea_adr : w_mv ? w_dst_ea_adr : r_xadr ),
        .i_wdat             ( w_mp ? {24'd0, w_mp_wbyte}
                            : w_xy_wr_start ? (w_xy_bcd ? {24'd0, w_bcd_res} : w_alu_result)
                            : w_stk_wr_start ? (w_dec_is_pea ? w_ea_adr : w_lk_val)
                            : w_mm ? w_mm_regval
                            : w_mv ? w_mv_value : w_sm ? w_shift_result : w_bo ? w_bit_result
                                                  : w_sx ? w_sx_wdat : w_alu_result ),
        .i_program          ( ((w_xs_rd_start || (w_mm_xfer && w_mm_load)) && w_ea_pc_rel) || w_db_go ),
        .i_abort            ( w_late_err             ),
        .o_bus_req          ( w_opu_bus_req          ),
        .o_bus_wr           ( w_opu_bus_wr           ),
        .o_bus_byte         ( w_opu_bus_byte         ),
        .o_bus_adr          ( w_opu_bus_adr          ),
        .o_bus_wdat         ( w_opu_bus_wdat         ),
        .o_bus_program      ( w_opu_bus_program      ),
        .i_bus_done         ( w_stack_bus_done       ),
        .i_bus_err          ( w_stack_bus_err        ),
        .i_bus_rdat         ( w_stack_bus_rdat       ),
        .o_busy             ( w_opu_busy             ),
        .o_last             ( w_opu_last             ),
        .o_done             ( w_opu_done             ),
        .o_err              ( w_opu_err              ),
        .o_rdat             ( w_opu_rdat             ));

    mot_68000_movem_unit
    u_movem_unit                                         //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs (tied off: no fetch seq. yet)         // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_mask             ( w_mm_src               ), // [16] Mask bits still to transfer
        .i_predec           ( w_ea_predec            ), // [1] EA mode is -(An)
        .i_step             ( w_mm_bit               ), // [4] Lowest of them
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_active           ( w_movem_active         ), // [1] Current mask bit is set
        .o_is_a             ( w_movem_is_a           ), // [1] Selected register is An
        .o_reg_num          ( w_movem_reg_num        ));// [3] Selected register number

    mot_68000_move_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Register width in bits
    u_move_unit                                         //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs (MOVEQ/SWAP/MOVE source operand)      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_data             ( w_move_data            ), // [32] MOVEQ/SWAP/MOVE source value
        .i_size             ( (w_exec_moveq || w_exec_swap) ? 2'b10 : w_dec_move_size ), // [2] Size: MOVEQ/SWAP=long, MOVE=per-inst
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_n                ( w_move_n               ), // [1] N flag
        .o_z                ( w_move_z               ), // [1] Z flag
        .o_v                ( w_move_v               ), // [1] V flag (always 0)
        .o_c                ( w_move_c               ), // [1] C flag (always 0)
        .o_swap_result      ( w_move_swap_result     ));// [32] SWAP result

    mot_68000_alu
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Operand width in bits
    u_alu                                               //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs (tied off: no control unit yet)       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_op               ( w_alu_op               ), // [4] Operation select
        .i_size             ( w_alu_size             ), // [2] Operand size
        .i_a                ( w_alu_a                ), // [32] Destination operand
        .i_b                ( w_alu_b                ), // [32] Source / sole operand
        .i_x_in             ( w_sr_x                 ), // [1]  Extend flag in
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_result           ( w_alu_result           ), // [32] ALU result
        .o_n                ( w_alu_n                ), // [1] N flag
        .o_z                ( w_alu_z                ), // [1] Z flag
        .o_v                ( w_alu_v                ), // [1] V flag
        .o_c                ( w_alu_c                ), // [1] C flag
        .o_x                ( w_alu_x                ));// [1] X flag

    mot_68000_shift_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Operand width in bits
    u_shift_unit                                         //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs (tied off: no control unit yet)       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_op               ( w_shift_op             ), // [2] Operation select
        .i_dir              ( w_dec_opmode[2]        ), // [1] 0=right, 1=left
        .i_size             ( w_sm ? 2'b01 : w_dec_opmode[1:0] ), // [2] Size (memory form: word)
        .i_data             ( w_sm ? w_sb_val : w_sel_d_ea ), // [32] Source value
        .i_count            ( w_shift_count          ), // [6] Shift/rotate count
        .i_x_in             ( w_sr_x                 ), // [1] Extend flag in
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_result           ( w_shift_result         ), // [32] Result
        .o_n                ( w_shift_n              ), // [1] N flag
        .o_z                ( w_shift_z              ), // [1] Z flag
        .o_v                ( w_shift_v              ), // [1] V flag
        .o_c                ( w_shift_c              ), // [1] C flag
        .o_x                ( w_shift_x              ));// [1] X flag

    mot_68000_bit_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Operand width in bits
    u_bit_unit                                          //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs (tied off: no control unit yet)       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_op               ( w_bit_op               ), // [3] Operation select
        .i_data             ( (w_bo || w_sx_tas) ? w_sb_val : w_sel_d_ea ), // [32] Destination operand
        .i_bitnum           ( w_bit_num              ), // [5] Bit number source
        .i_is_long          ( !w_bo                  ), // [1] Dn mod 32, memory byte mod 8
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_result           ( w_bit_result           ), // [32] Result
        .o_n                ( w_bit_n                ), // [1] N flag (TAS only)
        .o_z                ( w_bit_z                ), // [1] Z flag
        .o_v                ( w_bit_v                ), // [1] V flag (always 0)
        .o_c                ( w_bit_c                ));// [1] C flag (always 0)

    mot_68000_condition_unit
    u_condition_unit                                    //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs                                       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_cond             ( w_dec_cond             ), // [4] Condition-code field
        .i_n                ( w_sr_n                 ), // [1] Negative flag
        .i_z                ( w_sr_z                 ), // [1] Zero flag
        .i_v                ( w_sr_v                 ), // [1] Overflow flag
        .i_c                ( w_sr_c                 ), // [1] Carry flag
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_true             ( w_cond_true            ));// [1] Selected condition's truth

    mot_68000_branch_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( 32                     )) // Address width in bits
    u_branch_unit                                       //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Inputs                                       // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_base_pc          ( w_branch_base_pc       ), // [32] Address after the opcode
        .i_disp8            ( w_dec_disp8            ), // [8]  Bcc/BRA/BSR displacement
        .i_ext_disp16       ( w_fc_ext1                 ), // [16] Word displacement extension
        .i_is_dbcc          ( w_dec_is_dbcc          ), // [1]  DBcc selects word-only form
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_target           ( w_branch_target        ), // [32] Computed branch target
        .o_uses_ext_word    ( w_branch_uses_ext_word ),// [1]  Word displacement used
        .o_illegal          ( w_branch_illegal        ));// [1]  Unsupported long form

endmodule : mot_68000
`default_nettype wire
