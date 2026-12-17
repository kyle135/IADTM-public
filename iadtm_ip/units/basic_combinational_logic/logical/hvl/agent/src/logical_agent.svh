// Author: Kyle D. Gilsdorf
`ifndef __LOGICALAGENT__SVH
   `define __LOGICALAGENT__SVH
//---------------------------------------------------------------------------------
// Agent
//---------------------------------------------------------------------------------
class logical_agent extends uvm_agent;
   typedef logical_agent this_type_t;
    `uvm_component_utils(logical_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------   
    logical_sequencer sqr;
    logical_driver    drv;
    logical_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------    
    function new(string name = "logical_agent", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
       super.build_phase ( phase );
 
       sqr = logical_sequencer::type_id::create("sqr", this);
       drv = logical_driver::type_id::create("drv", this);
       mtr = logical_monitor::type_id::create("mtr", this);
    endfunction : build_phase
 
    function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

 endclass : logical_agent
 `endif // __LOGICALAGENT__SVH
