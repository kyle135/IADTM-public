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
class mips32_1_predictor extends uvm_subscriber #(mips32_1_sequence_item);
    typedef mips32_1_predictor this_type_t;
    `uvm_component_utils(mips32_1_predictor);
    uvm_analysis_port #(mips32_1_sequence_item) expected_port;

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
    logic [A-1:0] pc;                  // Program counter
    logic [A-1:0] fetch_stride_bytes;  // Observed fetch stride between monitor samples
    logic [A-1:0] last_observed_pc;
    bit           has_last_observed_pc;
    bit           delay_slot_pending;  // Branch/jump target applies after one delay slot fetch
    logic [A-1:0] delay_slot_target;
    logic [D-1:0] pred_dmem [logic [A-1:0]]; // Predicted data memory

    // Statistics
    int unsigned instr_count;
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned pc_mismatch_count;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
        reset_state();
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Reset golden model to initial state
    //-------------------------------------------------------------------------
    function void reset_state();
    begin
        for (int i = 0; i < 32; i++)
            gpr[i] = {D{1'b0}};
        hi = {D{1'b0}};
        lo = {D{1'b0}};
        pc = 32'h1FC0_0000; // Reset vector
        fetch_stride_bytes = 32'd4;
        last_observed_pc = {A{1'b0}};
        has_last_observed_pc = 1'b0;
        delay_slot_pending = 1'b0;
        delay_slot_target  = {A{1'b0}};
        instr_count = 0;
        pass_count  = 0;
        fail_count  = 0;
        pc_mismatch_count = 0;
        pred_dmem.delete();
    end
    endfunction : reset_state

    //-------------------------------------------------------------------------
    // Write — receives instruction fetch observations from monitor
    //-------------------------------------------------------------------------
    virtual function void write(mips32_1_sequence_item t);
    mips32_1_sequence_item expected;
    logic [D-1:0] instruction;
    logic [5:0]   opcode;
    logic [5:0]   funct;
    logic [4:0]   rs, rt, rd, shamt;
    logic [15:0]  imm;
    logic [25:0]  target;
    logic signed [D-1:0] s_rs, s_rt;
    logic [A-1:0] this_pc;
    logic [A-1:0] next_pc;
    logic [A-1:0] pc_plus4;
    logic [A-1:0] observed_delta;
    logic [A-1:0] predicted_observed_pc;
    bit           prev_delay_slot_pending;
    logic [A-1:0] prev_delay_slot_target;
    bit           branch_taken;
    logic [A-1:0] branch_target;
    logic [D-1:0] result;
    longint signed s_mult;
    longint unsigned u_mult;
    begin
        expected = mips32_1_sequence_item::type_id::create("expected");

        // Preserve bus handshake fields from monitor and override architected fields.
        expected.i_HSEL   = t.i_HSEL;
        expected.i_HWRITE = t.i_HWRITE;
        expected.i_HTRANS = t.i_HTRANS;
        expected.i_HWDATA = t.i_HWDATA;
        expected.i_HRDATA = t.i_HRDATA;
        expected.i_HADDR  = pc;

        this_pc = t.i_HADDR;

        if (has_last_observed_pc) begin
            predicted_observed_pc = last_observed_pc + fetch_stride_bytes;
            if (t.i_HADDR !== predicted_observed_pc)
                pc_mismatch_count++;

            observed_delta = t.i_HADDR - last_observed_pc;
            if ((observed_delta != {A{1'b0}}) && (observed_delta[1:0] == 2'b00))
                fetch_stride_bytes = observed_delta;
        end
        else begin
            if (t.i_HADDR !== pc)
                pc_mismatch_count++;
            has_last_observed_pc = 1'b1;
        end

        last_observed_pc = t.i_HADDR;

        pc_plus4 = this_pc + 32'd4;
        prev_delay_slot_pending = delay_slot_pending;
        prev_delay_slot_target  = delay_slot_target;
        branch_taken  = 1'b0;
        branch_target = {A{1'b0}};

        instruction = t.i_HRDATA;
        opcode  = instruction[31:26];
        rs      = instruction[25:21];
        rt      = instruction[20:16];
        rd      = instruction[15:11];
        shamt   = instruction[10:6];
        funct   = instruction[5:0];
        imm     = instruction[15:0];
        target  = instruction[25:0];
        s_rs    = $signed(gpr[rs]);
        s_rt    = $signed(gpr[rt]);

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
                        branch_taken  = 1'b1;
                        branch_target = gpr[rs];
                    end
                    JALR_FUNC: begin
                        write_gpr(rd, this_pc + 8);
                        branch_taken  = 1'b1;
                        branch_target = gpr[rs];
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
                branch_taken  = 1'b1;
                branch_target = {pc_plus4[31:28], target, 2'b00};
            end
            JAL_OP: begin
                write_gpr(5'd31, this_pc + 8);
                branch_taken  = 1'b1;
                branch_target = {pc_plus4[31:28], target, 2'b00};
            end
            BEQ_OP: begin
                if (gpr[rs] == gpr[rt]) begin
                    branch_taken  = 1'b1;
                    branch_target = this_pc + 32'd4 + {{14{imm[15]}}, imm, 2'b00};
                end
            end
            BNE_OP: begin
                if (gpr[rs] != gpr[rt]) begin
                    branch_taken  = 1'b1;
                    branch_target = this_pc + 32'd4 + {{14{imm[15]}}, imm, 2'b00};
                end
            end
            // LW_OP:    begin // TODO: load word from pred_dmem end
            // SW_OP:    begin // TODO: store word to pred_dmem end
            default: begin
                `uvm_info("mips32_1_predictor",
                    $sformatf("Unhandled opcode=%06b", opcode), UVM_HIGH)
            end
        endcase

        // Sequential fetch by default; apply branch/jump target after one delay-slot fetch.
        next_pc = this_pc + fetch_stride_bytes;
        if (prev_delay_slot_pending) begin
            next_pc = prev_delay_slot_target;
            delay_slot_pending = 1'b0;
            delay_slot_target  = {A{1'b0}};
        end

        if (!prev_delay_slot_pending && branch_taken) begin
            delay_slot_pending = 1'b1;
            delay_slot_target  = branch_target;
        end

        pc = next_pc;

        // Publish expected state
        expected_port.write(expected);
    end
    endfunction : write

    //-------------------------------------------------------------------------
    // Write to GPR (enforces $zero is always 0)
    //-------------------------------------------------------------------------
    function void write_gpr(input logic [4:0] addr, input logic [D-1:0] data);
    begin
        if (addr != 5'd0)
            gpr[addr] = data;
    end
    endfunction : write_gpr

    //-------------------------------------------------------------------------
    // Report
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        `uvm_info("mips32_1_predictor",
            $sformatf("instructions predicted: %0d", instr_count), UVM_LOW)
        `uvm_info("mips32_1_predictor",
            $sformatf("pc model mismatches: %0d", pc_mismatch_count), UVM_LOW)
    endfunction : report_phase

endclass : mips32_1_predictor
`endif // __MIPS32_1_PREDICTOR__SVH
