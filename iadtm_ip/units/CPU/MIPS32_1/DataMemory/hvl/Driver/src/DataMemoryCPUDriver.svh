`ifndef __DATAMEMORYCPUDRIVER__SVH
    `define __DATAMEMORYCPUDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the CPU pipeline side of the DataMemory. Drives
//              memory requests (opcode, address, data, read/write) and waits
//              for the DUT to de-assert MemoryStall before issuing the next.
//-----------------------------------------------------------------------------
class DataMemoryCPUDriver extends uvm_driver #(DataMemoryCPUSequenceItem);
    typedef DataMemoryCPUDriver this_type_t;
    `uvm_component_utils(DataMemoryCPUDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual DataMemoryInterface intf;
    DataMemoryConfig            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual DataMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("DataMemoryCPUDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(DataMemoryConfig)::get(this, "", "DataMemoryConfig", cfg))
            `uvm_fatal("DataMemoryCPUDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        DataMemoryCPUSequenceItem item;
        intf.reset_cpu_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Wait until DUT is not stalling (FSM is idle)
            while (intf.MemoryStall) @(posedge intf.clk);

            // Drive the request
            #1;
            intf.drive_cpu_request(
                item.opcode,
                item.address,
                item.write_data,
                item.reg_data,
                item.is_read,
                item.is_write
            );

            // Hold for one clock cycle (DUT samples)
            @(posedge intf.clk);

            // Wait for the transaction to complete (stall goes low)
            while (intf.MemoryStall) @(posedge intf.clk);

            // Deassert request
            #1;
            intf.reset_cpu_inputs();

            `uvm_info("DataMemoryCPUDriver", $sformatf("Drove: %s", item.convert2string()), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : DataMemoryCPUDriver
`endif // __DATAMEMORYCPUDRIVER__SVH
