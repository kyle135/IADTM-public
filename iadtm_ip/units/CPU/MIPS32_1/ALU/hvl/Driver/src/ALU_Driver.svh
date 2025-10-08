`ifndef __ALU_DRIVER__SVH
    `define __ALU_DRIVER__SVH
//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     ALU_Driver
// Description:     UVM Driver
// · Receives transactions from the Sequencer.
// · Sends transactions to the interface.
//-------------------------------------------------------------------------------------------------
class  ALU_Driver extends uvm_driver #(ALU_SequenceItem);
    typedef  ALU_Driver this_type_t;
    `uvm_component_utils(ALU_Driver)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------    
    virtual  ALU_Interface                alu_intf;
    ALU_Config                            alu_cfg; 
    uvm_analysis_port #(ALU_SequenceItem) drv_ap;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    // Class constructor
    function new(string name="ALU_Driver", uvm_component parent);
       super.new(name, parent);
 
       drv_ap = new("drv_ap", this);
    endfunction : new
 
    function void build_phase(uvm_phase phase);
       super.build_phase(phase);

        if (!uvm_config_db#(virtual ALU_Interface)::get(this, "", "alu_intf", alu_intf))
            `uvm_fatal("ALU_Driver", {"Virtual interface must be set for ", get_full_name ( ), "alu_intf"})
        if (!uvm_config_db#(ALU_Config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal("ALU_Driver", {"Configuration Object be set for ", get_full_name ( ), "alu_cfg"})
    endfunction : build_phase


    // /// Reset Phase Task, reset is Active LOW
    // task reset_phase(uvm_phase phase);
    //     phase.raise_objection(this);
    //     alu_intf.rstn = 1'b0;
    //     #13;
    //     alu_intf.rstn = 1'b1;
    //     phase.drop_objection(this);
    //   endtask: reset_phase 

    task run_phase ( uvm_phase phase );
        wait(alu_intf.rstn === 1'b1);
        @(posedge alu_intf.clk);
        drive( );
    endtask : run_phase
 
    virtual task drive( );
        // Local Task Variables
        ALU_SequenceItem item; // Declare a sequence_item handle.
 
        forever begin
            // Requence a new transaction.
            seq_item_port.get_next_item(item); 
            // Send transaction to DUT.
            alu_intf.drive_inputs (     //
                item.Instruction,       //
                item.ProgramCounter,    //
                item.GPR_a,             //
                item.GPR_b,             //
                item.GPR_c,             //
                item.SPR_h,             //
                item.SPR_l              //
            );
            // Driver is done with this handle.
            seq_item_port.item_done();

            drv_ap.write(item);
            @(posedge alu_intf.clk);
        end
    endtask : drive
 endclass :  ALU_Driver
 `endif // __ALU_DRIVER__SVH