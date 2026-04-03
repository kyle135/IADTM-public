//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_scoreboard
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via 
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares them using do_compare.
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTION_DECODER_SCOREBOARD__SVH
    `define __INSTRUCTION_DECODER_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class instruction_decoder_scoreboard extends uvm_scoreboard;
    typedef instruction_decoder_scoreboard this_type_t;
    `uvm_component_utils(instruction_decoder_scoreboard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(instruction_decoder_sequence_item, instruction_decoder_scoreboard) analysis_out;
    uvm_analysis_imp_driver  #(instruction_decoder_sequence_item, instruction_decoder_scoreboard) analysis_in;
    instruction_decoder_sequence_item seq_item_queue[$];
    instruction_decoder_config       idec_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        analysis_out = new("analysis_out", this);
        analysis_in  = new("analysis_in",  this);

        if (!uvm_config_db#(instruction_decoder_config)::get(this, "", "idec_cfg", idec_cfg))
            `uvm_fatal("instruction_decoder_scoreboard", {"Configuration object must be set for ", get_full_name(), ".idec_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input instruction_decoder_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input instruction_decoder_sequence_item output_item);
        instruction_decoder_sequence_item input_item;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("instruction_decoder_scoreboard", "No predicted item in queue to compare!")
                return;
            end

            input_item = seq_item_queue.pop_back();

            // Copy stimulus context from predicted item so convert2string is meaningful
            output_item.instruction      = input_item.instruction;
            output_item.instruction_valid = input_item.instruction_valid;
            output_item.program_counter   = input_item.program_counter;
            output_item.rd_stall         = input_item.rd_stall;
            output_item.rd_flush         = input_item.rd_flush;

            // compare predicted vs actual using do_compare
            if (output_item.compare(input_item)) begin
                `uvm_info("instruction_decoder_scoreboard", "PASS", UVM_HIGH)
            end else begin
                `uvm_error("instruction_decoder_scoreboard", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report();
        uvm_report_info(get_type_name(), $sformatf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : instruction_decoder_scoreboard
`endif // __INSTRUCTION_DECODER_SCOREBOARD__SVH
