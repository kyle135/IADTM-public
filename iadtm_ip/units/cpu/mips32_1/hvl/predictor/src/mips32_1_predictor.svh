//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_predictor
// Description:  UVM Predictor (golden model) for mips32_1 top-level.
//               Implements an ISA-level MIPS32 CPU model: maintains a register
//               file (32 GPRs + Hi/Lo), program counter, and simple memory
//               model. Receives instruction fetch observations from the
//               monitor and produces expected register/memory state.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_PREDICTOR__SVH
    `define __MIPS32_1_PREDICTOR__SVH
`uvm_analysis_imp_decl(_wb_actual)
`uvm_analysis_imp_decl(_exc)
`uvm_analysis_imp_decl(_seq)
class mips32_1_predictor extends uvm_subscriber #(mips32_1_sequence_item);
    typedef mips32_1_predictor this_type_t;
    `uvm_component_utils(mips32_1_predictor);

    // CP0 write masks of the 4KEc TLB registers (FEAT-051 step 3), 16 entries: Index[3:0]
    // (P read-only), EntryLo0/1 [25:0], Context PTEBase[31:23] (BadVPN2 hardware-written),
    // PageMask [28:13], Wired [3:0], EntryHi VPN2[31:13] and ASID[7:0]. Others: whole word.
    function automatic logic [31:0] cp0_write_merge(input logic [4:0] r, input logic [31:0] old,
                                                     input logic [31:0] wd);
        logic [31:0] m;
        case (r)
            5'd0:       m = 32'h0000_000F;
            5'd2, 5'd3: return wd & 32'h03FF_FFFF;
            5'd4:       m = 32'hFF80_0000;
            5'd5:       return wd & 32'h1FFF_E000;
            5'd6:       return wd & 32'h0000_000F;
            5'd7:       return wd & 32'h0000_000F;     // HWREna [3:0] (FEAT-051 step 5)
            5'd17:      return old;                    // LLAddr: read-only (FEAT-051 step 5)
            // WatchHi: G, ASID, Mask; the status bits [2:0] clear by writing 1 (FEAT-051 step 5)
            5'd19:      return (wd & 32'h40FF_0FF8) | (old & ~wd & 32'h0000_0007);
            5'd10:      return wd & 32'hFFFF_E0FF;
            // Status: SR [20] and NMI [19] can be cleared, not set (FEAT-051 step 4)
            5'd12:      return {wd[31:21], old[20:19] & wd[20:19], wd[18:0]};
            default:    return wd;
        endcase
        return (wd & m) | (old & ~m);
    endfunction
    uvm_analysis_port #(mips32_1_sequence_item) expected_port;
    uvm_analysis_port #(mips32_1_sequence_item) wb_expected_port;
    uvm_analysis_imp_wb_actual #(mips32_1_sequence_item, mips32_1_predictor) wb_actual_imp;
    uvm_analysis_imp_exc #(mips32_1_sequence_item, mips32_1_predictor) exc_imp;   // exceptions taken (monitor)
    uvm_analysis_imp_seq #(mips32_1_sequence_item, mips32_1_predictor) seq_imp;   // driver items (data preloads)

    // CP0 Count runs every cycle, so a read after MTC0 Count is the written value plus the
    // cycles in between, which the model cannot know. It accepts a read up to this many
    // counts past the last value written (VER-036).
    localparam int unsigned COUNT_SLACK = 100_000;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;

    //-------------------------------------------------------------------------
    // Golden Model State
    //-------------------------------------------------------------------------
    logic [D-1:0] gpr [0:31];          // General Purpose registers
    logic [D-1:0] hi;                  // Special Purpose Register Hi
    logic [D-1:0] lo;                  // Special Purpose Register Lo
    logic [A-1:0] pc;                  // Last observed fetch address (diagnostic)
    logic [D-1:0] pred_dmem [logic [A-1:0]]; // Predicted data memory
    logic [D-1:0] cp0_reg [0:31];      // Minimal CP0 architectural state
    logic [D-1:0] cp1_fpr [0:31];      // Minimal CP1 register state
    logic [D-1:0] cp1_fcsr;            // CP1 control/status state
    logic         ll_valid;            // LL/SC link valid
    logic [A-1:2] ll_word_addr;        // Linked word address

    // Statistics
    int unsigned instr_count;
    int unsigned pass_count;
    int unsigned fail_count;
    logic        pred_wb_c_val;
    logic [4:0]  pred_wb_c_adr;
    logic [D-1:0] pred_wb_c_dat;
    mips32_1_sequence_item wb_pred_by_id[int unsigned];
    mips32_1_sequence_item wb_actual_pending_by_id[int unsigned];
    int unsigned wb_pred_next_id;
    int unsigned wb_align_match_count;
    int unsigned wb_align_pending_store_count;
    int unsigned wb_align_pending_resolved_count;
    int unsigned wb_align_miss_count;
    int unsigned wb_actual_seen_count;
    int unsigned core_reset_count;     // resets of the core after the first
    logic [D-1:0] wb_pred_old_val[int unsigned];  // destination value before a predicted write
    bit           wb_pred_count_read[int unsigned]; // the predicted write is an MFC0 Count
    int unsigned  wb_unmatched_count;  // writes predicted but not made, or made but not predicted

    // Program order (VER-036): the PC the next commit should have. A branch or jump makes
    // its delay slot next and then its target (taken) or the word after the delay slot;
    // ERET goes to ErrorEPC while Status.ERL is set, else to EPC; a core reset to the
    // reset vector; an exception entry to its vector (VER-038). Only after a TLB
    // exception, which no program should take, is the next commit taken as given.
    logic [A-1:0] next_pc;
    bit           next_pc_known;
    bit           ds_pending;          // the next commit is a branch's delay slot
    bit           ds_taken;            //   and that branch was taken
    logic [A-1:0] ds_target;           //   to here

    // Exceptions (VER-038). The instruction memory the driver loads (MIPS_OP_LOAD_IMEM,
    // keyed by physical address like the driver's) gives the word at the PC an exception
    // names, so the model can say which exception that instruction should take.
    logic [D-1:0] pred_imem [logic [A-1:0]];
    logic [D-1:0] cp0_ebase;           // EBase {15,1}: only [29:12] is writable
    logic [4:0]   cp0_intctl_vs;       // IntCtl {12,1}.VS (FEAT-051 step 4); IPTI = IPPCI = 7
    bit           wb_pred_dontcare[int unsigned]; // a CP0 read the model does not follow
    int unsigned  exc_checked_count;   // exception entries checked against the model
    int unsigned  exc_int_count;       //   of which interrupts
    int unsigned  exc_error_count;     // exceptions taken wrongly or with wrong state
    int unsigned  exc_missed_count;    // instructions that committed but should have faulted

    virtual mips32_1_interface mips_intf;   // watched for core resets

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
        wb_expected_port = new("wb_expected_port", this);
        wb_actual_imp = new("wb_actual_imp", this);
        exc_imp = new("exc_imp", this);
        seq_imp = new("seq_imp", this);
        void'(uvm_config_db#(virtual mips32_1_interface)::get(this, "", "mips_intf", mips_intf));
        reset_state();
    end
    endfunction : build_phase

    // The driver resets the core before each newly loaded program. The reset clears the
    // GPRs, Hi, Lo and CP0, and the monitor restarts its retire IDs, so the model restarts
    // too. A predicted writeback that has not retired by then never will: that is an error.
    task run_phase(uvm_phase phase);
        if (mips_intf == null) return;
        wait (mips_intf.i_rst_n === 1'b1);
        forever begin
            @(negedge mips_intf.i_rst_n);
            restart_core();
        end
    endtask : run_phase

    function void restart_core();
        resolve_unmatched(32'hFFFF_FFFF);
        core_reset_count++;
        for (int i = 0; i < 32; i++) begin
            gpr[i]     = {D{1'b0}};
            cp0_reg[i] = {D{1'b0}};
            cp1_fpr[i] = {D{1'b0}};
        end
        cp1_fcsr = {D{1'b0}};
        ll_valid = 1'b0;
        ll_word_addr = {(A-2){1'b0}};
        hi = {D{1'b0}};
        lo = {D{1'b0}};
        cp0_reg[12] = 32'h0040_0004; // Status: BEV and ERL set at reset
        cp0_ebase   = 32'h8000_0000;
        cp0_intctl_vs = 5'd0;
        pc = 32'h1FC0_0000;
        next_pc = 32'hBFC0_0000;
        next_pc_known = 1'b1;
        ds_pending = 1'b0;
        pred_wb_c_val = 1'b0;
        pred_wb_c_adr = 5'd0;
        pred_wb_c_dat = '0;
        wb_pred_by_id.delete();
        wb_actual_pending_by_id.delete();
        wb_pred_old_val.delete();
        wb_pred_count_read.delete();
        wb_pred_dontcare.delete();
        wb_pred_next_id = 0;
    endfunction : restart_core

    // Commits before `before_id` are over, so a write predicted for one of them that has
    // not arrived was not made, and a write that arrived without a prediction (the
    // scoreboard has already flagged it) was not expected. Report each, and take the
    // core's state so one fault gives one error.
    function void resolve_unmatched(int unsigned before_id);
        int unsigned id;
        mips32_1_sequence_item e;
        foreach (wb_pred_by_id[id]) begin
            if (id >= before_id) continue;
            e = wb_pred_by_id[id];
            wb_unmatched_count++;
            `uvm_error("mips32_1_predictor", $sformatf(
                "Commit %0d, PC %08h, instruction %08h: predicted write r%0d = %08h, the core wrote nothing",
                id, e.i_HADDR, e.i_HRDATA, e.wb_c_adr, e.wb_c_dat))
            if (wb_pred_old_val.exists(id)) gpr[e.wb_c_adr] = wb_pred_old_val[id];
            wb_pred_by_id.delete(id);
            wb_pred_old_val.delete(id);
            wb_pred_count_read.delete(id);
            wb_pred_dontcare.delete(id);
        end
        foreach (wb_actual_pending_by_id[id]) begin
            if (id >= before_id) continue;
            e = wb_actual_pending_by_id[id];
            wb_unmatched_count++;
            `uvm_error("mips32_1_predictor", $sformatf(
                "Commit %0d, PC %08h, instruction %08h: the core wrote r%0d = %08h, no write predicted",
                id, e.i_HADDR, e.i_HRDATA, e.wb_c_adr, e.wb_c_dat))
            if (e.wb_c_adr != 5'd0) gpr[e.wb_c_adr] = e.wb_c_dat;
            wb_actual_pending_by_id.delete(id);
        end
    endfunction : resolve_unmatched

    virtual function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        resolve_unmatched(32'hFFFF_FFFF);
    endfunction : check_phase

    // Physical word address of a data access: kseg0/kseg1 drop the segment bits, and
    // kuseg is unmapped while Status.ERL is set (from reset until software clears it).
    // The model does not follow the TLB, so the sequences use kseg1 data addresses. The
    // driver keys its data memory by physical address.
    function logic [A-1:0] phys_word(input logic [A-1:0] va);
        logic [A-1:0] pa = (va[31:30] == 2'b10) ? {3'b000, va[28:0]} : va;
        return {pa[A-1:2], 2'b00};
    endfunction : phys_word

    // Data the driver preloads (MIPS_OP_LOAD_DMEM) is what loads read before any store;
    // the program it loads (MIPS_OP_LOAD_IMEM) is what the core fetches.
    virtual function void write_seq(input mips32_1_sequence_item t);
        if (t.op == MIPS_OP_LOAD_DMEM)
            pred_dmem[phys_word(t.address)] = t.data;
        else if (t.op == MIPS_OP_LOAD_IMEM)
            pred_imem[t.address] = t.data;
    endfunction : write_seq

    // The word the core fetches at virtual address `va`: the driver answers an address
    // it was never given with 0 (NOP).
    function logic [D-1:0] imem_word(input logic [A-1:0] va);
        logic [A-1:0] pa = phys_word(va);
        return pred_imem.exists(pa) ? pred_imem[pa] : '0;
    endfunction : imem_word

    //-------------------------------------------------------------------------
    // Synchronous exceptions (VER-038)
    //-------------------------------------------------------------------------
    // The exception `instr` takes with the model's registers as they are before it runs,
    // or none. Codes are Cause.ExcCode values. Traps, overflow, address errors and the
    // reserved REGIMM and SPECIAL2 encodings follow MIPS32 Release 1, which Config.AR
    // reports. Elsewhere Reserved Instruction follows the instructions this core
    // implements (mips32_1 README): it has no MOVCI or LDC1/SDC1 and raises RI for them,
    // and it takes MFHC1/MTHC1. Release 2 (FEAT-051 step 2): SPECIAL3 EXT, INS and BSHFL
    // (WSBH, SEB, SEH with rs = 0), MFMC0 (DI, EI) and WAIT are implemented; RDHWR,
    // RDPGPR and WRPGPR are not yet. Since BUG-055: a fetch from a misaligned PC, or from
    // a kernel address in user mode, is AdEL with BadVAddr = PC; a load or store to a
    // kernel address in user mode is AdEL/AdES; Coprocessor Unusable (CE in `ce`) comes
    // before Reserved Instruction for CP0 instructions and CACHE in user mode without
    // Status.CU0, every CP1 encoding without CU1, and every CP2 encoding. Not predicted:
    // FPE. Status is the model's, so an instruction right after an MTC0 to Status is
    // predicted with the new value; the core reads the old one (one instruction of
    // hazard), which no program here relies on.
    function bit predict_sync_exc(input logic [D-1:0] instr, input logic [A-1:0] pc,
                                  output logic [4:0] code, output logic [A-1:0] bad_vaddr,
                                  output logic [1:0] ce);
        logic [5:0]   op    = instr[31:26];
        logic [4:0]   rs    = instr[25:21];
        logic [4:0]   rt    = instr[20:16];
        logic [5:0]   funct = instr[5:0];
        logic [D-1:0] a     = gpr[instr[25:21]];
        logic [D-1:0] b     = gpr[instr[20:16]];
        logic [D-1:0] simm  = {{16{instr[15]}}, instr[15:0]};
        logic [A-1:0] ea    = a + simm;
        logic [D-1:0] sum;
        logic [D-1:0] st    = cp0_reg[12];
        bit           user  = (st[4:3] == 2'b10) && !st[1] && !st[2];
        bit           cu0_op = (op == 6'h10) || (op == 6'h2F);
        bit           cu1_op = (op inside {6'h11, 6'h13, 6'h31, 6'h35, 6'h39, 6'h3D})
                            || ((op == 6'h00) && (funct == 6'h01));
        bit           cu2_op = (op inside {6'h12, 6'h32, 6'h36, 6'h3A, 6'h3E});
        code      = 5'd0;
        bad_vaddr = ea;
        ce        = 2'd0;
        // Instruction fetch, then instruction validity, then the instruction itself.
        if ((pc[1:0] != 2'b00) || (user && pc[31])) begin
            code      = 5'd4;
            bad_vaddr = pc;
            return 1'b1;
        end
        if ((cu0_op && user && !st[28]) || (cu1_op && !st[29]) || cu2_op) begin
            code = 5'd11;
            ce   = cu2_op ? 2'd2 : (cu1_op ? 2'd1 : 2'd0);
            return 1'b1;
        end
        if (user && ea[31] && (op inside {6'h20, 6'h21, 6'h22, 6'h23, 6'h24, 6'h25, 6'h26, 6'h30, 6'h31})) begin
            code = 5'd4;
            return 1'b1;
        end
        if (user && ea[31] && (op inside {6'h28, 6'h29, 6'h2A, 6'h2B, 6'h2E, 6'h38, 6'h39})) begin
            code = 5'd5;
            return 1'b1;
        end
        case (op)
            6'h00: begin    // SPECIAL
                case (funct)
                    6'h0C: code = 5'd8;     // SYSCALL: Sys
                    6'h0D: code = 5'd9;     // BREAK: Bp
                    6'h20: begin            // ADD: Ov on signed overflow
                        sum = a + b;
                        if ((a[31] == b[31]) && (sum[31] != a[31])) code = 5'd12;
                    end
                    6'h22: begin            // SUB
                        sum = a - b;
                        if ((a[31] != b[31]) && (sum[31] != a[31])) code = 5'd12;
                    end
                    6'h30: if ($signed(a) >= $signed(b)) code = 5'd13;  // TGE
                    6'h31: if (a >= b)                   code = 5'd13;  // TGEU
                    6'h32: if ($signed(a) <  $signed(b)) code = 5'd13;  // TLT
                    6'h33: if (a <  b)                   code = 5'd13;  // TLTU
                    6'h34: if (a == b)                   code = 5'd13;  // TEQ
                    6'h36: if (a != b)                   code = 5'd13;  // TNE
                    6'h00, 6'h02, 6'h03, 6'h04, 6'h06, 6'h07,   // shifts
                    6'h08, 6'h09, 6'h0A, 6'h0B, 6'h0F,          // JR JALR MOVZ MOVN SYNC
                    6'h10, 6'h11, 6'h12, 6'h13,                 // MFHI MTHI MFLO MTLO
                    6'h18, 6'h19, 6'h1A, 6'h1B,                 // MULT MULTU DIV DIVU
                    6'h21, 6'h23, 6'h24, 6'h25, 6'h26, 6'h27,   // ADDU SUBU AND OR XOR NOR
                    6'h2A, 6'h2B: ;                             // SLT SLTU
                    default: code = 5'd10;
                endcase
            end
            6'h01: begin    // REGIMM
                case (rt)
                    5'h00, 5'h01, 5'h02, 5'h03,                 // BLTZ BGEZ BLTZL BGEZL
                    5'h10, 5'h11, 5'h12, 5'h13,                 // ... AL and ALL forms
                    5'h1F: ;                                    // SYNCI (this core has it)
                    5'h08: if ($signed(a) >= $signed(simm)) code = 5'd13;   // TGEI
                    5'h09: if (a >= simm)                   code = 5'd13;   // TGEIU
                    5'h0A: if ($signed(a) <  $signed(simm)) code = 5'd13;   // TLTI
                    5'h0B: if (a <  simm)                   code = 5'd13;   // TLTIU
                    5'h0C: if (a == simm)                   code = 5'd13;   // TEQI
                    5'h0E: if (a != simm)                   code = 5'd13;   // TNEI
                    default: code = 5'd10;
                endcase
            end
            6'h08: begin    // ADDI
                sum = a + simm;
                if ((a[31] == simm[31]) && (sum[31] != a[31])) code = 5'd12;
            end
            6'h1C: begin    // SPECIAL2: MADD MADDU MUL MSUB MSUBU CLZ CLO
                if (!(funct inside {6'h00, 6'h01, 6'h02, 6'h04, 6'h05, 6'h20, 6'h21}))
                    code = 5'd10;
            end
            6'h1F: begin    // SPECIAL3: EXT INS, WSBH SEB SEH (BSHFL, rs = 0), RDHWR 0-3 (kernel mode)
                if (!((funct inside {6'h00, 6'h04}) ||
                      ((funct == 6'h3B) && (rs == 5'd0) && (instr[10:6] == 5'd0) && (instr[15:11] < 5'd4)) ||
                      ((funct == 6'h20) && (rs == 5'd0) && (instr[10:6] inside {5'h02, 5'h10, 5'h18}))))
                    code = 5'd10;
            end
            6'h23, 6'h30, 6'h31: if (ea[1:0] != 2'b00) code = 5'd4;   // LW LL LWC1: AdEL
            6'h21, 6'h25:        if (ea[0])            code = 5'd4;   // LH LHU
            6'h2B, 6'h38, 6'h39: if (ea[1:0] != 2'b00) code = 5'd5;   // SW SC SWC1: AdES
            6'h29:               if (ea[0])            code = 5'd5;   // SH
            6'h10: begin    // COP0: MFC0, MTC0, DI/EI, RDPGPR/WRPGPR, WAIT, and CO-format ERET and TLB operations
                if (!((rs == 5'h00) || (rs == 5'h04) ||
                      ((rs == 5'h0B) && (instr[15:11] == 5'd12) && (instr[10:6] == 5'd0) && (instr[4:0] == 5'd0)) ||
                      (((rs == 5'h0A) || (rs == 5'h0E)) && (instr[10:0] == 11'd0)) ||
                      (rs[4] && (funct == 6'h20)) ||
                      ((rs == 5'h10) && (funct inside {6'h01, 6'h02, 6'h06, 6'h08, 6'h18}))))
                    code = 5'd10;
            end
            6'h11: begin    // COP1: MFC1 CFC1 MFHC1 MTC1 CTC1 MTHC1, BC1F/BC1T, S and W formats
                if (!((rs inside {5'h00, 5'h02, 5'h03, 5'h04, 5'h06, 5'h07, 5'h10, 5'h14}) ||
                      ((rs == 5'h08) && !instr[17])))
                    code = 5'd10;
            end
            6'h02, 6'h03, 6'h04, 6'h05, 6'h06, 6'h07,           // J JAL BEQ BNE BLEZ BGTZ
            6'h09, 6'h0A, 6'h0B, 6'h0C, 6'h0D, 6'h0E, 6'h0F,    // ADDIU .. LUI
            6'h14, 6'h15, 6'h16, 6'h17,                         // branch likely
            6'h20, 6'h22, 6'h24, 6'h26,                         // LB LWL LBU LWR
            6'h28, 6'h2A, 6'h2E,                                // SB SWL SWR
            6'h2F, 6'h33: ;                                     // CACHE PREF
            default: code = 5'd10;
        endcase
        return (code != 5'd0);
    endfunction : predict_sync_exc

    // Exception entry. The faulting instruction is the one program order makes next; it
    // does not commit. EPC is its PC, or the branch's when it is a delay slot (Cause.BD).
    // The ExcCode must be the one the model predicts for that instruction, or an
    // interrupt the model's Status allows; address errors write BadVAddr with the
    // address, and nothing else writes it. The handler's first commit must be at the
    // vector: BEV ? 0xBFC0_0200 : EBase, plus 0x200 for an interrupt with Cause.IV set,
    // else 0x180. With IntCtl.VS != 0, BEV = 0 and Cause.IV the interrupt vector also
    // adds VN * VS * 32 for the highest pending line, which the model cannot see, so the
    // handler's PC is not checked there (mips32_1_exception_tb VEC_INT and the CP0
    // interrupt bench check it). The model then writes EPC and Cause.BD unless Status.EXL was already
    // set, Cause.ExcCode, BadVAddr, and sets EXL. ERET returns to ErrorEPC and clears
    // ERL while ERL is set, else returns to EPC and clears EXL.
    virtual function void write_exc(input mips32_1_sequence_item t);
        logic [D-1:0] status;
        logic [A-1:0] fault_pc;
        logic [A-1:0] exp_epc;
        logic [D-1:0] instr;
        logic [4:0]   p_code;
        logic [A-1:0] p_bad;
        logic [1:0]   p_ce;
        bit           p_sync;
        bit           int_ok;
        bit           bad;
        string        where;
        status = cp0_reg[12];
        `uvm_info("mips32_1_predictor", t.exc_eret ? $sformatf("ERET to %08h",
                  status[2] ? cp0_reg[30] : cp0_reg[14]) :
                  $sformatf("exception: ExcCode %0d, EPC %08h, BD %0b, BadVAddr %08h (%s)",
                            t.exc_code, t.exc_epc, t.exc_bd, t.exc_bad_vaddr,
                            t.exc_bad_vaddr_we ? "written" : "unchanged"), UVM_HIGH)
        if (t.exc_eret) begin
            next_pc       = status[2] ? cp0_reg[30] : cp0_reg[14];
            next_pc_known = 1'b1;
            ds_pending    = 1'b0;
            if (status[2]) cp0_reg[12][2] = 1'b0;
            else           cp0_reg[12][1] = 1'b0;
            return;
        end

        if (next_pc_known) begin
            fault_pc = next_pc;
            exp_epc  = ds_pending ? pc : fault_pc;
            instr    = imem_word(fault_pc);
            p_sync   = predict_sync_exc(instr, fault_pc, p_code, p_bad, p_ce);
            int_ok   = status[0] && !status[1] && !status[2] && (status[15:8] != 8'h00);
            where    = $sformatf("PC %08h, instruction %08h", fault_pc, instr);
            bad      = 1'b0;
            exc_checked_count++;
            if ((t.exc_epc !== exp_epc) || (t.exc_bd !== ds_pending)) begin
                bad = 1'b1;
                `uvm_error("mips32_1_predictor", $sformatf(
                    "Exception at %s: EPC %08h BD %0b, expected EPC %08h BD %0b",
                    where, t.exc_epc, t.exc_bd, exp_epc, ds_pending))
            end
            if (t.exc_code == 5'd0) begin
                exc_int_count++;
                if (!int_ok) begin
                    bad = 1'b1;
                    `uvm_error("mips32_1_predictor", $sformatf(
                        "Interrupt taken at %s while Status %08h masks it", where, status))
                end
            end
            else if (!p_sync) begin
                bad = 1'b1;
                `uvm_error("mips32_1_predictor", $sformatf(
                    "Exception ExcCode %0d taken at %s: the instruction takes none", t.exc_code, where))
            end
            else if (t.exc_code != p_code) begin
                bad = 1'b1;
                `uvm_error("mips32_1_predictor", $sformatf(
                    "Exception at %s: ExcCode %0d, expected %0d", where, t.exc_code, p_code))
            end
            if ((t.exc_code inside {5'd4, 5'd5}) && (t.exc_code == p_code)) begin
                if (!t.exc_bad_vaddr_we || (t.exc_bad_vaddr !== p_bad)) begin
                    bad = 1'b1;
                    `uvm_error("mips32_1_predictor", $sformatf(
                        "Address error at %s: BadVAddr %08h (%s), expected %08h", where,
                        t.exc_bad_vaddr, t.exc_bad_vaddr_we ? "written" : "not written", p_bad))
                end
            end
            else if (t.exc_bad_vaddr_we && !(t.exc_code inside {5'd1, 5'd2, 5'd3, 5'd4, 5'd5})) begin
                bad = 1'b1;
                `uvm_error("mips32_1_predictor", $sformatf(
                    "Exception ExcCode %0d at %s wrote BadVAddr", t.exc_code, where))
            end
            if (bad) exc_error_count++;
        end
        else
            `uvm_info("mips32_1_predictor", $sformatf(
                "exception ExcCode %0d at EPC %08h not checked: program order unknown",
                t.exc_code, t.exc_epc), UVM_LOW)

        // No program here maps an address through the TLB, so a TLB exception means one
        // used a kuseg address after clearing Status.ERL; the handler would restart the
        // program and the test would quietly skip what follows.
        if (t.exc_code inside {5'd1, 5'd2, 5'd3})
            `uvm_error("mips32_1_predictor", $sformatf(
                "Unexpected TLB exception (ExcCode %0d) at EPC %08h, BadVAddr %08h: no program maps kuseg",
                t.exc_code, t.exc_epc, t.exc_bad_vaddr))

        // Take the core's values, so one fault gives one error.
        if (!status[1]) begin
            cp0_reg[14]     = t.exc_epc;
            cp0_reg[13][31] = t.exc_bd;
        end
        cp0_reg[13][6:2] = t.exc_code;
        // Cause.CE names the coprocessor of a Coprocessor Unusable and is 0 otherwise.
        cp0_reg[13][29:28] = ((t.exc_code == 5'd11) && next_pc_known && p_sync && (p_code == 5'd11)) ? p_ce : 2'd0;
        cp0_reg[12][1]   = 1'b1;
        if (t.exc_bad_vaddr_we) cp0_reg[8] = t.exc_bad_vaddr;

        ds_pending = 1'b0;
        if (t.exc_code inside {5'd1, 5'd2, 5'd3})
            next_pc_known = 1'b0;   // the refill vector also depends on the TLB
        else if ((t.exc_code == 5'd0) && cp0_reg[13][23] && !status[22] && (cp0_intctl_vs != 5'd0))
            next_pc_known = 1'b0;   // vectored interrupt: the offset depends on the IP lines
        else begin
            next_pc = (status[22] ? 32'hBFC0_0200 : {2'b10, cp0_ebase[29:12], 12'h000})
                    + (((t.exc_code == 5'd0) && cp0_reg[13][23]) ? 32'h200 : 32'h180);
            next_pc_known = 1'b1;
        end
    endfunction : write_exc

    //-------------------------------------------------------------------------
    // Reset golden model to initial state
    //-------------------------------------------------------------------------
    function void reset_state();
    begin
        for (int i = 0; i < 32; i++)
            gpr[i] = {D{1'b0}};
        for (int i = 0; i < 32; i++) begin
            cp0_reg[i] = {D{1'b0}};
            cp1_fpr[i] = {D{1'b0}};
        end
        cp1_fcsr = {D{1'b0}};
        ll_valid = 1'b0;
        ll_word_addr = {(A-2){1'b0}};
        hi = {D{1'b0}};
        lo = {D{1'b0}};
        cp0_reg[12] = 32'h0040_0004; // Status: BEV and ERL set at reset
        cp0_ebase   = 32'h8000_0000;
        cp0_intctl_vs = 5'd0;
        pc = 32'h1FC0_0000; // Reset vector
        next_pc = 32'hBFC0_0000;
        next_pc_known = 1'b1;
        ds_pending = 1'b0;
        instr_count = 0;
        pass_count  = 0;
        fail_count  = 0;
        exc_checked_count = 0;
        exc_int_count     = 0;
        exc_error_count   = 0;
        exc_missed_count  = 0;
        pred_dmem.delete();
        pred_imem.delete();
        // The driver's boot stub at the reset vector: j 0xBFC0_0200; nop
        pred_imem[32'h1FC0_0000] = 32'h0BF0_0080;
        pred_imem[32'h1FC0_0004] = 32'h0000_0000;
        pred_wb_c_val = 1'b0;
        pred_wb_c_adr = 5'd0;
        pred_wb_c_dat = '0;
        wb_pred_by_id.delete();
        wb_actual_pending_by_id.delete();
        wb_pred_next_id = 0;
        wb_align_match_count = 0;
        wb_align_pending_store_count = 0;
        wb_align_pending_resolved_count = 0;
        wb_align_miss_count = 0;
        wb_actual_seen_count = 0;
    end
    endfunction : reset_state

    //-------------------------------------------------------------------------
    // Write — receives instruction fetch observations from monitor
    //-------------------------------------------------------------------------
    // write — receives instruction fetch observations from monitor.
    // The PC is driven directly from the observed i_HADDR (no stride prediction),
    // so expected.i_HADDR always equals t.i_HADDR and there are never PC mismatches.
    virtual function void write(mips32_1_sequence_item t);
    mips32_1_sequence_item expected;
    mips32_1_sequence_item expected_wb;
    int unsigned expected_wb_id;
    logic [D-1:0] instruction;
    logic [5:0]   opcode;
    logic [5:0]   funct;
    logic [4:0]   rs, rt, rd, shamt;
    logic [15:0]  imm;
    logic [25:0]  target;
    logic signed [D-1:0] s_rs, s_rt;
    logic [A-1:0] this_pc;
    logic [A-1:0] pc_plus4;
    logic [A-1:0] link_pc_plus8;
    logic [A-1:0] eff_addr;
    logic [A-1:0] word_addr;
    logic [D-1:0] result;
    logic [D-1:0] mem_word;
    logic [7:0]  mem_byte;
    logic [15:0] mem_half;
    logic [4:0]  cop_rs;
    longint signed s_mult;
    longint unsigned u_mult;
    int unsigned commit_id;
    logic [D-1:0] gpr_before [0:31];
    bit count_read;
    bit is_branch;
    bit is_likely;
    logic [1:0]   p_ce;
    bit br_taken;
    logic [A-1:0] br_target;
    logic [4:0]   p_code;
    logic [A-1:0] p_bad;
    bit dontcare;
    begin
        count_read = 1'b0;
        dontcare   = 1'b0;
        expected = mips32_1_sequence_item::type_id::create("expected");

        // One call per committed instruction (VER-036); its retire ID is the commit's
        // number, which its write (if any) also carries. Earlier commits are over.
        commit_id = t.wb_retire_id;
        resolve_unmatched(commit_id);
        gpr_before = gpr;

        // The committed instruction's PC, as the core recorded it.
        this_pc = t.i_HADDR;
        pc      = this_pc;

        // The scoreboard compares this commit's PC with the one program order predicts.
        expected.i_HSEL   = t.i_HSEL;
        expected.i_HWRITE = t.i_HWRITE;
        expected.i_HTRANS = t.i_HTRANS;
        expected.i_HWDATA = t.i_HWDATA;
        expected.i_HRDATA = t.i_HRDATA;
        expected.i_HADDR  = next_pc_known ? next_pc : this_pc;
        pred_wb_c_val = 1'b0;
        pred_wb_c_adr = 5'd0;
        pred_wb_c_dat = '0;

        pc_plus4 = this_pc + 32'd4;
        link_pc_plus8 = this_pc + 32'd8;
        if (this_pc[31:20] == 12'h1FC)
            link_pc_plus8 = (this_pc | 32'hA000_0000) + 32'd8;

        instruction = t.i_HRDATA;
        opcode  = instruction[31:26];
        rs      = instruction[25:21];
        rt      = instruction[20:16];
        rd      = instruction[15:11];
        shamt   = instruction[10:6];
        funct   = instruction[5:0];
        imm     = instruction[15:0];
        target  = instruction[25:0];
        cop_rs  = instruction[25:21];
        s_rs    = $signed(gpr[rs]);
        s_rt    = $signed(gpr[rt]);
        eff_addr = gpr[rs] + {{16{imm[15]}}, imm};

        instr_count++;
        `uvm_info("mips32_1_predictor", $sformatf("commit %0d: PC %08h instruction %08h",
                  commit_id, this_pc, instruction), UVM_HIGH)

        // An instruction that should fault does not commit (VER-038).
        if (predict_sync_exc(instruction, this_pc, p_code, p_bad, p_ce)) begin
            exc_missed_count++;
            `uvm_error("mips32_1_predictor", $sformatf(
                "Commit %0d, PC %08h, instruction %08h committed; it should take ExcCode %0d",
                commit_id, this_pc, instruction, p_code))
        end

        // Program order. Branch conditions use the registers before this instruction.
        // Following from the observed PC, a wrong turn mismatches once.
        // A branch-likely not taken annuls its delay slot (BUG-055): the next commit is the
        // word after the slot.
        is_branch = 1'b0;
        is_likely = 1'b0;
        br_taken  = 1'b0;
        br_target = pc_plus4 + {{14{imm[15]}}, imm, 2'b00};
        case (opcode)
            BEQ_OP:  begin is_branch = 1'b1; br_taken = (gpr[rs] == gpr[rt]); end
            BNE_OP:  begin is_branch = 1'b1; br_taken = (gpr[rs] != gpr[rt]); end
            BLEZ_OP: begin is_branch = 1'b1; br_taken = ($signed(gpr[rs]) <= 0); end
            BGTZ_OP: begin is_branch = 1'b1; br_taken = ($signed(gpr[rs]) >  0); end
            6'h14:   begin is_branch = 1'b1; is_likely = 1'b1; br_taken = (gpr[rs] == gpr[rt]); end // BEQL
            6'h15:   begin is_branch = 1'b1; is_likely = 1'b1; br_taken = (gpr[rs] != gpr[rt]); end // BNEL
            6'h16:   begin is_branch = 1'b1; is_likely = 1'b1; br_taken = ($signed(gpr[rs]) <= 0); end // BLEZL
            6'h17:   begin is_branch = 1'b1; is_likely = 1'b1; br_taken = ($signed(gpr[rs]) >  0); end // BGTZL
            6'h01: begin    // REGIMM: BLTZ, BGEZ and their L, AL and ALL forms
                case (rt)
                    5'h00, 5'h02, 5'h10, 5'h12: begin
                        is_branch = 1'b1; is_likely = rt[1]; br_taken = ($signed(gpr[rs]) <  0);
                    end
                    5'h01, 5'h03, 5'h11, 5'h13: begin
                        is_branch = 1'b1; is_likely = rt[1]; br_taken = ($signed(gpr[rs]) >= 0);
                    end
                    default: ;
                endcase
            end
            J_OP, JAL_OP: begin
                is_branch = 1'b1; br_taken = 1'b1;
                br_target = {pc_plus4[31:28], target, 2'b00};
            end
            SPECIAL_OP: begin
                if (funct == JR_FUNC || funct == JALR_FUNC) begin
                    is_branch = 1'b1; br_taken = 1'b1; br_target = gpr[rs];
                end
            end
            default: ;
        endcase
        if (ds_pending) begin
            next_pc    = ds_taken ? ds_target : pc_plus4;
            ds_pending = 1'b0;
        end
        else
            next_pc = pc_plus4;
        next_pc_known = 1'b1;
        if (is_branch && is_likely && !br_taken)
            next_pc = pc_plus4 + 32'd4;
        else if (is_branch) begin
            ds_pending = 1'b1;
            ds_taken   = br_taken;
            ds_target  = br_target;
        end

        // Execute instruction (ISA-level, no pipeline delay modeling)
        case (opcode)
            SPECIAL_OP: begin
                case (funct)
                    ADD_FUNC:  begin result = s_rs + s_rt;          write_gpr(rd, result); end
                    ADDU_FUNC: begin result = gpr[rs] + gpr[rt];   write_gpr(rd, result); end
                    SUB_FUNC:  begin result = s_rs - s_rt;          write_gpr(rd, result); end
                    SUBU_FUNC: begin result = gpr[rs] - gpr[rt];   write_gpr(rd, result); end
                    AND_FUNC:  begin result = gpr[rs] & gpr[rt];   write_gpr(rd, result); end
                    OR_FUNC:   begin result = gpr[rs] | gpr[rt];   write_gpr(rd, result); end
                    XOR_FUNC:  begin result = gpr[rs] ^ gpr[rt];   write_gpr(rd, result); end
                    NOR_FUNC:  begin result = ~(gpr[rs] | gpr[rt]);write_gpr(rd, result); end
                    SLT_FUNC:  begin result = (s_rs < s_rt) ? 32'd1 : 32'd0; write_gpr(rd, result); end
                    SLTU_FUNC: begin result = (gpr[rs] < gpr[rt]) ? 32'd1 : 32'd0; write_gpr(rd, result); end
                    SLL_FUNC:  begin result = gpr[rt] << shamt;    write_gpr(rd, result); end
                    // ROTR (Release 2): SRL with the R bit (rs[0]) set
                    SRL_FUNC:  begin
                        result = rs[0] ? ((gpr[rt] >> shamt) | (gpr[rt] << (6'd32 - shamt))) : (gpr[rt] >> shamt);
                        write_gpr(rd, result);
                    end
                    SRA_FUNC:  begin result = $signed(gpr[rt]) >>> shamt; write_gpr(rd, result); end
                    SLLV_FUNC: begin result = gpr[rt] << gpr[rs][4:0]; write_gpr(rd, result); end
                    // ROTRV (Release 2): SRLV with sa = 1
                    SRLV_FUNC: begin
                        result = (shamt == 5'd1) ? ((gpr[rt] >> gpr[rs][4:0]) | (gpr[rt] << (6'd32 - gpr[rs][4:0])))
                                                 : (gpr[rt] >> gpr[rs][4:0]);
                        write_gpr(rd, result);
                    end
                    SRAV_FUNC: begin result = $signed(gpr[rt]) >>> gpr[rs][4:0]; write_gpr(rd, result); end
                    MULT_FUNC: begin
                        s_mult = $signed(s_rs) * $signed(s_rt);
                        hi = s_mult[63:32];
                        lo = s_mult[31:0];
                    end
                    MULTU_FUNC: begin
                        u_mult = {32'b0, gpr[rs]} * {32'b0, gpr[rt]};
                        hi = u_mult[63:32];
                        lo = u_mult[31:0];
                    end
                    // A zero divisor and 0x80000000 / -1 are UNPREDICTABLE in MIPS32; the
                    // core's divider gives all ones / the dividend, and 0x80000000 / 0.
                    DIV_FUNC: begin
                        if (gpr[rt] == 0) begin
                            lo = '1;
                            hi = gpr[rs];
                        end
                        else if (gpr[rs] == 32'h8000_0000 && gpr[rt] == 32'hFFFF_FFFF) begin
                            lo = 32'h8000_0000;
                            hi = '0;
                        end
                        else begin
                            lo = s_rs / s_rt;
                            hi = s_rs % s_rt;
                        end
                    end
                    DIVU_FUNC: begin
                        if (gpr[rt] == 0) begin
                            lo = '1;
                            hi = gpr[rs];
                        end
                        else begin
                            lo = gpr[rs] / gpr[rt];
                            hi = gpr[rs] % gpr[rt];
                        end
                    end
                    MFHI_FUNC: write_gpr(rd, hi);
                    MFLO_FUNC: write_gpr(rd, lo);
                    MTHI_FUNC: hi = gpr[rs];
                    MTLO_FUNC: lo = gpr[rs];
                    JR_FUNC: begin
                        /* PC advance tracked via observation */
                    end
                    JALR_FUNC: begin
                        write_gpr(rd, link_pc_plus8);
                    end
                    MOVZ_FUNC: begin
                        if (gpr[rt] == '0)
                            write_gpr(rd, gpr[rs]);
                    end
                    MOVN_FUNC: begin
                        if (gpr[rt] != '0)
                            write_gpr(rd, gpr[rs]);
                    end
                    default: begin
                        `uvm_info("mips32_1_predictor",
                            $sformatf("Unhandled SPECIAL funct=%06b", funct), UVM_HIGH)
                    end
                endcase
            end
            SPECIAL2_OP: begin
                case (funct)
                    CLO_FUNC: begin
                        result = 0;
                        for (int i = 31; i >= 0; i--) begin
                            if (gpr[rs][i] == 1'b1) result++;
                            else break;
                        end
                        write_gpr(rd, result);
                    end
                    CLZ_FUNC: begin
                        result = 0;
                        for (int i = 31; i >= 0; i--) begin
                            if (gpr[rs][i] == 1'b0) result++;
                            else break;
                        end
                        write_gpr(rd, result);
                    end
                    MUL_FUNC: begin
                        s_mult = $signed(s_rs) * $signed(s_rt);
                        write_gpr(rd, s_mult[31:0]);
                    end
                    MADD_FUNC: begin
                        s_mult = $signed(s_rs) * $signed(s_rt);
                        {hi, lo} = {hi, lo} + s_mult;
                    end
                    MADDU_FUNC: begin
                        u_mult = {32'b0, gpr[rs]} * {32'b0, gpr[rt]};
                        {hi, lo} = {hi, lo} + u_mult;
                    end
                    MSUB_FUNC: begin
                        s_mult = $signed(s_rs) * $signed(s_rt);
                        {hi, lo} = {hi, lo} - s_mult;
                    end
                    MSUBU_FUNC: begin
                        u_mult = {32'b0, gpr[rs]} * {32'b0, gpr[rt]};
                        {hi, lo} = {hi, lo} - u_mult;
                    end
                    default: begin
                        `uvm_info("mips32_1_predictor",
                            $sformatf("Unhandled SPECIAL2 funct=%06b", funct), UVM_HIGH)
                    end
                endcase
            end
            // SPECIAL3 (Release 2): EXT and INS write rt; rd holds size-1 (EXT) or
            // pos+size-1 (INS) and sa holds pos. BSHFL writes rd.
            6'h1F: begin
                case (funct)
                    6'h00: write_gpr(rt, (gpr[rs] >> shamt) & (32'hFFFF_FFFF >> (5'd31 - rd)));
                    6'h04: begin
                        mem_word = (32'hFFFF_FFFF >> (5'd31 - rd)) & (32'hFFFF_FFFF << shamt);  // mask
                        write_gpr(rt, (gpr[rt] & ~mem_word) | ((gpr[rs] << shamt) & mem_word));
                    end
                    6'h20: begin
                        case (shamt)
                            5'h02: write_gpr(rd, {gpr[rt][23:16], gpr[rt][31:24], gpr[rt][7:0], gpr[rt][15:8]});
                            5'h10: write_gpr(rd, {{24{gpr[rt][7]}}, gpr[rt][7:0]});
                            5'h18: write_gpr(rd, {{16{gpr[rt][15]}}, gpr[rt][15:0]});
                            default: ;
                        endcase
                    end
                    // RDHWR (FEAT-051 step 5): the bench's core has CORE_ID 0 and no caches, so
                    // CPUNum and SYNCI_Step read 0; CC is a Count read; CCRes is 1
                    6'h3B: begin
                        case (rd)
                            5'd2: begin write_gpr(rt, cp0_reg[9]); count_read = 1'b1; end
                            5'd3: write_gpr(rt, 32'd1);
                            default: write_gpr(rt, 32'd0);
                        endcase
                    end
                    default: ;
                endcase
            end
            ADDI_OP:  begin result = s_rs + $signed(imm);                  write_gpr(rt, result); end
            ADDIU_OP: begin result = gpr[rs] + {{16{imm[15]}}, imm};      write_gpr(rt, result); end
            ANDI_OP:  begin result = gpr[rs] & {16'h0000, imm};           write_gpr(rt, result); end
            ORI_OP:   begin result = gpr[rs] | {16'h0000, imm};           write_gpr(rt, result); end
            XORI_OP:  begin result = gpr[rs] ^ {16'h0000, imm};           write_gpr(rt, result); end
            SLTI_OP:  begin result = (s_rs < $signed(imm)) ? 32'd1 : 32'd0; write_gpr(rt, result); end
            SLTIU_OP: begin result = (gpr[rs] < {{16{imm[15]}}, imm}) ? 32'd1 : 32'd0; write_gpr(rt, result); end
            LUI_OP:   begin result = {imm, 16'h0000};                     write_gpr(rt, result); end
            J_OP: begin
                /* PC advance tracked via observation */
            end
            JAL_OP: begin
                write_gpr(5'd31, link_pc_plus8);
            end
            6'h01: begin
                // PC path is observed from monitor; model only link writeback.
                // The and-link forms link whether or not they branch (BUG-055).
                if (rt inside {5'h10, 5'h11, 5'h12, 5'h13})
                    write_gpr(5'd31, link_pc_plus8);
            end
            BEQ_OP: begin
                /* PC advance tracked via observation */
            end
            BNE_OP: begin
                /* PC advance tracked via observation */
            end
            LW_OP: begin
                word_addr = phys_word(eff_addr);
                if (pred_dmem.exists(word_addr))
                    write_gpr(rt, pred_dmem[word_addr]);
                else
                    write_gpr(rt, '0);
            end
            LWL_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                case (eff_addr[1:0])
                    2'b00: result = {mem_word[ 7: 0], gpr[rt][23:0]};
                    2'b01: result = {mem_word[15: 0], gpr[rt][15:0]};
                    2'b10: result = {mem_word[23: 0], gpr[rt][ 7:0]};
                    2'b11: result = mem_word;
                endcase
                write_gpr(rt, result);
            end
            LWR_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                case (eff_addr[1:0])
                    2'b00: result = mem_word;
                    2'b01: result = {gpr[rt][31:24], mem_word[31: 8]};
                    2'b10: result = {gpr[rt][31:16], mem_word[31:16]};
                    2'b11: result = {gpr[rt][31: 8], mem_word[31:24]};
                endcase
                write_gpr(rt, result);
            end
            LL_OP: begin
                word_addr = phys_word(eff_addr);
                if (pred_dmem.exists(word_addr))
                    write_gpr(rt, pred_dmem[word_addr]);
                else
                    write_gpr(rt, '0);
                ll_valid = 1'b1;
                ll_word_addr = eff_addr[A-1:2];
            end
            LB_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_byte = mem_word[eff_addr[1:0]*8 +: 8];
                write_gpr(rt, {{24{mem_byte[7]}}, mem_byte});
            end
            LBU_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_byte = mem_word[eff_addr[1:0]*8 +: 8];
                write_gpr(rt, {24'h0, mem_byte});
            end
            LH_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_half = eff_addr[1] ? mem_word[31:16] : mem_word[15:0];
                write_gpr(rt, {{16{mem_half[15]}}, mem_half});
            end
            LHU_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_half = eff_addr[1] ? mem_word[31:16] : mem_word[15:0];
                write_gpr(rt, {16'h0, mem_half});
            end
            SW_OP: begin
                word_addr = phys_word(eff_addr);
                pred_dmem[word_addr] = gpr[rt];
                ll_valid = 1'b0;
            end
            SB_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_word[eff_addr[1:0]*8 +: 8] = gpr[rt][7:0];
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            SH_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                if (eff_addr[1])
                    mem_word[31:16] = gpr[rt][15:0];
                else
                    mem_word[15:0] = gpr[rt][15:0];
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            SWL_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                case (eff_addr[1:0])
                    2'b00: mem_word[ 7: 0] = gpr[rt][31:24];
                    2'b01: mem_word[15: 0] = gpr[rt][31:16];
                    2'b10: mem_word[23: 0] = gpr[rt][31: 8];
                    2'b11: mem_word = gpr[rt];
                endcase
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            SWR_OP: begin
                word_addr = phys_word(eff_addr);
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                case (eff_addr[1:0])
                    2'b00: mem_word = gpr[rt];
                    2'b01: mem_word[31: 8] = gpr[rt][23:0];
                    2'b10: mem_word[31:16] = gpr[rt][15:0];
                    2'b11: mem_word[31:24] = gpr[rt][7:0];
                endcase
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            // SC always writes rt: 1 when it stores (the link holds, same word as the LL),
            // 0 when it does not. It clears the link either way.
            SC_OP: begin
                word_addr = phys_word(eff_addr);
                if (ll_valid && (ll_word_addr == eff_addr[A-1:2])) begin
                    pred_dmem[word_addr] = gpr[rt];
                    write_gpr(rt, 32'd1);
                end
                else
                    write_gpr(rt, 32'd0);
                ll_valid = 1'b0;
            end
            // CP0 moves name {rd, sel}. The model follows the sel-0 registers it writes,
            // PRId (read-only), EBase's writable field and IntCtl.VS; another read (Config, Random,
            // the performance counters) takes the core's value.
            COP0_OP: begin
                case (cop_rs)
                    5'd0: begin
                        case ({rd, instruction[2:0]})
                            {5'd15, 3'd0}: write_gpr(rt, coprocessor_0_hdl_pkg::CP0_PRID_VALUE);
                            {5'd15, 3'd1}: write_gpr(rt, {cp0_ebase[31:12], 12'h000});
                            {5'd12, 3'd1}: write_gpr(rt, {6'b111111, 16'd0, cp0_intctl_vs, 5'd0});
                            default: begin
                                write_gpr(rt, cp0_reg[rd]);
                                count_read = (rd == 5'd9) && (instruction[2:0] == 3'd0);
                                // LLAddr (17) holds a physical address the model does not track
                                dontcare   = (instruction[2:0] != 3'd0) || (rd inside {5'd1, 5'd16, 5'd17});
                            end
                        endcase
                    end
                    // RDPGPR / WRPGPR (Release 2, FEAT-051 step 4): the bench's core has one
                    // shadow set, so both move rt to rd
                    5'h0A, 5'h0E: write_gpr(rd, gpr[rt]);
                    // DI / EI (Release 2): rt = Status, then Status.IE = sc (bit 5)
                    5'h0B: begin
                        write_gpr(rt, cp0_reg[12]);
                        cp0_reg[12][0] = instruction[5];
                    end
                    5'd4: begin
                        if ({rd, instruction[2:0]} == {5'd15, 3'd1})
                            cp0_ebase[29:12] = gpr[rt][29:12];
                        else if ({rd, instruction[2:0]} == {5'd12, 3'd1})
                            cp0_intctl_vs = gpr[rt][9:5];
                        else if ((instruction[2:0] == 3'd0) && !(rd inside {5'd1, 5'd15, 5'd16}))
                            cp0_reg[rd] = cp0_write_merge(rd, cp0_reg[rd], gpr[rt]);
                    end
                    default: begin end
                endcase
            end
            COP1_OP: begin
                case (cop_rs)
                    5'd0: write_gpr(rt, cp1_fpr[rd]);
                    5'd2: begin
                        if (rd == 5'd0)
                            write_gpr(rt, coprocessor_1_hdl_pkg::CP1_FIR_VALUE);   // FIR
                        else
                            write_gpr(rt, cp1_fcsr);
                    end
                    5'd4: cp1_fpr[rd] = gpr[rt];
                    5'd6: cp1_fcsr = gpr[rt];
                    default: begin end
                endcase
            end
            default: begin
                `uvm_info("mips32_1_predictor",
                    $sformatf("Unhandled opcode=%06b", opcode), UVM_HIGH)
            end
        endcase

        expected.wb_c_val = pred_wb_c_val;
        expected.wb_c_adr = pred_wb_c_adr;
        expected.wb_c_dat = pred_wb_c_dat;

        // Publish expected state
        expected_port.write(expected);

        // Queue the expected write under this commit's ID; write_wb_actual() pairs it with
        // the core's write of the same commit.
        wb_pred_next_id = commit_id;
        if (pred_wb_c_val && (pred_wb_c_adr != 5'd0)) begin
            expected_wb = mips32_1_sequence_item::type_id::create("expected_wb");
            expected_wb_id = commit_id;
            wb_pred_old_val[expected_wb_id] = gpr_before[pred_wb_c_adr];
            if (count_read) wb_pred_count_read[expected_wb_id] = 1'b1;
            if (dontcare)   wb_pred_dontcare[expected_wb_id]   = 1'b1;
            expected_wb.wb_c_val = 1'b1;
            expected_wb.wb_c_adr = pred_wb_c_adr;
            expected_wb.wb_c_dat = pred_wb_c_dat;
            expected_wb.i_HADDR  = this_pc;
            expected_wb.i_HRDATA = instruction;
            expected_wb.wb_retire_id    = expected_wb_id;
            expected_wb.wb_retire_valid = 1'b1;
            wb_pred_by_id[expected_wb_id] = expected_wb;

            // If the actual WB retire was seen before this expected intent,
            // publish now and clear both pending entries.
            if (wb_actual_pending_by_id.exists(expected_wb_id)) begin
                wb_expected_port.write(expected_wb);
                wb_align_match_count++;
                wb_align_pending_resolved_count++;
                wb_pred_by_id.delete(expected_wb_id);
                wb_actual_pending_by_id.delete(expected_wb_id);
            end
        end
    end
    endfunction : write

    virtual function void write_wb_actual(input mips32_1_sequence_item t);
    mips32_1_sequence_item expected_wb;
    int unsigned actual_id;
    begin
        if (!(t.wb_c_val && (t.wb_c_adr != 5'd0)))
            return;

        wb_actual_seen_count++;
        if (!t.wb_retire_valid) begin
            wb_align_miss_count++;
            `uvm_warning("mips32_1_predictor",
                $sformatf("Retired WB missing retire ID: adr=%0d dat=%08X",
                    t.wb_c_adr, t.wb_c_dat))
            return;
        end

        actual_id = t.wb_retire_id;

        if (wb_pred_by_id.exists(actual_id)) begin
            expected_wb = wb_pred_by_id[actual_id];
            // MFC0 Count: the counter has run on since the value written.
            if (wb_pred_count_read.exists(actual_id) && (expected_wb.wb_c_adr == t.wb_c_adr)
                && ((t.wb_c_dat - expected_wb.wb_c_dat) <= COUNT_SLACK))
                expected_wb.wb_c_dat = t.wb_c_dat;
            // A CP0 register the model does not follow: the destination still has to match.
            if (wb_pred_dontcare.exists(actual_id) && (expected_wb.wb_c_adr == t.wb_c_adr))
                expected_wb.wb_c_dat = t.wb_c_dat;
            wb_expected_port.write(expected_wb);
            wb_align_match_count++;
            // Take the core's result, so a wrong value mismatches once rather than again
            // in every later instruction that reads it.
            if ((expected_wb.wb_c_adr != t.wb_c_adr) && wb_pred_old_val.exists(actual_id))
                gpr[expected_wb.wb_c_adr] = wb_pred_old_val[actual_id];
            gpr[t.wb_c_adr] = t.wb_c_dat;
            wb_pred_by_id.delete(actual_id);
            wb_pred_old_val.delete(actual_id);
            wb_pred_count_read.delete(actual_id);
            wb_pred_dontcare.delete(actual_id);
            return;
        end

        if (wb_actual_pending_by_id.exists(actual_id)) begin
            wb_align_miss_count++;
            `uvm_warning("mips32_1_predictor",
                $sformatf("Duplicate retired WB ID observed: id=%0d adr=%0d dat=%08X",
                    actual_id, t.wb_c_adr, t.wb_c_dat))
            return;
        end

        // Actual retire arrived before the expected intent was produced.
        // Store and resolve when write() creates the matching expected ID.
        wb_actual_pending_by_id[actual_id] = t;
        wb_align_pending_store_count++;
        `uvm_info("mips32_1_predictor",
            $sformatf("WB retire pending expected ID: id=%0d adr=%0d dat=%08X",
                actual_id, t.wb_c_adr, t.wb_c_dat), UVM_HIGH)
    end
    endfunction : write_wb_actual

    //-------------------------------------------------------------------------
    // Write to GPR (enforces $zero is always 0)
    //-------------------------------------------------------------------------
    function void write_gpr(input logic [4:0] addr, input logic [D-1:0] data);
    begin
        if (addr != 5'd0) begin
            gpr[addr] = data;
            pred_wb_c_val = 1'b1;
            pred_wb_c_adr = addr;
            pred_wb_c_dat = data;
        end
    end
    endfunction : write_gpr

    //-------------------------------------------------------------------------
    // Report
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        `uvm_info("mips32_1_predictor",
            $sformatf("instructions predicted: %0d", instr_count), UVM_LOW)
        `uvm_info("mips32_1_predictor",
            $sformatf("WB alignment: matched=%0d pending_stored=%0d pending_resolved=%0d misses=%0d actual_seen=%0d expected_pending=%0d actual_pending=%0d core_resets=%0d",
                wb_align_match_count, wb_align_pending_store_count,
                wb_align_pending_resolved_count, wb_align_miss_count,
                wb_actual_seen_count, wb_pred_by_id.num(), wb_actual_pending_by_id.num(),
                core_reset_count), UVM_LOW)
        `uvm_info("mips32_1_predictor",
            $sformatf("Exceptions: checked=%0d (interrupts %0d) wrong=%0d missed=%0d",
                exc_checked_count, exc_int_count, exc_error_count, exc_missed_count), UVM_LOW)
    endfunction : report_phase

endclass : mips32_1_predictor
`endif // __MIPS32_1_PREDICTOR__SVH
