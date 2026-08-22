`ifndef __FIFO_SYNCHRONOUS_READMONITOR__SVH
    `define __FIFO_SYNCHRONOUS_READMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the FIFO read side. Detects valid reads
//              (rena & ~empty) and captures rdat on the following clock edge
//              (1-cycle read latency from simple_dual_port_memory registered
//              output). Publishes captured data to the scoreboard.
//-----------------------------------------------------------------------------
class fifo_synchronous_read_monitor extends uvm_monitor;
    typedef fifo_synchronous_read_monitor this_type_t;
    `uvm_component_utils(fifo_synchronous_read_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_synchronous_interface                           intf;
    fifo_synchronous_config                                      cfg;
    uvm_analysis_port #(fifo_synchronous_read_sequence_item)       rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_synchronous_read_monitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_synchronous_config)::get(this, "", "fifo_synchronous_config", cfg))
            `uvm_fatal("fifo_synchronous_read_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fifo_synchronous_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_synchronous_read_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fifo_synchronous_read_sequence_item item;
        bit read_pending;

        // Wait for reset deassertion
        @(posedge intf.rst_n);

        read_pending = 1'b0;

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // Capture rdat from the previous cycle's read request
            if (read_pending) begin
                item = fifo_synchronous_read_sequence_item::type_id::create("item");
                item.rdat = intf.rdat;
                `uvm_info("fifo_synchronous_read_monitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
            end

            // Check for a new valid read request this cycle
            read_pending = intf.rst_n && intf.rena && !intf.empty;
        end
    endtask : monitor

endclass : fifo_synchronous_read_monitor
`endif // __FIFO_SYNCHRONOUS_READMONITOR__SVH
