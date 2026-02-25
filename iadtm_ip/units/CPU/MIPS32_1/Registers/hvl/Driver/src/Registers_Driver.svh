`ifndef __REGISTERS_DRIVER__SVH
    `define __REGISTERS_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Driver
// Description:  UVM Driver for Registers testbench. Drives decoded instruction,
//               write-back, and pipeline control signals onto the interface.
//-----------------------------------------------------------------------------
class Registers_Driver extends uvm_driver #(Registers_SequenceItem);
    typedef Registers_Driver this_type_t;
    `uvm_component_utils(Registers_Driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual Registers_Interface                     reg_intf;
    Registers_Config                                reg_cfg;
    uvm_analysis_port #(Registers_SequenceItem)     drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual Registers_Interface)::get(this, "", "reg_intf", reg_intf))
            `uvm_fatal("Registers_Driver", {"Virtual interface must be set for ", get_full_name(), ".reg_intf"})
        if (!uvm_config_db#(Registers_Config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("Registers_Driver", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(reg_intf.rstn === 1'b1);
        @(posedge reg_intf.clk);
        drive();
    endtask : run_phase

    virtual task drive();
        Registers_SequenceItem item;
        forever begin
            seq_item_port.get_next_item(item);
            reg_intf.drive_inputs(
                .i_rd_Stall            (item.rd_Stall),
                .i_rd_Flush            (item.rd_Flush),
                .i_id_Instruction      (item.id_Instruction),
                .i_id_InstructionValid (item.id_InstructionValid),
                .i_id_a_adr            (item.id_a_adr),
                .i_id_b_adr            (item.id_b_adr),
                .i_id_c_adr            (item.id_c_adr),
                .i_id_Immediate        (item.id_Immediate),
                .i_id_ProgramCounter   (item.id_ProgramCounter),
                .i_id_Zero             (item.id_Zero),
                .i_id_Jump             (item.id_Jump),
                .i_id_Target           (item.id_Target),
                .i_id_Branch           (item.id_Branch),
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
            @(posedge reg_intf.clk);
        end
    endtask : drive

endclass : Registers_Driver
`endif // __REGISTERS_DRIVER__SVH
