//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:          Kyle D. Gilsdorf
// Module Name:     alu_agent
// Description:     UVM Agent
//-------------------------------------------------------------------------------------------------
`ifndef __ALU_AGENT__SVH
   `define __ALU_AGENT__SVH
//-----------------------------------------------------------------------------
// Agent
//-----------------------------------------------------------------------------
class  alu_agent extends uvm_agent;
    typedef  alu_agent this_type_t;
    `uvm_component_utils(alu_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    alu_sequencer alu_sqr;
    alu_driver    alu_drv;
    alu_monitor   alu_mon;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "alu_agent", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        // Monitor is always created (active or passive).
        alu_mon =  alu_monitor::type_id::create("alu_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            alu_sqr =  new("alu_sqr", this); 
            alu_drv =  alu_driver::type_id::create("alu_drv", this);
        end
    endfunction : build_phase
 
    function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       // The driver port and sequencer export are connected during the connect phase.
       if (get_is_active() == UVM_ACTIVE) begin
           alu_drv.seq_item_port.connect(alu_sqr.seq_item_export);
       end
    endfunction : connect_phase

 endclass :  alu_agent
 `endif // __ALU_AGENT__SVH