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
    function bit compare_instruction_effects(
        input mips32_1_sequence_item actual,
        input mips32_1_sequence_item expected,
        output string mismatch_detail
    );
    begin
        mismatch_detail = "";

        // Compare only architecturally meaningful instruction-fetch fields.
        if (actual.i_HSEL !== expected.i_HSEL) begin
            mismatch_detail = $sformatf("i_HSEL exp=%0b act=%0b", expected.i_HSEL, actual.i_HSEL);
            return 1'b0;
        end

        if (actual.i_HTRANS !== expected.i_HTRANS) begin
            mismatch_detail = $sformatf("i_HTRANS exp=%02b act=%02b", expected.i_HTRANS, actual.i_HTRANS);
            return 1'b0;
        end

        if (actual.i_HRDATA !== expected.i_HRDATA) begin
            mismatch_detail = $sformatf("i_HRDATA exp=%08X act=%08X", expected.i_HRDATA, actual.i_HRDATA);
            return 1'b0;
        end

        if (actual.wb_c_val !== expected.wb_c_val) begin
            mismatch_detail = $sformatf("wb_c_val exp=%0b act=%0b", expected.wb_c_val, actual.wb_c_val);
            return 1'b0;
        end

        if (expected.wb_c_val) begin
            if (actual.wb_c_adr !== expected.wb_c_adr) begin
                mismatch_detail = $sformatf("wb_c_adr exp=%0d act=%0d", expected.wb_c_adr, actual.wb_c_adr);
                return 1'b0;
            end
            if (actual.wb_c_dat !== expected.wb_c_dat) begin
                mismatch_detail = $sformatf("wb_c_dat exp=%08X act=%08X", expected.wb_c_dat, actual.wb_c_dat);
                return 1'b0;
            end
        end

        return 1'b1;
    end
    endfunction : compare_instruction_effects

    virtual function void write_monitor(input mips32_1_sequence_item output_item);
    mips32_1_sequence_item expected_item;
    string mismatch_detail;
    begin
        total_count++;

        if (seq_item_queue.size() == 0) begin
            `uvm_warning("mips32_1_score_board",
                "Monitor received transaction but no predicted transaction available")
            return;
        end

        expected_item = seq_item_queue.pop_back();

        if (compare_instruction_effects(output_item, expected_item, mismatch_detail)) begin
            pass_count++;
            `uvm_info("mips32_1_score_board", "PASS", UVM_HIGH)
        end else begin
            fail_count++;
            `uvm_error("mips32_1_score_board", {"MISMATCH detected: ", mismatch_detail})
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
