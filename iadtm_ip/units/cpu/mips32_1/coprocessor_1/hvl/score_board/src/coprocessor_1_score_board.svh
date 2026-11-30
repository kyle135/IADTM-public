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
    int unsigned active_count;          // Compared cycles with an MTC1/MFC1 access or a CTC1

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count = 0;
        fail_count = 0;
        active_count = 0;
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
    // Every output is compared every cycle (VER-040). The FPR read used to be checked
    // only when cp1_en was set without cp1_we, although cp1_rdata is a plain read.
    virtual function void write_monitor(input coprocessor_1_sequence_item output_item);
        coprocessor_1_sequence_item predicted;
        string mismatches;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("coprocessor_1_score_board", "No predicted item in queue to compare!")
                return;
            end
            predicted  = seq_item_queue.pop_back();
            mismatches = "";
            if (output_item.cp1_rdata !== predicted.cp1_rdata)
                mismatches = {mismatches, $sformatf(" cp1_rdata: FPR[%0d] expected 0x%08X, got 0x%08X;",
                    predicted.cp1_addr, predicted.cp1_rdata, output_item.cp1_rdata)};
            if (output_item.cp1_ctrl_rdata !== predicted.cp1_ctrl_rdata)
                mismatches = {mismatches, $sformatf(" cp1_ctrl_rdata: ctrl[%0d] expected 0x%08X, got 0x%08X;",
                    predicted.cp1_ctrl_addr, predicted.cp1_ctrl_rdata, output_item.cp1_ctrl_rdata)};
            if (output_item.cp1_fcc !== predicted.cp1_fcc)
                mismatches = {mismatches, $sformatf(" cp1_fcc: expected 0x%02X, got 0x%02X;",
                    predicted.cp1_fcc, output_item.cp1_fcc)};
            if (output_item.cp1_ready !== predicted.cp1_ready)
                mismatches = {mismatches, $sformatf(" cp1_ready: expected %0b, got %0b;", predicted.cp1_ready, output_item.cp1_ready)};
            if (output_item.cp1_usable !== predicted.cp1_usable)
                mismatches = {mismatches, $sformatf(" cp1_usable: expected %0b, got %0b;", predicted.cp1_usable, output_item.cp1_usable)};
            if (output_item.cp1_hold !== predicted.cp1_hold)
                mismatches = {mismatches, $sformatf(" cp1_hold: expected %0b, got %0b;", predicted.cp1_hold, output_item.cp1_hold)};
            if (output_item.cp1_fp_except !== predicted.cp1_fp_except)
                mismatches = {mismatches, $sformatf(" cp1_fp_except: expected %0b, got %0b;", predicted.cp1_fp_except, output_item.cp1_fp_except)};

            if (predicted.cp1_en || predicted.cp1_ctrl_we)
                active_count++;
            if (mismatches == "") begin
                pass_count++;
                `uvm_info("coprocessor_1_score_board", "PASS", UVM_HIGH)
            end else begin
                fail_count++;
                `uvm_error("coprocessor_1_score_board", {"MISMATCH:", mismatches})
                `uvm_info("expected", predicted.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    // A run that compares nothing must fail (VER-040): it used to end at time 0 with
    // PASS=0 FAIL=0 and print SIMULATION PASS.
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pass_count + fail_count == 0)
            `uvm_error("coprocessor_1_score_board", "No transactions compared: the bench checked nothing")
        else if (active_count == 0)
            `uvm_error("coprocessor_1_score_board", "Only idle cycles compared: no MTC1/MFC1/CTC1 traffic was checked")
    endfunction : check_phase

    virtual function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_type_name(), $sformatf(
            "Scoreboard Report — PASS: %0d  FAIL: %0d  ACTIVE: %0d", pass_count, fail_count, active_count), UVM_LOW)
    endfunction : report_phase

endclass : coprocessor_1_score_board
`endif // __COPROCESSOR_1_SCOREBOARD__SVH
