// Author: Kyle D. Gilsdorf
`ifndef __BIT_WISE_DRIVER_SVH__
    `define __BIT_WISE_DRIVER_SVH__
//---------------------------------------------------------------------------------
// Driver
//---------------------------------------------------------------------------------
class bit_wise_driver extends uvm_driver #(bit_wise_sequence_item);
    typedef bit_wise_driver this_type_t;
    `uvm_component_utils(bit_wise_driver)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------    
    virtual bit_wise_interface                 intf;
    bit_wise_config                            cfg; 
    uvm_analysis_port #(bit_wise_sequence_item) in_ap;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    function new ( string name = "bit_wise_driver", uvm_component parent );
       super.new ( name, parent );
 
       in_ap = new ( "in_ap", this );
    endfunction : new
 
    function void build_phase ( uvm_phase phase );
       super.build_phase ( phase );

        if (!uvm_config_db#(virtual bit_wise_interface)::get (this, "", "intf", intf))
            `uvm_fatal ("bit_wise_driver", { "Virtual interface must be set for ", get_full_name ( ), ".intf"})
        if (!uvm_config_db#(bit_wise_config)::get (this, "", "cfg", cfg))
            `uvm_fatal ("bit_wise_driver", { "Configuration Object connect be set for ", get_full_name ( ), ".cfg"})
    endfunction : build_phase
 
    task run_phase ( uvm_phase phase );
        drive ( );
    endtask : run_phase
 
    virtual task drive ( );
        bit_wise_sequence_item item;
        intf.drive_inputs ( 1'b0, 1'b0 );
 
        forever begin
            seq_item_port.get_next_item ( item );
 
            `uvm_info ("bit_wise_driver", item.sprint(), UVM_LOW );
            intf.drive_inputs ( item.a, item.b );
 
            // Ping the event so that the monitor knows to capture the output
            cfg.capture.trigger();
            in_ap.write(item);
            seq_item_port.item_done();
            #10;
        end
    endtask : drive
 endclass : bit_wise_driver
 `endif // __BIT_WISE_DRIVER_SVH__