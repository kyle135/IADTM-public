`ifndef __FIFO_ASYNCHRONOUS_WRITE_DRIVER__SVH
    `define __FIFO_ASYNCHRONOUS_WRITE_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the write side of the AsynchronousFIFO.
//              Receives write sequence items from the sequencer, waits for
//              the FIFO to not be full, then drives wena/wdat on the write
//              clock domain.
//-----------------------------------------------------------------------------
class fifo_asynchronous_write_driver extends uvm_driver #(fifo_asynchronous_write_sequence_item);
    typedef fifo_asynchronous_write_driver this_type_t;
    `uvm_component_utils(fifo_asynchronous_write_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_asynchronous_interface intf;
    fifo_asynchronous_config            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fifo_asynchronous_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_asynchronous_write_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(fifo_asynchronous_config)::get(this, "", "fifo_asynchronous_config", cfg))
            `uvm_fatal("fifo_asynchronous_write_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        fifo_asynchronous_write_sequence_item item;
        intf.reset_write_inputs();

        // Wait for reset deassertion
        @(posedge intf.wrst_n);
        @(posedge intf.wclk);

        forever begin
            seq_item_port.get_next_item(item);

            // Drive the write 1 after an edge, never on one (see the read driver,
            // BUG-085), and hold it until the edge where the DUT accepts it (not full)
            @(posedge intf.wclk);
            #1;
            intf.drive_write(1'b1, item.wdat);

            do @(posedge intf.wclk); while (intf.full);
            #1;

            // Deassert write enable
            intf.drive_write(1'b0, {32{1'b0}}); // AXD is a parameter, but repetition multiplier must be constant in QuestaSim

            `uvm_info("fifo_asynchronous_write_driver", $sformatf("Wrote: wdat=0x%08h", item.wdat), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : fifo_asynchronous_write_driver
`endif // __FIFO_ASYNCHRONOUS_WRITE_DRIVER__SVH
