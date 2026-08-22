`ifndef __INSTRUCTION_MEMORYCPUDRIVER__SVH
    `define __INSTRUCTION_MEMORYCPUDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the CPU pipeline side of the instruction_memory.
//              Drives program_counter, Stall, and Flush signals. Each sequence
//              item represents one fetch cycle's worth of pipeline control.
//              The driver presents the signals for one clock cycle per item.
//-----------------------------------------------------------------------------
class instruction_memory_cpu_driver extends uvm_driver #(instruction_memory_cpu_sequence_item);
    typedef instruction_memory_cpu_driver this_type_t;
    `uvm_component_utils(instruction_memory_cpu_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_memory_interface intf;
    instruction_memory_config            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual instruction_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("instruction_memory_cpu_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(instruction_memory_config)::get(this, "", "instruction_memory_config", cfg))
            `uvm_fatal("instruction_memory_cpu_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        instruction_memory_cpu_sequence_item item;
        intf.reset_cpu_inputs();

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Drive the pipeline control signals
            #1;
            intf.drive_cpu_request(
                item.program_counter,
                item.stall,
                item.flush
            );

            // Hold for one clock cycle
            @(posedge intf.i_clk);

            // If not stalling or flushing, wait for fetch to complete
            // (FSM goes S_IDLE → S_ADDR → S_DATA → S_IDLE)
            if (!item.stall && !item.flush) begin
                // Wait for the fetch FSM to complete (3 cycles: IDLE→ADDR→DATA→IDLE)
                // The DUT will be stalling internally during the fetch
                // We need to keep the PC stable but let the fetch finish
                // by not requesting another fetch (keep Stall=0, Flush=0)
                repeat (2) @(posedge intf.i_clk);  // S_ADDR, S_DATA
                // Wait for HREADY (may have wait states)
                while (!intf.HREADY) @(posedge intf.i_clk);
                @(posedge intf.i_clk);  // One more for data capture
            end

            `uvm_info("instruction_memory_cpu_driver", $sformatf("Drove: %s", item.convert2string()), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : instruction_memory_cpu_driver
`endif // __INSTRUCTION_MEMORYCPUDRIVER__SVH
