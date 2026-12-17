// Author: Kyle D. Gilsdorf
`ifndef __BIT_WISE_MONITOR_SVH__
    `define __BIT_WISE_MONITOR_SVH__
class bit_wise_monitor extends uvm_monitor;
    typedef bit_wise_monitor this_type_t;
    `uvm_component_utils(bit_wise_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual bit_wise_interface intf;
    bit_wise_config            cfg;
    // The monitor is a publisher as it broadcasts the ouput of the dut. 
    uvm_analysis_port #(bit_wise_sequence_item) out_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------        
    function new (string name = "bit_wise_monitor", uvm_component parent);
        super.new (name, parent);
        out_ap = new ("out_ap", this);
    endfunction : new
     
    function void build_phase ( uvm_phase phase );
        super.build_phase ( phase );
        if ( !uvm_config_db#(bit_wise_config)::get(this, "", "cfg", cfg ) )
            `uvm_fatal ("bit_wise_monitor", { "Configuration object must be set for ", get_full_name ( ), ".cfg" });
        
        if ( !uvm_config_db#(virtual bit_wise_interface)::get(this, "", "intf", intf ) )
            `uvm_fatal ("bit_wise_monitor", {"Virtual interface must be set for ", get_full_name ( ), ".intf" });

    endfunction : build_phase
     
    task run_phase(uvm_phase phase);
        monitor( );
    endtask : run_phase
     
    virtual task monitor ( );
        bit_wise_sequence_item item;
        item = bit_wise_sequence_item::type_id::create("item");
     
        forever begin
            // Wait for an event to be triggered
            cfg.capture.wait_trigger ( );
     
            // Wait 1 unit time for the AND gate to propagate result.
            #1 intf.capture_outputs ( item.c );
            `uvm_info ( "bit_wise_monitor", item.sprint(), UVM_LOW );
            // Write into scoreboard
            out_ap.write ( item );
        end
    endtask : monitor

endclass : bit_wise_monitor
`endif // __BIT_WISE_MONITOR_SVH__