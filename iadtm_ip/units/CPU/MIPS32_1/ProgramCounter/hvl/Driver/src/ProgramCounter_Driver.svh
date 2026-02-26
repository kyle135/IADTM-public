`ifndef __PROGRAMCOUNTER_DRIVER__SVH
    `define __PROGRAMCOUNTER_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Driver
// Description:  UVM Driver for ProgramCounter testbench. Drives instruction,
//               zero, jump, and branch signals onto the interface.
//-----------------------------------------------------------------------------
class ProgramCounter_Driver extends uvm_driver #(ProgramCounter_SequenceItem);
    typedef ProgramCounter_Driver this_type_t;
    `uvm_component_utils(ProgramCounter_Driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual ProgramCounter_Interface                    pc_intf;
    ProgramCounter_Config                               pc_cfg;
    uvm_analysis_port #(ProgramCounter_SequenceItem)    drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ProgramCounter_Interface)::get(this, "", "pc_intf", pc_intf))
            `uvm_fatal("ProgramCounter_Driver", {"Virtual interface must be set for ", get_full_name(), "pc_intf"})
        if (!uvm_config_db#(ProgramCounter_Config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("ProgramCounter_Driver", {"Configuration Object must be set for ", get_full_name(), "pc_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(pc_intf.rstn === 1'b1);
        @(posedge pc_intf.clk);
        drive();
    endtask : run_phase

    virtual task drive();
        ProgramCounter_SequenceItem item;
        forever begin
            seq_item_port.get_next_item(item);
            pc_intf.drive_inputs(
                item.Instruction,
                item.Zero,
                item.Jump,
                item.Branch,
                item.JumpTarget
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge pc_intf.clk);
        end
    endtask : drive

endclass : ProgramCounter_Driver
`endif // __PROGRAMCOUNTER_DRIVER__SVH
