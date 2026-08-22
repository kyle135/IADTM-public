`ifndef __DATAMEMORYAHBMONITOR__SVH
    `define __DATAMEMORYAHBMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AHB-Lite bus side of the data_memory.
//              Observes HSEL, HTRANS during address phase, captures HWDATA/
//              HRDATA during data phase, and publishes completed AHB
//              transactions via ahb_ap.
//-----------------------------------------------------------------------------
class data_memory_ahb_monitor extends uvm_monitor;
    typedef data_memory_ahb_monitor this_type_t;
    `uvm_component_utils(data_memory_ahb_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual data_memory_interface intf;
    data_memory_config            cfg;
    uvm_analysis_port #(data_memory_ahb_sequence_item) ahb_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ahb_ap = new("ahb_ap", this);
        if (!uvm_config_db#(virtual data_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("data_memory_ahb_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(data_memory_config)::get(this, "", "data_memory_config", cfg))
            `uvm_fatal("data_memory_ahb_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        data_memory_ahb_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);

        forever begin
            @(posedge intf.i_clk);

            // Detect active address phase: HSEL=1 and HTRANS is NONSEQ/SEQ.
            if (intf.HSEL && intf.HTRANS[1]) begin
                item = data_memory_ahb_sequence_item::type_id::create("ahb_item");
                item.hsel   = intf.HSEL;
                item.hwrite = intf.HWRITE;
                item.htrans = intf.HTRANS;
                item.hsize  = intf.HSIZE;
                item.hprot  = intf.HPROT;
                item.haddr  = intf.HADDR;

                // Wait for data phase to complete (HREADY)
                do begin
                    @(posedge intf.i_clk);
                end while (!intf.HREADY);

                // Capture data phase
                item.hwdata = intf.HWDATA;
                item.hrdata = intf.HRDATA;

                `uvm_info("data_memory_ahb_monitor", $sformatf("AHB TXN: %s", item.convert2string()), UVM_HIGH)
                ahb_ap.write(item);
            end
        end
    endtask : monitor

endclass : data_memory_ahb_monitor
`endif // __DATAMEMORYAHBMONITOR__SVH
