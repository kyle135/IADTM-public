`ifndef __FIFO_READ_BUFFERREADDRIVER__SVH
    `define __FIFO_READ_BUFFERREADDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the downstream buffered read side. Controls
//              out_fifo_rena to simulate consumer backpressure. Each sequence
//              item specifies an optional delay before asserting rena.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferReadDriver extends uvm_driver #(FIFO_Read_BufferReadSequenceItem);
    typedef FIFO_Read_BufferReadDriver this_type_t;
    `uvm_component_utils(FIFO_Read_BufferReadDriver)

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
            `uvm_fatal("FIFO_Read_BufferReadDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal("FIFO_Read_BufferReadDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFO_Read_BufferReadSequenceItem item;
        intf.reset_read_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Optional delay before asserting rena (backpressure)
            repeat (item.rena_delay) @(posedge intf.clk);

            // Wait for buffer to have data
            while (intf.out_fifo_empty) @(posedge intf.clk);

            // Assert read enable
            #1;
            intf.drive_read_enable(1'b1);

            // Wait for DUT to present data
            @(posedge intf.clk);
            #1;

            // Deassert read enable
            intf.drive_read_enable(1'b0);

            `uvm_info("FIFO_Read_BufferReadDriver",
                $sformatf("Read requested, delay=%0d", item.rena_delay), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFO_Read_BufferReadDriver
`endif // __FIFO_READ_BUFFERREADDRIVER__SVH
