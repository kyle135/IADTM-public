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

    // One sample per clock, 1 ns after the edge, once the driver has applied the
    // cycle's inputs: the inputs go to the predictor and, in the same cycle, the
    // outputs they produce go to the scoreboard. cp1_rdata and cp1_ctrl_rdata are
    // combinational reads of state written by earlier cycles, so the predictor reads
    // before it applies the cycle's writes. (VER-040: the outputs used to be sampled a
    // cycle later than their inputs, and both tasks reused a single item object.)
    task run_phase(uvm_phase phase);
        coprocessor_1_sequence_item in_item;
        coprocessor_1_sequence_item out_item;
        wait(cp1_intf.i_rst_n === 1'b1);
        @(posedge cp1_intf.i_clk);
        forever begin
            in_item  = coprocessor_1_sequence_item::type_id::create("input_item");
            out_item = coprocessor_1_sequence_item::type_id::create("output_item");
            cp1_intf.capture_inputs(
                .o_cp1_en(in_item.cp1_en),
                .o_cp1_we(in_item.cp1_we),
                .o_cp1_addr(in_item.cp1_addr),
                .o_cp1_wdata(in_item.cp1_wdata),
                .o_cp1_ctrl_we(in_item.cp1_ctrl_we),
                .o_cp1_ctrl_addr(in_item.cp1_ctrl_addr),
                .o_cp1_ctrl_wdata(in_item.cp1_ctrl_wdata)
            );
            cp1_intf.capture_outputs(
                .o_cp1_rdata(out_item.cp1_rdata),
                .o_cp1_ready(out_item.cp1_ready),
                .o_cp1_usable(out_item.cp1_usable),
                .o_cp1_ctrl_rdata(out_item.cp1_ctrl_rdata),
                .o_cp1_hold(out_item.cp1_hold),
                .o_cp1_fcc(out_item.cp1_fcc),
                .o_cp1_fp_except(out_item.cp1_fp_except)
            );
            drv_ap.write(in_item);   // To the predictor, which feeds the scoreboard first
            mon_ap.write(out_item);  // Then the DUT's outputs for the same cycle
            @(posedge cp1_intf.i_clk);
        end
    endtask : run_phase

endclass : coprocessor_1_monitor
`endif // __COPROCESSOR_1_MONITOR__SVH
