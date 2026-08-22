`ifndef __INSTRUCTION_DECODER_DRIVER__SVH
    `define __INSTRUCTION_DECODER_DRIVER__SVH
//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_driver
//----------------------------------------------------------------------------- 
class instruction_decoder_driver extends uvm_driver #(instruction_decoder_sequence_item);
    typedef instruction_decoder_driver this_type_t;
    `uvm_component_utils(instruction_decoder_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_decoder_interface                    id_intf;
    instruction_decoder_config                               id_cfg;
    uvm_analysis_port #(instruction_decoder_sequence_item)    drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual instruction_decoder_interface)::get(this, "", "id_intf", id_intf))
            `uvm_fatal("instruction_decoder_driver", {"Virtual interface must be set for ", get_full_name(), "id_intf"})
        if (!uvm_config_db#(instruction_decoder_config)::get(this, "", "id_cfg", id_cfg))
            `uvm_fatal("instruction_decoder_driver", {"Configuration Object must be set for ", get_full_name(), "id_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(id_intf.i_rst_n === 1'b1);
        @(posedge id_intf.i_clk);
        drive();
    endtask : run_phase

    virtual task drive();
        instruction_decoder_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);
            id_intf.drive_inputs(
                item.instruction,
                item.instruction_valid,
                item.program_counter,
                item.rd_stall,
                item.rd_flush
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge id_intf.i_clk);
        end
    endtask : drive

endclass : instruction_decoder_driver
`endif // __INSTRUCTION_DECODER_DRIVER__SVH
