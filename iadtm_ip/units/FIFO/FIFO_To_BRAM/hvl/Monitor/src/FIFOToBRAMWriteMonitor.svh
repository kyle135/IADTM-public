`ifndef __FIFOTOBRAMWRITEMONITOR__SVH
    `define __FIFOTOBRAMWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO side. Observes when DUT asserts
//              fifo_rena while fifo_empty is low and captures fifo_rdata.
//              Publishes to the scoreboard as a reference write.
//-----------------------------------------------------------------------------
class FIFOToBRAMWriteMonitor extends uvm_monitor;
    typedef FIFOToBRAMWriteMonitor this_type_t;
    `uvm_component_utils(FIFOToBRAMWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOToBRAMInterface                                 intf;
    FIFOToBRAMConfig                                            cfg;
    uvm_analysis_port #(FIFOToBRAMWriteSequenceItem)            wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFOToBRAMInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOToBRAMWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFOToBRAMWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            if (intf.rstn && intf.fifo_rena && !intf.fifo_empty) begin
                item = FIFOToBRAMWriteSequenceItem::type_id::create("item");
                item.rdata = intf.fifo_rdata;
                `uvm_info("FIFOToBRAMWriteMonitor",
                    $sformatf("FIFO read captured: rdata=0x%08h", item.rdata), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFOToBRAMWriteMonitor
`endif // __FIFOTOBRAMWRITEMONITOR__SVH
