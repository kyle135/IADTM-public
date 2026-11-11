//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_score_board
// Description:  UVM Scoreboard for program_counter: compares each cycle's
//               predicted next program counter and branch target with the outputs
//               the monitor publishes a cycle later.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SCOREBOARD__SVH
    `define __PROGRAM_COUNTER_SCOREBOARD__SVH
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class program_counter_score_board extends uvm_scoreboard;
    typedef program_counter_score_board this_type_t;
    `uvm_component_utils(program_counter_score_board)

    uvm_analysis_imp_monitor #(program_counter_sequence_item, program_counter_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(program_counter_sequence_item, program_counter_score_board) AnalysisIn;
    program_counter_sequence_item expected_queue[$];
    program_counter_config        pc_cfg;
    int unsigned                  n_compared;
    int unsigned                  n_mismatched;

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

    // Predictions, from the predictor
    virtual function void write_driver(input program_counter_sequence_item expected_item);
        expected_queue.push_back(expected_item);
    endfunction : write_driver

    // Outputs, from the monitor
    virtual function void write_monitor(input program_counter_sequence_item actual_item);
        program_counter_sequence_item expected_item;
        if (expected_queue.size() == 0) begin
            `uvm_error("program_counter_score_board", "Output with no prediction to compare it with")
            return;
        end
        expected_item = expected_queue.pop_front();
        n_compared++;
        if (actual_item.pc_out !== expected_item.pc_out || actual_item.branch_target !== expected_item.branch_target) begin
            n_mismatched++;
            `uvm_error("program_counter_score_board",
                $sformatf("MISMATCH: pc_out %08h (expected %08h), branch_target %08h (expected %08h) for %s",
                          actual_item.pc_out, expected_item.pc_out,
                          actual_item.branch_target, expected_item.branch_target,
                          expected_item.convert2string()))
        end
        else
            `uvm_info("program_counter_score_board", {"PASS ", expected_item.convert2string()}, UVM_HIGH)
    endfunction : write_monitor

    // A run that compares nothing proves nothing. The inputs of the last cycle are
    // always still waiting for their outputs when the test ends.
    virtual function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (n_compared == 0)
            `uvm_error("program_counter_score_board", "No output was compared with a prediction")
        if (expected_queue.size() > 1)
            `uvm_error("program_counter_score_board", $sformatf("%0d predictions were never matched by an output", expected_queue.size()))
    endfunction : check_phase

    virtual function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(), $sformatf("%0d cycles compared, %0d mismatched", n_compared, n_mismatched), UVM_LOW)
    endfunction : report_phase

endclass : program_counter_score_board
`endif // __PROGRAM_COUNTER_SCOREBOARD__SVH
