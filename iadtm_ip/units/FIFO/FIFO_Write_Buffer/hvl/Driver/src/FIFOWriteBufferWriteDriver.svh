`ifndef __FIFOWRITEBUFFERWRITEDRIVER__SVH
    `define __FIFOWRITEBUFFERWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the upstream write side of the FIFO_Write_Buffer
//              testbench. Receives write sequence items from the sequencer,
//              waits for the buffer to not report full, then drives
//              in_fifo_wena/in_fifo_wdata.
//-----------------------------------------------------------------------------
class FIFOWriteBufferWriteDriver extends uvm_driver #(FIFOWriteBufferWriteSequenceItem);
    typedef FIFOWriteBufferWriteDriver this_type_t;
    `uvm_component_utils(FIFOWriteBufferWriteDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOWriteBufferInterface            intf;
    FIFOWriteBufferConfig                       cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FIFOWriteBufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOWriteBufferWriteDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFOWriteBufferConfig)::get(this, "", "FIFOWriteBufferConfig", cfg))
            `uvm_fatal("FIFOWriteBufferWriteDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFOWriteBufferWriteSequenceItem item;
        intf.reset_upstream_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait for buffer to have space (full deasserted)
            while (intf.in_fifo_full) @(posedge intf.clk);

            // Drive write data (setup between clock edges)
            #1;
            intf.drive_upstream_write(1'b1, item.wdata);

            // Wait for DUT to sample on next posedge
            @(posedge intf.clk);
            #1;

            // Deassert write enable
            intf.drive_upstream_write(1'b0, {cfg.AXD{1'b0}});

            `uvm_info("FIFOWriteBufferWriteDriver",
                $sformatf("Wrote: wdata=0x%016h", item.wdata), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFOWriteBufferWriteDriver
`endif // __FIFOWRITEBUFFERWRITEDRIVER__SVH
