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
class fifo_to_bram_write_monitor extends uvm_monitor;
    typedef fifo_to_bram_write_monitor this_type_t;
    `uvm_component_utils(fifo_to_bram_write_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_to_bram_interface                                 intf;
    fifo_to_bram_config                                            cfg;
    uvm_analysis_port #(fifo_to_bram_write_sequence_item)            wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_write_monitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_write_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fifo_to_bram_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_to_bram_write_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fifo_to_bram_write_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.rst_n);

        forever begin
            @(posedge intf.clk);
            if (intf.rst_n && intf.fifo_rena && !intf.fifo_empty) begin
                item = fifo_to_bram_write_sequence_item::type_id::create("item");
                item.rdata = intf.fifo_rdata;
                `uvm_info("fifo_to_bram_write_monitor",
                    $sformatf("FIFO read captured: rdata=0x%08h", item.rdata), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : fifo_to_bram_write_monitor
`endif // __FIFOTOBRAMWRITEMONITOR__SVH
