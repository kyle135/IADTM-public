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
`uvm_analysis_imp_decl(_monitor_wb)
`uvm_analysis_imp_decl(_predictor_wb)
class mips32_1_score_board extends uvm_scoreboard;
    typedef mips32_1_score_board this_type_t;
    `uvm_component_utils(mips32_1_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor   #(mips32_1_sequence_item, mips32_1_score_board) AnalysisOut;
    uvm_analysis_imp_predictor #(mips32_1_sequence_item, mips32_1_score_board) AnalysisIn;
    uvm_analysis_imp_monitor_wb   #(mips32_1_sequence_item, mips32_1_score_board) AnalysisOutWb;
    uvm_analysis_imp_predictor_wb #(mips32_1_sequence_item, mips32_1_score_board) AnalysisInWb;
    mips32_1_sequence_item seq_item_queue[$];
    mips32_1_sequence_item wb_item_queue[$];
    mips32_1_config       mips_cfg;

    // Statistics
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned total_count;
    int unsigned wb_total_count;
    int unsigned wb_fail_count;
    int unsigned wb_queue_empty_count;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count  = 0;
        fail_count  = 0;
        total_count = 0;
        wb_total_count = 0;
        wb_fail_count = 0;
        wb_queue_empty_count = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);
        AnalysisOutWb = new("AnalysisOutWb", this);
        AnalysisInWb  = new("AnalysisInWb",  this);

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

    virtual function void write_predictor_wb(input mips32_1_sequence_item input_item);
        if (input_item.wb_c_val && input_item.wb_c_adr != 5'd0)
            wb_item_queue.push_front(input_item);
    endfunction : write_predictor_wb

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

        // The PC of each committed instruction against the one the predictor expects after
        // the previous commit (sequential, branch or jump after its delay slot, ERET to EPC,
        // reset vector; the first commit after an exception entry is taken as given).
        if (actual.i_HADDR !== expected.i_HADDR) begin
            mismatch_detail = $sformatf("PC exp=%08X act=%08X (instruction %08X)",
                                        expected.i_HADDR, actual.i_HADDR, actual.i_HRDATA);
            return 1'b0;
        end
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

        return 1'b1;
    end
    endfunction : compare_instruction_effects

    function bit compare_writeback_effects(
        input mips32_1_sequence_item actual,
        input mips32_1_sequence_item expected,
        output string mismatch_detail
    );
    begin
        mismatch_detail = "";

        if (actual.wb_c_adr !== expected.wb_c_adr) begin
            mismatch_detail = $sformatf("wb_c_adr exp=%0d act=%0d", expected.wb_c_adr, actual.wb_c_adr);
            return 1'b0;
        end

        if (actual.wb_c_dat !== expected.wb_c_dat) begin
            mismatch_detail = $sformatf("wb_c_dat exp=%08X act=%08X", expected.wb_c_dat, actual.wb_c_dat);
            return 1'b0;
        end

        return 1'b1;
    end
    endfunction : compare_writeback_effects

    virtual function void write_monitor_wb(input mips32_1_sequence_item output_item);
    mips32_1_sequence_item expected_wb_item;
    string mismatch_detail;
    begin
        if (!(output_item.wb_c_val && output_item.wb_c_adr != 5'd0))
            return;

        wb_total_count++;

        if (wb_item_queue.size() == 0) begin
            wb_fail_count++;
            wb_queue_empty_count++;
            `uvm_error("mips32_1_score_board",
                "WRITEBACK mismatch detected: observed wb_c_val with no predicted writeback")
            return;
        end

        expected_wb_item = wb_item_queue.pop_back();
        if (!compare_writeback_effects(output_item, expected_wb_item, mismatch_detail)) begin
            wb_fail_count++;
            `uvm_error("mips32_1_score_board", {"WRITEBACK mismatch detected: ", mismatch_detail})
            `uvm_info("expected_wb", expected_wb_item.convert2string(), UVM_LOW)
            `uvm_info("actual_wb",   output_item.convert2string(),      UVM_LOW)
        end
    end
    endfunction : write_monitor_wb

    virtual function void write_monitor(input mips32_1_sequence_item output_item);
    mips32_1_sequence_item expected_item;
    string mismatch_detail;
    bit item_ok;
    begin
        total_count++;

        if (seq_item_queue.size() == 0) begin
            `uvm_warning("mips32_1_score_board",
                "Monitor received transaction but no predicted transaction available")
            return;
        end

        expected_item = seq_item_queue.pop_back();
        item_ok = 1'b1;

        if (!compare_instruction_effects(output_item, expected_item, mismatch_detail)) begin
            item_ok = 1'b0;
            `uvm_error("mips32_1_score_board", {"MISMATCH detected: ", mismatch_detail})
            `uvm_info("expected", expected_item.convert2string(), UVM_LOW)
            `uvm_info("actual",   output_item.convert2string(),   UVM_LOW)
        end

        if (item_ok) begin
            pass_count++;
            `uvm_info("mips32_1_score_board", "PASS", UVM_HIGH)
        end else begin
            fail_count++;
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
        `uvm_info("mips32_1_score_board",
            $sformatf("WRITEBACK: Total=%0d  Fail=%0d  Pending=%0d",
                wb_total_count, wb_fail_count, wb_item_queue.size()),
            UVM_LOW)
        `uvm_info("mips32_1_score_board",
            $sformatf("WRITEBACK ALIGNMENT: strict=1 queue_empty=%0d",
                wb_queue_empty_count),
            UVM_LOW)
        if ((wb_item_queue.size() > 0) && ((fail_count > 0) || (wb_fail_count > 0)))
            `uvm_warning("mips32_1_score_board",
                $sformatf("Predicted writeback entries pending: %0d", wb_item_queue.size()))
        if (fail_count > 0)
            `uvm_error("mips32_1_score_board",
                $sformatf("%0d mismatches detected!", fail_count))
        if (wb_fail_count > 0)
            `uvm_error("mips32_1_score_board",
                $sformatf("%0d writeback mismatches detected!", wb_fail_count))
    endfunction : report_phase

endclass : mips32_1_score_board
`endif // __MIPS32_1_SCOREBOARD__SVH
