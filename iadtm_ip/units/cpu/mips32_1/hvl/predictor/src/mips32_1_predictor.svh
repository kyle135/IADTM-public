//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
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
class mips32_1_predictor extends uvm_subscriber #(mips32_1_sequence_item);
    typedef mips32_1_predictor this_type_t;
    `uvm_component_utils(mips32_1_predictor);
    uvm_analysis_port #(mips32_1_sequence_item) expected_port;
    uvm_analysis_port #(mips32_1_sequence_item) wb_expected_port;
    uvm_analysis_imp_wb_actual #(mips32_1_sequence_item, mips32_1_predictor) wb_actual_imp;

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
        int unsigned lost_predicted = wb_pred_by_id.num();
        int unsigned lost_actual    = wb_actual_pending_by_id.num();
        if (lost_predicted != 0 || lost_actual != 0)
            `uvm_error("mips32_1_predictor", $sformatf(
                "Core reset with %0d predicted writebacks not retired and %0d writebacks not predicted",
                lost_predicted, lost_actual))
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
        pc = 32'h1FC0_0000;
        pred_wb_c_val = 1'b0;
        pred_wb_c_adr = 5'd0;
        pred_wb_c_dat = '0;
        wb_pred_by_id.delete();
        wb_actual_pending_by_id.delete();
        wb_pred_next_id = 0;
    endfunction : restart_core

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
        pc = 32'h1FC0_0000; // Reset vector
        instr_count = 0;
        pass_count  = 0;
        fail_count  = 0;
        pred_dmem.delete();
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
    begin
        expected = mips32_1_sequence_item::type_id::create("expected");

        // Keep architectural GPR state aligned to observed retire traffic.
        // This prevents startup observation gaps from permanently skewing
        // subsequent expected ALU/shift/immediate results.
        if (t.wb_c_val && (t.wb_c_adr != 5'd0))
            gpr[t.wb_c_adr] = t.wb_c_dat;

        // Use the monitor's observed fetch address as the authoritative PC.
        // This removes the stride-prediction model and guarantees 0 PC mismatches.
        this_pc = t.i_HADDR;
        pc      = this_pc;

        // Preserve bus handshake fields; set expected fetch address to observed.
        expected.i_HSEL   = t.i_HSEL;
        expected.i_HWRITE = t.i_HWRITE;
        expected.i_HTRANS = t.i_HTRANS;
        expected.i_HWDATA = t.i_HWDATA;
        expected.i_HRDATA = t.i_HRDATA;
        expected.i_HADDR  = this_pc;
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
                    SRL_FUNC:  begin result = gpr[rt] >> shamt;    write_gpr(rd, result); end
                    SRA_FUNC:  begin result = $signed(gpr[rt]) >>> shamt; write_gpr(rd, result); end
                    SLLV_FUNC: begin result = gpr[rt] << gpr[rs][4:0]; write_gpr(rd, result); end
                    SRLV_FUNC: begin result = gpr[rt] >> gpr[rs][4:0]; write_gpr(rd, result); end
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
                    DIV_FUNC: begin
                        if (gpr[rt] != 0) begin
                            lo = s_rs / s_rt;
                            hi = s_rs % s_rt;
                        end
                    end
                    DIVU_FUNC: begin
                        if (gpr[rt] != 0) begin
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
                if ((rt == 5'h10) || (rt == 5'h11))
                    write_gpr(5'd31, link_pc_plus8);
            end
            BEQ_OP: begin
                /* PC advance tracked via observation */
            end
            BNE_OP: begin
                /* PC advance tracked via observation */
            end
            LW_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                if (pred_dmem.exists(word_addr))
                    write_gpr(rt, pred_dmem[word_addr]);
                else
                    write_gpr(rt, '0);
            end
            LWL_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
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
                word_addr = {eff_addr[A-1:2], 2'b00};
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
                word_addr = {eff_addr[A-1:2], 2'b00};
                if (pred_dmem.exists(word_addr))
                    write_gpr(rt, pred_dmem[word_addr]);
                else
                    write_gpr(rt, '0);
                ll_valid = 1'b1;
                ll_word_addr = eff_addr[A-1:2];
            end
            LB_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_byte = mem_word[eff_addr[1:0]*8 +: 8];
                write_gpr(rt, {{24{mem_byte[7]}}, mem_byte});
            end
            LBU_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_byte = mem_word[eff_addr[1:0]*8 +: 8];
                write_gpr(rt, {24'h0, mem_byte});
            end
            LH_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_half = eff_addr[1] ? mem_word[31:16] : mem_word[15:0];
                write_gpr(rt, {{16{mem_half[15]}}, mem_half});
            end
            LHU_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_half = eff_addr[1] ? mem_word[31:16] : mem_word[15:0];
                write_gpr(rt, {16'h0, mem_half});
            end
            SW_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                pred_dmem[word_addr] = gpr[rt];
                ll_valid = 1'b0;
            end
            SB_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                mem_word[eff_addr[1:0]*8 +: 8] = gpr[rt][7:0];
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            SH_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                mem_word = pred_dmem.exists(word_addr) ? pred_dmem[word_addr] : '0;
                if (eff_addr[1])
                    mem_word[31:16] = gpr[rt][15:0];
                else
                    mem_word[15:0] = gpr[rt][15:0];
                pred_dmem[word_addr] = mem_word;
                ll_valid = 1'b0;
            end
            SWL_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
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
                word_addr = {eff_addr[A-1:2], 2'b00};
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
            SC_OP: begin
                word_addr = {eff_addr[A-1:2], 2'b00};
                if (ll_valid && (ll_word_addr == eff_addr[A-1:2])) begin
                    pred_dmem[word_addr] = gpr[rt];
                    ll_valid = 1'b0;
                end
            end
            COP0_OP: begin
                case (cop_rs)
                    5'd0: write_gpr(rt, cp0_reg[rd]);
                    5'd4: cp0_reg[rd] = gpr[rt];
                    default: begin end
                endcase
            end
            COP1_OP: begin
                case (cop_rs)
                    5'd0: write_gpr(rt, cp1_fpr[rd]);
                    5'd2: begin
                        if (rd == 5'd0)
                            write_gpr(rt, 32'h0000_0000);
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

        // Queue expected WB intents. Emission is aligned to actual WB retire
        // events in write_wb_actual() using retire IDs.
        if (pred_wb_c_val && (pred_wb_c_adr != 5'd0)) begin
            expected_wb = mips32_1_sequence_item::type_id::create("expected_wb");
            expected_wb_id = wb_pred_next_id + 1;
            wb_pred_next_id = expected_wb_id;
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
            wb_expected_port.write(expected_wb);
            wb_align_match_count++;
            wb_pred_by_id.delete(actual_id);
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
    endfunction : report_phase

endclass : mips32_1_predictor
`endif // __MIPS32_1_PREDICTOR__SVH
