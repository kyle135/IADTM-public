`ifndef __REGISTERS_DRIVER__SVH
    `define __REGISTERS_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_driver
// Description:  UVM Driver for registers testbench. Drives decoded instruction,
//               write-back, and pipeline control signals onto the interface.
//-----------------------------------------------------------------------------
class registers_driver extends uvm_driver #(registers_sequence_item);
    typedef registers_driver this_type_t;
    `uvm_component_utils(registers_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual registers_interface                     reg_intf;
    registers_config                                reg_cfg;
    uvm_analysis_port #(registers_sequence_item)     drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual registers_interface)::get(this, "", "reg_intf", reg_intf))
            `uvm_fatal("registers_driver", {"Virtual interface must be set for ", get_full_name(), ".reg_intf"})
        if (!uvm_config_db#(registers_config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("registers_driver", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(reg_intf.i_rst_n === 1'b1);
        @(posedge reg_intf.i_clk);
        drive();
    endtask : run_phase

    virtual task drive();
        registers_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);
            reg_intf.drive_inputs(
                .i_rd_stall            (item.rd_stall),
                .i_rd_flush            (item.rd_flush),
                .i_id_instruction      (item.id_instruction),
                .i_id_instruction_valid (item.id_instruction_valid),
                .i_id_a_adr            (item.id_a_adr),
                .i_id_b_adr            (item.id_b_adr),
                .i_id_c_adr            (item.id_c_adr),
                .i_id_immediate        (item.id_immediate),
                .i_id_program_counter   (item.id_program_counter),
                .i_id_zero             (item.id_zero),
                .i_id_jump             (item.id_jump),
                .i_id_target           (item.id_target),
                .i_id_branch           (item.id_branch),
                .i_wb_c_adr            (item.wb_c_adr),
                .i_wb_c_dat            (item.wb_c_dat),
                .i_wb_c_val            (item.wb_c_val),
                .i_wb_c_sel            (item.wb_c_sel),
                .i_wb_h_dat            (item.wb_h_dat),
                .i_wb_h_val            (item.wb_h_val),
                .i_wb_l_dat            (item.wb_l_dat),
                .i_wb_l_val            (item.wb_l_val)
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge reg_intf.i_clk);
        end
    endtask : drive

endclass : registers_driver
`endif // __REGISTERS_DRIVER__SVH
