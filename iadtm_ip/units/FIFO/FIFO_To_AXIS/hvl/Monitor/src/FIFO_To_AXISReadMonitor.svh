`ifndef __FIFO_TO_AXISREADMONITOR__SVH
    `define __FIFO_TO_AXISREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AXI-Stream output side. Detects AXI-Stream
//              handshakes (tvalid & tready both high) at posedge clk and
//              publishes the transferred tdata to the scoreboard.
//-----------------------------------------------------------------------------
class FIFO_To_AXISReadMonitor extends uvm_monitor;
    typedef FIFO_To_AXISReadMonitor this_type_t;
    `uvm_component_utils(FIFO_To_AXISReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_To_AXISInterface                          intf;
    FIFO_To_AXISConfig                                     cfg;
    uvm_analysis_port #(FIFO_To_AXISReadSequenceItem)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_To_AXISReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFO_To_AXISConfig)::get(this, "", "FIFO_To_AXISConfig", cfg))
            `uvm_fatal("FIFO_To_AXISReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFO_To_AXISInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_To_AXISReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFO_To_AXISReadSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // AXI-Stream handshake: tvalid & tready both high
            if (intf.rstn && intf.axis_tvalid && intf.axis_tready) begin
                item = FIFO_To_AXISReadSequenceItem::type_id::create("item");
                item.tdata = intf.axis_tdata;
                `uvm_info("FIFO_To_AXISReadMonitor",
                    $sformatf("AXIS transfer captured: tdata=0x%08h", item.tdata), UVM_HIGH)
                rd_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFO_To_AXISReadMonitor
`endif // __FIFO_TO_AXISREADMONITOR__SVH
