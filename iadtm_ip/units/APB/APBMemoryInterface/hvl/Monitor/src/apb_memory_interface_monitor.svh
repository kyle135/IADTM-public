//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_monitor
// Description:  UVM Monitor for apb_memory_interface testbench.
//               Detects completed APB transactions (pselx & penable & pready)
//               and sends captured inputs to the Predictor (via drv_ap) and
//               captured outputs to the ScoreBoard (via mon_ap).
//               Ordering: drv_ap is written before mon_ap to ensure the
//               Predictor updates the ScoreBoard queue before comparison.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_MONITOR__SVH
    `define __APBMEMORYINTERFACE_MONITOR__SVH
class apb_memory_interface_monitor extends uvm_monitor;
    typedef apb_memory_interface_monitor this_type_t;
    `uvm_component_utils(apb_memory_interface_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_vif_t                                               apb_intf;
    apb_memory_interface_config                               apb_cfg;
    uvm_analysis_port #(apb_memory_interface_sequence_item)    drv_ap;
    uvm_analysis_port #(apb_memory_interface_sequence_item)    mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(apb_vif_t)::get(this, "", "apb_intf", apb_intf))
            `uvm_fatal("apb_memory_interface_monitor", {"Virtual interface must be set for ", get_full_name(), ".apb_intf"});
        if (!uvm_config_db#(apb_memory_interface_config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("apb_memory_interface_monitor", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(apb_intf.presetn === 1'b1);
        @(posedge apb_intf.clk);
        monitor_transactions();
    endtask : run_phase

    //-------------------------------------------------------------------------
    // monitor_transactions — detects completed APB transfers
    //
    // A completed transfer is detected when all three are asserted:
    //   pselx[0], penable, pready
    // At that point, both inputs and outputs are valid and can be captured.
    //-------------------------------------------------------------------------
    virtual task monitor_transactions();
    apb_memory_interface_sequence_item input_item;
    apb_memory_interface_sequence_item output_item;
    begin
        forever begin
            @(posedge apb_intf.clk);
            #1;

            if (apb_intf.pselx[0] && apb_intf.penable && apb_intf.pready) begin
                //─── Capture Inputs (for Predictor) ──────────────
                input_item = apb_memory_interface_sequence_item::type_id::create("input_item");
                apb_intf.capture_inputs(
                    .o_addr  (input_item.addr),
                    .o_write (input_item.write),
                    .o_wdata (input_item.wdata),
                    .o_strb  (input_item.strb)
                );

                //─── Capture Outputs (for ScoreBoard) ────────────
                output_item = apb_memory_interface_sequence_item::type_id::create("output_item");
                output_item.addr  = input_item.addr;
                output_item.write = input_item.write;
                output_item.wdata = input_item.wdata;
                output_item.strb  = input_item.strb;
                apb_intf.capture_response(
                    .o_rdata  (output_item.rdata),
                    .o_slverr (output_item.slverr)
                );

                //─── Send to Predictor FIRST, then ScoreBoard ────
                // Ordering matters: predictor updates expected queue
                // before scoreboard attempts comparison.
                drv_ap.write(input_item);
                mon_ap.write(output_item);
            end
        end
    end
    endtask : monitor_transactions

endclass : apb_memory_interface_monitor
`endif // __APBMEMORYINTERFACE_MONITOR__SVH
