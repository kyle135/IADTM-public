//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_score_board.svh
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares cp0_rdata between expected and actual.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_SCORE_BOARD__SVH
    `define __COPROCESSOR_0_SCORE_BOARD__SVH
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class coprocessor_0_score_board extends uvm_scoreboard;
    typedef coprocessor_0_score_board this_type_t;
    `uvm_component_utils(coprocessor_0_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(coprocessor_0_sequence_item, coprocessor_0_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(coprocessor_0_sequence_item, coprocessor_0_score_board) AnalysisIn;
    coprocessor_0_sequence_item seq_item_queue[$];
    coprocessor_0_config        cp0_cfg;

    int unsigned pass_count;
    int unsigned fail_count;
    // Compared cycles with cp0_en set (real MTC0/MFC0 traffic, not idle).
    int unsigned active_count;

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
        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_score_board", {"Configuration object must be set for ", get_full_name(), ".cp0_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    virtual function void write_driver(input coprocessor_0_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    virtual function void write_monitor(input coprocessor_0_sequence_item output_item);
    coprocessor_0_sequence_item input_item;
    begin
        if (seq_item_queue.size() == 0) begin
            `uvm_error("coprocessor_0_score_board", "No predicted item in queue to compare!")
            return;
        end

        input_item = seq_item_queue.pop_back();

        output_item.cp0_en    = input_item.cp0_en;
        output_item.cp0_we    = input_item.cp0_we;
        output_item.cp0_addr  = input_item.cp0_addr;
        output_item.cp0_wdata = input_item.cp0_wdata;
        output_item.cp0_tlbop = input_item.cp0_tlbop;

        if (input_item.cp0_en)
            active_count++;

        if (output_item.cp0_rdata === input_item.cp0_rdata) begin
            pass_count++;
            `uvm_info("coprocessor_0_score_board", "PASS", UVM_HIGH)
        end else begin
            fail_count++;
            `uvm_error("coprocessor_0_score_board", "MISMATCH detected!")
            `uvm_info("expected", input_item.convert2string(),  UVM_LOW)
            `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
        end
    end
    endfunction : write_monitor

    // A bench that compares nothing proves nothing: fail it.
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pass_count + fail_count == 0)
            `uvm_error("coprocessor_0_score_board", "No transactions compared: the bench checked nothing")
        else if (active_count == 0)
            `uvm_error("coprocessor_0_score_board", "Only idle cycles compared: no MTC0/MFC0 traffic was checked")
    endfunction : check_phase

    function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(),
            $sformatf("Scoreboard Report — PASS: %0d  FAIL: %0d  ACTIVE: %0d", pass_count, fail_count, active_count),
            UVM_LOW)
    endfunction : report_phase

endclass : coprocessor_0_score_board
`endif // __COPROCESSOR_0_SCORE_BOARD__SVH
