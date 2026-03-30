`ifndef __ASYNCHRONOUSFIFOWRITEDRIVER__SVH
    `define __ASYNCHRONOUSFIFOWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the write side of the AsynchronousFIFO.
//              Receives write sequence items from the sequencer, waits for
//              the FIFO to not be full, then drives wena/wdat on the write
//              clock domain.
//-----------------------------------------------------------------------------
class asynchronous_fifo_write_driver extends uvm_driver #(asynchronous_fifo_write_sequence_item);
    typedef asynchronous_fifo_write_driver this_type_t;
    `uvm_component_utils(asynchronous_fifo_write_driver)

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
            `uvm_fatal("asynchronous_fifo_write_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(asynchronous_fifo_config)::get(this, "", "asynchronous_fifo_config", cfg))
            `uvm_fatal("asynchronous_fifo_write_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        asynchronous_fifo_write_sequence_item item;
        intf.reset_write_inputs();

        // Wait for reset deassertion
        @(posedge intf.wrstn);
        @(posedge intf.wclk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait for FIFO to have space
            while (intf.full) @(posedge intf.wclk);

            // Drive write data (setup between clock edges)
            #1;
            intf.drive_write(1'b1, item.wdat);

            // Wait for DUT to sample on next posedge
            @(posedge intf.wclk);
            #1;

            // Deassert write enable
            intf.drive_write(1'b0, {cfg.D{1'b0}});

            `uvm_info("asynchronous_fifo_write_driver", $sformatf("Wrote: wdat=0x%08h", item.wdat), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : asynchronous_fifo_write_driver
`endif // __ASYNCHRONOUSFIFOWRITEDRIVER__SVH
