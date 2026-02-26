`ifndef __SYNCHRONOUSFIFOWRITEMONITOR__SVH
    `define __SYNCHRONOUSFIFOWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO write side. Samples wena and wdat at
//              each posedge clk. When a valid write is detected (wena=1 and
//              not full), publishes write data to the scoreboard via analysis
//              port.
//-----------------------------------------------------------------------------
class SynchronousFIFOWriteMonitor extends uvm_monitor;
    typedef SynchronousFIFOWriteMonitor this_type_t;
    `uvm_component_utils(SynchronousFIFOWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual SynchronousFIFOInterface                            intf;
    SynchronousFIFOConfig                                       cfg;
    uvm_analysis_port #(SynchronousFIFOWriteSequenceItem)       wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "SynchronousFIFOWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(SynchronousFIFOConfig)::get(this, "", "SynchronousFIFOConfig", cfg))
            `uvm_fatal("SynchronousFIFOWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual SynchronousFIFOInterface)::get(this, "", "intf", intf))
            `uvm_fatal("SynchronousFIFOWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        SynchronousFIFOWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.rstn && intf.wena && !intf.full) begin
                item = SynchronousFIFOWriteSequenceItem::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("SynchronousFIFOWriteMonitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : SynchronousFIFOWriteMonitor
`endif // __SYNCHRONOUSFIFOWRITEMONITOR__SVH
