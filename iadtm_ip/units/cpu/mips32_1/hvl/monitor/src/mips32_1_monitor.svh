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
    uvm_analysis_port #(mips32_1_sequence_item)       wb_ap;      // WB retire events (to ScoreBoard)
    uvm_analysis_port #(mips32_1_sequence_item)       exc_ap;     // Exceptions taken (to Predictor)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
        wb_ap  = new("wb_ap",  this);
        exc_ap = new("exc_ap", this);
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
        fork
            monitor_commits();
            monitor_dmem_bus();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Committed instructions (VER-036)
    //-------------------------------------------------------------------------
    // The predictor models the instructions the core executes, not instruction-bus
    // fetches: since the fetch line buffer (FEAT-039) the bus carries whole lines,
    // including words a taken branch skips, and a loop inside a line repeats with no bus
    // traffic. The testbench registers, at each edge, whether the instruction leaving EX
    // committed (no memory stall, no exception or ERET), its PC and word, and the GPR
    // write it made in that cycle. Each commit gets the next retire ID, and its write (if
    // any) carries that ID, so a missing or extra write mismatches once instead of
    // shifting every later pair. The commit is published before its write, so the
    // prediction exists when the write reaches the predictor and the scoreboard.
    // Exceptions taken go to exc_ap, for the predictor's CP0 model.
    virtual task monitor_commits();
    mips32_1_sequence_item item;
    mips32_1_sequence_item wb_item;
    mips32_1_sequence_item exc_item;
    int unsigned commit_counter;
    begin
        commit_counter = 0;
        forever begin
            @(posedge mips_intf.i_clk);
            #1ns;
            if (mips_intf.i_rst_n !== 1'b1) begin
                // Retire IDs restart with the core; the predictor restarts its own count
                // at the same reset.
                commit_counter = 0;
                continue;
            end
            if (mips_intf.exc_valid === 1'b1 || mips_intf.eret_valid === 1'b1) begin
                exc_item = mips32_1_sequence_item::type_id::create("exc_item");
                exc_item.exc_valid        = (mips_intf.exc_valid === 1'b1);
                exc_item.exc_eret         = (mips_intf.exc_valid !== 1'b1);
                exc_item.exc_code         = mips_intf.exc_code;
                exc_item.exc_epc          = mips_intf.exc_epc;
                exc_item.exc_bd           = mips_intf.exc_bd;
                exc_item.exc_bad_vaddr_we = mips_intf.exc_bad_vaddr_we;
                exc_item.exc_bad_vaddr    = mips_intf.exc_bad_vaddr;
                exc_ap.write(exc_item);
            end
            if (mips_intf.commit_valid === 1'b1) begin
                commit_counter++;
                item = mips32_1_sequence_item::type_id::create("commit_item");
                item.i_HSEL          = 1'b1;
                item.i_HWRITE        = 1'b0;
                item.i_HTRANS        = 2'b10;
                item.i_HADDR         = mips_intf.commit_pc;
                item.i_HWDATA        = '0;
                item.i_HRDATA        = mips_intf.commit_instr;
                item.wb_c_val        = 1'b0;
                item.wb_c_adr        = '0;
                item.wb_c_dat        = '0;
                item.wb_retire_id    = commit_counter;
                item.wb_retire_valid = 1'b1;
                drv_ap.write(item);
                if (mips_intf.commit_wb_val === 1'b1) begin
                    wb_item = mips32_1_sequence_item::type_id::create("wb_item");
                    wb_item.wb_c_val        = 1'b1;
                    wb_item.wb_c_adr        = mips_intf.commit_wb_adr;
                    wb_item.wb_c_dat        = mips_intf.commit_wb_dat;
                    wb_item.wb_retire_id    = commit_counter;
                    wb_item.wb_retire_valid = 1'b1;
                    wb_item.i_HADDR         = mips_intf.commit_pc;
                    wb_item.i_HRDATA        = mips_intf.commit_instr;
                    wb_ap.write(wb_item);
                end
            end
        end
    end
    endtask : monitor_commits

    //-------------------------------------------------------------------------
    // Monitor data memory bus — captures load/store transactions
    //-------------------------------------------------------------------------
    virtual task monitor_dmem_bus();
    mips32_1_sequence_item item;
    begin
        forever begin
            @(posedge mips_intf.i_clk);

            if (mips_intf.i_rst_n !== 1'b1)
                continue;

            #2ns;
            // Capture when data bus is active
            if (mips_intf.d_HSEL === 1'b1 && mips_intf.d_HTRANS[1] === 1'b1 &&
                mips_intf.d_HREADY === 1'b1) begin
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
