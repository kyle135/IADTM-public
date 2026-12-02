`ifndef __COUNTLEADINGSCOREBOARD__SVH
    `define __COUNTLEADINGSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the count_leading testbench. Receives
//              stimulus from the driver (via AnalysisIn) and DUT results
//              from the monitor (via AnalysisOut). For each transaction it:
//                1. Computes the expected CLZ and CLO counts.
//                2. Compares against both modules' outputs.
//                3. Tracks per-module pass/fail counts.
//                4. Samples a functional covergroup.
//              A summary report is printed during the UVM report_phase.
//
//              Note: the output is clog2(D+1) bits wide, 6 bits for D=32
//              (range 0..32), so an all-zeros input checks CLZ=32 and an
//              all-ones input checks CLO=32. Until 2026-12-02 the output was
//              clog2(D) = 5 bits and both counts wrapped to 0.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)

class CountLeadingScoreboard extends uvm_scoreboard;
    typedef CountLeadingScoreboard this_type_t;
    `uvm_component_utils(CountLeadingScoreboard)

    //-------------------------------------------------------------------------
    // Constants
    //-------------------------------------------------------------------------
    localparam int NUM_MODULES = 2;
    // Module index:
    //   0 = count_leading_zeros
    //   1 = count_leading_ones

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(count_leading_sequence_item, CountLeadingScoreboard) AnalysisOut;
    uvm_analysis_imp_driver  #(count_leading_sequence_item, CountLeadingScoreboard) AnalysisIn;
    count_leading_sequence_item seq_item_queue[$];
    count_leading_config       cfg;

    int unsigned pass_count [NUM_MODULES];
    int unsigned fail_count [NUM_MODULES];
    int unsigned total_tests;

    string module_names [NUM_MODULES];

    // ── Functional Coverage ─────────────────────────────────────
    logic [31:0] cov_a;

    covergroup countleading_cg;
        cp_a: coverpoint cov_a {
            bins zero       = {32'h00000000};
            bins all_ones   = {32'hFFFFFFFF};
            bins msb_only   = {32'h80000000};
            bins lsb_only   = {32'h00000001};
            bins upper_nib  = {32'hF0000000};
            bins upper_byte = {32'hFF000000};
            bins upper_half = {32'hFFFF0000};
            bins lower_half = {32'h0000FFFF};
            bins lower_byte = {32'h000000FF};
            bins alt_10     = {32'hAAAAAAAA};
            bins alt_01     = {32'h55555555};
            bins all_but_msb= {32'h7FFFFFFF};
            bins all_but_lsb= {32'hFFFFFFFE};
            bins others     = default;
        }
    endgroup : countleading_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        AnalysisOut  = new("AnalysisOut", this);
        AnalysisIn   = new("AnalysisIn",  this);
        countleading_cg = new();
        total_tests  = 0;
        foreach (pass_count[i]) pass_count[i] = 0;
        foreach (fail_count[i]) fail_count[i] = 0;
        module_names[0] = "count_leading_zeros";
        module_names[1] = "count_leading_ones";
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(count_leading_config)::get(this, "", "count_leading_config", cfg))
            `uvm_fatal("CountLeadingScoreboard", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Analysis Port Callbacks
    //-------------------------------------------------------------------------
    // Called by the driver's analysis port — queue the stimulus item.
    virtual function void write_driver(input count_leading_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    // Called by the monitor's analysis port — compare both DUT outputs.
    virtual function void write_monitor(input count_leading_sequence_item output_item);
        count_leading_sequence_item input_item;
        bit [5:0] clz_exp;
        bit [5:0] clo_exp;

        if (seq_item_queue.size() == 0) begin
            `uvm_error("CountLeadingScoreboard", "Monitor fired but no stimulus queued")
            return;
        end

        input_item = seq_item_queue.pop_back();
        total_tests++;

        // ── Coverage ────────────────────────────────────────────
        cov_a = input_item.a;
        countleading_cg.sample();

        // ── Expected: Count Leading Zeros ───────────────────────
        clz_exp = 0;
        for (int i = 31; i >= 0; i--) begin
            if (input_item.a[i] == 1'b0) clz_exp++;
            else break;
        end

        // ── Expected: Count Leading Ones ────────────────────────
        clo_exp = 0;
        for (int i = 31; i >= 0; i--) begin
            if (input_item.a[i] == 1'b1) clo_exp++;
            else break;
        end

        // ── Check count_leading_zeros ─────────────────────────────
        if (output_item.c_clz !== clz_exp) begin
            fail_count[0]++;
            `uvm_error("SCOREBOARD", $sformatf(
                "[%s] FAILED: a=0x%08x -> c_clz_act=%0d (exp=%0d)",
                module_names[0], input_item.a,
                output_item.c_clz, clz_exp))
        end else begin
            pass_count[0]++;
            `uvm_info("SCOREBOARD", $sformatf(
                "[%s] PASSED: a=0x%08x -> c_clz=%0d",
                module_names[0], input_item.a,
                output_item.c_clz), UVM_HIGH)
        end

        // ── Check count_leading_ones ──────────────────────────────
        if (output_item.c_clo !== clo_exp) begin
            fail_count[1]++;
            `uvm_error("SCOREBOARD", $sformatf(
                "[%s] FAILED: a=0x%08x -> c_clo_act=%0d (exp=%0d)",
                module_names[1], input_item.a,
                output_item.c_clo, clo_exp))
        end else begin
            pass_count[1]++;
            `uvm_info("SCOREBOARD", $sformatf(
                "[%s] PASSED: a=0x%08x -> c_clo=%0d",
                module_names[1], input_item.a,
                output_item.c_clo), UVM_HIGH)
        end
    endfunction : write_monitor

    //-------------------------------------------------------------------------
    // Report Phase — print per-module summary
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        string line;
        super.report_phase(phase);

        `uvm_info("SCOREBOARD", $sformatf(
            "\n============================================================\n COUNTLEADING VERIFICATION SUMMARY  (total vectors: %0d)\n============================================================",
            total_tests), UVM_LOW)

        for (int i = 0; i < NUM_MODULES; i++) begin
            line = (fail_count[i] == 0) ? "PASS" : "FAIL";
            `uvm_info("SCOREBOARD", $sformatf(
                "  %-28s : %s  (%0d passed, %0d failed)",
                module_names[i], line, pass_count[i], fail_count[i]), UVM_LOW)
        end

        `uvm_info("SCOREBOARD",
            "============================================================", UVM_LOW)
    endfunction : report_phase

endclass : CountLeadingScoreboard
`endif // __COUNTLEADINGSCOREBOARD__SVH
