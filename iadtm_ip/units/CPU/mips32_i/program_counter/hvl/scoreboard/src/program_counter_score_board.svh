//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_score_board
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares them using do_compare.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SCOREBOARD__SVH
    `define __PROGRAM_COUNTER_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class program_counter_score_board extends uvm_scoreboard;
    typedef program_counter_score_board this_type_t;
    `uvm_component_utils(program_counter_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(program_counter_sequence_item, program_counter_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(program_counter_sequence_item, program_counter_score_board) AnalysisIn;
    program_counter_sequence_item seq_item_queue[$];
    program_counter_config       pc_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);

        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_score_board", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input program_counter_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input program_counter_sequence_item output_item);
        program_counter_sequence_item input_item;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("program_counter_score_board", "No predicted item in queue to compare!")
                return;
            end

            input_item = seq_item_queue.pop_back();

            // Copy stimulus context from predicted item so convert2string is meaningful
            output_item.instruction = input_item.instruction;
            output_item.zero        = input_item.zero;
            output_item.jump        = input_item.jump;
            output_item.branch      = input_item.branch;
            output_item.jump_target  = input_item.jump_target;

            // compare predicted vs actual using do_compare
            if (output_item.compare(input_item)) begin
                `uvm_info("program_counter_score_board", "PASS", UVM_HIGH)
            end else begin
                `uvm_error("program_counter_score_board", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report();
        uvm_report_info(get_type_name(), $sformatf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : program_counter_score_board
`endif // __PROGRAM_COUNTER_SCOREBOARD__SVH
