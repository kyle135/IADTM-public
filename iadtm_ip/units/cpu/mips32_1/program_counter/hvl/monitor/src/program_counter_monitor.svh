//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_monitor
// Description:  UVM Monitor for program_counter testbench. Monitors inputs
//               (sent to Predictor) and outputs (sent to ScoreBoard).
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_MONITOR__SVH
    `define __PROGRAM_COUNTER_MONITOR__SVH
class program_counter_monitor extends uvm_monitor;
    typedef program_counter_monitor this_type_t;
    `uvm_component_utils(program_counter_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual program_counter_interface                    pc_intf;
    program_counter_config                               pc_cfg;
    uvm_analysis_port #(program_counter_sequence_item)    drv_ap;
    uvm_analysis_port #(program_counter_sequence_item)    mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual program_counter_interface)::get(this, "", "pc_intf", pc_intf))
            `uvm_fatal("program_counter_monitor", {"Virtual interface must be set for ", get_full_name(), ".pc_intf"});
        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_monitor", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(pc_intf.i_rst_n === 1'b1);
        @(posedge pc_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    program_counter_sequence_item item;
    begin
        item = program_counter_sequence_item::type_id::create("input_item");
        forever begin
            pc_intf.capture_inputs(
                .o_instruction(item.instruction),
                .o_zero(item.zero),
                .o_jump(item.jump),
                .o_branch(item.branch),
                .o_jump_target(item.jump_target)
            );
            drv_ap.write(item);
            @(posedge pc_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    program_counter_sequence_item item;
    begin
        item = program_counter_sequence_item::type_id::create("output_item");
        forever begin
            @(posedge pc_intf.i_clk);
            #1ns;
            pc_intf.capture_outputs(
                .o_program_counter(item.pc_out)
            );
            mon_ap.write(item);
        end
    end
    endtask : monitor_outputs

endclass : program_counter_monitor
`endif // __PROGRAM_COUNTER_MONITOR__SVH
