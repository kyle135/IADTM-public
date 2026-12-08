//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:        Kyle D. Gilsdorf
// Module Name:     apb_agent
// Description:     UVM Agent
//-------------------------------------------------------------------------------------------------
`ifndef __APBAGENT__SVH
   `define __APBAGENT__SVH
//-----------------------------------------------------------------------------
// Agent
//-----------------------------------------------------------------------------
class  apb_agent extends uvm_agent;
    typedef  apb_agent this_type_t;
    `uvm_component_utils(apb_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_sequencer apb_sqr;
    apb_driver    apb_drv;
    apb_monitor   apb_mon;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_agent", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        // The driver and, sequencer and monitor are created during the build phase.
        // Create the driver with new() and not the factory. This is because we are not making 
        // any change to the Sequencer.
        apb_sqr =  new("apb_sqr", this); 
        apb_drv =  apb_driver::type_id::create("apb_drv", this);
        apb_mon =  apb_monitor::type_id::create("apb_mon", this);
    endfunction : build_phase
 
    function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       // The driver port and sequencer export are connected during the connect phase.
       apb_drv.seq_item_port.connect(apb_sqr.seq_item_export);
    endfunction : connect_phase

 endclass :  apb_agent
 `endif // __APBAGENT__SVH