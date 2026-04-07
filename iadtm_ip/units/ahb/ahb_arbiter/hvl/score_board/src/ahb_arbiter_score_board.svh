//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_score_board
// Description:  Scoreboard for ahb_arbiter.
//               Compares expected transactions (from driver stimulus through
//               predictor model) versus observed transactions from monitor.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_SCORE_BOARD__SVH
`define __AHB_ARBITER_SCORE_BOARD__SVH

class ahb_arbiter_score_board extends uvm_scoreboard;
    `uvm_component_utils(ahb_arbiter_score_board)

    // Expected stimulus stream from driver
    uvm_tlm_analysis_fifo #(ahb_arbiter_seq_item) exp_in_fifo;

    // Observed stream from monitor
    uvm_tlm_analysis_fifo #(ahb_arbiter_seq_item) act_fifo;

    int unsigned pass_count;
    int unsigned fail_count;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count = 0;
        fail_count = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        exp_in_fifo = new("exp_in_fifo", this);
        act_fifo    = new("act_fifo", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        ahb_arbiter_seq_item req_tx;
        ahb_arbiter_seq_item act_tx;

        forever begin
            exp_in_fifo.get(req_tx);
            act_fifo.get(act_tx);

            if (compare_tx(req_tx, act_tx)) begin
                pass_count++;
                `uvm_info(get_type_name(),
                    $sformatf("PASS[%0d]: grant=%0d addr=0x%08x",
                              pass_count, act_tx.granted_master, act_tx.s_HADDR),
                    UVM_MEDIUM)
            end else begin
                fail_count++;
                `uvm_error(get_type_name(),
                    $sformatf("FAIL[%0d]:\nEXP=%s\nACT=%s",
                              fail_count, req_tx.convert2string(), act_tx.convert2string()))
            end
        end
    endtask : run_phase

    function bit compare_tx(
        input ahb_arbiter_seq_item req_tx,
        input ahb_arbiter_seq_item act_tx
    );
        bit ok;
        bit [AHB_ARB_N-1:0] exp_hready;
        int sel;

        ok = 1'b1;
        sel = act_tx.granted_master;

        // At least one requester should produce an active transfer.
        if (req_tx.m_active != '0)
            ok &= act_tx.s_HSEL;
        ok &= (act_tx.s_HTRANS == 2'b10);
        ok &= (act_tx.s_HSIZE  == 3'b010);

        // Selected master must be valid and active.
        ok &= (sel >= 0 && sel < AHB_ARB_N);
        if (sel >= 0 && sel < AHB_ARB_N) begin
            ok &= req_tx.m_active[sel];
            ok &= (act_tx.s_HADDR  == req_tx.m_addr[sel]);
            ok &= (act_tx.s_HWRITE == req_tx.m_write[sel]);
            if (req_tx.m_write[sel])
                ok &= (act_tx.s_HWDATA == req_tx.m_wdata[sel]);
        end

        // HREADY policy: selected active master=1, other active masters=0,
        // inactive masters=1.
        for (int i = 0; i < AHB_ARB_N; i++) begin
            if (req_tx.m_active[i])
                exp_hready[i] = (i == sel);
            else
                exp_hready[i] = 1'b1;
        end
        ok &= (act_tx.m_HREADY === exp_hready);

        // Read data must be broadcast to all masters.
        for (int i = 0; i < AHB_ARB_N; i++)
            ok &= (act_tx.m_HRDATA[i*AHB_ARB_D +: AHB_ARB_D] == req_tx.slave_rdata);

        return ok;
    endfunction : compare_tx

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_type_name(),
            $sformatf("Scoreboard summary: pass=%0d fail=%0d", pass_count, fail_count),
            UVM_LOW)
        if (fail_count != 0)
            `uvm_error(get_type_name(), "One or more scoreboard mismatches detected")
    endfunction : report_phase

endclass : ahb_arbiter_score_board

`endif // __AHB_ARBITER_SCORE_BOARD__SVH
