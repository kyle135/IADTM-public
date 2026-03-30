//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_score_board
// Description:  UVM ScoreBoard for mips32_1 top-level verification.
//               Compares predicted transactions (from Predictor) with actual
//               transactions (from Monitor). Tracks pass/fail statistics.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SCOREBOARD__SVH
    `define __MIPS32_1_SCOREBOARD__SVH
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_predictor)
class mips32_1_score_board extends uvm_scoreboard;
    typedef mips32_1_score_board this_type_t;
    `uvm_component_utils(mips32_1_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor   #(mips32_1_sequence_item, mips32_1_score_board) AnalysisOut;
    uvm_analysis_imp_predictor #(mips32_1_sequence_item, mips32_1_score_board) AnalysisIn;
    mips32_1_sequence_item seq_item_queue[$];
    mips32_1_config       mips_cfg;

    // Statistics
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned total_count;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count  = 0;
        fail_count  = 0;
        total_count = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);

        if (!uvm_config_db#(mips32_1_config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("mips32_1_score_board",
                {"Configuration object must be set for ", get_full_name(), ".mips_cfg"});
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Receive predicted (expected) transactions from Predictor
    //-------------------------------------------------------------------------
    virtual function void write_predictor(input mips32_1_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_predictor

    //-------------------------------------------------------------------------
    // Receive actual transactions from Monitor and compare
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input mips32_1_sequence_item output_item);
    mips32_1_sequence_item expected_item;
    begin
        total_count++;

        if (seq_item_queue.size() == 0) begin
            `uvm_warning("mips32_1_score_board",
                "Monitor received transaction but no predicted transaction available")
            return;
        end

        expected_item = seq_item_queue.pop_back();

        if (output_item.compare(expected_item)) begin
            pass_count++;
            `uvm_info("mips32_1_score_board", "PASS", UVM_HIGH)
        end else begin
            fail_count++;
            `uvm_error("mips32_1_score_board", "MISMATCH detected!")
            `uvm_info("expected", expected_item.convert2string(), UVM_LOW)
            `uvm_info("actual",   output_item.convert2string(),   UVM_LOW)
        end
    end
    endfunction : write_monitor

    //-------------------------------------------------------------------------
    // Report
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        `uvm_info("mips32_1_score_board",
            $sformatf("Total=%0d  Pass=%0d  Fail=%0d  Pending=%0d",
                total_count, pass_count, fail_count, seq_item_queue.size()),
            UVM_LOW)
        if (fail_count > 0)
            `uvm_error("mips32_1_score_board",
                $sformatf("%0d mismatches detected!", fail_count))
    endfunction : report_phase

endclass : mips32_1_score_board
`endif // __MIPS32_1_SCOREBOARD__SVH
