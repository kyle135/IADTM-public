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

    task run_phase(uvm_phase phase);
        wait(reg_intf.i_rst_n === 1'b1);
        @(posedge reg_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    registers_sequence_item item;
    begin
        item = registers_sequence_item::type_id::create("input_item");
        forever begin
            reg_intf.capture_inputs(
                .o_rd_stall            (item.rd_stall),
                .o_rd_flush            (item.rd_flush),
                .o_id_instruction      (item.id_instruction),
                .o_id_instruction_valid (item.id_instruction_valid),
                .o_id_a_adr            (item.id_a_adr),
                .o_id_b_adr            (item.id_b_adr),
                .o_id_c_adr            (item.id_c_adr),
                .o_id_immediate        (item.id_immediate),
                .o_id_program_counter   (item.id_program_counter),
                .o_id_zero             (item.id_zero),
                .o_id_jump             (item.id_jump),
                .o_id_target           (item.id_target),
                .o_id_branch           (item.id_branch),
                .o_wb_c_adr            (item.wb_c_adr),
                .o_wb_c_dat            (item.wb_c_dat),
                .o_wb_c_val            (item.wb_c_val),
                .o_wb_c_sel            (item.wb_c_sel),
                .o_wb_h_dat            (item.wb_h_dat),
                .o_wb_h_val            (item.wb_h_val),
                .o_wb_l_dat            (item.wb_l_dat),
                .o_wb_l_val            (item.wb_l_val)
            );
            drv_ap.write(item);
            @(posedge reg_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    registers_sequence_item item;
    begin
        item = registers_sequence_item::type_id::create("output_item");
        forever begin
            @(posedge reg_intf.i_clk);
            #1ns;
            reg_intf.capture_outputs(
                .o_id_stall            (item.out_id_stall),
                .o_id_flush            (item.out_id_flush),
                .o_rd_instruction      (item.out_rd_instruction),
                .o_rd_instruction_valid (item.out_rd_instruction_valid),
                .o_rd_a_adr            (item.out_rd_a_adr),
                .o_rd_b_adr            (item.out_rd_b_adr),
                .o_rd_c_adr            (item.out_rd_c_adr),
                .o_rd_immediate        (item.out_rd_immediate),
                .o_rd_program_counter   (item.out_rd_program_counter),
                .o_rd_zero             (item.out_rd_zero),
                .o_rd_jump             (item.out_rd_jump),
                .o_rd_target           (item.out_rd_target),
                .o_rd_branch           (item.out_rd_branch),
                .o_rd_a_dat            (item.out_rd_a_dat),
                .o_rd_b_dat            (item.out_rd_b_dat),
                .o_rd_c_dat            (item.out_rd_c_dat),
                .o_rd_h_dat            (item.out_rd_h_dat),
                .o_rd_l_dat            (item.out_rd_l_dat)
            );
            mon_ap.write(item);
        end
    end
    endtask : monitor_outputs

endclass : registers_monitor
`endif // __REGISTERS_MONITOR__SVH
