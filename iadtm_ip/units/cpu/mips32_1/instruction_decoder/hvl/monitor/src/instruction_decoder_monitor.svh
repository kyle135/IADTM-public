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

    // One loop publishes both sides, so they stay paired one to one: the registered outputs
    // seen after an edge belong to the inputs captured in the cycle before it, and they are
    // published exactly when those inputs were. (Publishing outputs only when
    // id_instruction_valid was set dropped every flushed instruction, so every later output was
    // compared with the wrong prediction.) if_stall and if_flush are wires from the current
    // inputs, so they are sampled with those inputs. Each publication is a new item.
    task run_phase(uvm_phase phase);
        instruction_decoder_sequence_item in_item;
        instruction_decoder_sequence_item out_item;
        logic in_valid;
        logic unused_valid;
        logic in_if_stall;
        logic in_if_flush;
        wait(id_intf.i_rst_n === 1'b1);
        @(posedge id_intf.i_clk);
        in_valid = 1'b0;
        forever begin
            // Outputs registered on this edge, for last cycle's inputs (edge + 1 ns)
            if (in_valid === 1'b1) begin
                out_item = instruction_decoder_sequence_item::type_id::create("output_item");
                id_intf.capture_outputs(
                    .o_instruction(out_item.id_instruction),
                    .o_instructionValid(out_item.id_instruction_valid),
                    .o_a_adr(out_item.id_a_adr),
                    .o_b_adr(out_item.id_b_adr),
                    .o_c_adr(out_item.id_c_adr),
                    .o_Immediate(out_item.id_immediate),
                    .o_program_counter(out_item.id_program_counter),
                    .o_zero(out_item.id_zero),
                    .o_jump(out_item.id_jump),
                    .o_Target(out_item.id_target),
                    .o_branch(out_item.id_branch),
                    .o_if_stall(out_item.id_if_stall),
                    .o_if_flush(out_item.id_if_flush),
                    .o_valid(unused_valid)
                );
                out_item.id_if_stall = in_if_stall;
                out_item.id_if_flush = in_if_flush;
                mon_ap.write(out_item);
            end else begin
                #1ns;
            end
            // This cycle's inputs and their pass-through outputs (edge + 2 ns)
            in_item = instruction_decoder_sequence_item::type_id::create("input_item");
            id_intf.capture_inputs(
                .o_instruction(in_item.instruction),
                .o_instructionValid(in_item.instruction_valid),
                .o_program_counter(in_item.program_counter),
                .o_rd_stall(in_item.rd_stall),
                .o_rd_flush(in_item.rd_flush),
                .o_valid(in_valid)
            );
            in_if_stall = id_intf.if_stall;
            in_if_flush = id_intf.if_flush;
            if (in_valid === 1'b1) begin
                drv_ap.write(in_item); // To the predictor
            end
            @(posedge id_intf.i_clk);
        end
    endtask : run_phase

endclass : instruction_decoder_monitor
`endif // __INSTRUCTION_DECODER_MONITOR__SVH
