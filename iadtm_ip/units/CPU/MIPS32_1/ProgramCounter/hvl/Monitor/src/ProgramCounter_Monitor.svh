//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Monitor
// Description:  UVM Monitor for ProgramCounter testbench. Monitors inputs
//               (sent to Predictor) and outputs (sent to ScoreBoard).
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_MONITOR__SVH
    `define __PROGRAMCOUNTER_MONITOR__SVH
class ProgramCounter_Monitor extends uvm_monitor;
    typedef ProgramCounter_Monitor this_type_t;
    `uvm_component_utils(ProgramCounter_Monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual ProgramCounter_Interface                    pc_intf;
    ProgramCounter_Config                               pc_cfg;
    uvm_analysis_port #(ProgramCounter_SequenceItem)    drv_ap;
    uvm_analysis_port #(ProgramCounter_SequenceItem)    mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ProgramCounter_Interface)::get(this, "", "pc_intf", pc_intf))
            `uvm_fatal("ProgramCounter_Monitor", {"Virtual interface must be set for ", get_full_name(), ".pc_intf"});
        if (!uvm_config_db#(ProgramCounter_Config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("ProgramCounter_Monitor", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(pc_intf.rstn === 1'b1);
        @(posedge pc_intf.clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    ProgramCounter_SequenceItem item;
    begin
        item = ProgramCounter_SequenceItem::type_id::create("input_item");
        forever begin
            pc_intf.capture_inputs(
                .o_Instruction(item.Instruction),
                .o_Zero(item.Zero),
                .o_Jump(item.Jump),
                .o_Branch(item.Branch),
                .o_JumpTarget(item.JumpTarget)
            );
            drv_ap.write(item);
            @(posedge pc_intf.clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    ProgramCounter_SequenceItem item;
    begin
        item = ProgramCounter_SequenceItem::type_id::create("output_item");
        forever begin
            @(posedge pc_intf.clk);
            #1ns;
            pc_intf.capture_outputs(
                .o_ProgramCounter(item.pc_out)
            );
            mon_ap.write(item);
        end
    end
    endtask : monitor_outputs

endclass : ProgramCounter_Monitor
`endif // __PROGRAMCOUNTER_MONITOR__SVH
