`ifndef __ASYNCHRONOUSFIFOREADMONITOR__SVH
    `define __ASYNCHRONOUSFIFOREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the read side of the AsynchronousFIFO.
//              Detects when rena is asserted (and FIFO not empty) at posedge
//              rclk, then captures the registered rdat on the NEXT posedge
//              rclk (accounting for the 1-cycle read latency of the
//              SimpleDualPortMemory's registered output).
//-----------------------------------------------------------------------------
class AsynchronousFIFOReadMonitor extends uvm_monitor;
    typedef AsynchronousFIFOReadMonitor this_type_t;
    `uvm_component_utils(AsynchronousFIFOReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual AsynchronousFIFOInterface                          intf;
    AsynchronousFIFOConfig                                     cfg;
    uvm_analysis_port #(AsynchronousFIFOReadSequenceItem)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AsynchronousFIFOReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(AsynchronousFIFOConfig)::get(this, "", "AsynchronousFIFOConfig", cfg))
            `uvm_fatal("AsynchronousFIFOReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual AsynchronousFIFOInterface)::get(this, "", "intf", intf))
            `uvm_fatal("AsynchronousFIFOReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        AsynchronousFIFOReadSequenceItem item;
        bit read_pending;

        // Wait for reset deassertion
        @(posedge intf.rrstn);

        read_pending = 1'b0;

        forever begin
            @(posedge intf.rclk);
            #1; // Allow NBA from SimpleDualPortMemory to settle

            // If a read was initiated last cycle, rdat is now valid
            if (read_pending) begin
                item = AsynchronousFIFOReadSequenceItem::type_id::create("item");
                item.rdat  = intf.rdat;
                item.empty = intf.empty;
                `uvm_info("AsynchronousFIFOReadMonitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
                read_pending = 1'b0;
            end

            // Check if a new read was initiated THIS cycle
            if (intf.rrstn && intf.rena && !intf.empty) begin
                read_pending = 1'b1;
            end
        end
    endtask : monitor

endclass : AsynchronousFIFOReadMonitor
`endif // __ASYNCHRONOUSFIFOREADMONITOR__SVH
