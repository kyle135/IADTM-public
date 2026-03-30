`ifndef __ADDSCOREBOARD__SVH
    `define __ADDSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the adder testbench. Receives stimulus
//              from the driver (via AnalysisIn) and DUT results from the
//              monitor (via AnalysisOut). For each transaction it:
//                1. Computes the expected 33-bit unsigned sum.
//                2. Compares against all 7 adder architectures' outputs.
//                3. Tracks per-architecture pass/fail counts.
//                4. Samples a functional covergroup.
//              A summary report is printed during the UVM report_phase.
//
//              Note: signed_unsigned is always driven to 0 (unsigned mode)
//              so all adders produce raw carry-out. A future extension
//              could add a signed-mode test for ripple_carry_add specifically.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)

class AddScoreboard extends uvm_scoreboard;
    typedef AddScoreboard this_type_t;
    `uvm_component_utils(AddScoreboard)

    //-------------------------------------------------------------------------
    // Constants
    //-------------------------------------------------------------------------
    localparam int NUM_ADDERS = 7;
    // Architecture index:
    //   0 = ripple_carry_add         1 = carry_look_ahead_add
    //   2 = block_carry_look_ahead_add 3 = carry_skip_add
    //   4 = carry_save_add           5 = carry_select_add
    //   6 = carry_look_ahead_generator

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(add_sequence_item, AddScoreboard) AnalysisOut;
    uvm_analysis_imp_driver  #(add_sequence_item, AddScoreboard) AnalysisIn;
    add_sequence_item seq_item_queue[$];
    add_config       cfg;

    int unsigned pass_count [NUM_ADDERS];
    int unsigned fail_count [NUM_ADDERS];
    int unsigned total_tests;

    string adder_names [NUM_ADDERS];

    // ── Functional Coverage ─────────────────────────────────────
    logic [31:0] cov_a, cov_b;
    logic        cov_ci;

    covergroup add_cg;
        cp_a: coverpoint cov_a {
            bins zero     = {32'h00000000};
            bins all_ones = {32'hFFFFFFFF};
            bins msb_only = {32'h80000000};
            bins max_pos  = {32'h7FFFFFFF};
            bins others   = default;
        }
        cp_b: coverpoint cov_b {
            bins zero     = {32'h00000000};
            bins all_ones = {32'hFFFFFFFF};
            bins msb_only = {32'h80000000};
            bins max_pos  = {32'h7FFFFFFF};
            bins others   = default;
        }
        cp_ci: coverpoint cov_ci {
            bins no_carry = {1'b0};
            bins carry    = {1'b1};
        }
        cross_a_b:  cross cp_a, cp_b;
        cross_a_ci: cross cp_a, cp_ci;
    endgroup : add_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);
        add_cg      = new();
        total_tests = 0;
        foreach (pass_count[i]) pass_count[i] = 0;
        foreach (fail_count[i]) fail_count[i] = 0;
        adder_names[0] = "ripple_carry_add";
        adder_names[1] = "carry_look_ahead_add";
        adder_names[2] = "block_carry_look_ahead_add";
        adder_names[3] = "carry_skip_add";
        adder_names[4] = "carry_save_add";
        adder_names[5] = "carry_select_add";
        adder_names[6] = "carry_look_ahead_generator";
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(add_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("AddScoreboard", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Analysis Port Callbacks
    //-------------------------------------------------------------------------
    // Called by the driver's analysis port — queue the stimulus item.
    virtual function void write_driver(input add_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    // Called by the monitor's analysis port — compare all 7 DUT outputs.
    virtual function void write_monitor(input add_sequence_item output_item);
        add_sequence_item input_item;
        logic [32:0]    expected_wide;
        logic [31:0]    c_exp;
        logic           co_exp;

        if (seq_item_queue.size() == 0) begin
            `uvm_error("AddScoreboard", "Monitor fired but no stimulus queued")
            return;
        end

        input_item = seq_item_queue.pop_back();
        total_tests++;

        // ── Coverage ────────────────────────────────────────────
        cov_a  = input_item.a;
        cov_b  = input_item.b;
        cov_ci = input_item.ci;
        add_cg.sample();

        // ── Expected: unsigned 33-bit sum ───────────────────────
        expected_wide = {1'b0, input_item.a} + {1'b0, input_item.b} + {32'b0, input_item.ci};
        c_exp  = expected_wide[31:0];
        co_exp = expected_wide[32];

        // ── Check each architecture ─────────────────────────────
        for (int i = 0; i < NUM_ADDERS; i++) begin
            if (output_item.c[i] !== c_exp || output_item.co[i] !== co_exp) begin
                fail_count[i]++;
                `uvm_error("SCOREBOARD", $sformatf(
                    "[%s] FAILED: a=0x%08x b=0x%08x ci=%0b -> c_act=0x%08x co_act=%0b (exp c=0x%08x co=%0b)",
                    adder_names[i], input_item.a, input_item.b, input_item.ci,
                    output_item.c[i], output_item.co[i], c_exp, co_exp))
            end else begin
                pass_count[i]++;
                `uvm_info("SCOREBOARD", $sformatf(
                    "[%s] PASSED: a=0x%08x b=0x%08x ci=%0b -> c=0x%08x co=%0b",
                    adder_names[i], input_item.a, input_item.b, input_item.ci,
                    output_item.c[i], output_item.co[i]), UVM_HIGH)
            end
        end
    endfunction : write_monitor

    //-------------------------------------------------------------------------
    // Report Phase — print per-architecture summary
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        string line;
        super.report_phase(phase);

        `uvm_info("SCOREBOARD", $sformatf(
            "\n============================================================\n ADDER VERIFICATION SUMMARY  (total vectors: %0d)\n============================================================",
            total_tests), UVM_LOW)

        for (int i = 0; i < NUM_ADDERS; i++) begin
            line = (fail_count[i] == 0) ? "PASS" : "FAIL";
            `uvm_info("SCOREBOARD", $sformatf(
                "  %-28s : %s  (%0d passed, %0d failed)",
                adder_names[i], line, pass_count[i], fail_count[i]), UVM_LOW)
        end

        `uvm_info("SCOREBOARD",
            "============================================================", UVM_LOW)
    endfunction : report_phase

endclass : AddScoreboard
`endif // __ADDSCOREBOARD__SVH
