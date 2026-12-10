`ifndef __DIVIDESCOREBOARD__SVH
    `define __DIVIDESCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the divide module. Computes expected
//              quotient for both signed and unsigned modes and compares
//              against DUT output.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_out)
class divide_score_board extends uvm_scoreboard;
    typedef divide_score_board this_type_t;
    `uvm_component_utils(divide_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    divide_config                      cfg;
    uvm_analysis_imp #(divide_sequence_item, divide_score_board) in_imp;
    uvm_analysis_imp_out #(divide_sequence_item, divide_score_board) out_imp;

    // Storage
    divide_sequence_item in_queue[$];
    divide_sequence_item out_queue[$];

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;

    // Functional Coverage
    logic [31:0] cov_a, cov_b;
    logic        cov_su;

    covergroup divide_coverage;
        cp_signed_unsigned: coverpoint cov_su {
            bins unsigned_mode = {1'b0};
            bins signed_mode   = {1'b1};
        }
        cp_a_boundary: coverpoint cov_a {
            bins zero      = {32'h0000_0000};
            bins one       = {32'h0000_0001};
            bins max_val   = {32'hFFFF_FFFF};
            bins mid_val   = {32'h8000_0000};
            bins max_pos   = {32'h7FFF_FFFF};
            bins others    = default;
        }
        cp_b_boundary: coverpoint cov_b {
            bins one       = {32'h0000_0001};
            bins two       = {32'h0000_0002};
            bins pow2_4    = {32'h0000_0004};
            bins pow2_8    = {32'h0000_0008};
            bins pow2_16   = {32'h0000_0010};
            bins pow2_256  = {32'h0000_0100};
            bins max_val   = {32'hFFFF_FFFF};
            bins mid_val   = {32'h8000_0000};
            bins max_pos   = {32'h7FFF_FFFF};
            bins others    = default;
        }
        cross_mode_a: cross cp_signed_unsigned, cp_a_boundary;
        cross_mode_b: cross cp_signed_unsigned, cp_b_boundary;
    endgroup : divide_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        divide_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        in_imp  = new("in_imp",  this);
        out_imp = new("out_imp", this);
        if (!uvm_config_db#(divide_config)::get(this, "", "divide_config", cfg))
            `uvm_fatal(get_name(), "Failed to get divide_config from config_db")
        pass_count = 0;
        fail_count = 0;
    endfunction : build_phase

    // Receive stimulus from driver
    function void write(divide_sequence_item item);
        in_queue.push_back(item);
        check_results();
    endfunction : write

    // Receive outputs from monitor
    function void write_out(divide_sequence_item item);
        out_queue.push_back(item);
        check_results();
    endfunction : write_out

    // compare when both queues have data
    function void check_results();
        divide_sequence_item in_item;
        divide_sequence_item out_item;
        bit [63:0] c_exp;

        while (in_queue.size() > 0 && out_queue.size() > 0) begin
            in_item  = in_queue.pop_front();
            out_item = out_queue.pop_front();

            // Compute expected result
            // c = {remainder, quotient}. Signed division truncates toward zero (the
            // remainder takes the dividend's sign); 0x80000000 / -1 gives 0x80000000
            // remainder 0, as divide_sim_tb expects.
            if (in_item.b != 0) begin
                if (in_item.signed_unsigned && in_item.a == 32'h8000_0000 && in_item.b == 32'hFFFF_FFFF)
                    c_exp = {32'h0, 32'h8000_0000};
                else if (in_item.signed_unsigned)
                    c_exp = {32'($signed(in_item.a) % $signed(in_item.b)),
                             32'($signed(in_item.a) / $signed(in_item.b))};
                else
                    c_exp = {in_item.a % in_item.b, in_item.a / in_item.b};
            end else begin
                // divide-by-zero guard — should not occur with constraints
                `uvm_warning(get_name(), $sformatf(
                    "divide-by-zero detected: a=0x%08h b=0x%08h — skipping check",
                    in_item.a, in_item.b))
                continue;
            end

            // Sample coverage
            cov_a  = in_item.a;
            cov_b  = in_item.b;
            cov_su = in_item.signed_unsigned;
            divide_coverage.sample();

            // Check correctness
            if (out_item.c !== c_exp) begin
                `uvm_error(get_name(), $sformatf(
                    "MISMATCH: a=0x%08h b=0x%08h su=%0b -> DUT(c=0x%016h) EXP(c=0x%016h)",
                    in_item.a, in_item.b, in_item.signed_unsigned,
                    out_item.c, c_exp))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "PASS: a=0x%08h b=0x%08h su=%0b -> c=0x%016h",
                    in_item.a, in_item.b, in_item.signed_unsigned,
                    out_item.c), UVM_HIGH)
                pass_count++;
            end
        end
    endfunction : check_results

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_name(), "============================================", UVM_LOW)
        `uvm_info(get_name(), "        DIVIDE SCOREBOARD SUMMARY           ", UVM_LOW)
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

endclass : divide_score_board
`endif // __DIVIDESCOREBOARD__SVH
