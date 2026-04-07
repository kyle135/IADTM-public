//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_predictor
// Description:  Reference model for round-robin arbiter behavior.
//               Consumes stimulus items and predicts expected selected master
//               and corresponding slave-side muxed signals.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_PREDICTOR__SVH
`define __AHB_ARBITER_PREDICTOR__SVH

class ahb_arbiter_predictor extends uvm_component;
    `uvm_component_utils(ahb_arbiter_predictor)

    //-------------------------------------------------------------------------
    // Internal round-robin state
    //-------------------------------------------------------------------------
    int unsigned last_grant;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        last_grant = 0;
    endfunction : new

    // Compute expected output transaction from one input stimulus transaction.
    function ahb_arbiter_seq_item predict(input ahb_arbiter_seq_item in_tx);
        ahb_arbiter_seq_item exp;
        int i;
        int candidate;
        int grant;

        exp = ahb_arbiter_seq_item::type_id::create("exp");
        exp.copy(in_tx);

        // Round-robin search from last_grant+1
        grant = -1;
        for (i = 0; i < AHB_ARB_N; i++) begin
            candidate = (last_grant + 1 + i) % AHB_ARB_N;
            if (in_tx.m_active[candidate]) begin
                grant = candidate;
                break;
            end
        end

        exp.granted_master = grant;

        if (grant >= 0) begin
            exp.s_HSEL   = 1'b1;
            exp.s_HWRITE = in_tx.m_write[grant];
            exp.s_HTRANS = 2'b10;
            exp.s_HSIZE  = 3'b010;
            exp.s_HADDR  = in_tx.m_addr[grant];
            exp.s_HWDATA = in_tx.m_wdata[grant];

            // Ready behavior at completion cycle: only granted master sees ready.
            exp.m_HREADY = '0;
            for (i = 0; i < AHB_ARB_N; i++) begin
                if (in_tx.m_active[i])
                    exp.m_HREADY[i] = (i == grant);
                else
                    exp.m_HREADY[i] = 1'b1;
            end

            // Read data is broadcast to all masters.
            for (i = 0; i < AHB_ARB_N; i++)
                exp.m_HRDATA[i*AHB_ARB_D +: AHB_ARB_D] = in_tx.slave_rdata;

            last_grant = grant;
        end else begin
            exp.s_HSEL         = 1'b0;
            exp.s_HWRITE       = 1'b0;
            exp.s_HTRANS       = 2'b00;
            exp.s_HSIZE        = 3'b010;
            exp.s_HADDR        = '0;
            exp.s_HWDATA       = '0;
            exp.m_HREADY       = '1;
            exp.m_HRDATA       = '0;
            exp.granted_master = -1;
        end

        return exp;
    endfunction : predict

endclass : ahb_arbiter_predictor

`endif // __AHB_ARBITER_PREDICTOR__SVH
