`ifndef __DATAMEMORYCPUMONITOR__SVH
    `define __DATAMEMORYCPUMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the CPU pipeline side of the data_memory.
//              Observes memory requests when they are issued (memory_read or
//              memory_write asserted while not stalling) and captures the
//              response when the transaction completes (stall deasserts).
//              Publishes completed transactions to the scoreboard via cpu_ap.
//-----------------------------------------------------------------------------
class data_memory_cpu_monitor extends uvm_monitor;
    typedef data_memory_cpu_monitor this_type_t;
    `uvm_component_utils(data_memory_cpu_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual data_memory_interface intf;
    data_memory_config            cfg;
    uvm_analysis_port #(data_memory_cpu_sequence_item) cpu_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_ap = new("cpu_ap", this);
        if (!uvm_config_db#(virtual data_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("data_memory_cpu_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(data_memory_config)::get(this, "", "data_memory_config", cfg))
            `uvm_fatal("data_memory_cpu_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        data_memory_cpu_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            @(posedge intf.i_clk);

            // Detect a new request: Read or Write is asserted
            if (intf.memory_read || intf.memory_write) begin
                item = data_memory_cpu_sequence_item::type_id::create("cpu_item");
                item.opcode     = intf.memory_op_code;
                item.address    = intf.memory_address;
                item.write_data = intf.memory_write_data;
                item.reg_data   = intf.memory_reg_data;
                item.is_read    = intf.memory_read;
                item.is_write   = intf.memory_write;

                // Check for immediate fault/SC fail (combinational outputs)
                item.align_fault = intf.memory_align_fault;
                item.sc_fail     = intf.memory_sc_fail;

                if (item.align_fault || item.sc_fail) begin
                    // Fault/SC-fail: no bus transaction, publish immediately
                    item.stall     = 1'b0;
                    item.read_data = 32'h0;
                    `uvm_info("data_memory_cpu_monitor", $sformatf("FAULT/SC_FAIL: %s", item.convert2string()), UVM_HIGH)
                    cpu_ap.write(item);
                end
                else begin
                    // Normal transaction: wait for stall to deassert
                    // (transaction completes when FSM returns to IDLE)
                    @(posedge intf.i_clk);  // S_IDLE -> S_ADDR
                    @(posedge intf.i_clk);  // S_ADDR -> S_DATA

                    // Wait for HREADY (may have wait states)
                    while (intf.memory_stall) @(posedge intf.i_clk);

                    // Capture response on the cycle stall goes low
                    item.read_data = intf.memory_read_data;
                    item.stall     = intf.memory_stall;

                    `uvm_info("data_memory_cpu_monitor", $sformatf("COMPLETE: %s", item.convert2string()), UVM_HIGH)
                    cpu_ap.write(item);
                end
            end
        end
    endtask : monitor

endclass : data_memory_cpu_monitor
`endif // __DATAMEMORYCPUMONITOR__SVH
