`ifndef __FIFOTOBRAMREADMONITOR__SVH
    `define __FIFOTOBRAMREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the BRAM side. Passively observes when the DUT
//              writes to BRAM (bram_ena && bram_wena != 0) and captures the
//              address, data, and byte-enable values. Publishes to scoreboard
//              as actual output transactions.
//-----------------------------------------------------------------------------
class FIFOToBRAMReadMonitor extends uvm_monitor;
    typedef FIFOToBRAMReadMonitor this_type_t;
    `uvm_component_utils(FIFOToBRAMReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOToBRAMInterface                                 intf;
    FIFOToBRAMConfig                                            cfg;
    uvm_analysis_port #(FIFOToBRAMReadSequenceItem)             rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFOToBRAMInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOToBRAMReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFOToBRAMReadSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            if (intf.rstn && intf.bram_ena && (intf.bram_wena != 0)) begin
                item = FIFOToBRAMReadSequenceItem::type_id::create("item");
                item.bram_addr  = intf.bram_addr;
                item.bram_wdata = intf.bram_wdata;
                `uvm_info("FIFOToBRAMReadMonitor",
                    $sformatf("BRAM write captured: addr=0x%08h wdata=0x%08h",
                        item.bram_addr, item.bram_wdata), UVM_HIGH)
                rd_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFOToBRAMReadMonitor
`endif // __FIFOTOBRAMREADMONITOR__SVH
