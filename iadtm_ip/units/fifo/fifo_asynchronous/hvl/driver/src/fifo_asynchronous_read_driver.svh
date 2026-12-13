`ifndef __FIFO_ASYNCHRONOUS_READ_DRIVER__SVH
    `define __FIFO_ASYNCHRONOUS_READ_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the read side of the AsynchronousFIFO.
//              Receives read sequence items from the sequencer, waits for
//              the FIFO to not be empty, then asserts rena on the read
//              clock domain.
//-----------------------------------------------------------------------------
class fifo_asynchronous_read_driver extends uvm_driver #(fifo_asynchronous_read_sequence_item);
    typedef fifo_asynchronous_read_driver this_type_t;
    `uvm_component_utils(fifo_asynchronous_read_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_asynchronous_interface               intf;
    fifo_asynchronous_config                          cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fifo_asynchronous_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_asynchronous_read_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(fifo_asynchronous_config)::get(this, "", "fifo_asynchronous_config", cfg))
            `uvm_fatal("fifo_asynchronous_read_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        fifo_asynchronous_read_sequence_item item;
        intf.reset_read_inputs();

        // Wait for reset deassertion
        @(posedge intf.rrst_n);
        @(posedge intf.rclk);

        forever begin
            seq_item_port.get_next_item(item);

            // Raise rena 1 after an edge, never on one: raised at an edge's own time
            // step, the DUT took that edge as a read too, and one item became two
            // reads (BUG-085).
            @(posedge intf.rclk);
            #1;
            intf.drive_read(1'b1);

            // Hold it until the edge where the DUT accepts the read (not empty)
            do @(posedge intf.rclk); while (intf.empty);
            #1;

            // Deassert read enable
            intf.drive_read(1'b0);

            `uvm_info("asynchronous_fifo_read_driver", "Read requested", UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : fifo_asynchronous_read_driver
`endif // __FIFO_ASYNCHRONOUS_READ_DRIVER__SVH
