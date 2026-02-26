`ifndef __INSTRUCTIONMEMORYCPUMONITOR__SVH
    `define __INSTRUCTIONMEMORYCPUMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the CPU pipeline side of the InstructionMemory.
//              Observes when the DUT produces an instruction (InstructionValid
//              asserted) and captures the fetched instruction along with the
//              pipeline control state. Publishes completed observations to the
//              scoreboard via cpu_ap.
//-----------------------------------------------------------------------------
class InstructionMemoryCPUMonitor extends uvm_monitor;
    typedef InstructionMemoryCPUMonitor this_type_t;
    `uvm_component_utils(InstructionMemoryCPUMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual InstructionMemoryInterface intf;
    InstructionMemoryConfig            cfg;
    uvm_analysis_port #(InstructionMemoryCPUSequenceItem) cpu_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_ap = new("cpu_ap", this);
        if (!uvm_config_db#(virtual InstructionMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("InstructionMemoryCPUMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(InstructionMemoryConfig)::get(this, "", "InstructionMemoryConfig", cfg))
            `uvm_fatal("InstructionMemoryCPUMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        InstructionMemoryCPUSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            @(posedge intf.clk);

            // Observe when InstructionValid is asserted (successful fetch delivery)
            if (intf.InstructionValid) begin
                item = InstructionMemoryCPUSequenceItem::type_id::create("cpu_item");
                item.program_counter   = intf.ProgramCounter;
                item.stall             = intf.Stall;
                item.flush             = intf.Flush;
                item.instruction       = intf.Instruction;
                item.instruction_valid = intf.InstructionValid;

                `uvm_info("InstructionMemoryCPUMonitor", $sformatf("VALID: %s", item.convert2string()), UVM_HIGH)
                cpu_ap.write(item);
            end

            // Also observe flush events for coverage
            if (intf.Flush) begin
                item = InstructionMemoryCPUSequenceItem::type_id::create("cpu_flush_item");
                item.program_counter   = intf.ProgramCounter;
                item.stall             = intf.Stall;
                item.flush             = intf.Flush;
                item.instruction       = intf.Instruction;
                item.instruction_valid = 1'b0;  // Flush invalidates

                `uvm_info("InstructionMemoryCPUMonitor", $sformatf("FLUSH: %s", item.convert2string()), UVM_HIGH)
                cpu_ap.write(item);
            end
        end
    endtask : monitor

endclass : InstructionMemoryCPUMonitor
`endif // __INSTRUCTIONMEMORYCPUMONITOR__SVH
