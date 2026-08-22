//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_driver
// Description:  UVM Driver for ahb_arbiter verification.
//
//               For each sequence item the driver:
//                 1. Asserts HSEL and HTRANS=NONSEQ for all active masters.
//                 2. Drives unique word-aligned addresses and write data.
//                 3. Holds the slave response (s_HRDATA, s_HREADY) according
//                    to slave_wait: insert slave_wait cycles of HREADY=0 then
//                    assert HREADY=1.
//                 4. Waits for the DUT to acknowledge (s_HREADY=1).
//                 5. Deasserts all active masters' HSEL to return to IDLE.
//
//               The driver does NOT predict which master will win arbitration —
//               that is the scoreboard/predictor's responsibility.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_DRIVER__SVH
`define __AHB_ARBITER_DRIVER__SVH

class ahb_arbiter_driver extends uvm_driver #(ahb_arbiter_seq_item);
    `uvm_component_utils(ahb_arbiter_driver)

    // Driven stimulus stream for scoreboard expected path
    uvm_analysis_port #(ahb_arbiter_seq_item) drv_ap;
    // Captured DUT response stream for scoreboard actual path
    uvm_analysis_port #(ahb_arbiter_seq_item) act_ap;

    //-------------------------------------------------------------------------
    // Virtual interface
    //-------------------------------------------------------------------------
    virtual ahb_arbiter_interface #(
        .N ( AHB_ARB_N ),
        .A ( AHB_ARB_A ),
        .D ( AHB_ARB_D )
    ) vif;

    //=========================================================================
    // Constructor
    //=========================================================================
    function new(string name, uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
        act_ap = new("act_ap", this);
    endfunction : new

    //=========================================================================
    // build_phase — fetch virtual interface from config DB
    //=========================================================================
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual ahb_arbiter_interface #(
                .N ( AHB_ARB_N ),
                .A ( AHB_ARB_A ),
                .D ( AHB_ARB_D )))::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", {get_full_name(), ": no virtual interface found in config_db"})
    endfunction : build_phase

    //=========================================================================
    // run_phase
    //=========================================================================
    virtual task run_phase(uvm_phase phase);
        ahb_arbiter_seq_item req;

        // Hold all masters idle and present a ready slave until reset releases
        vif.initialize();
        @(posedge vif.rst_n);
        @(posedge vif.clk);

        forever begin
            ahb_arbiter_seq_item exp_tx;
            seq_item_port.get_next_item(req);
            drive_item(req);
            if (!$cast(exp_tx, req.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone ahb_arbiter_seq_item")
            drv_ap.write(exp_tx);
            seq_item_port.item_done();
        end
    endtask : run_phase

    //=========================================================================
    // drive_item — execute one ahb_arbiter_seq_item
    //=========================================================================
    task drive_item(ahb_arbiter_seq_item req);
        int unsigned wait_remaining;
        ahb_arbiter_seq_item act_tx;

        // ---- Address phase: assert all active masters simultaneously ----
        @(posedge vif.clk);
        #1;                         // Small skew so sampled after edge
        for (int i = 0; i < AHB_ARB_N; i++) begin
            if (req.m_active[i]) begin
                vif.set_master(
                    .master_id ( i             ),
                    .hsel      ( 1'b1          ),
                    .hwrite    ( req.m_write[i]),
                    .htrans    ( 2'b10         ),   // NONSEQ
                    .hsize     ( 3'b010        ),   // WORD
                    .hprot     ( req.m_prot[i] ),
                    .haddr     ( req.m_addr[i] ),
                    .hwdata    ( req.m_wdata[i])
                );
            end else begin
                vif.idle_master(i);
            end
        end

        // ---- Model slave response: insert wait states then HREADY=1 ----
        // Pre-cycle: slave not yet ready
        vif.s_HRDATA = req.slave_rdata;
        vif.s_HREADY = (req.slave_wait == 0) ? 1'b1 : 1'b0;

        wait_remaining = req.slave_wait;
        while (wait_remaining > 0) begin
            @(posedge vif.clk);
            wait_remaining--;
            vif.s_HREADY = (wait_remaining == 0) ? 1'b1 : 1'b0;
        end

        // ---- Wait for slave to accept (HREADY=1) ----
        // Already driven above; wait for the output edge
        @(posedge vif.clk);
        #1;

        // ---- Capture actual DUT outputs at completion boundary ----
        act_tx = ahb_arbiter_seq_item::type_id::create("act_tx", this);
        act_tx.copy(req);
        act_tx.s_HSEL   = vif.s_HSEL;
        act_tx.s_HWRITE = vif.s_HWRITE;
        act_tx.s_HTRANS = vif.s_HTRANS;
        act_tx.s_HSIZE  = vif.s_HSIZE;
        act_tx.s_HADDR  = vif.s_HADDR;
        act_tx.s_HWDATA = vif.s_HWDATA;
        act_tx.m_HREADY = vif.m_HREADY;
        act_tx.m_HRDATA = vif.m_HRDATA;
        act_tx.granted_master = -1;

        for (int i = 0; i < AHB_ARB_N; i++) begin
            if (req.m_active[i] && vif.m_HREADY[i])
                act_tx.granted_master = i;
        end

        act_ap.write(act_tx);

        // ---- Deassert all masters (return to IDLE) ----
        for (int i = 0; i < AHB_ARB_N; i++) begin
            vif.idle_master(i);
        end
        vif.s_HREADY = 1'b1;
        vif.s_HRDATA = '0;

    endtask : drive_item

endclass : ahb_arbiter_driver

`endif // __AHB_ARBITER_DRIVER__SVH
