//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_ScoreBoard
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               Compares them using do_compare.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SCOREBOARD__SVH
    `define __REGISTERS_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class Registers_ScoreBoard extends uvm_scoreboard;
    typedef Registers_ScoreBoard this_type_t;
    `uvm_component_utils(Registers_ScoreBoard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(Registers_SequenceItem, Registers_ScoreBoard) AnalysisOut;
    uvm_analysis_imp_driver  #(Registers_SequenceItem, Registers_ScoreBoard) AnalysisIn;
    Registers_SequenceItem seq_item_queue[$];
    Registers_Config       reg_cfg;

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

        if (!uvm_config_db#(Registers_Config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("Registers_ScoreBoard", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input Registers_SequenceItem input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input Registers_SequenceItem output_item);
        Registers_SequenceItem input_item;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("Registers_ScoreBoard", "No predicted item in queue to compare!")
                return;
            end

            input_item = seq_item_queue.pop_back();

            // Copy stimulus context from predicted item for debugging
            output_item.rd_Stall            = input_item.rd_Stall;
            output_item.rd_Flush            = input_item.rd_Flush;
            output_item.id_Instruction      = input_item.id_Instruction;
            output_item.id_InstructionValid = input_item.id_InstructionValid;
            output_item.id_a_adr            = input_item.id_a_adr;
            output_item.id_b_adr            = input_item.id_b_adr;
            output_item.id_c_adr            = input_item.id_c_adr;
            output_item.id_Immediate        = input_item.id_Immediate;
            output_item.id_ProgramCounter   = input_item.id_ProgramCounter;
            output_item.id_Zero             = input_item.id_Zero;
            output_item.id_Jump             = input_item.id_Jump;
            output_item.id_Target           = input_item.id_Target;
            output_item.id_Branch           = input_item.id_Branch;
            output_item.wb_c_adr            = input_item.wb_c_adr;
            output_item.wb_c_dat            = input_item.wb_c_dat;
            output_item.wb_c_val            = input_item.wb_c_val;
            output_item.wb_c_sel            = input_item.wb_c_sel;
            output_item.wb_h_dat            = input_item.wb_h_dat;
            output_item.wb_h_val            = input_item.wb_h_val;
            output_item.wb_l_dat            = input_item.wb_l_dat;
            output_item.wb_l_val            = input_item.wb_l_val;

            // Compare predicted vs actual using do_compare
            if (output_item.compare(input_item)) begin
                `uvm_info("Registers_ScoreBoard", "PASS", UVM_HIGH)
            end else begin
                `uvm_error("Registers_ScoreBoard", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report();
        uvm_report_info(get_type_name(), $sformatf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : Registers_ScoreBoard
`endif // __REGISTERS_SCOREBOARD__SVH
