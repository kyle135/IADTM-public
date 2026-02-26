//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_ScoreBoard
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares them using do_compare.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_SCOREBOARD__SVH
    `define __PROGRAMCOUNTER_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class ProgramCounter_ScoreBoard extends uvm_scoreboard;
    typedef ProgramCounter_ScoreBoard this_type_t;
    `uvm_component_utils(ProgramCounter_ScoreBoard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(ProgramCounter_SequenceItem, ProgramCounter_ScoreBoard) AnalysisOut;
    uvm_analysis_imp_driver  #(ProgramCounter_SequenceItem, ProgramCounter_ScoreBoard) AnalysisIn;
    ProgramCounter_SequenceItem seq_item_queue[$];
    ProgramCounter_Config       pc_cfg;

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

        if (!uvm_config_db#(ProgramCounter_Config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("ProgramCounter_ScoreBoard", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input ProgramCounter_SequenceItem input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input ProgramCounter_SequenceItem output_item);
        ProgramCounter_SequenceItem input_item;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("ProgramCounter_ScoreBoard", "No predicted item in queue to compare!")
                return;
            end

            input_item = seq_item_queue.pop_back();

            // Copy stimulus context from predicted item so convert2string is meaningful
            output_item.Instruction = input_item.Instruction;
            output_item.Zero        = input_item.Zero;
            output_item.Jump        = input_item.Jump;
            output_item.Branch      = input_item.Branch;
            output_item.JumpTarget  = input_item.JumpTarget;

            // Compare predicted vs actual using do_compare
            if (output_item.compare(input_item)) begin
                `uvm_info("ProgramCounter_ScoreBoard", "PASS", UVM_HIGH)
            end else begin
                `uvm_error("ProgramCounter_ScoreBoard", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report();
        uvm_report_info(get_type_name(), $sformatf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : ProgramCounter_ScoreBoard
`endif // __PROGRAMCOUNTER_SCOREBOARD__SVH
