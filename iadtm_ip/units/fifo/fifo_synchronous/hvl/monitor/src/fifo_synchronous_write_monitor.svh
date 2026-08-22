`ifndef __FIFO_SYNCHRONOUS_WRITEMONITOR__SVH
    `define __FIFO_SYNCHRONOUS_WRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO write side. Samples wena and wdat at
//              each posedge clk. When a valid write is detected (wena=1 and
//              not full), publishes write data to the scoreboard via analysis
//              port.
//-----------------------------------------------------------------------------
class fifo_synchronous_write_monitor extends uvm_monitor;
    typedef fifo_synchronous_write_monitor this_type_t;
    `uvm_component_utils(fifo_synchronous_write_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_synchronous_interface                            intf;
    fifo_synchronous_config                                       cfg;
    uvm_analysis_port #(fifo_synchronous_write_sequence_item)       wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_synchronous_write_monitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_synchronous_config)::get(this, "", "fifo_synchronous_config", cfg))
            `uvm_fatal("fifo_synchronous_write_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fifo_synchronous_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_synchronous_write_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fifo_synchronous_write_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.rst_n);

        forever begin
            @(posedge intf.clk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.rst_n && intf.wena && !intf.full) begin
                item = fifo_synchronous_write_sequence_item::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("fifo_synchronous_write_monitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : fifo_synchronous_write_monitor
`endif // __FIFO_SYNCHRONOUS_WRITEMONITOR__SVH
