//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_score_board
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
class registers_score_board extends uvm_scoreboard;
    typedef registers_score_board this_type_t;
    `uvm_component_utils(registers_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(registers_sequence_item, registers_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(registers_sequence_item, registers_score_board) AnalysisIn;
    registers_sequence_item seq_item_queue[$];
    registers_config       reg_cfg;
    int unsigned pass_count   = 0;      // Comparisons that matched
    int unsigned fail_count   = 0;      // Comparisons that mismatched
    int unsigned active_count = 0;      // Of those, a cycle that wrote a GPR, HI or LO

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

        if (!uvm_config_db#(registers_config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("registers_score_board", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input registers_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input registers_sequence_item output_item);
        registers_sequence_item input_item;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("registers_score_board", "No predicted item in queue to compare!")
                return;
            end

            input_item = seq_item_queue.pop_back();

            // Copy stimulus context from predicted item for debugging
            output_item.rd_stall            = input_item.rd_stall;
            output_item.rd_flush            = input_item.rd_flush;
            output_item.id_instruction      = input_item.id_instruction;
            output_item.id_instruction_valid = input_item.id_instruction_valid;
            output_item.id_a_adr            = input_item.id_a_adr;
            output_item.id_b_adr            = input_item.id_b_adr;
            output_item.id_c_adr            = input_item.id_c_adr;
            output_item.id_immediate        = input_item.id_immediate;
            output_item.id_program_counter   = input_item.id_program_counter;
            output_item.id_zero             = input_item.id_zero;
            output_item.id_jump             = input_item.id_jump;
            output_item.id_target           = input_item.id_target;
            output_item.id_branch           = input_item.id_branch;
            output_item.wb_c_adr            = input_item.wb_c_adr;
            output_item.wb_c_dat            = input_item.wb_c_dat;
            output_item.wb_c_val            = input_item.wb_c_val;
            output_item.wb_c_sel            = input_item.wb_c_sel;
            output_item.wb_h_dat            = input_item.wb_h_dat;
            output_item.wb_h_val            = input_item.wb_h_val;
            output_item.wb_l_dat            = input_item.wb_l_dat;
            output_item.wb_l_val            = input_item.wb_l_val;

            // compare predicted vs actual using do_compare
            if (input_item.wb_c_val || input_item.wb_h_val || input_item.wb_l_val)
                active_count++;
            if (output_item.compare(input_item)) begin
                pass_count++;
                `uvm_info("registers_score_board", "PASS", UVM_HIGH)
            end else begin
                fail_count++;
                `uvm_error("registers_score_board", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    // A run that compares nothing must fail (VER-040): it used to print SIMULATION PASS.
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pass_count + fail_count == 0)
            `uvm_error("registers_score_board", "No transactions compared: the bench checked nothing")
        else if (active_count == 0)
            `uvm_error("registers_score_board", "No register was written: only reads of reset values compared")
    endfunction : check_phase

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("registers_score_board",
            $sformatf("Scoreboard Report — PASS: %0d  FAIL: %0d  ACTIVE: %0d", pass_count, fail_count, active_count),
            UVM_LOW)
    endfunction : report_phase

endclass : registers_score_board
`endif // __REGISTERS_SCOREBOARD__SVH
