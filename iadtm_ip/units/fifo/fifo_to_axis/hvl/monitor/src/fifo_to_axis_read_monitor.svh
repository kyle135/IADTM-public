`ifndef __FIFO_TO_AXISREADMONITOR__SVH
    `define __FIFO_TO_AXISREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AXI-Stream output side. Detects AXI-Stream
//              handshakes (tvalid & tready both high) at posedge clk and
//              publishes the transferred tdata to the scoreboard.
//-----------------------------------------------------------------------------
class fifo_to_axis_read_monitor extends uvm_monitor;
    typedef fifo_to_axis_read_monitor this_type_t;
    `uvm_component_utils(fifo_to_axis_read_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_to_axis_interface                          intf;
    fifo_to_axis_config                                     cfg;
    uvm_analysis_port #(fifo_to_axis_read_sequence_item)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_axis_read_monitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_axis_config)::get(this, "", "fifo_to_axis_config", cfg))
            `uvm_fatal("fifo_to_axis_read_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fifo_to_axis_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_to_axis_read_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fifo_to_axis_read_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.rst_n);

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // AXI-Stream handshake: tvalid & tready both high
            if (intf.rst_n && intf.axis_tvalid && intf.axis_tready) begin
                item = fifo_to_axis_read_sequence_item::type_id::create("item");
                item.tdata = intf.axis_tdata;
                `uvm_info("fifo_to_axis_read_monitor",
                    $sformatf("AXIS transfer captured: tdata=0x%08h", item.tdata), UVM_HIGH)
                rd_ap.write(item);
            end
        end
    endtask : monitor

endclass : fifo_to_axis_read_monitor
`endif // __FIFO_TO_AXISREADMONITOR__SVH
