// Author: Kyle D. Gilsdorf
`ifndef __LOGICAL_MONITOR_SVH__
    `define __LOGICAL_MONITOR_SVH__
class logical_monitor extends uvm_monitor;
    typedef logical_monitor this_type_t;
    `uvm_component_utils(logical_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual logical_interface intf;
    logical_config            cfg;
    // The monitor is a publisher as it broadcasts the ouput of the dut. 
    uvm_analysis_port #(logical_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------        
    function new (string name = "logical_monitor", uvm_component parent);
        super.new (name, parent);
        out_ap = new ("out_ap", this);
    endfunction : new
     
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        if ( !uvm_config_db#(logical_config)::get(this, "", "cfg", cfg ) )
            `uvm_fatal ("logical_monitor", { "Configuration object must be set for ", get_full_name ( ), ".cfg" });
        
        if ( !uvm_config_db#(virtual logical_interface)::get(this, "", "intf", intf ) )
            `uvm_fatal ("logical_monitor", {"Virtual interface must be set for ", get_full_name ( ), ".intf" });

    endfunction : build_phase
     
    task run_phase(uvm_phase phase);
        monitor( );
    endtask : run_phase
     
    virtual task monitor ( );
        logical_sequence_item item;
        item = logical_sequence_item::type_id::create("item");
     
        forever begin
            // Wait for an event to be triggered
            cfg.capture.wait_trigger ( );
     
            // Wait 1 unit time for the AND gate to propagate result.
            #1 intf.capture_outputs ( item.c );
            `uvm_info ( "logical_monitor", item.sprint(), UVM_LOW );
            // Write into scoreboard
            out_ap.write ( item );
        end
    endtask : monitor

endclass : logical_monitor
`endif // __LOGICAL_MONITOR_SVH__