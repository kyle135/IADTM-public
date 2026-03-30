`ifndef __ASYNCHRONOUSFIFOREADDRIVER__SVH
    `define __ASYNCHRONOUSFIFOREADDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the read side of the AsynchronousFIFO.
//              Receives read sequence items from the sequencer, waits for
//              the FIFO to not be empty, then asserts rena on the read
//              clock domain.
//-----------------------------------------------------------------------------
class asynchronous_fifo_read_driver extends uvm_driver #(asynchronous_fifo_read_sequence_item);
    typedef asynchronous_fifo_read_driver this_type_t;
    `uvm_component_utils(asynchronous_fifo_read_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual asynchronous_fifo_interface               intf;
    asynchronous_fifo_config                          cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual asynchronous_fifo_interface)::get(this, "", "intf", intf))
            `uvm_fatal("asynchronous_fifo_read_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(asynchronous_fifo_config)::get(this, "", "asynchronous_fifo_config", cfg))
            `uvm_fatal("asynchronous_fifo_read_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        asynchronous_fifo_read_sequence_item item;
        intf.reset_read_inputs();

        // Wait for reset deassertion
        @(posedge intf.rrstn);
        @(posedge intf.rclk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait for FIFO to have data
            while (intf.empty) @(posedge intf.rclk);

            // Assert read enable (setup between clock edges)
            #1;
            intf.drive_read(1'b1);

            // Wait for DUT to sample rena and latch rdat
            @(posedge intf.rclk);
            #1;

            // Deassert read enable
            intf.drive_read(1'b0);

            `uvm_info("asynchronous_fifo_read_driver", "Read requested", UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : asynchronous_fifo_read_driver
`endif // __ASYNCHRONOUSFIFOREADDRIVER__SVH
