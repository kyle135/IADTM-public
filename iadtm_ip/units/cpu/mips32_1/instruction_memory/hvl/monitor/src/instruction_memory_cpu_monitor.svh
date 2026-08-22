`ifndef __INSTRUCTION_MEMORYCPUMONITOR__SVH
    `define __INSTRUCTION_MEMORYCPUMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the CPU pipeline side of the instruction_memory.
//              Observes when the DUT produces an instruction (instructionValid
//              asserted) and captures the fetched instruction along with the
//              pipeline control state. Publishes completed observations to the
//              scoreboard via cpu_ap.
//-----------------------------------------------------------------------------
class instruction_memory_cpu_monitor extends uvm_monitor;
    typedef instruction_memory_cpu_monitor this_type_t;
    `uvm_component_utils(instruction_memory_cpu_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_memory_interface intf;
    instruction_memory_config            cfg;
    uvm_analysis_port #(instruction_memory_cpu_sequence_item) cpu_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_ap = new("cpu_ap", this);
        if (!uvm_config_db#(virtual instruction_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("instruction_memory_cpu_monitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(instruction_memory_config)::get(this, "", "instruction_memory_config", cfg))
            `uvm_fatal("instruction_memory_cpu_monitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        instruction_memory_cpu_sequence_item item;

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            @(posedge intf.i_clk);

            // Observe when instructionValid is asserted (successful fetch delivery)
            if (intf.instructionValid) begin
                item = instruction_memory_cpu_sequence_item::type_id::create("cpu_item");
                item.program_counter   = intf.program_counter;
                item.stall             = intf.Stall;
                item.flush             = intf.Flush;
                item.instruction       = intf.instruction;
                item.instruction_valid = intf.instructionValid;

                `uvm_info("instruction_memory_cpu_monitor", $sformatf("VALID: %s", item.convert2string()), UVM_HIGH)
                cpu_ap.write(item);
            end

            // Also observe flush events for coverage
            if (intf.Flush) begin
                item = instruction_memory_cpu_sequence_item::type_id::create("cpu_flush_item");
                item.program_counter   = intf.program_counter;
                item.stall             = intf.Stall;
                item.flush             = intf.Flush;
                item.instruction       = intf.instruction;
                item.instruction_valid = 1'b0;  // Flush invalidates

                `uvm_info("instruction_memory_cpu_monitor", $sformatf("FLUSH: %s", item.convert2string()), UVM_HIGH)
                cpu_ap.write(item);
            end
        end
    endtask : monitor

endclass : instruction_memory_cpu_monitor
`endif // __INSTRUCTION_MEMORYCPUMONITOR__SVH
