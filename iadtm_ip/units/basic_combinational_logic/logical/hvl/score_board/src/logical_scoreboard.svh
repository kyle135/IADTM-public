// Author: Kyle D. Gilsdorf
`ifndef __LOGICAL_SCOREBOARD_SVH__
   `define __LOGICAL_SCOREBOARD_SVH__
//---------------------------------------------------------------------------------------
// Scoreboard
//---------------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class logical_scoreboard extends uvm_scoreboard;
    typedef logical_scoreboard this_type_t;
    `uvm_component_utils(logical_scoreboard)

    parameter N = 32;
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(logical_sequence_item, logical_scoreboard) analysis_out;
    uvm_analysis_imp_driver #(logical_sequence_item, logical_scoreboard) analysis_in;
    logical_sequence_item seq_item_queue[$];
    logical_config       cfg;

    logic [N-1:0] a;
    logic [N-1:0] b;
    logic         c;    

    covergroup a_b_c_cg;
	    cp_a : coverpoint a;
	    cp_b : coverpoint b;
	    cp_c : coverpoint c;
	    a_b: cross cp_a, cp_b;
    endgroup : a_b_c_cg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------    
    function new ( string name, uvm_component parent );
        super.new ( name, parent );
        // Creating analysis port
        analysis_out = new ("analysis_out", this );
        analysis_in = new ("analysis_in", this );
        // Create cover group
        a_b_c_cg = new ( );
    endfunction : new

    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
      
        if (!uvm_config_db#(logical_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("logical_scoreboard", {"Configuration object must be set for ", get_full_name(), ".cfg" });
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
    endfunction : connect_phase

  	virtual function void write_driver (input logical_sequence_item input_item);
		seq_item_queue.push_front (input_item);
    endfunction : write_driver

    virtual function void write_monitor(input logical_sequence_item output_item);
        // Local Variables
        logical_sequence_item input_item;
        bit           pass;
        begin
            input_item = seq_item_queue.pop_back();

            a = input_item.a;
            b = input_item.b;
            c = output_item.c;
            a_b_c_cg.sample ( );

            if      ((cfg.dut == "logical_and")  && (output_item.c == (input_item.a && input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_eq")   && (output_item.c == (input_item.a == input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_gt")   && (output_item.c == (input_item.a >  input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_gteq") && (output_item.c == (input_item.a >= input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_lt")   && (output_item.c == (input_item.a <  input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_lteq") && (output_item.c == (input_item.a <= input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)    
            else if ((cfg.dut == "logical_neq")  && (output_item.c == (input_item.a != input_item.b)))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [C]=0x%08x [%s]",             input_item.a,               output_item.c, cfg.dut), UVM_LOW)
            else if ((cfg.dut == "logical_not")  && (output_item.c == !(input_item.a               )))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)    
            else if ((cfg.dut == "logical_or")   && (output_item.c == input_item.a || input_item.b))
                `uvm_info("RESULT", $psprintf("write_monitor: PASSED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]",  input_item.a, input_item.b, output_item.c, cfg.dut), UVM_LOW)    
            else
                `uvm_error("RESULT", $psprintf("write_monitor: FAILED [A]=0x%08x [B]=0x%08x [C]=0x%08x [%s]", input_item.a, input_item.b, output_item.c, cfg.dut))
        end
    endfunction : write_monitor

   virtual function void report ( );
      uvm_report_info(get_type_name(), $psprintf("Scoreboard Report %s", this.sprint()), UVM_LOW);
   endfunction : report

endclass : logical_scoreboard
`endif // __LOGICAL_SCOREBOARD_SVH__