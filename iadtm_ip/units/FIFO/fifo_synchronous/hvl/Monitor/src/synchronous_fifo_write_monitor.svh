`ifndef __SYNCHRONOUSFIFOWRITEMONITOR__SVH
    `define __SYNCHRONOUSFIFOWRITEMONITOR__SVH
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
class synchronous_fifo_write_monitor extends uvm_monitor;
    typedef synchronous_fifo_write_monitor this_type_t;
    `uvm_component_utils(synchronous_fifo_write_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual synchronous_fifo_interface                            intf;
    synchronous_fifo_config                                       cfg;
    uvm_analysis_port #(synchronous_fifo_write_sequence_item)       wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "synchronous_fifo_write_monitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(synchronous_fifo_config)::get(this, "", "synchronous_fifo_config", cfg))
            `uvm_fatal("synchronous_fifo_write_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual synchronous_fifo_interface)::get(this, "", "intf", intf))
            `uvm_fatal("synchronous_fifo_write_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        synchronous_fifo_write_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            // Sample at posedge — wena and wdat were set up before this edge
            if (intf.rstn && intf.wena && !intf.full) begin
                item = synchronous_fifo_write_sequence_item::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("synchronous_fifo_write_monitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : synchronous_fifo_write_monitor
`endif // __SYNCHRONOUSFIFOWRITEMONITOR__SVH
