`ifndef __FIFO_READ_BUFFERWRITEDRIVER__SVH
    `define __FIFO_READ_BUFFERWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the upstream FIFO write side. Receives write
//              sequence items from the sequencer, waits for the FIFO to not
//              be full, then drives wena/wdat on the clock domain.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferWriteDriver extends uvm_driver #(FIFO_Read_BufferWriteSequenceItem);
    typedef FIFO_Read_BufferWriteDriver this_type_t;
    `uvm_component_utils(FIFO_Read_BufferWriteDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_Read_BufferInterface               intf;
    FIFO_Read_BufferConfig                          cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FIFO_Read_BufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_Read_BufferWriteDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal("FIFO_Read_BufferWriteDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFO_Read_BufferWriteSequenceItem item;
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

            `uvm_info("FIFO_Read_BufferWriteDriver", $sformatf("Wrote: wdat=0x%08h", item.wdat), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFO_Read_BufferWriteDriver
`endif // __FIFO_READ_BUFFERWRITEDRIVER__SVH
