//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module:          UVM ScoreBoard Class for ALU
//-----------------------------------------------------------------------------
`ifndef __ALU_SCOREBOARD__SVH
    `define __ALU_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class  ALU_ScoreBoard extends uvm_scoreboard;
    typedef  ALU_ScoreBoard this_type_t;
    `uvm_component_utils(ALU_ScoreBoard)

    parameter integer D = 32;
    parameter integer O = $clog2(D);
    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(ALU_SequenceItem, ALU_ScoreBoard) AnalysisOut;
    uvm_analysis_imp_driver  #(ALU_SequenceItem, ALU_ScoreBoard) AnalysisIn;
    ALU_SequenceItem                                             seq_item_queue[$];
    ALU_Config                                                   alu_cfg;
    uvm_packer                                                   alu_pkr;
    //
    bit             m_bits[];
    int             m_number_of_bits;
    //---------------------------------------------------------------------------------------------
    // Coverage
    //---------------------------------------------------------------------------------------------
    // logic [N-1:0] Instruction;          // Encoded ALU Operation Commands from ALU Decoder
    // logic [N-1:0] ProgramCounter;       //
    // logic [N-1:0] GPR_a;                //
    // logic [N-1:0] GPR_b;                //
    // logic [N-1:0] GPR_c;                //
    // logic [N-1:0] SPR_h;                //
    // logic [N-1:0] SPR_l;                //
    // logic [N-1:0] GPR_a_dat;            // Register write back data for GPR a
    // logic         GPR_a_val;            // Register write back data of GPR a is valid.
    // logic [N-1:0] GPR_b_dat;            // Register write back data for GPR b
    // logic         GPR_b_val;            // Register write back data of GPR b is valid.
    // logic [N-1:0] GPR_c_dat;            // Register write back data for GPR c
    // logic         GPR_c_val;            // Register write back data of GPR c is valid.
    // logic [N-1:0] SPR_h_dat;            //
    // logic         SPR_h_val;            // Special Purpose Register H
    // logic [N-1:0] SPR_l_dat;            //
    // logic         SPR_l_val;            //
    // logic         SPR_o_val;            // OverFlow
    // logic         SPR_z_val;            // Zero    

    // covergroup Instruction_cg;
    //    coverpoint Instruction {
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
        // Instruction_cg = new ( );
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Creating analysis port
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn = new("AnalysisIn", this);

        if (!uvm_config_db#(ALU_Config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal ("ALU_ScoreBoard", {"Configuration object must be set for ", get_full_name(), ".alu_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    virtual function void write_driver(input ALU_SequenceItem input_item);
        seq_item_queue.push_front(input_item);
   	endfunction : write_driver

    virtual function void write_monitor(input ALU_SequenceItem output_item);
        ALU_SequenceItem input_item;
        begin
            input_item = seq_item_queue.pop_back( );
            // Copy instruction context from the predicted item to the actual output item
            // so that convert2string() can decode the instruction name.
            output_item.Instruction    = input_item.Instruction;
            output_item.ProgramCounter = input_item.ProgramCounter;

            // Compare the predicted (input_item from Predictor) vs actual (output_item from Monitor).
            // The do_compare in ALU_SequenceItem compares only ex_* output fields.
            if (output_item.compare(input_item)) begin
                `uvm_info("ALU_ScoreBoard", "PASS", UVM_HIGH)
            end else begin
                `uvm_error("ALU_ScoreBoard", "MISMATCH detected!")
                `uvm_info("expected", input_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(), UVM_LOW)
            end
        end
    endfunction : write_monitor

    virtual function void report ( );
        uvm_report_info(get_type_name(), $sformatf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : ALU_ScoreBoard
`endif // __ALU_SCOREBOARD__SVH
