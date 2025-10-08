//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     ALU_Agent
// Description:     UVM Agent
//-------------------------------------------------------------------------------------------------
`ifndef __ALU_AGENT__SVH
   `define __ALU_AGENT__SVH
//-----------------------------------------------------------------------------
// Agent
//-----------------------------------------------------------------------------
class  ALU_Agent extends uvm_agent;
    typedef  ALU_Agent this_type_t;
    `uvm_component_utils(ALU_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ALU_Sequencer alu_sqr;
    ALU_Driver    alu_drv;
    ALU_Monitor   alu_mon;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ALU_Agent", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        // The driver and, sequencer and monitor are created during the build phase.
        // Create the driver with new() and not the factory. This is because we are not making 
        // any change to the Sequencer.
        alu_sqr =  new("alu_sqr", this); 
        alu_drv =  ALU_Driver::type_id::create("alu_drv", this);
        alu_mon =  ALU_Monitor::type_id::create("alu_mon", this);
    endfunction : build_phase
 
    function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       // The driver port and sequencer export are connected during the connect phase.
       alu_drv.seq_item_port.connect(alu_sqr.seq_item_export);
    endfunction : connect_phase

 endclass :  ALU_Agent
 `endif // __ALU_AGENT__SVH