`ifndef __ASYNCHRONOUSFIFOREADMONITOR__SVH
    `define __ASYNCHRONOUSFIFOREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the read side of the AsynchronousFIFO.
//              Detects when rena is asserted (and FIFO not empty) at posedge
//              rclk, then captures the registered rdat on the NEXT posedge
//              rclk (accounting for the 1-cycle read latency of the
//              simple_dual_port_memory's registered output).
//-----------------------------------------------------------------------------
class asynchronous_fifo_read_monitor extends uvm_monitor;
    typedef asynchronous_fifo_read_monitor this_type_t;
    `uvm_component_utils(asynchronous_fifo_read_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual asynchronous_fifo_interface                          intf;
    asynchronous_fifo_config                                     cfg;
    uvm_analysis_port #(asynchronous_fifo_read_sequence_item)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "asynchronous_fifo_read_monitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(asynchronous_fifo_config)::get(this, "", "asynchronous_fifo_config", cfg))
            `uvm_fatal("asynchronous_fifo_read_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual asynchronous_fifo_interface)::get(this, "", "intf", intf))
            `uvm_fatal("asynchronous_fifo_read_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        asynchronous_fifo_read_sequence_item item;
        bit read_pending;

        // Wait for reset deassertion
        @(posedge intf.rrstn);

        read_pending = 1'b0;

        forever begin
            @(posedge intf.rclk);
            #1; // Allow NBA from simple_dual_port_memory to settle

            // If a read was initiated last cycle, rdat is now valid
            if (read_pending) begin
                item = asynchronous_fifo_read_sequence_item::type_id::create("item");
                item.rdat  = intf.rdat;
                item.empty = intf.empty;
                `uvm_info("asynchronous_fifo_read_monitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
                read_pending = 1'b0;
            end

            // Check if a new read was initiated THIS cycle
            if (intf.rrstn && intf.rena && !intf.empty) begin
                read_pending = 1'b1;
            end
        end
    endtask : monitor

endclass : asynchronous_fifo_read_monitor
`endif // __ASYNCHRONOUSFIFOREADMONITOR__SVH
