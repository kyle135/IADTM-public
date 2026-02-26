`ifndef __DATAMEMORYAHBMONITOR__SVH
    `define __DATAMEMORYAHBMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AHB-Lite bus side of the DataMemory.
//              Observes HSEL, HTRANS during address phase, captures HWDATA/
//              HRDATA during data phase, and publishes completed AHB
//              transactions via ahb_ap.
//-----------------------------------------------------------------------------
class DataMemoryAHBMonitor extends uvm_monitor;
    typedef DataMemoryAHBMonitor this_type_t;
    `uvm_component_utils(DataMemoryAHBMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual DataMemoryInterface intf;
    DataMemoryConfig            cfg;
    uvm_analysis_port #(DataMemoryAHBSequenceItem) ahb_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ahb_ap = new("ahb_ap", this);
        if (!uvm_config_db#(virtual DataMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("DataMemoryAHBMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(DataMemoryConfig)::get(this, "", "DataMemoryConfig", cfg))
            `uvm_fatal("DataMemoryAHBMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        DataMemoryAHBSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);

            // Detect address phase: HSEL=1 and HTRANS=NONSEQ
            if (intf.HSEL && intf.HTRANS == 2'b10) begin
                item = DataMemoryAHBSequenceItem::type_id::create("ahb_item");
                item.hsel   = intf.HSEL;
                item.hwrite = intf.HWRITE;
                item.htrans = intf.HTRANS;
                item.hsize  = intf.HSIZE;
                item.hprot  = intf.HPROT;
                item.haddr  = intf.HADDR;

                // Wait for data phase to complete (HREADY)
                do begin
                    @(posedge intf.clk);
                end while (!intf.HREADY);

                // Capture data phase
                item.hwdata = intf.HWDATA;
                item.hrdata = intf.HRDATA;

                `uvm_info("DataMemoryAHBMonitor", $sformatf("AHB TXN: %s", item.convert2string()), UVM_HIGH)
                ahb_ap.write(item);
            end
        end
    endtask : monitor

endclass : DataMemoryAHBMonitor
`endif // __DATAMEMORYAHBMONITOR__SVH
