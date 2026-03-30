`ifndef __COMPARESCOREBOARD__SVH
    `define __COMPARESCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the compare module. Computes expected
//              gt, eq, lt results for both signed and unsigned modes.
//              Checks mutual exclusivity of output flags.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_out)
class compare_score_board extends uvm_scoreboard;
    typedef compare_score_board this_type_t;
    `uvm_component_utils(compare_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    compare_config                      cfg;
    uvm_analysis_imp #(compare_sequence_item, compare_score_board) in_imp;
    uvm_analysis_imp_out #(compare_sequence_item, compare_score_board) out_imp;

    // Storage
    compare_sequence_item in_queue[$];
    compare_sequence_item out_queue[$];

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;

    // Coverage sampling variables (populated before calling .sample())
    logic        cov_signed_unsigned;
    logic [2:0]  cov_result;
    logic [31:0] cov_a;
    logic [31:0] cov_b;

    // Functional Coverage
    covergroup compare_coverage;
        cp_signed_unsigned: coverpoint cov_signed_unsigned {
            bins unsigned_mode = {1'b0};
            bins signed_mode   = {1'b1};
        }
        cp_result: coverpoint cov_result {
            bins greater_than = {3'b100};
            bins equal_to     = {3'b010};
            bins less_than    = {3'b001};
        }
        cp_a_boundary: coverpoint cov_a {
            bins zero      = {32'h0000_0000};
            bins max_val   = {32'hFFFF_FFFF};
            bins mid_val   = {32'h8000_0000};
            bins others    = default;
        }
        cp_b_boundary: coverpoint cov_b {
            bins zero      = {32'h0000_0000};
            bins max_val   = {32'hFFFF_FFFF};
            bins mid_val   = {32'h8000_0000};
            bins others    = default;
        }
        cross_mode_result: cross cp_signed_unsigned, cp_result;
    endgroup : compare_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        compare_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        in_imp  = new("in_imp",  this);
        out_imp = new("out_imp", this);
        if (!uvm_config_db#(compare_config)::get(this, "", "compare_config", cfg))
            `uvm_fatal(get_name(), "Failed to get compare_config from config_db")
        pass_count = 0;
        fail_count = 0;
    endfunction : build_phase

    // Receive stimulus from driver
    function void write(compare_sequence_item item);
        in_queue.push_back(item);
        check_results();
    endfunction : write

    // Receive outputs from monitor
    function void write_out(compare_sequence_item item);
        out_queue.push_back(item);
        check_results();
    endfunction : write_out

    // compare when both queues have data
    function void check_results();
        compare_sequence_item in_item;
        compare_sequence_item out_item;
        bit gt_exp, eq_exp, lt_exp;

        while (in_queue.size() > 0 && out_queue.size() > 0) begin
            in_item  = in_queue.pop_front();
            out_item = out_queue.pop_front();

            // Compute expected results
            if (in_item.signed_unsigned) begin
                // Signed comparison
                gt_exp = ($signed(in_item.a) >  $signed(in_item.b)) ? 1'b1 : 1'b0;
                eq_exp = ($signed(in_item.a) == $signed(in_item.b)) ? 1'b1 : 1'b0;
                lt_exp = ($signed(in_item.a) <  $signed(in_item.b)) ? 1'b1 : 1'b0;
            end else begin
                // Unsigned comparison
                gt_exp = (in_item.a >  in_item.b) ? 1'b1 : 1'b0;
                eq_exp = (in_item.a == in_item.b) ? 1'b1 : 1'b0;
                lt_exp = (in_item.a <  in_item.b) ? 1'b1 : 1'b0;
            end

            // Copy stimulus into in_item for coverage sampling
            in_item.gt = out_item.gt;
            in_item.eq = out_item.eq;
            in_item.lt = out_item.lt;

            // Populate coverage variables then sample
            cov_signed_unsigned = in_item.signed_unsigned;
            cov_result          = {in_item.gt, in_item.eq, in_item.lt};
            cov_a               = in_item.a;
            cov_b               = in_item.b;
            compare_coverage.sample();

            // Check mutual exclusivity: exactly one flag must be set
            if ((out_item.gt + out_item.eq + out_item.lt) != 1) begin
                `uvm_error(get_name(), $sformatf(
                    "MUTUAL EXCLUSIVITY VIOLATION: a=0x%08h b=0x%08h su=%0b -> gt=%0b eq=%0b lt=%0b (expected exactly one flag set)",
                    in_item.a, in_item.b, in_item.signed_unsigned,
                    out_item.gt, out_item.eq, out_item.lt))
                fail_count++;
            end
            // Check correctness
            else if (out_item.gt !== gt_exp || out_item.eq !== eq_exp || out_item.lt !== lt_exp) begin
                `uvm_error(get_name(), $sformatf(
                    "MISMATCH: a=0x%08h b=0x%08h su=%0b -> DUT(gt=%0b eq=%0b lt=%0b) EXP(gt=%0b eq=%0b lt=%0b)",
                    in_item.a, in_item.b, in_item.signed_unsigned,
                    out_item.gt, out_item.eq, out_item.lt,
                    gt_exp, eq_exp, lt_exp))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "PASS: a=0x%08h b=0x%08h su=%0b -> gt=%0b eq=%0b lt=%0b",
                    in_item.a, in_item.b, in_item.signed_unsigned,
                    out_item.gt, out_item.eq, out_item.lt), UVM_HIGH)
                pass_count++;
            end
        end
    endfunction : check_results

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_name(), "============================================", UVM_LOW)
        `uvm_info(get_name(), "         COMPARE SCOREBOARD SUMMARY         ", UVM_LOW)
        `uvm_info(get_name(), "============================================", UVM_LOW)
        `uvm_info(get_name(), $sformatf("  PASS: %0d", pass_count), UVM_LOW)
        `uvm_info(get_name(), $sformatf("  FAIL: %0d", fail_count), UVM_LOW)
        `uvm_info(get_name(), $sformatf("  TOTAL: %0d", pass_count + fail_count), UVM_LOW)
        `uvm_info(get_name(), "============================================", UVM_LOW)
        if (fail_count > 0)
            `uvm_error(get_name(), $sformatf("TEST FAILED with %0d errors", fail_count))
        else
            `uvm_info(get_name(), "TEST PASSED", UVM_LOW)
    endfunction : report_phase

endclass : compare_score_board
`endif // __COMPARESCOREBOARD__SVH
