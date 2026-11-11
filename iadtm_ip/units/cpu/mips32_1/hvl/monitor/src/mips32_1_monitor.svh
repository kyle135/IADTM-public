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

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
        wb_ap  = new("wb_ap",  this);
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
            monitor_imem_bus();
            monitor_dmem_bus();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Monitor instruction memory bus — captures instruction fetches
    //-------------------------------------------------------------------------
    virtual task monitor_imem_bus();
    mips32_1_sequence_item item;
    logic pending_valid;
    logic pending_i_HSEL;
    logic pending_i_HWRITE;
    logic [1:0] pending_i_HTRANS;
    logic [A-1:0] pending_i_HADDR;
    logic [D-1:0] pending_i_HWDATA;
    logic prev_wb_valid;
    logic [4:0] prev_wb_adr;
    logic [D-1:0] prev_wb_dat;
    int unsigned wb_retire_counter;
    mips32_1_sequence_item wb_item;
    logic wb_seen_valid;
    logic [4:0] wb_seen_adr;
    logic [D-1:0] wb_seen_dat;
    begin
        pending_valid = 1'b0;
        prev_wb_valid = 1'b0;
        prev_wb_adr   = '0;
        prev_wb_dat   = '0;
        wb_retire_counter = 0;
        wb_seen_valid = 1'b0;
        wb_seen_adr   = '0;
        wb_seen_dat   = '0;

        forever begin
            @(posedge mips_intf.i_clk);

            if (mips_intf.i_rst_n !== 1'b1) begin
                pending_valid = 1'b0;
                prev_wb_valid = 1'b0;
                wb_seen_valid = 1'b0;
                // Retire IDs restart with the core; the predictor restarts its own count
                // at the same reset.
                wb_retire_counter = 0;
                continue;
            end

            // Publish WB retire events on their own channel, sampled every clock. Writebacks
            // retire on back-to-back cycles while fetch responses complete only every other
            // cycle, so sampling them with the fetch response (as before VER-024) missed about
            // half and shifted the retire-ID pairing. A writeback held unchanged over several
            // cycles still counts once.
            if (mips_intf.wb_c_val === 1'b1 && mips_intf.wb_c_adr != 5'd0) begin
                if (!(wb_seen_valid &&
                      mips_intf.wb_c_adr == wb_seen_adr &&
                      mips_intf.wb_c_dat == wb_seen_dat)) begin
                    wb_retire_counter++;
                    wb_item = mips32_1_sequence_item::type_id::create("wb_item");
                    wb_item.wb_c_val        = 1'b1;
                    wb_item.wb_c_adr        = mips_intf.wb_c_adr;
                    wb_item.wb_c_dat        = mips_intf.wb_c_dat;
                    wb_item.wb_retire_id    = wb_retire_counter;
                    wb_item.wb_retire_valid = 1'b1;
                    wb_item.i_HADDR         = mips_intf.i_HADDR;
                    wb_item.i_HRDATA        = mips_intf.i_HRDATA;
                    wb_ap.write(wb_item);
                end
                wb_seen_valid = 1'b1;
                wb_seen_adr   = mips_intf.wb_c_adr;
                wb_seen_dat   = mips_intf.wb_c_dat;
            end else begin
                wb_seen_valid = 1'b0;
            end

            // Emit response for the previously accepted fetch request.
            if (pending_valid && mips_intf.i_HREADY === 1'b1) begin
                item = mips32_1_sequence_item::type_id::create("imem_item");
                item.i_HSEL   = pending_i_HSEL;
                item.i_HWRITE = pending_i_HWRITE;
                item.i_HTRANS = pending_i_HTRANS;
                item.i_HADDR  = pending_i_HADDR;
                item.i_HWDATA = pending_i_HWDATA;
                item.i_HRDATA = mips_intf.i_HRDATA;
                item.wb_c_adr = mips_intf.wb_c_adr;
                item.wb_c_dat = mips_intf.wb_c_dat;
                item.wb_c_val = mips_intf.wb_c_val;
                item.wb_retire_id = '0;
                item.wb_retire_valid = 1'b0;

                // Some DUT implementations keep wb_c_val asserted across
                // multiple cycles for a single retirement. Collapse repeated
                // identical samples so downstream compare logic sees one event.
                if (item.wb_c_val && item.wb_c_adr != 5'd0) begin
                    if (prev_wb_valid &&
                        item.wb_c_adr == prev_wb_adr &&
                        item.wb_c_dat == prev_wb_dat)
                        item.wb_c_val = 1'b0;
                    else begin
                        prev_wb_valid = 1'b1;
                        prev_wb_adr   = item.wb_c_adr;
                        prev_wb_dat   = item.wb_c_dat;
                    end
                end else begin
                    prev_wb_valid = 1'b0;
                end

                // Retire IDs belong to the per-clock wb_ap events above, not to fetch items.
                drv_ap.write(item);
            end

            #2ns;
            // Latch next accepted fetch request for response matching.
            pending_valid = (mips_intf.i_HSEL === 1'b1 &&
                             mips_intf.i_HTRANS[1] === 1'b1 &&
                             mips_intf.i_HREADY === 1'b1);
            if (pending_valid) begin
                pending_i_HSEL   = mips_intf.i_HSEL;
                pending_i_HWRITE = mips_intf.i_HWRITE;
                pending_i_HTRANS = mips_intf.i_HTRANS;
                pending_i_HADDR  = mips_intf.i_HADDR;
                pending_i_HWDATA = mips_intf.i_HWDATA;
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
