`ifndef __COPROCESSOR_1_DRIVER__SVH
    `define __COPROCESSOR_1_DRIVER__SVH
//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_driver
// Description:  UVM Driver for coprocessor_1 testbench. Drives FPR and
//               control-register interface signals onto the interface.
//---------------------------------------------------------------------------
class coprocessor_1_driver extends uvm_driver #(coprocessor_1_sequence_item);
    typedef coprocessor_1_driver this_type_t;
    `uvm_component_utils(coprocessor_1_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual coprocessor_1_interface                    cp1_intf;
    coprocessor_1_config                               cp1_cfg;
    uvm_analysis_port #(coprocessor_1_sequence_item)   drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual coprocessor_1_interface)::get(this, "", "cp1_intf", cp1_intf))
            `uvm_fatal("coprocessor_1_driver", {"Virtual interface must be set for ", get_full_name(), "cp1_intf"})
        if (!uvm_config_db#(coprocessor_1_config)::get(this, "", "cp1_cfg", cp1_cfg))
            `uvm_fatal("coprocessor_1_driver", {"Configuration Object must be set for ", get_full_name(), "cp1_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(cp1_intf.i_rst_n === 1'b1);
        @(posedge cp1_intf.i_clk);
        drive();
    endtask : run_phase

    virtual task drive();
        coprocessor_1_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);
            cp1_intf.drive_inputs(
                item.cp1_en,
                item.cp1_we,
                item.cp1_addr,
                item.cp1_wdata,
                item.cp1_ctrl_we,
                item.cp1_ctrl_addr,
                item.cp1_ctrl_wdata
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge cp1_intf.i_clk);
        end
    endtask : drive

endclass : coprocessor_1_driver
`endif // __COPROCESSOR_1_DRIVER__SVH
