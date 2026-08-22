//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_monitor
// Description:  Passive monitor for ahb_arbiter.
//               Captures completed transfers (s_HSEL && s_HTRANS[1] && s_HREADY)
//               and publishes observed bus activity as sequence items.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_MONITOR__SVH
`define __AHB_ARBITER_MONITOR__SVH

class ahb_arbiter_monitor extends uvm_monitor;
    `uvm_component_utils(ahb_arbiter_monitor)

    //-------------------------------------------------------------------------
    // Virtual interface
    //-------------------------------------------------------------------------
    virtual ahb_arbiter_interface #(
        .N ( AHB_ARB_N ),
        .A ( AHB_ARB_A ),
        .D ( AHB_ARB_D )
    ) vif;

    // Analysis port with observed transactions
    uvm_analysis_port #(ahb_arbiter_seq_item) mon_ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual ahb_arbiter_interface #(
                .N ( AHB_ARB_N ),
                .A ( AHB_ARB_A ),
                .D ( AHB_ARB_D )))::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", {get_full_name(), ": no virtual interface found in config_db"})
    endfunction : build_phase

    virtual task run_phase(uvm_phase phase);
        ahb_arbiter_seq_item tx;

        @(posedge vif.rst_n);
        forever begin
            @(posedge vif.clk);
            #1;

            if (vif.s_HSEL && vif.s_HTRANS[1] && vif.s_HREADY) begin
                tx = ahb_arbiter_seq_item::type_id::create("tx", this);

                tx.s_HSEL   = vif.s_HSEL;
                tx.s_HWRITE = vif.s_HWRITE;
                tx.s_HTRANS = vif.s_HTRANS;
                tx.s_HSIZE  = vif.s_HSIZE;
                tx.s_HADDR  = vif.s_HADDR;
                tx.s_HWDATA = vif.s_HWDATA;
                tx.m_HREADY = vif.m_HREADY;
                tx.m_HRDATA = vif.m_HRDATA;

                // Infer granted master from per-master HREADY bit mask.
                tx.granted_master = -1;
                for (int i = 0; i < AHB_ARB_N; i++) begin
                    if (vif.m_HREADY[i] && vif.m_HSEL[i] && (vif.m_HTRANS[i*2 +: 2] != 2'b00))
                        tx.granted_master = i;
                end

                mon_ap.write(tx);
                `uvm_info(get_type_name(), tx.convert2string(), UVM_HIGH)
            end
        end
    endtask : run_phase

endclass : ahb_arbiter_monitor

`endif // __AHB_ARBITER_MONITOR__SVH
