//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Scoreboard — Reference-model comparison for n-bit unary reduction operators.
//-----------------------------------------------------------------------------
`ifndef __UNARY_SCOREBOARD_SVH__
   `define __UNARY_SCOREBOARD_SVH__

`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)

class unary_scoreboard extends uvm_scoreboard;
    typedef unary_scoreboard this_type_t;
    `uvm_component_utils(unary_scoreboard)

    parameter N = 32;
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(unary_sequence_item, unary_scoreboard) analysis_out;
    uvm_analysis_imp_driver  #(unary_sequence_item, unary_scoreboard) analysis_in;
    unary_sequence_item                                               seq_item_queue[$];
    unary_config                                                      cfg;

    // Per-transaction snapshot used by the covergroup.
    logic [N-1:0] a;
    logic         c;

    covergroup a_c_cg;
        cp_a : coverpoint a;
        cp_c : coverpoint c;
    endgroup : a_c_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name, uvm_component parent);
        super.new (name, parent);
        analysis_out = new ("analysis_out", this);
        analysis_in  = new ("analysis_in",  this);
        a_c_cg = new ();
    endfunction : new

    function void build_phase (uvm_phase phase);
        super.build_phase (phase);
        if (!uvm_config_db#(unary_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("unary_scoreboard", {"Configuration object must be set for ", get_full_name(), ".cfg"});
    endfunction : build_phase

    function void connect_phase (uvm_phase phase);
        super.connect_phase (phase);
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // Reference Model — compute the expected reduction for the configured DUT
    //-------------------------------------------------------------------------
    function logic predict (input string dut_name, input logic [N-1:0] in_a);
        case (dut_name)
            "unary_and",  "behavioral_unary_and"  : predict = &in_a;
            "unary_nand", "behavioral_unary_nand" : predict = ~(&in_a);
            "unary_or",   "behavioral_unary_or"   : predict = |in_a;
            "unary_nor",  "behavioral_unary_nor"  : predict = ~(|in_a);
            "unary_xor",  "behavioral_unary_xor"  : predict = ^in_a;
            "unary_xnor", "behavioral_unary_xnor",
            "unary_nxor", "behavioral_unary_nxor" : predict = ~^in_a;
            default                                : predict = 1'bx;
        endcase
    endfunction : predict

    //-------------------------------------------------------------------------
    // Analysis-port hooks
    //-------------------------------------------------------------------------
    virtual function void write_driver (input unary_sequence_item input_item);
        seq_item_queue.push_front (input_item);
    endfunction : write_driver

    virtual function void write_monitor (input unary_sequence_item output_item);
        unary_sequence_item input_item;
        logic               expected;
        begin
            if (seq_item_queue.size() == 0) begin
                `uvm_error("unary_scoreboard", "Monitor sample arrived with no pending driver item")
                return;
            end
            input_item = seq_item_queue.pop_back();

            a = input_item.a;
            c = output_item.c;
            a_c_cg.sample ();

            expected = predict(cfg.dut, input_item.a);

            if (expected === 1'bx)
                `uvm_error("RESULT", $psprintf("write_monitor: UNKNOWN DUT \"%s\" — scoreboard has no reference model", cfg.dut))
            else if (output_item.c === expected)
                `uvm_info ("RESULT", $psprintf("write_monitor: PASSED [A]=0x%0h [C]=%0b [EXP]=%0b [%s]",
                                               input_item.a, output_item.c, expected, cfg.dut), UVM_LOW)
            else
                `uvm_error("RESULT", $psprintf("write_monitor: FAILED [A]=0x%0h [C]=%0b [EXP]=%0b [%s]",
                                               input_item.a, output_item.c, expected, cfg.dut))
        end
    endfunction : write_monitor

    virtual function void report ();
        uvm_report_info(get_type_name(), $psprintf("Scoreboard Report %s", this.sprint()), UVM_LOW);
    endfunction : report

endclass : unary_scoreboard

`endif // __UNARY_SCOREBOARD_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Reference-model checks
//                                   for AND/NAND/OR/NOR/XOR/XNOR reductions
//                                   plus a_c covergroup.
//-----------------------------------------------------------------------------
