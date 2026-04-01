`ifndef __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
    `define __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the write side of the AsynchronousFIFO.
//              Samples wena and wdat at each posedge wclk. When a valid
//              write is detected (wena=1 while not in reset), publishes
//              the write data to the scoreboard via analysis port.
//-----------------------------------------------------------------------------
class asynchronous_fifo_write_monitor extends uvm_monitor;
    typedef asynchronous_fifo_write_monitor this_type_t;
    `uvm_component_utils(asynchronous_fifo_write_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual asynchronous_fifo_interface                           intf;
    asynchronous_fifo_config                                      cfg;
    uvm_analysis_port #(asynchronous_fifo_write_sequence_item)      wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "asynchronous_fifo_write_monitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(asynchronous_fifo_config)::get(this, "", "asynchronous_fifo_config", cfg))
            `uvm_fatal("asynchronous_fifo_write_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual asynchronous_fifo_interface)::get(this, "", "intf", intf))
            `uvm_fatal("asynchronous_fifo_write_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        asynchronous_fifo_write_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.wrstn);

        forever begin
            @(posedge intf.wclk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.wrstn && intf.wena && !intf.full) begin
                item = asynchronous_fifo_write_sequence_item::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("asynchronous_fifo_write_monitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : asynchronous_fifo_write_monitor
`endif // __ASYNCHRONOUSFIFOWRITEMONITOR__SVH
