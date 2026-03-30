`ifndef __MULTIPLYSCOREBOARD__SVH
    `define __MULTIPLYSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the multiply module. Computes expected
//              product for both signed and unsigned modes and compares
//              against DUT output.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_out)
class multiply_score_board extends uvm_scoreboard;
    typedef multiply_score_board this_type_t;
    `uvm_component_utils(multiply_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    multiply_config                      cfg;
    uvm_analysis_imp #(multiply_sequence_item, multiply_score_board) in_imp;
    uvm_analysis_imp_out #(multiply_sequence_item, multiply_score_board) out_imp;

    // Storage
    multiply_sequence_item in_queue[$];
    multiply_sequence_item out_queue[$];

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;

    // Coverage sampling variables
    bit          cov_su;
    bit [31:0]   cov_a;
    bit [31:0]   cov_b;

    // Functional Coverage
    covergroup multiply_coverage;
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
            bins zero      = {32'h0000_0000};
            bins one       = {32'h0000_0001};
            bins max_val   = {32'hFFFF_FFFF};
            bins mid_val   = {32'h8000_0000};
            bins max_pos   = {32'h7FFF_FFFF};
            bins others    = default;
        }
        cross_mode_a: cross cp_signed_unsigned, cp_a_boundary;
        cross_mode_b: cross cp_signed_unsigned, cp_b_boundary;
    endgroup : multiply_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        multiply_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        in_imp  = new("in_imp",  this);
        out_imp = new("out_imp", this);
        if (!uvm_config_db#(multiply_config)::get(this, "", "multiply_config", cfg))
            `uvm_fatal(get_name(), "Failed to get multiply_config from config_db")
        pass_count = 0;
        fail_count = 0;
    endfunction : build_phase

    // Receive stimulus from driver
    function void write(multiply_sequence_item item);
        in_queue.push_back(item);
        check_results();
    endfunction : write

    // Receive outputs from monitor
    function void write_out(multiply_sequence_item item);
        out_queue.push_back(item);
        check_results();
    endfunction : write_out

    // compare when both queues have data
    function void check_results();
        multiply_sequence_item in_item;
        multiply_sequence_item out_item;
        bit [63:0] c_exp;

        while (in_queue.size() > 0 && out_queue.size() > 0) begin
            in_item  = in_queue.pop_front();
            out_item = out_queue.pop_front();

            // Compute expected result
            if (in_item.signed_unsigned) begin
                // Signed multiplication
                c_exp = $signed(in_item.a) * $signed(in_item.b);
            end else begin
                // Unsigned multiplication
                c_exp = {32'b0, in_item.a} * {32'b0, in_item.b};
            end

            // Sample coverage using intermediate variables
            cov_su = in_item.signed_unsigned;
            cov_a  = in_item.a;
            cov_b  = in_item.b;
            multiply_coverage.sample();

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
        `uvm_info(get_name(), "        MULTIPLY SCOREBOARD SUMMARY         ", UVM_LOW)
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

endclass : multiply_score_board
`endif // __MULTIPLYSCOREBOARD__SVH
