//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_score_board
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares cp1_rdata (on FPR reads) and cp1_ctrl_rdata.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_SCOREBOARD__SVH
    `define __COPROCESSOR_1_SCOREBOARD__SVH
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class coprocessor_1_score_board extends uvm_scoreboard;
    typedef coprocessor_1_score_board this_type_t;
    `uvm_component_utils(coprocessor_1_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(coprocessor_1_sequence_item, coprocessor_1_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(coprocessor_1_sequence_item, coprocessor_1_score_board) AnalysisIn;
    coprocessor_1_sequence_item seq_item_queue[$];
    coprocessor_1_config        cp1_cfg;

    int unsigned pass_count;
    int unsigned fail_count;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count = 0;
        fail_count = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);

        if (!uvm_config_db#(coprocessor_1_config)::get(this, "", "cp1_cfg", cp1_cfg))
            `uvm_fatal("coprocessor_1_score_board", {"Configuration object must be set for ", get_full_name(), ".cp1_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input coprocessor_1_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input coprocessor_1_sequence_item output_item);
        coprocessor_1_sequence_item predicted;
        bit fpr_match;
        bit ctrl_match;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("coprocessor_1_score_board", "No predicted item in queue to compare!")
                return;
            end

            predicted = seq_item_queue.pop_back();

            output_item.cp1_en        = predicted.cp1_en;
            output_item.cp1_we        = predicted.cp1_we;
            output_item.cp1_addr      = predicted.cp1_addr;
            output_item.cp1_wdata     = predicted.cp1_wdata;
            output_item.cp1_ctrl_we   = predicted.cp1_ctrl_we;
            output_item.cp1_ctrl_addr = predicted.cp1_ctrl_addr;
            output_item.cp1_ctrl_wdata = predicted.cp1_ctrl_wdata;

            fpr_match  = 1'b1;
            ctrl_match = 1'b1;

            if (predicted.cp1_en && !predicted.cp1_we) begin
                fpr_match = (output_item.cp1_rdata === predicted.cp1_rdata);
                if (!fpr_match) begin
                    `uvm_error("coprocessor_1_score_board", $sformatf(
                        "FPR MISMATCH: addr=%02d expected=0x%08X actual=0x%08X",
                        predicted.cp1_addr, predicted.cp1_rdata, output_item.cp1_rdata))
                end
            end

            ctrl_match = (output_item.cp1_ctrl_rdata === predicted.cp1_ctrl_rdata);
            if (!ctrl_match) begin
                `uvm_error("coprocessor_1_score_board", $sformatf(
                    "CTRL MISMATCH: addr=%02d expected=0x%08X actual=0x%08X",
                    predicted.cp1_ctrl_addr, predicted.cp1_ctrl_rdata, output_item.cp1_ctrl_rdata))
            end

            if (fpr_match && ctrl_match) begin
                `uvm_info("coprocessor_1_score_board", "PASS", UVM_HIGH)
                pass_count++;
            end else begin
                fail_count++;
                `uvm_info("expected", predicted.convert2string(),   UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(), $sformatf(
            "Scoreboard Report: PASS=%0d  FAIL=%0d", pass_count, fail_count), UVM_LOW)
        if (fail_count > 0)
            `uvm_error(get_type_name(), "One or more comparisons FAILED")
    endfunction : report_phase

endclass : coprocessor_1_score_board
`endif // __COPROCESSOR_1_SCOREBOARD__SVH
