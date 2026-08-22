`ifndef __INSTRUCTION_MEMORYAHBMONITOR__SVH
    `define __INSTRUCTION_MEMORYAHBMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AHB-Lite side of the instruction_memory.
//              Captures active address phases (HSEL=1, HTRANS[1]=1) and then
//              the data phase (HREADY=1, HRDATA valid). Publishes observed
//              AHB transactions to the scoreboard via ahb_ap.
//-----------------------------------------------------------------------------
class instruction_memory_ahb_monitor extends uvm_monitor;
    typedef instruction_memory_ahb_monitor this_type_t;
    `uvm_component_utils(instruction_memory_ahb_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_memory_interface intf;
    instruction_memory_config            cfg;
    uvm_analysis_port #(instruction_memory_ahb_sequence_item) ahb_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ahb_ap = new("ahb_ap", this);
        if (!uvm_config_db#(virtual instruction_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("instruction_memory_ahb_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(instruction_memory_config)::get(this, "", "instruction_memory_config", cfg))
            `uvm_fatal("instruction_memory_ahb_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        instruction_memory_ahb_sequence_item item;
        int unsigned wait_count;

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            @(posedge intf.i_clk);

            // Detect active address phase: HSEL=1 and HTRANS is NONSEQ/SEQ.
            if (intf.HSEL && intf.HTRANS[1]) begin
                item = instruction_memory_ahb_sequence_item::type_id::create("ahb_item");
                item.hsel   = intf.HSEL;
                item.hwrite = intf.HWRITE;
                item.htrans = intf.HTRANS;
                item.hsize  = intf.HSIZE;
                item.hprot  = intf.HPROT;
                item.haddr  = intf.HADDR;

                // Wait for data phase completion (HREADY=1)
                wait_count = 0;
                @(posedge intf.i_clk);  // Move to data phase
                while (!intf.HREADY) begin
                    wait_count++;
                    @(posedge intf.i_clk);
                end
                item.hrdata      = intf.HRDATA;
                item.wait_cycles = wait_count;

                `uvm_info("instruction_memory_ahb_monitor", $sformatf("AHB TXN: %s", item.convert2string()), UVM_HIGH)
                ahb_ap.write(item);
            end
        end
    endtask : monitor

endclass : instruction_memory_ahb_monitor
`endif // __INSTRUCTION_MEMORYAHBMONITOR__SVH
