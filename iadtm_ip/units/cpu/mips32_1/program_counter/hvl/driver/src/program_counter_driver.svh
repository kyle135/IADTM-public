`ifndef __PROGRAM_COUNTER_DRIVER__SVH
    `define __PROGRAM_COUNTER_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_driver
// Description:  UVM Driver for program_counter testbench. Drives instruction,
//               zero, jump, and branch signals onto the interface.
//-----------------------------------------------------------------------------
class program_counter_driver extends uvm_driver #(program_counter_sequence_item);
    typedef program_counter_driver this_type_t;
    `uvm_component_utils(program_counter_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual program_counter_interface                    pc_intf;
    program_counter_config                               pc_cfg;
    uvm_analysis_port #(program_counter_sequence_item)    drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual program_counter_interface)::get(this, "", "pc_intf", pc_intf))
            `uvm_fatal("program_counter_driver", {"Virtual interface must be set for ", get_full_name(), "pc_intf"})
        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_driver", {"Configuration Object must be set for ", get_full_name(), "pc_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(pc_intf.i_rst_n === 1'b1);
        @(posedge pc_intf.i_clk);
        drive();
    endtask : run_phase

    virtual task drive();
        program_counter_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);
            pc_intf.drive_inputs(
                item.instruction,
                item.zero,
                item.jump,
                item.branch,
                item.jump_target
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge pc_intf.i_clk);
        end
    endtask : drive

endclass : program_counter_driver
`endif // __PROGRAM_COUNTER_DRIVER__SVH
