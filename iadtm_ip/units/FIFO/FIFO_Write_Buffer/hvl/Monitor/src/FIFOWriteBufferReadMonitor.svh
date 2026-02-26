`ifndef __FIFOWRITEBUFFERREADMONITOR__SVH
    `define __FIFOWRITEBUFFERREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the downstream output side. Detects valid
//              writes (out_fifo_wena & ~out_fifo_full) and captures
//              out_fifo_wdata. Publishes captured data to the scoreboard.
//-----------------------------------------------------------------------------
class FIFOWriteBufferReadMonitor extends uvm_monitor;
    typedef FIFOWriteBufferReadMonitor this_type_t;
    `uvm_component_utils(FIFOWriteBufferReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOWriteBufferInterface                              intf;
    FIFOWriteBufferConfig                                         cfg;
    uvm_analysis_port #(FIFOWriteBufferReadSequenceItem)          rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOWriteBufferReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOWriteBufferConfig)::get(this, "", "FIFOWriteBufferConfig", cfg))
            `uvm_fatal("FIFOWriteBufferReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFOWriteBufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOWriteBufferReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFOWriteBufferReadSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // Capture when DUT is outputting valid data and downstream accepts
            if (intf.rstn && intf.out_fifo_wena && !intf.out_fifo_full) begin
                item = FIFOWriteBufferReadSequenceItem::type_id::create("item");
                item.wdata = intf.out_fifo_wdata;
                `uvm_info("FIFOWriteBufferReadMonitor",
                    $sformatf("Output captured: wdata=0x%016h", item.wdata), UVM_HIGH)
                rd_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFOWriteBufferReadMonitor
`endif // __FIFOWRITEBUFFERREADMONITOR__SVH
