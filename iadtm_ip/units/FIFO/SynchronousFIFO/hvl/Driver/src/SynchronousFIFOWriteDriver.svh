`ifndef __SYNCHRONOUSFIFOWRITEDRIVER__SVH
    `define __SYNCHRONOUSFIFOWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the FIFO write side of the SynchronousFIFO
//              testbench. Receives write sequence items from the sequencer,
//              waits for the FIFO to not be full, then drives wena/wdat.
//-----------------------------------------------------------------------------
class SynchronousFIFOWriteDriver extends uvm_driver #(SynchronousFIFOWriteSequenceItem);
    typedef SynchronousFIFOWriteDriver this_type_t;
    `uvm_component_utils(SynchronousFIFOWriteDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual SynchronousFIFOInterface                intf;
    SynchronousFIFOConfig                           cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual SynchronousFIFOInterface)::get(this, "", "intf", intf))
            `uvm_fatal("SynchronousFIFOWriteDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(SynchronousFIFOConfig)::get(this, "", "SynchronousFIFOConfig", cfg))
            `uvm_fatal("SynchronousFIFOWriteDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        SynchronousFIFOWriteSequenceItem item;
        intf.reset_write_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait for FIFO to have space
            while (intf.full) @(posedge intf.clk);

            // Drive write data (setup between clock edges)
            #1;
            intf.drive_write(1'b1, item.wdat);

            // Wait for DUT to sample on next posedge
            @(posedge intf.clk);
            #1;

            // Deassert write enable
            intf.drive_write(1'b0, {cfg.AXD{1'b0}});

            `uvm_info("SynchronousFIFOWriteDriver", $sformatf("Wrote: wdat=0x%08h", item.wdat), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : SynchronousFIFOWriteDriver
`endif // __SYNCHRONOUSFIFOWRITEDRIVER__SVH
