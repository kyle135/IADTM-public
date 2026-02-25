`ifndef __FIXEDPOINTADDSUBTRACTSCOREBOARD__SVH
    `define __FIXEDPOINTADDSUBTRACTSCOREBOARD__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractScoreBoard                               ║
// ║ Description : UVM scoreboard for the FixedPointAddSubtract testbench.       ║
// ║               Receives stimulus from the driver (via AnalysisIn) and DUT    ║
// ║               results from the monitor (via AnalysisOut). For each          ║
// ║               transaction it:                                               ║
// ║                 1. Computes the expected add/subtract result.               ║
// ║                 2. Compares both c and co against the DUT outputs.          ║
// ║                 3. Tracks pass/fail counts.                                 ║
// ║                 4. Samples a functional covergroup.                         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_out)

class FixedPointAddSubtractScoreBoard extends uvm_scoreboard;
    typedef FixedPointAddSubtractScoreBoard this_type_t;
    `uvm_component_utils(FixedPointAddSubtractScoreBoard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_out #(FixedPointAddSubtractSequenceItem, FixedPointAddSubtractScoreBoard) AnalysisOut;
    uvm_analysis_imp     #(FixedPointAddSubtractSequenceItem, FixedPointAddSubtractScoreBoard) AnalysisIn;
    FixedPointAddSubtractSequenceItem seq_item_queue[$];
    FixedPointAddSubtractConfig       cfg;

    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned total_tests;

    // ── Functional Coverage ─────────────────────────────────────
    logic        cov_subtract;
    logic        cov_ci;
    logic        cov_signed_unsigned;
    logic [31:0] cov_a;
    logic [31:0] cov_b;

    covergroup fixedpointaddsub_cg;
        cp_subtract: coverpoint cov_subtract {
            bins add      = {1'b0};
            bins subtract = {1'b1};
        }
        cp_ci: coverpoint cov_ci {
            bins no_carry = {1'b0};
            bins carry    = {1'b1};
        }
        cp_su: coverpoint cov_signed_unsigned {
            bins unsigned_op = {1'b0};
            bins signed_op   = {1'b1};
        }
        cp_a_boundary: coverpoint cov_a {
            bins zero     = {32'h00000000};
            bins one      = {32'h00000001};
            bins max_pos  = {32'h7FFFFFFF};
            bins min_neg  = {32'h80000000};
            bins max_uns  = {32'hFFFFFFFF};
            bins other    = default;
        }
        cp_b_boundary: coverpoint cov_b {
            bins zero     = {32'h00000000};
            bins one      = {32'h00000001};
            bins max_pos  = {32'h7FFFFFFF};
            bins min_neg  = {32'h80000000};
            bins max_uns  = {32'hFFFFFFFF};
            bins other    = default;
        }
        cross_sub_ci: cross cp_subtract, cp_ci;
        cross_sub_su: cross cp_subtract, cp_su;
    endgroup : fixedpointaddsub_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        AnalysisOut  = new("AnalysisOut", this);
        AnalysisIn   = new("AnalysisIn",  this);
        fixedpointaddsub_cg = new();
        pass_count   = 0;
        fail_count   = 0;
        total_tests  = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FixedPointAddSubtractConfig)::get(this, "", "FixedPointAddSubtractConfig", cfg))
            `uvm_fatal("FixedPointAddSubtractScoreBoard", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Analysis Port Callbacks
    //-------------------------------------------------------------------------
    // Called by the driver's analysis port — queue the stimulus item.
    virtual function void write(input FixedPointAddSubtractSequenceItem input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write

    // Called by the monitor's analysis port — compare DUT output.
    virtual function void write_out(input FixedPointAddSubtractSequenceItem output_item);
        FixedPointAddSubtractSequenceItem in_item;
        bit [32:0] sum;
        bit [31:0] b_eff;
        bit        ci_eff;
        bit [31:0] c_exp;
        bit        co_exp;

        if (seq_item_queue.size() == 0) begin
            `uvm_error("FixedPointAddSubtractScoreBoard", "Monitor fired but no stimulus queued")
            return;
        end

        in_item = seq_item_queue.pop_back();
        total_tests++;

        // ── Coverage ────────────────────────────────────────────
        cov_subtract        = in_item.subtract;
        cov_ci              = in_item.ci;
        cov_signed_unsigned = in_item.signed_unsigned;
        cov_a               = in_item.a;
        cov_b               = in_item.b;
        fixedpointaddsub_cg.sample();

        // ── Compute expected result ─────────────────────────────
        b_eff  = in_item.subtract ? ~in_item.b : in_item.b;
        ci_eff = in_item.subtract ^ in_item.ci;
        sum    = {1'b0, in_item.a} + {1'b0, b_eff} + {32'b0, ci_eff};
        c_exp  = sum[31:0];
        co_exp = sum[32];

        // ── Compare c ───────────────────────────────────────────
        if (output_item.c !== c_exp || output_item.co !== co_exp) begin
            fail_count++;
            `uvm_error("SCOREBOARD", $sformatf(
                "FAILED: sub=%0b a=0x%08x b=0x%08x ci=%0b su=%0b -> c_act=0x%08x co_act=%0b (exp c=0x%08x co=%0b)",
                in_item.subtract, in_item.a, in_item.b, in_item.ci, in_item.signed_unsigned,
                output_item.c, output_item.co, c_exp, co_exp))
        end else begin
            pass_count++;
            `uvm_info("SCOREBOARD", $sformatf(
                "PASSED: sub=%0b a=0x%08x b=0x%08x ci=%0b su=%0b -> c=0x%08x co=%0b",
                in_item.subtract, in_item.a, in_item.b, in_item.ci, in_item.signed_unsigned,
                output_item.c, output_item.co), UVM_HIGH)
        end
    endfunction : write_out

    //-------------------------------------------------------------------------
    // Report Phase — print summary
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        string result;
        super.report_phase(phase);

        result = (fail_count == 0) ? "ALL PASSED" : "FAILURES DETECTED";

        `uvm_info("SCOREBOARD", $sformatf(
            "\n============================================================\n FIXEDPOINTADDSUBTRACT VERIFICATION SUMMARY  (total vectors: %0d)\n============================================================\n  Result: %s  (%0d passed, %0d failed)\n============================================================",
            total_tests, result, pass_count, fail_count), UVM_LOW)
    endfunction : report_phase

endclass : FixedPointAddSubtractScoreBoard
`endif // __FIXEDPOINTADDSUBTRACTSCOREBOARD__SVH
