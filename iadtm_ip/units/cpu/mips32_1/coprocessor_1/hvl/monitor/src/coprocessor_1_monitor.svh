//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_monitor
// Description:  UVM Monitor for coprocessor_1 testbench. Monitors inputs
//               (sent to Predictor) and outputs (sent to ScoreBoard).
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_MONITOR__SVH
    `define __COPROCESSOR_1_MONITOR__SVH
class coprocessor_1_monitor extends uvm_monitor;
    typedef coprocessor_1_monitor this_type_t;
    `uvm_component_utils(coprocessor_1_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual coprocessor_1_interface                    cp1_intf;
    coprocessor_1_config                               cp1_cfg;
    uvm_analysis_port #(coprocessor_1_sequence_item)   drv_ap;
    uvm_analysis_port #(coprocessor_1_sequence_item)   mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual coprocessor_1_interface)::get(this, "", "cp1_intf", cp1_intf))
            `uvm_fatal("coprocessor_1_monitor", {"Virtual interface must be set for ", get_full_name(), ".cp1_intf"});
        if (!uvm_config_db#(coprocessor_1_config)::get(this, "", "cp1_cfg", cp1_cfg))
            `uvm_fatal("coprocessor_1_monitor", {"Configuration object must be set for ", get_full_name(), ".cp1_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(cp1_intf.i_rst_n === 1'b1);
        @(posedge cp1_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    coprocessor_1_sequence_item item;
    begin
        item = coprocessor_1_sequence_item::type_id::create("input_item");
        forever begin
            cp1_intf.capture_inputs(
                .o_cp1_en(item.cp1_en),
                .o_cp1_we(item.cp1_we),
                .o_cp1_addr(item.cp1_addr),
                .o_cp1_wdata(item.cp1_wdata),
                .o_cp1_ctrl_we(item.cp1_ctrl_we),
                .o_cp1_ctrl_addr(item.cp1_ctrl_addr),
                .o_cp1_ctrl_wdata(item.cp1_ctrl_wdata)
            );
            drv_ap.write(item);
            @(posedge cp1_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    coprocessor_1_sequence_item item;
    begin
        item = coprocessor_1_sequence_item::type_id::create("output_item");
        forever begin
            @(posedge cp1_intf.i_clk);
            #1ns;
            cp1_intf.capture_outputs(
                .o_cp1_rdata(item.cp1_rdata),
                .o_cp1_ready(item.cp1_ready),
                .o_cp1_usable(item.cp1_usable),
                .o_cp1_ctrl_rdata(item.cp1_ctrl_rdata)
            );
            mon_ap.write(item);
        end
    end
    endtask : monitor_outputs

endclass : coprocessor_1_monitor
`endif // __COPROCESSOR_1_MONITOR__SVH
