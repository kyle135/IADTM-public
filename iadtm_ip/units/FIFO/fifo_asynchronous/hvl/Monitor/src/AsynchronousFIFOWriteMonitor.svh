`ifndef __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
    `define __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the write side of the AsynchronousFIFO.
//              Samples wena and wdat at each posedge wclk. When a valid
//              write is detected (wena=1 while not in reset), publishes
//              the write data to the scoreboard via analysis port.
//-----------------------------------------------------------------------------
class AsynchronousFIFOWriteMonitor extends uvm_monitor;
    typedef AsynchronousFIFOWriteMonitor this_type_t;
    `uvm_component_utils(AsynchronousFIFOWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual AsynchronousFIFOInterface                           intf;
    AsynchronousFIFOConfig                                      cfg;
    uvm_analysis_port #(AsynchronousFIFOWriteSequenceItem)      wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AsynchronousFIFOWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(AsynchronousFIFOConfig)::get(this, "", "AsynchronousFIFOConfig", cfg))
            `uvm_fatal("AsynchronousFIFOWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual AsynchronousFIFOInterface)::get(this, "", "intf", intf))
            `uvm_fatal("AsynchronousFIFOWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        AsynchronousFIFOWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.wrstn);

        forever begin
            @(posedge intf.wclk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.wrstn && intf.wena && !intf.full) begin
                item = AsynchronousFIFOWriteSequenceItem::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("AsynchronousFIFOWriteMonitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : AsynchronousFIFOWriteMonitor
`endif // __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
