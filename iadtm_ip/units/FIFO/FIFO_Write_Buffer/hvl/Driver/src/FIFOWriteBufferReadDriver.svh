`ifndef __FIFOWRITEBUFFERREADDRIVER__SVH
    `define __FIFOWRITEBUFFERREADDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the downstream side of the FIFO_Write_Buffer
//              testbench. Controls out_fifo_full to simulate downstream
//              backpressure. Each sequence item specifies whether full should
//              be asserted and an optional delay.
//-----------------------------------------------------------------------------
class FIFOWriteBufferReadDriver extends uvm_driver #(FIFOWriteBufferReadSequenceItem);
    typedef FIFOWriteBufferReadDriver this_type_t;
    `uvm_component_utils(FIFOWriteBufferReadDriver)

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
            `uvm_fatal("FIFOWriteBufferReadDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFOWriteBufferConfig)::get(this, "", "FIFOWriteBufferConfig", cfg))
            `uvm_fatal("FIFOWriteBufferReadDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFOWriteBufferReadSequenceItem item;
        intf.reset_downstream_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Optional delay before changing backpressure
            repeat (item.full_delay) @(posedge intf.clk);

            // Drive downstream full (backpressure)
            #1;
            intf.drive_downstream_full(item.full);

            // Hold for one cycle
            @(posedge intf.clk);

            #1;
            // Return to accepting state
            intf.drive_downstream_full(1'b0);

            `uvm_info("FIFOWriteBufferReadDriver",
                $sformatf("full=%0b delay=%0d", item.full, item.full_delay), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFOWriteBufferReadDriver
`endif // __FIFOWRITEBUFFERREADDRIVER__SVH
