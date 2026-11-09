//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_monitor
// Description:  UVM Monitor for registers testbench. Captures inputs
//               (sent to Predictor via drv_ap) and outputs (sent to
//               ScoreBoard via mon_ap).
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_MONITOR__SVH
    `define __REGISTERS_MONITOR__SVH
class registers_monitor extends uvm_monitor;
    typedef registers_monitor this_type_t;
    `uvm_component_utils(registers_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual registers_interface                     reg_intf;
    registers_config                                reg_cfg;
    uvm_analysis_port #(registers_sequence_item)     drv_ap;
    uvm_analysis_port #(registers_sequence_item)     mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual registers_interface)::get(this, "", "reg_intf", reg_intf))
            `uvm_fatal("registers_monitor", {"Virtual interface must be set for ", get_full_name(), ".reg_intf"});
        if (!uvm_config_db#(registers_config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("registers_monitor", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    end
    endfunction : build_phase

    // One loop publishes both sides, one item each per cycle: the registered outputs seen
    // after an edge belong to the inputs captured in the cycle before it. id_stall and
    // id_flush are wires from the current inputs, so they are sampled with those inputs.
    // Each publication is a new item.
    task run_phase(uvm_phase phase);
        registers_sequence_item in_item;
        registers_sequence_item out_item;
        logic have_input;
        logic in_id_stall;
        logic in_id_flush;
        wait(reg_intf.i_rst_n === 1'b1);
        @(posedge reg_intf.i_clk);
        have_input = 1'b0;
        forever begin
            // Outputs registered on this edge, for last cycle's inputs (edge + 1 ns)
            if (have_input) begin
                out_item = registers_sequence_item::type_id::create("output_item");
                reg_intf.capture_outputs(
                    .o_id_stall            (out_item.out_id_stall),
                    .o_id_flush            (out_item.out_id_flush),
                    .o_rd_instruction      (out_item.out_rd_instruction),
                    .o_rd_instruction_valid (out_item.out_rd_instruction_valid),
                    .o_rd_a_adr            (out_item.out_rd_a_adr),
                    .o_rd_b_adr            (out_item.out_rd_b_adr),
                    .o_rd_c_adr            (out_item.out_rd_c_adr),
                    .o_rd_immediate        (out_item.out_rd_immediate),
                    .o_rd_program_counter   (out_item.out_rd_program_counter),
                    .o_rd_zero             (out_item.out_rd_zero),
                    .o_rd_jump             (out_item.out_rd_jump),
                    .o_rd_target           (out_item.out_rd_target),
                    .o_rd_branch           (out_item.out_rd_branch),
                    .o_rd_a_dat            (out_item.out_rd_a_dat),
                    .o_rd_b_dat            (out_item.out_rd_b_dat),
                    .o_rd_c_dat            (out_item.out_rd_c_dat),
                    .o_rd_h_dat            (out_item.out_rd_h_dat),
                    .o_rd_l_dat            (out_item.out_rd_l_dat)
                );
                out_item.out_id_stall = in_id_stall;
                out_item.out_id_flush = in_id_flush;
                mon_ap.write(out_item);
            end else begin
                #1ns;
            end
            // This cycle's inputs and their pass-through outputs (edge + 2 ns)
            in_item = registers_sequence_item::type_id::create("input_item");
            reg_intf.capture_inputs(
                .o_rd_stall            (in_item.rd_stall),
                .o_rd_flush            (in_item.rd_flush),
                .o_id_instruction      (in_item.id_instruction),
                .o_id_instruction_valid (in_item.id_instruction_valid),
                .o_id_a_adr            (in_item.id_a_adr),
                .o_id_b_adr            (in_item.id_b_adr),
                .o_id_c_adr            (in_item.id_c_adr),
                .o_id_immediate        (in_item.id_immediate),
                .o_id_program_counter   (in_item.id_program_counter),
                .o_id_zero             (in_item.id_zero),
                .o_id_jump             (in_item.id_jump),
                .o_id_target           (in_item.id_target),
                .o_id_branch           (in_item.id_branch),
                .o_wb_c_adr            (in_item.wb_c_adr),
                .o_wb_c_dat            (in_item.wb_c_dat),
                .o_wb_c_val            (in_item.wb_c_val),
                .o_wb_c_sel            (in_item.wb_c_sel),
                .o_wb_h_dat            (in_item.wb_h_dat),
                .o_wb_h_val            (in_item.wb_h_val),
                .o_wb_l_dat            (in_item.wb_l_dat),
                .o_wb_l_val            (in_item.wb_l_val)
            );
            in_id_stall = reg_intf.id_stall;
            in_id_flush = reg_intf.id_flush;
            drv_ap.write(in_item); // To the predictor
            have_input = 1'b1;
            @(posedge reg_intf.i_clk);
        end
    endtask : run_phase

endclass : registers_monitor
`endif // __REGISTERS_MONITOR__SVH
