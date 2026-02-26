`ifndef __DATAMEMORYCPUMONITOR__SVH
    `define __DATAMEMORYCPUMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the CPU pipeline side of the DataMemory.
//              Observes memory requests when they are issued (MemoryRead or
//              MemoryWrite asserted while not stalling) and captures the
//              response when the transaction completes (stall deasserts).
//              Publishes completed transactions to the scoreboard via cpu_ap.
//-----------------------------------------------------------------------------
class DataMemoryCPUMonitor extends uvm_monitor;
    typedef DataMemoryCPUMonitor this_type_t;
    `uvm_component_utils(DataMemoryCPUMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual DataMemoryInterface intf;
    DataMemoryConfig            cfg;
    uvm_analysis_port #(DataMemoryCPUSequenceItem) cpu_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_ap = new("cpu_ap", this);
        if (!uvm_config_db#(virtual DataMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("DataMemoryCPUMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(DataMemoryConfig)::get(this, "", "DataMemoryConfig", cfg))
            `uvm_fatal("DataMemoryCPUMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        DataMemoryCPUSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            @(posedge intf.clk);

            // Detect a new request: Read or Write is asserted
            if (intf.MemoryRead || intf.MemoryWrite) begin
                item = DataMemoryCPUSequenceItem::type_id::create("cpu_item");
                item.opcode     = intf.MemoryOpCode;
                item.address    = intf.MemoryAddress;
                item.write_data = intf.MemoryWriteData;
                item.reg_data   = intf.MemoryRegData;
                item.is_read    = intf.MemoryRead;
                item.is_write   = intf.MemoryWrite;

                // Check for immediate fault/SC fail (combinational outputs)
                item.align_fault = intf.MemoryAlignFault;
                item.sc_fail     = intf.MemorySCFail;

                if (item.align_fault || item.sc_fail) begin
                    // Fault/SC-fail: no bus transaction, publish immediately
                    item.stall     = 1'b0;
                    item.read_data = 32'h0;
                    `uvm_info("DataMemoryCPUMonitor", $sformatf("FAULT/SC_FAIL: %s", item.convert2string()), UVM_HIGH)
                    cpu_ap.write(item);
                end
                else begin
                    // Normal transaction: wait for stall to deassert
                    // (transaction completes when FSM returns to IDLE)
                    @(posedge intf.clk);  // S_IDLE -> S_ADDR
                    @(posedge intf.clk);  // S_ADDR -> S_DATA

                    // Wait for HREADY (may have wait states)
                    while (intf.MemoryStall) @(posedge intf.clk);

                    // Capture response on the cycle stall goes low
                    item.read_data = intf.MemoryReadData;
                    item.stall     = intf.MemoryStall;

                    `uvm_info("DataMemoryCPUMonitor", $sformatf("COMPLETE: %s", item.convert2string()), UVM_HIGH)
                    cpu_ap.write(item);
                end
            end
        end
    endtask : monitor

endclass : DataMemoryCPUMonitor
`endif // __DATAMEMORYCPUMONITOR__SVH
