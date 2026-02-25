//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Monitor
// Description:  UVM Monitor for Registers testbench. Captures inputs
//               (sent to Predictor via drv_ap) and outputs (sent to
//               ScoreBoard via mon_ap).
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_MONITOR__SVH
    `define __REGISTERS_MONITOR__SVH
class Registers_Monitor extends uvm_monitor;
    typedef Registers_Monitor this_type_t;
    `uvm_component_utils(Registers_Monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual Registers_Interface                     reg_intf;
    Registers_Config                                reg_cfg;
    uvm_analysis_port #(Registers_SequenceItem)     drv_ap;
    uvm_analysis_port #(Registers_SequenceItem)     mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual Registers_Interface)::get(this, "", "reg_intf", reg_intf))
            `uvm_fatal("Registers_Monitor", {"Virtual interface must be set for ", get_full_name(), ".reg_intf"});
        if (!uvm_config_db#(Registers_Config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("Registers_Monitor", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(reg_intf.rstn === 1'b1);
        @(posedge reg_intf.clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    Registers_SequenceItem item;
    begin
        item = Registers_SequenceItem::type_id::create("input_item");
        forever begin
            reg_intf.capture_inputs(
                .o_rd_Stall            (item.rd_Stall),
                .o_rd_Flush            (item.rd_Flush),
                .o_id_Instruction      (item.id_Instruction),
                .o_id_InstructionValid (item.id_InstructionValid),
                .o_id_a_adr            (item.id_a_adr),
                .o_id_b_adr            (item.id_b_adr),
                .o_id_c_adr            (item.id_c_adr),
                .o_id_Immediate        (item.id_Immediate),
                .o_id_ProgramCounter   (item.id_ProgramCounter),
                .o_id_Zero             (item.id_Zero),
                .o_id_Jump             (item.id_Jump),
                .o_id_Target           (item.id_Target),
                .o_id_Branch           (item.id_Branch),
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
            @(posedge reg_intf.clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    Registers_SequenceItem item;
    begin
        item = Registers_SequenceItem::type_id::create("output_item");
        forever begin
            @(posedge reg_intf.clk);
            #1ns;
            reg_intf.capture_outputs(
                .o_id_Stall            (item.out_id_Stall),
                .o_id_Flush            (item.out_id_Flush),
                .o_rd_Instruction      (item.out_rd_Instruction),
                .o_rd_InstructionValid (item.out_rd_InstructionValid),
                .o_rd_a_adr            (item.out_rd_a_adr),
                .o_rd_b_adr            (item.out_rd_b_adr),
                .o_rd_c_adr            (item.out_rd_c_adr),
                .o_rd_Immediate        (item.out_rd_Immediate),
                .o_rd_ProgramCounter   (item.out_rd_ProgramCounter),
                .o_rd_Zero             (item.out_rd_Zero),
                .o_rd_Jump             (item.out_rd_Jump),
                .o_rd_Target           (item.out_rd_Target),
                .o_rd_Branch           (item.out_rd_Branch),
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

endclass : Registers_Monitor
`endif // __REGISTERS_MONITOR__SVH
