`ifndef __FIFOWRITEBUFFERWRITEMONITOR__SVH
    `define __FIFOWRITEBUFFERWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the upstream write side. Samples in_fifo_wena
//              and in_fifo_wdata at each posedge clk. When a valid write is
//              detected (wena=1 and not full), publishes write data to the
//              scoreboard via analysis port.
//-----------------------------------------------------------------------------
class FIFOWriteBufferWriteMonitor extends uvm_monitor;
    typedef FIFOWriteBufferWriteMonitor this_type_t;
    `uvm_component_utils(FIFOWriteBufferWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOWriteBufferInterface                                intf;
    FIFOWriteBufferConfig                                           cfg;
    uvm_analysis_port #(FIFOWriteBufferWriteSequenceItem)           wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOWriteBufferWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOWriteBufferConfig)::get(this, "", "FIFOWriteBufferConfig", cfg))
            `uvm_fatal("FIFOWriteBufferWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFOWriteBufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOWriteBufferWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFOWriteBufferWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            // Sample at posedge — wena and wdata were set up before this edge
            if (intf.rstn && intf.in_fifo_wena && !intf.in_fifo_full) begin
                item = FIFOWriteBufferWriteSequenceItem::type_id::create("item");
                item.wdata = intf.in_fifo_wdata;
                item.full  = intf.in_fifo_full;
                `uvm_info("FIFOWriteBufferWriteMonitor",
                    $sformatf("Write captured: wdata=0x%016h", item.wdata), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFOWriteBufferWriteMonitor
`endif // __FIFOWRITEBUFFERWRITEMONITOR__SVH
