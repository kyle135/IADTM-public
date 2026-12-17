// Author: Kyle D. Gilsdorf
`ifndef __BIT_WISE_SCOREBOARD_SVH__
   `define __BIT_WISE_SCOREBOARD_SVH__
//---------------------------------------------------------------------------------------
// Scoreboard
//---------------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class bit_wise_scoreboard extends uvm_scoreboard;
    typedef bit_wise_scoreboard this_type_t;
    `uvm_component_utils(bit_wise_scoreboard)

    parameter N = 32;
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(bit_wise_sequence_item, bit_wise_scoreboard) analysis_out;
    uvm_analysis_imp_driver #(bit_wise_sequence_item, bit_wise_scoreboard) analysis_in;
    bit_wise_sequence_item seq_item_queue[$];
    bit_wise_config       cfg;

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
      
        if (!uvm_config_db#(bit_wise_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("bit_wise_scoreboard", {"Configuration object must be set for ", get_full_name(), ".cfg" });
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
    endfunction : connect_phase

  	virtual function void write_driver (input bit_wise_sequence_item input_item);
		seq_item_queue.push_front (input_item);
    endfunction : write_driver

    virtual function void write_monitor(input bit_wise_sequence_item output_item);
        // Local Variables
        bit_wise_sequence_item input_item;
        bit           pass;
        begin
            input_item = seq_item_queue.pop_back();

            a = input_item.a;
            b = input_item.b;
            c = output_item.c;
            a_b_c_cg.sample ( );

            // DUT-specific checks should be implemented here
            // Example:
            // if ((cfg.dut == "bit_wise_and") && (output_item.c == (input_item.a & input_item.b)))
            //     `uvm_info("RESULT", $psprintf("write_monitor: PASSED ..."), UVM_LOW)
            // else
            //     `uvm_error("RESULT", $psprintf("write_monitor: FAILED ..."))
        end
    endfunction : write_monitor

   virtual function void report ( );
      uvm_report_info(get_type_name(), $psprintf("Scoreboard Report %s", this.sprint()), UVM_LOW);
   endfunction : report

endclass : bit_wise_scoreboard
`endif // __BIT_WISE_SCOREBOARD_SVH__