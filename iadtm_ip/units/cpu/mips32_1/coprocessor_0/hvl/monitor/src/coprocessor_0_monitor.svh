//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_monitor.svh
// Description:  UVM Monitor for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_MONITOR__SVH
    `define __COPROCESSOR_0_MONITOR__SVH
class coprocessor_0_monitor extends uvm_monitor;
    `uvm_component_utils(coprocessor_0_monitor)
    virtual coprocessor_0_interface                      cp0_intf;
    coprocessor_0_config                                 cp0_cfg;
    uvm_analysis_port #(coprocessor_0_sequence_item)     drv_ap;
    uvm_analysis_port #(coprocessor_0_sequence_item)     mon_ap;

    function new(string name = "coprocessor_0_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual coprocessor_0_interface)::get(this, "", "cp0_intf", cp0_intf))
            `uvm_fatal("coprocessor_0_monitor", {"Virtual interface must be set for ", get_full_name(), ".cp0_intf"});
        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_monitor", {"Configuration object must be set for ", get_full_name(), ".cp0_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(cp0_intf.i_rst_n === 1'b1);
        @(posedge cp0_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    coprocessor_0_sequence_item item;
    begin
        item = coprocessor_0_sequence_item::type_id::create("input_item");
        forever begin
            cp0_intf.capture_inputs(
                .o_cp0_en   (item.cp0_en),
                .o_cp0_we   (item.cp0_we),
                .o_cp0_addr (item.cp0_addr),
                .o_cp0_wdata(item.cp0_wdata),
                .o_cp0_tlbop(item.cp0_tlbop)
            );
            drv_ap.write(item);
            @(posedge cp0_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    coprocessor_0_sequence_item item;
    begin
        item = coprocessor_0_sequence_item::type_id::create("output_item");
        // Sample the same cycle as monitor_inputs: inputs at posedge+1ns (inside
        // capture_inputs), outputs at posedge+2ns (this #1ns plus the one inside
        // capture_outputs). The predictor therefore sees each cycle's inputs
        // before the scoreboard sees that cycle's outputs, and the read mux
        // output belongs to the address driven in the same cycle.
        forever begin
            #1ns;
            cp0_intf.capture_outputs(
                .o_cp0_rdata   (item.cp0_rdata),
                .o_cp0_ready   (item.cp0_ready),
                .o_cp0_usable  (item.cp0_usable),
                .o_tlb_we      (item.tlb_we),
                .o_tlb_index   (item.tlb_index),
                .o_tlb_entry_hi(item.tlb_entry_hi),
                .o_tlb_entry_lo(item.tlb_entry_lo),
                .o_tlb_asid    (item.tlb_asid)
            );
            mon_ap.write(item);
            @(posedge cp0_intf.i_clk);
        end
    end
    endtask : monitor_outputs

endclass : coprocessor_0_monitor
`endif // __COPROCESSOR_0_MONITOR__SVH
