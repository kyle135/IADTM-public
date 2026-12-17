// Author: Kyle D. Gilsdorf
`ifndef __ALU_COVERAGE_COLLECTOR__SVH
   `define __ALU_COVERAGE_COLLECTOR__SVH

// Functional coverage for the MIPS32 ALU.
//
// Subscribes to the monitor's analysis port.  On every completed transaction
// it samples a covergroup that answers three questions:
//
//   1. Were all ALU instruction classes exercised?
//   2. Were both overflow and zero-flag outcomes produced?
//   3. Were interesting data-pattern corners hit?
//
// Coverage goals:
//   cp_opcode     — SPECIAL-class (R-type) vs immediate (I-type) ops
//   cp_func       — all function codes within SPECIAL executed
//   cp_zero       — zero-result flag set and clear
//   cp_overflow   — overflow flag set and clear
//   cp_data_pat   — gpr_a corners: zero, all-ones, alternating, other
//   cx_func_zero  — cross functional group × zero flag

class alu_coverage_collector extends uvm_subscriber #(alu_sequence_item);

    `uvm_component_utils(alu_coverage_collector)

    alu_sequence_item item_q;

    covergroup cg_alu_ops;

        // Primary opcode: SPECIAL (R-type), SPECIAL2 (multiply extensions),
        // and the immediate-type arithmetic/logic group.
        cp_opcode: coverpoint item_q.instruction.r_instruction.instruction_fields.OpCode {
            bins special   = {SPECIAL_OP};
            bins special2  = {SPECIAL2_OP};
            bins addi      = {ADDI_OP};
            bins addiu     = {ADDIU_OP};
            bins andi      = {ANDI_OP};
            bins ori       = {ORI_OP};
            bins slti      = {SLTI_OP};
            bins sltiu     = {SLTIU_OP};
            bins xori      = {XORI_OP};
            bins other     = default;
        }

        // Function code: only meaningful when OpCode == SPECIAL_OP.
        // Bins cover the arithmetic, logical, shift, compare, and
        // multiply/divide sub-groups implemented in the ALU.
        cp_func: coverpoint item_q.instruction.r_instruction.instruction_fields.FuncCode
            iff (item_q.instruction.r_instruction.instruction_fields.OpCode == SPECIAL_OP) {
            bins add_grp   = {ADD_FUNC,  ADDU_FUNC};
            bins sub_grp   = {SUB_FUNC,  SUBU_FUNC};
            bins logic_grp = {AND_FUNC,  OR_FUNC,  XOR_FUNC, NOR_FUNC};
            bins slt_grp   = {SLT_FUNC,  SLTU_FUNC};
            bins mult_grp  = {MULT_FUNC, MULTU_FUNC};
            bins div_grp   = {DIV_FUNC,  DIVU_FUNC};
            bins other     = default;
        }

        // Zero flag: must see both set (result == 0) and clear.
        cp_zero: coverpoint item_q.ex_z_val {
            bins zero_set   = {1'b1};
            bins zero_clear = {1'b0};
        }

        // Overflow flag: must see both set and clear (unsigned ops never set it).
        cp_overflow: coverpoint item_q.ex_o_val {
            bins ov_set   = {1'b1};
            bins ov_clear = {1'b0};
        }

        // Data pattern on gpr_a: zero, all-ones, 8-bit-alternating, anything else.
        cp_data_pat: coverpoint item_q.gpr_a {
            bins zero      = {32'h0000_0000};
            bins all_ones  = {32'hFFFF_FFFF};
            bins alt_aa    = {32'hAAAA_AAAA};
            bins alt_55    = {32'h5555_5555};
            bins other     = default;
        }

        // Cross: were zero-flag outcomes achieved across the main instruction
        // groups (not just one opcode)?
        cx_func_zero: cross cp_opcode, cp_zero;

    endgroup : cg_alu_ops

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_alu_ops = new();
    endfunction : new

    function void write(alu_sequence_item t);
        item_q = t;
        cg_alu_ops.sample();
    endfunction : write

    function void report_phase(uvm_phase phase);
`ifdef VERILATOR
        // $get_coverage() is unsupported in Verilator; covergroups are not modeled.
        `uvm_info("ALU_COV",
            "ALU functional coverage: (covergroups not modeled under Verilator)",
            UVM_LOW)
`else
        `uvm_info("ALU_COV",
            $sformatf("ALU functional coverage: %.1f%%", $get_coverage()),
            UVM_LOW)
`endif
    endfunction : report_phase

endclass : alu_coverage_collector

`endif // __ALU_COVERAGE_COLLECTOR__SVH
