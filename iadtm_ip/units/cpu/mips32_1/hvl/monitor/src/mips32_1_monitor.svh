//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_monitor
// Description:  UVM Monitor for mips32_1 top-level verification.
//               Monitors both AHB-Lite instruction and data bus transactions.
//               Sends captured input transactions to the Predictor via drv_ap,
//               and captured output transactions to the ScoreBoard via mon_ap.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_MONITOR__SVH
    `define __MIPS32_1_MONITOR__SVH
class mips32_1_monitor extends uvm_monitor;
    typedef mips32_1_monitor this_type_t;
    `uvm_component_utils(mips32_1_monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual mips32_1_interface                       mips_intf;
    mips32_1_config                                  mips_cfg;
    uvm_analysis_port #(mips32_1_sequence_item)       drv_ap;     // Input transactions (to Predictor)
    uvm_analysis_port #(mips32_1_sequence_item)       mon_ap;     // Output transactions (to ScoreBoard)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual mips32_1_interface)::get(this, "", "mips_intf", mips_intf))
            `uvm_fatal("mips32_1_monitor", {"Virtual interface must be set for ", get_full_name(), ".mips_intf"});
        if (!uvm_config_db#(mips32_1_config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("mips32_1_monitor", {"Configuration object must be set for ", get_full_name(), ".mips_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(mips_intf.i_rstn === 1'b1);
        @(posedge mips_intf.i_clk);
        fork
            monitor_imem_bus();
            monitor_dmem_bus();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Monitor instruction memory bus — captures instruction fetches
    //-------------------------------------------------------------------------
    virtual task monitor_imem_bus();
    mips32_1_sequence_item item;
    begin
        forever begin
            @(posedge mips_intf.i_clk);
            #1ns;
            // Capture when instruction bus is active
            if (mips_intf.i_HSEL === 1'b1 && mips_intf.i_HTRANS[1] === 1'b1) begin
                item = mips32_1_sequence_item::type_id::create("imem_item");
                item.i_HSEL   = mips_intf.i_HSEL;
                item.i_HWRITE = mips_intf.i_HWRITE;
                item.i_HTRANS = mips_intf.i_HTRANS;
                item.i_HADDR  = mips_intf.i_HADDR;
                item.i_HWDATA = mips_intf.i_HWDATA;
                item.i_HRDATA = mips_intf.i_HRDATA;
                item.wb_c_adr = mips_intf.wb_c_adr;
                item.wb_c_dat = mips_intf.wb_c_dat;
                item.wb_c_val = mips_intf.wb_c_val;
                drv_ap.write(item);
            end
        end
    end
    endtask : monitor_imem_bus

    //-------------------------------------------------------------------------
    // Monitor data memory bus — captures load/store transactions
    //-------------------------------------------------------------------------
    virtual task monitor_dmem_bus();
    mips32_1_sequence_item item;
    begin
        forever begin
            @(posedge mips_intf.i_clk);
            #1ns;
            // Capture when data bus is active
            if (mips_intf.d_HSEL === 1'b1 && mips_intf.d_HTRANS[1] === 1'b1) begin
                item = mips32_1_sequence_item::type_id::create("dmem_item");
                item.d_HSEL   = mips_intf.d_HSEL;
                item.d_HWRITE = mips_intf.d_HWRITE;
                item.d_HTRANS = mips_intf.d_HTRANS;
                item.d_HADDR  = mips_intf.d_HADDR;
                item.d_HWDATA = mips_intf.d_HWDATA;
                item.d_HRDATA = mips_intf.d_HRDATA;
                mon_ap.write(item);
            end
        end
    end
    endtask : monitor_dmem_bus

endclass : mips32_1_monitor
`endif // __MIPS32_1_MONITOR__SVH
