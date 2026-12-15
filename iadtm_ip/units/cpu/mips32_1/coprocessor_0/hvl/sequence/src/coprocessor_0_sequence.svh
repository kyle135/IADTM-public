//---------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_sequence.svh
// Description:  Base UVM Sequence for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_SEQUENCE__SVH
    `define __COPROCESSOR_0_SEQUENCE__SVH
class coprocessor_0_sequence extends uvm_sequence #(coprocessor_0_sequence_item);
    typedef coprocessor_0_sequence this_type_t;
    `uvm_object_utils(coprocessor_0_sequence)

    //-------------------------------------------------------------------------
    // Stimulus scope. Only registers whose read value the predictor models
    // exactly are targeted. Count, Compare and Cause are left out: Count runs
    // free from reset (the predictor never sees its starting value) and
    // Cause.TI follows Count == Compare. TLB ops stay at TLBOP_NONE because
    // the bench ties the TLB read/probe inputs to zero.
    //-------------------------------------------------------------------------
    int unsigned n_random = 400;

    localparam int unsigned N_RW = 17;
    const logic [7:0] RW_ADDRS [N_RW] = '{
        coprocessor_0_hdl_pkg::CP0_INDEX,    coprocessor_0_hdl_pkg::CP0_RANDOM,
        coprocessor_0_hdl_pkg::CP0_ENTRYLO0, coprocessor_0_hdl_pkg::CP0_WIRED,
        // 4KEc TLB registers (FEAT-051 step 3)
        coprocessor_0_hdl_pkg::CP0_ENTRYLO1, coprocessor_0_hdl_pkg::CP0_CONTEXT,
        coprocessor_0_hdl_pkg::CP0_PAGEMASK,
        coprocessor_0_hdl_pkg::CP0_BADVADDR, coprocessor_0_hdl_pkg::CP0_ENTRYHI,
        coprocessor_0_hdl_pkg::CP0_STATUS,   coprocessor_0_hdl_pkg::CP0_INTCTL,
        coprocessor_0_hdl_pkg::CP0_EPC,      coprocessor_0_hdl_pkg::CP0_EBASE,
        // Performance counters (FEAT-026): the bench ties perf_event to 0, so the
        // counters change only by MTC0
        coprocessor_0_hdl_pkg::CP0_PERFCTL0, coprocessor_0_hdl_pkg::CP0_PERFCNT0,
        coprocessor_0_hdl_pkg::CP0_PERFCTL1, coprocessor_0_hdl_pkg::CP0_PERFCNT1
    };
    // Other slots, written and read with the same patterns: Debug is unimplemented
    // (writes ignored, reads zero), ErrorEPC is read/write, PRId and Config1 are
    // read-only, and Config has only K0 writable (FEAT-044). Config2 and Config3 are
    // read-only too (FEAT-051 step 4).
    localparam int unsigned N_RAZ = 7;
    const logic [7:0] RAZ_ADDRS [N_RAZ] = '{
        coprocessor_0_hdl_pkg::CP0_PRID,  coprocessor_0_hdl_pkg::CP0_CONFIG,
        coprocessor_0_hdl_pkg::CP0_CONFIG1, coprocessor_0_hdl_pkg::CP0_CONFIG2,
        coprocessor_0_hdl_pkg::CP0_CONFIG3,
        coprocessor_0_hdl_pkg::CP0_DEBUG, coprocessor_0_hdl_pkg::CP0_ERROREPC
    };

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_sequence");
        super.new(name);
    endfunction : new

    // Send one bus cycle: MTC0 when en && we, MFC0 when en && !we, idle otherwise.
    task send(logic en, logic we, logic [7:0] addr, logic [31:0] wdata);
    coprocessor_0_sequence_item item;
    begin
        item = coprocessor_0_sequence_item::type_id::create("item");
        start_item(item);
        item.cp0_en    = en;
        item.cp0_we    = we;
        item.cp0_addr  = addr;
        item.cp0_wdata = wdata;
        item.cp0_tlbop = 3'b000;
        finish_item(item);
    end
    endtask : send

    task body();
    logic [31:0] patterns [4] = '{32'hFFFF_FFFF, 32'h0000_0000, 32'hA5A5_A5A5, 32'h5A5A_5A5A};
    logic [7:0]  addr;
    int unsigned pick;
    begin
        // Reset values: read every targeted slot before anything is written.
        foreach (RW_ADDRS[i])  send(1'b1, 1'b0, RW_ADDRS[i],  32'h0);
        foreach (RAZ_ADDRS[i]) send(1'b1, 1'b0, RAZ_ADDRS[i], 32'h0);

        // Directed write / read-back with fixed bit patterns.
        foreach (patterns[p]) begin
            foreach (RW_ADDRS[i]) begin
                send(1'b1, 1'b1, RW_ADDRS[i], patterns[p]);
                send(1'b1, 1'b0, RW_ADDRS[i], 32'h0);
            end
            foreach (RAZ_ADDRS[i]) begin
                send(1'b1, 1'b1, RAZ_ADDRS[i], patterns[p]);
                send(1'b1, 1'b0, RAZ_ADDRS[i], 32'h0);
            end
        end

        // Random mix of writes, reads and idle cycles.
        repeat (n_random) begin
            pick = $urandom_range(N_RW + N_RAZ - 1);
            addr = (pick < N_RW) ? RW_ADDRS[pick] : RAZ_ADDRS[pick - N_RW];
            case ($urandom_range(3))
                0:       send(1'b1, 1'b1, addr, $urandom());
                1, 2:    send(1'b1, 1'b0, addr, 32'h0);
                default: send(1'b0, 1'b0, addr, $urandom());
            endcase
        end

        // Leave the bus idle so nothing is re-written after the sequence ends.
        send(1'b0, 1'b0, 8'h00, 32'h0);
    end
    endtask : body

endclass : coprocessor_0_sequence
`endif // __COPROCESSOR_0_SEQUENCE__SVH
