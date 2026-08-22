//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_monitor
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_MONITOR__SVH
    `define __INSTRUCTION_DECODER_MONITOR__SVH
class instruction_decoder_monitor extends uvm_monitor;
    typedef instruction_decoder_monitor this_type_t;
    `uvm_component_utils(instruction_decoder_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_decoder_interface                    id_intf;
    instruction_decoder_config                               id_cfg;
    uvm_analysis_port #(instruction_decoder_sequence_item)    drv_ap;
    uvm_analysis_port #(instruction_decoder_sequence_item)    mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual instruction_decoder_interface)::get(this, "", "id_intf", id_intf))
            `uvm_fatal("instruction_decoder_monitor", {"Virtual interface must be set for ", get_full_name(), ".id_intf"});
        if (!uvm_config_db#(instruction_decoder_config)::get(this, "", "id_cfg", id_cfg))
            `uvm_fatal("instruction_decoder_monitor", {"Configuration object must be set for ", get_full_name(), ".id_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(id_intf.i_rst_n === 1'b1);
        @(posedge id_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    instruction_decoder_sequence_item item;
    logic valid;
    begin
        item = instruction_decoder_sequence_item::type_id::create("input_item");
        forever begin
            valid = 1'b0;
            id_intf.capture_inputs(
                .o_instruction(item.instruction),
                .o_instructionValid(item.instruction_valid),
                .o_program_counter(item.program_counter),
                .o_rd_stall(item.rd_stall),
                .o_rd_flush(item.rd_flush),
                .o_valid(valid)
            );
            if (valid === 1'b1) begin
                drv_ap.write(item);
            end
            @(posedge id_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    instruction_decoder_sequence_item item;
    logic valid;
    begin
        item = instruction_decoder_sequence_item::type_id::create("output_item");
        forever begin
            valid = 1'b0;
            @(posedge id_intf.i_clk);
            #1ns;
            id_intf.capture_outputs(
                .o_instruction(item.id_instruction),
                .o_instructionValid(item.id_instruction_valid),
                .o_a_adr(item.id_a_adr),
                .o_b_adr(item.id_b_adr),
                .o_c_adr(item.id_c_adr),
                .o_Immediate(item.id_immediate),
                .o_program_counter(item.id_program_counter),
                .o_zero(item.id_zero),
                .o_jump(item.id_jump),
                .o_Target(item.id_target),
                .o_branch(item.id_branch),
                .o_if_stall(item.id_if_stall),
                .o_if_flush(item.id_if_flush),
                .o_valid(valid)
            );
            if (valid === 1'b1) begin
                mon_ap.write(item);
            end
        end
    end
    endtask : monitor_outputs

endclass : instruction_decoder_monitor
`endif // __INSTRUCTION_DECODER_MONITOR__SVH
