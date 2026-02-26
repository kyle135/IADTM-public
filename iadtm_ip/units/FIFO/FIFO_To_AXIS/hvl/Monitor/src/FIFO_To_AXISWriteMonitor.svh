`ifndef __FIFO_TO_AXISWRITEMONITOR__SVH
    `define __FIFO_TO_AXISWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO write side. Samples wena and wdat at
//              each posedge wclk. When a valid write is detected (wena=1 and
//              not full), publishes write data to the scoreboard via analysis
//              port.
//-----------------------------------------------------------------------------
class FIFO_To_AXISWriteMonitor extends uvm_monitor;
    typedef FIFO_To_AXISWriteMonitor this_type_t;
    `uvm_component_utils(FIFO_To_AXISWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_To_AXISInterface                           intf;
    FIFO_To_AXISConfig                                      cfg;
    uvm_analysis_port #(FIFO_To_AXISWriteSequenceItem)      wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_To_AXISWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFO_To_AXISConfig)::get(this, "", "FIFO_To_AXISConfig", cfg))
            `uvm_fatal("FIFO_To_AXISWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFO_To_AXISInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_To_AXISWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFO_To_AXISWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.wrstn);

        forever begin
            @(posedge intf.wclk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.wrstn && intf.wena && !intf.full) begin
                item = FIFO_To_AXISWriteSequenceItem::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("FIFO_To_AXISWriteMonitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFO_To_AXISWriteMonitor
`endif // __FIFO_TO_AXISWRITEMONITOR__SVH
