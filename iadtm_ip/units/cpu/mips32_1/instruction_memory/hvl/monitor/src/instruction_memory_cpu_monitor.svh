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

    // instruction and instructionValid are registered: the values after an edge answer the
    // program counter, Stall and Flush of the cycle before it. (Pairing the program counter
    // with the instruction on the same edge failed once the line buffer, the line port and
    // early restart made deliveries one cycle apart, VER-034.) Each cycle this publishes the
    // previous cycle's inputs with the outputs they produced and the outputs before them,
    // sampled 2 ns after the edge: the driver applies inputs 1 ns after it.
    virtual task monitor();
        instruction_memory_cpu_sequence_item item;
        bit [31:0] last_pc;
        bit        last_stall;
        bit        last_flush;
        bit [31:0] last_instruction;
        bit        last_valid;

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);
        #2;
        last_pc          = intf.program_counter;
        last_stall       = intf.Stall;
        last_flush       = intf.Flush;
        last_instruction = intf.instruction;
        last_valid       = intf.instructionValid;

        forever begin
            @(posedge intf.i_clk);
            #2;
            item = instruction_memory_cpu_sequence_item::type_id::create("cpu_item");
            item.program_counter        = last_pc;
            item.stall                  = last_stall;
            item.flush                  = last_flush;
            item.instruction            = intf.instruction;
            item.instruction_valid      = intf.instructionValid;
            item.prev_instruction       = last_instruction;
            item.prev_instruction_valid = last_valid;
            `uvm_info("instruction_memory_cpu_monitor", item.convert2string(), UVM_HIGH)
            cpu_ap.write(item);

            last_pc          = intf.program_counter;
            last_stall       = intf.Stall;
            last_flush       = intf.Flush;
            last_instruction = intf.instruction;
            last_valid       = intf.instructionValid;
        end
    endtask : monitor

endclass : instruction_memory_cpu_monitor
`endif // __INSTRUCTION_MEMORYCPUMONITOR__SVH
