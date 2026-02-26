`ifndef __SYNCHRONOUSFIFOREADMONITOR__SVH
    `define __SYNCHRONOUSFIFOREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO read side. Detects valid reads
//              (rena & ~empty) and captures rdat on the following clock edge
//              (1-cycle read latency from SimpleDualPortMemory registered
//              output). Publishes captured data to the scoreboard.
//-----------------------------------------------------------------------------
class SynchronousFIFOReadMonitor extends uvm_monitor;
    typedef SynchronousFIFOReadMonitor this_type_t;
    `uvm_component_utils(SynchronousFIFOReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual SynchronousFIFOInterface                           intf;
    SynchronousFIFOConfig                                      cfg;
    uvm_analysis_port #(SynchronousFIFOReadSequenceItem)       rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "SynchronousFIFOReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(SynchronousFIFOConfig)::get(this, "", "SynchronousFIFOConfig", cfg))
            `uvm_fatal("SynchronousFIFOReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual SynchronousFIFOInterface)::get(this, "", "intf", intf))
            `uvm_fatal("SynchronousFIFOReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        SynchronousFIFOReadSequenceItem item;
        bit read_pending;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        read_pending = 1'b0;

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // Capture rdat from the previous cycle's read request
            if (read_pending) begin
                item = SynchronousFIFOReadSequenceItem::type_id::create("item");
                item.rdat = intf.rdat;
                `uvm_info("SynchronousFIFOReadMonitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
            end

            // Check for a new valid read request this cycle
            read_pending = intf.rstn && intf.rena && !intf.empty;
        end
    endtask : monitor

endclass : SynchronousFIFOReadMonitor
`endif // __SYNCHRONOUSFIFOREADMONITOR__SVH
