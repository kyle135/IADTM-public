//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Monitor
// Description:  UVM Monitor for MIPS32_1 top-level verification.
//               Monitors both AHB-Lite instruction and data bus transactions.
//               Sends captured input transactions to the Predictor via drv_ap,
//               and captured output transactions to the ScoreBoard via mon_ap.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_MONITOR__SVH
    `define __MIPS32_1_MONITOR__SVH
class MIPS32_1_Monitor extends uvm_monitor;
    typedef MIPS32_1_Monitor this_type_t;
    `uvm_component_utils(MIPS32_1_Monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual MIPS32_1_Interface                       mips_intf;
    MIPS32_1_Config                                  mips_cfg;
    uvm_analysis_port #(MIPS32_1_SequenceItem)       drv_ap;     // Input transactions (to Predictor)
    uvm_analysis_port #(MIPS32_1_SequenceItem)       mon_ap;     // Output transactions (to ScoreBoard)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual MIPS32_1_Interface)::get(this, "", "mips_intf", mips_intf))
            `uvm_fatal("MIPS32_1_Monitor", {"Virtual interface must be set for ", get_full_name(), ".mips_intf"});
        if (!uvm_config_db#(MIPS32_1_Config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("MIPS32_1_Monitor", {"Configuration object must be set for ", get_full_name(), ".mips_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(mips_intf.rstn === 1'b1);
        @(posedge mips_intf.clk);
        fork
            monitor_imem_bus();
            monitor_dmem_bus();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Monitor instruction memory bus — captures instruction fetches
    //-------------------------------------------------------------------------
    virtual task monitor_imem_bus();
    MIPS32_1_SequenceItem item;
    begin
        forever begin
            @(posedge mips_intf.clk);
            #1ns;
            // Capture when instruction bus is active
            if (mips_intf.i_HSEL === 1'b1 && mips_intf.i_HTRANS[1] === 1'b1) begin
                item = MIPS32_1_SequenceItem::type_id::create("imem_item");
                item.i_HSEL   = mips_intf.i_HSEL;
                item.i_HWRITE = mips_intf.i_HWRITE;
                item.i_HTRANS = mips_intf.i_HTRANS;
                item.i_HADDR  = mips_intf.i_HADDR;
                item.i_HWDATA = mips_intf.i_HWDATA;
                item.i_HRDATA = mips_intf.i_HRDATA;
                drv_ap.write(item);
            end
        end
    end
    endtask : monitor_imem_bus

    //-------------------------------------------------------------------------
    // Monitor data memory bus — captures load/store transactions
    //-------------------------------------------------------------------------
    virtual task monitor_dmem_bus();
    MIPS32_1_SequenceItem item;
    begin
        forever begin
            @(posedge mips_intf.clk);
            #1ns;
            // Capture when data bus is active
            if (mips_intf.d_HSEL === 1'b1 && mips_intf.d_HTRANS[1] === 1'b1) begin
                item = MIPS32_1_SequenceItem::type_id::create("dmem_item");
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

endclass : MIPS32_1_Monitor
`endif // __MIPS32_1_MONITOR__SVH
