`ifndef __FIFO_TO_AXISWRITEDRIVER__SVH
    `define __FIFO_TO_AXISWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the FIFO write side of the FIFO_To_AXIS
//              testbench. Receives write sequence items from the sequencer,
//              waits for the FIFO to not be full, then drives wena/wdat on
//              the write clock domain.
//-----------------------------------------------------------------------------
class FIFO_To_AXISWriteDriver extends uvm_driver #(FIFO_To_AXISWriteSequenceItem);
    typedef FIFO_To_AXISWriteDriver this_type_t;
    `uvm_component_utils(FIFO_To_AXISWriteDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_To_AXISInterface               intf;
    FIFO_To_AXISConfig                          cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FIFO_To_AXISInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_To_AXISWriteDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFO_To_AXISConfig)::get(this, "", "FIFO_To_AXISConfig", cfg))
            `uvm_fatal("FIFO_To_AXISWriteDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFO_To_AXISWriteSequenceItem item;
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
            intf.drive_write(1'b0, {cfg.AXD{1'b0}});

            `uvm_info("FIFO_To_AXISWriteDriver", $sformatf("Wrote: wdat=0x%08h", item.wdat), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFO_To_AXISWriteDriver
`endif // __FIFO_TO_AXISWRITEDRIVER__SVH
