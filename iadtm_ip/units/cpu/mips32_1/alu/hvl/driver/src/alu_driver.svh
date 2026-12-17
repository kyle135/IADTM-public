`ifndef __ALU_DRIVER__SVH
    `define __ALU_DRIVER__SVH
//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:          Kyle D. Gilsdorf
// Module Name:     alu_driver
// Description:     UVM Driver
// · Receives transactions from the Sequencer.
// · Sends transactions to the interface.
//-------------------------------------------------------------------------------------------------
class  alu_driver extends uvm_driver #(alu_sequence_item);
    typedef  alu_driver this_type_t;
    `uvm_component_utils(alu_driver)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------    
    virtual  alu_interface                alu_intf;
    alu_config                            alu_cfg; 
    uvm_analysis_port #(alu_sequence_item) drv_ap;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    // Class constructor
    function new(string name="alu_driver", uvm_component parent);
       super.new(name, parent);
 
       drv_ap = new("drv_ap", this);
    endfunction : new
 
    function void build_phase(uvm_phase phase);
       super.build_phase(phase);

        if (!uvm_config_db#(virtual alu_interface)::get(this, "", "alu_intf", alu_intf))
            `uvm_fatal("alu_driver", {"Virtual interface must be set for ", get_full_name ( ), "alu_intf"})
        if (!uvm_config_db#(alu_config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal("alu_driver", {"Configuration Object be set for ", get_full_name ( ), "alu_cfg"})
    endfunction : build_phase


    // /// Reset Phase Task, reset is Active LOW
    // task reset_phase(uvm_phase phase);
    //     phase.raise_objection(this);
    //     alu_intf.i_rst_n = 1'b0;
    //     #13;
    //     alu_intf.i_rst_n = 1'b1;
    //     phase.drop_objection(this);
    //   endtask: reset_phase 

    task run_phase ( uvm_phase phase );
        wait(alu_intf.i_rst_n === 1'b1);
        @(posedge alu_intf.i_clk);
        drive( );
    endtask : run_phase
 
    virtual task drive( );
        // Local Task Variables
        alu_sequence_item item; // Declare a sequence_item handle.
 
        forever begin
            // Requence a new transaction.
            seq_item_port.get_next_item(item); 
            // Send transaction to DUT.
            alu_intf.drive_inputs (     //
                item.instruction,       //
                item.program_counter,    //
                item.gpr_a,             //
                item.gpr_b,             //
                item.gpr_c,             //
                item.SPR_h,             //
                item.SPR_l              //
            );
            // Driver is done with this handle.
            seq_item_port.item_done();

            drv_ap.write(item);
            @(posedge alu_intf.i_clk);
        end
    endtask : drive
 endclass :  alu_driver
 `endif // __ALU_DRIVER__SVH