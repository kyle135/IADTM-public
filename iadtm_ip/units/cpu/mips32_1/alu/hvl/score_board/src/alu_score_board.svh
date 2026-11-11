//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module:          UVM ScoreBoard Class for alu
//-----------------------------------------------------------------------------
`ifndef __ALU_SCOREBOARD__SVH
    `define __ALU_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class  alu_score_board extends uvm_scoreboard;
    typedef  alu_score_board this_type_t;
    `uvm_component_utils(alu_score_board)

    parameter integer D = 32;
    parameter integer O = $clog2(D);
    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(alu_sequence_item, alu_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(alu_sequence_item, alu_score_board) AnalysisIn;
    alu_sequence_item                                             seq_item_queue[$];
    alu_config                                                   alu_cfg;
    uvm_packer                                                   alu_pkr;
    //
    bit             m_bits[];
    int             m_number_of_bits;
    int unsigned    n_compared;     // outputs compared with a prediction
    int unsigned    n_mismatched;   // of those, outputs that differed
    //---------------------------------------------------------------------------------------------
    // Coverage
    //---------------------------------------------------------------------------------------------
    // logic [N-1:0] instruction;          // Encoded alu Operation Commands from alu Decoder
    // logic [N-1:0] program_counter;       //
    // logic [N-1:0] gpr_a;                //
    // logic [N-1:0] gpr_b;                //
    // logic [N-1:0] gpr_c;                //
    // logic [N-1:0] SPR_h;                //
    // logic [N-1:0] SPR_l;                //
    // logic [N-1:0] gpr_a_dat;            // Register write back data for GPR a
    // logic         gpr_a_val;            // Register write back data of GPR a is valid.
    // logic [N-1:0] gpr_b_dat;            // Register write back data for GPR b
    // logic         gpr_b_val;            // Register write back data of GPR b is valid.
    // logic [N-1:0] gpr_c_dat;            // Register write back data for GPR c
    // logic         gpr_c_val;            // Register write back data of GPR c is valid.
    // logic [N-1:0] SPR_h_dat;            //
    // logic         SPR_h_val;            // Special Purpose Register H
    // logic [N-1:0] SPR_l_dat;            //
    // logic         SPR_l_val;            //
    // logic         SPR_o_val;            // OverFlow
    // logic         SPR_z_val;            // zero    

    // covergroup instruction_cg;
    //    coverpoint instruction {
    //       wildcard bins OR  = { OR_OP,    5'b?????, 5'b?????, 5'b?????, 5'b00000, OR_FUNC    }; 
    //       wildcard bins XOR = { XOR_OP,   5'b?????, 5'b?????, 5'b?????, 5'b00000, XOR_FUNC   };
    //       wildcard bins NOR = { NOR_OP,   5'b?????, 5'b?????, 5'b?????, 5'b00000, NOR_FUNC   };
    //       wildcard bins SLT = { SLT_OP,   5'b?????, 5'b?????, 5'b?????, 5'b00000, SLT_FUNC   };
    //    }
    // endgroup
    
    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        // Create cover groups
        // instruction_cg = new ( );
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Creating analysis port
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn = new("AnalysisIn", this);

        if (!uvm_config_db#(alu_config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal ("alu_score_board", {"Configuration object must be set for ", get_full_name(), ".alu_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    virtual function void write_driver(input alu_sequence_item input_item);
        seq_item_queue.push_front(input_item);
   	endfunction : write_driver

    virtual function void write_monitor(input alu_sequence_item output_item);
        alu_sequence_item input_item;
        begin
            input_item = seq_item_queue.pop_back( );
            // Copy instruction context from the predicted item to the actual output item
            // so that convert2string() can decode the instruction name.
            output_item.instruction    = input_item.instruction;
            output_item.program_counter = input_item.program_counter;

            // compare the predicted (input_item from Predictor) vs actual (output_item from Monitor).
            // The do_compare in alu_sequence_item compares only ex_* output fields.
            n_compared++;
            if (output_item.compare(input_item)) begin
                `uvm_info("alu_score_board", "PASS", UVM_HIGH)
            end else begin
                n_mismatched++;
                `uvm_error("alu_score_board", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    // A run that compares nothing proves nothing, so it fails.
    virtual function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (n_compared == 0)
            `uvm_error("alu_score_board", "No alu output was compared with a prediction")
        // The monitor publishes each cycle's inputs and, a cycle later, their outputs, so
        // the inputs of the last cycle are always still waiting when the test ends.
        if (seq_item_queue.size() > 1)
            `uvm_error("alu_score_board", $sformatf("%0d predictions were never matched by an output", seq_item_queue.size()))
    endfunction : check_phase

    virtual function void report ( );
        uvm_report_info(get_type_name(), $sformatf("%0d outputs compared, %0d mismatched", n_compared, n_mismatched), UVM_LOW);
    endfunction : report

endclass : alu_score_board
`endif // __ALU_SCOREBOARD__SVH
