`ifndef __DATAMEMORYCPUDRIVER__SVH
    `define __DATAMEMORYCPUDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the CPU pipeline side of the data_memory. Drives
//              memory requests (opcode, address, data, read/write) and waits
//              for the DUT to de-assert memory_stall before issuing the next.
//-----------------------------------------------------------------------------
class data_memory_cpu_driver extends uvm_driver #(data_memory_cpu_sequence_item);
    typedef data_memory_cpu_driver this_type_t;
    `uvm_component_utils(data_memory_cpu_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual data_memory_interface intf;
    data_memory_config            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual data_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("data_memory_cpu_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(data_memory_config)::get(this, "", "data_memory_config", cfg))
            `uvm_fatal("data_memory_cpu_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        data_memory_cpu_sequence_item item;
        intf.reset_cpu_inputs();

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait until DUT is not stalling (FSM is idle)
            while (intf.memory_stall) @(posedge intf.i_clk);

            // Drive the request
            #1;
            intf.drive_cpu_request(
                item.opcode,
                item.address,
                item.write_data,
                item.reg_data,
                item.is_read,
                item.is_write
            );

            // Hold for one clock cycle (DUT samples)
            @(posedge intf.i_clk);

            // Wait for the transaction to complete (stall goes low)
            while (intf.memory_stall) @(posedge intf.i_clk);

            // Deassert request
            #1;
            intf.reset_cpu_inputs();

            `uvm_info("data_memory_cpu_driver", $sformatf("Drove: %s", item.convert2string()), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : data_memory_cpu_driver
`endif // __DATAMEMORYCPUDRIVER__SVH
