//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_driver.svh
// Description:  UVM Driver for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_DRIVER__SVH
    `define __COPROCESSOR_0_DRIVER__SVH
class coprocessor_0_driver extends uvm_driver #(coprocessor_0_sequence_item);
    `uvm_component_utils(coprocessor_0_driver)
    virtual coprocessor_0_interface                      cp0_intf;
    coprocessor_0_config                                 cp0_cfg;
    uvm_analysis_port #(coprocessor_0_sequence_item)     drv_ap;

    function new(string name = "coprocessor_0_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual coprocessor_0_interface)::get(this, "", "cp0_intf", cp0_intf))
            `uvm_fatal("coprocessor_0_driver", {"Virtual interface must be set for ", get_full_name(), "cp0_intf"})
        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_driver", {"Configuration Object must be set for ", get_full_name(), "cp0_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Hold the bus idle through reset so the monitor never samples X.
        cp0_intf.drive_inputs(1'b0, 1'b0, '0, '0, 3'b000);
        wait(cp0_intf.i_rst_n === 1'b1);
        @(posedge cp0_intf.i_clk);
        drive();
    endtask : run_phase

    virtual task drive();
        coprocessor_0_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);
            cp0_intf.drive_inputs(
                item.cp0_en,
                item.cp0_we,
                item.cp0_addr,
                item.cp0_wdata,
                item.cp0_tlbop
            );
            seq_item_port.item_done();
            drv_ap.write(item);
            @(posedge cp0_intf.i_clk);
        end
    endtask : drive

endclass : coprocessor_0_driver
`endif // __COPROCESSOR_0_DRIVER__SVH
