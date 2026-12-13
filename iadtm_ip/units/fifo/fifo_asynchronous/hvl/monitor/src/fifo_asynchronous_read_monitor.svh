`ifndef __FIFO_ASYNCHRONOUS_READ_MONITOR__SVH
    `define __FIFO_ASYNCHRONOUS_READ_MONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the read side of the AsynchronousFIFO.
//              Detects when rena is asserted (and FIFO not empty) at posedge
//              rclk, then captures the registered rdat on the NEXT posedge
//              rclk (accounting for the 1-cycle read latency of the
//              simple_dual_port_memory's registered output).
//-----------------------------------------------------------------------------
class fifo_asynchronous_read_monitor extends uvm_monitor;
    typedef fifo_asynchronous_read_monitor this_type_t;
    `uvm_component_utils(fifo_asynchronous_read_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_asynchronous_interface                          intf;
    fifo_asynchronous_config                                     cfg;
    uvm_analysis_port #(fifo_asynchronous_read_sequence_item)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_asynchronous_read_monitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_asynchronous_config)::get(this, "", "fifo_asynchronous_config", cfg))
            `uvm_fatal("fifo_asynchronous_read_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual fifo_asynchronous_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_asynchronous_read_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        fifo_asynchronous_read_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.rrst_n);

        forever begin
            // Decide at the edge, as the DUT does, whether a read is accepted. The
            // driver changes rena #1 after an edge; sampling at that same #1 raced it
            // and missed reads the DUT took (BUG-085).
            @(posedge intf.rclk);
            if (intf.rrst_n && intf.rena && !intf.empty) begin
                #1; // the registered read data is on rdat after this edge
                item = fifo_asynchronous_read_sequence_item::type_id::create("item");
                item.rdat  = intf.rdat;
                item.empty = intf.empty;
                `uvm_info("fifo_asynchronous_read_monitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
            end
        end
    endtask : monitor

endclass : fifo_asynchronous_read_monitor
`endif // __FIFO_ASYNCHRONOUS_READ_MONITOR__SVH
