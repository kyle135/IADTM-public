`ifndef __INSTRUCTIONDECODER_DRIVER__SVH
    `define __INSTRUCTIONDECODER_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Driver
//-----------------------------------------------------------------------------
class InstructionDecoder_Driver extends uvm_driver #(InstructionDecoder_SequenceItem);
    typedef InstructionDecoder_Driver this_type_t;
    `uvm_component_utils(InstructionDecoder_Driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual InstructionDecoder_Interface                    id_intf;
    InstructionDecoder_Config                               id_cfg;
    uvm_analysis_port #(InstructionDecoder_SequenceItem)    drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual InstructionDecoder_Interface)::get(this, "", "id_intf", id_intf))
            `uvm_fatal("InstructionDecoder_Driver", {"Virtual interface must be set for ", get_full_name(), "id_intf"})
        if (!uvm_config_db#(InstructionDecoder_Config)::get(this, "", "id_cfg", id_cfg))
            `uvm_fatal("InstructionDecoder_Driver", {"Configuration Object must be set for ", get_full_name(), "id_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(id_intf.rstn === 1'b1);
        @(posedge id_intf.clk);
        drive();
    endtask : run_phase

    virtual task drive();
        InstructionDecoder_SequenceItem item;
        forever begin
            seq_item_port.get_next_item(item);
            id_intf.drive_inputs(
                item.Instruction,
                item.InstructionValid,
                item.ProgramCounter,
                item.rd_Stall,
                item.rd_Flush
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge id_intf.clk);
        end
    endtask : drive

endclass : InstructionDecoder_Driver
`endif // __INSTRUCTIONDECODER_DRIVER__SVH
