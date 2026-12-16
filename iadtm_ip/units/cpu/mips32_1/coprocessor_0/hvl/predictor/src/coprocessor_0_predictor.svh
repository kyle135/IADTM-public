//---------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_predictor.svh
// Description:  UVM Predictor (golden model) for coprocessor_0 verification.
//
//   Maintains a 256-entry shadow indexed by the 8-bit {rd[4:0], sel[2:0]}
//   composite address and predicts cp0_rdata for each MFC0/MTC0 transaction
//   captured by the monitor.
//
//   Architectural state modelled:
//     - Status[BEV] = 1 and Status[ERL] = 1 at reset (per MIPS32 PRA §9.7).
//     - Random = N-1 at reset (top of TLB index range); it counts down to Wired,
//       and a write to Wired sets it to N-1. Random is read-only.
//     - 4KEc TLB register write masks (FEAT-051 step 3): Index[iw-1:0] (P read-only),
//       EntryLo0/1 [25:0], Context PTEBase[31:23], PageMask [28:13], Wired [iw-1:0],
//       EntryHi VPN2[31:13] and ASID[7:0] (iw = clog2(N), 4 for 16 entries).
//     - Status.SR and Status.NMI can be cleared but not set by MTC0 (FEAT-051 step 4).
//     - IntCtl (FEAT-051 step 4): only VS[9:5] is writable; IPTI and IPPCI read 7.
//       Config2 = 0x8000_0000 and Config3 = 0x0000_0020 (VInt) are constants.
//     - EBase[CPUNum] tied to the DUT's CORE_ID parameter — MTC0 writes to
//       EBase only update bits [29:12]; bits [31:30] = 2'b10 are constant
//       and bits [9:0] always read back as CORE_ID.
//     - Read-as-zero for unimplemented {rd, sel} pairs (per PRA §6.1).
//
//   Architectural state NOT modelled here (deliberate scope cut):
//     - Per-register write masks beyond EBase (Status, Cause, etc. accept
//       full 32-bit writes here; the DUT does too today, but real MIPS
//       semantics restrict many fields).
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_PREDICTOR__SVH
    `define __COPROCESSOR_0_PREDICTOR__SVH
class coprocessor_0_predictor extends uvm_subscriber #(coprocessor_0_sequence_item);
    typedef coprocessor_0_predictor this_type_t;
    `uvm_component_utils(coprocessor_0_predictor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_port #(coprocessor_0_sequence_item) expected_port;
    coprocessor_0_config cp0_cfg;

    // 256-entry shadow indexed by the 8-bit {rd, sel} composite.
    logic [31:0] shadow_regs [0:255];

    // Mirrors of CORE_ID / N captured at build time so EBase composition and
    // Random reset use the DUT's actual parameter values.
    int unsigned core_id;
    int unsigned tlb_n;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);

        // Pull DUT mirror values from the config (defaults in coprocessor_0_config
        // match the DUT's parameter defaults: CORE_ID=0, N=16).
        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_predictor",
                {"Configuration object must be set for ", get_full_name(), ".cp0_cfg"})
        core_id = cp0_cfg.core_id;
        tlb_n   = cp0_cfg.tlb_n;

        // Default every shadow slot to zero — read-as-zero behavior for any
        // unimplemented {rd, sel} pair falls out of this initialization.
        foreach (shadow_regs[i])
            shadow_regs[i] = 32'h0;

        // Apply DUT reset overrides.
        // Status[BEV] = 1 at reset (boot vectors live in the BFC0_xxxx region),
        // and Status[ERL] = 1 (kuseg unmapped until software clears it).
        shadow_regs[coprocessor_0_hdl_pkg::CP0_STATUS][coprocessor_0_hdl_pkg::CP0_STATUS_BEV_BIT] = 1'b1;
        shadow_regs[coprocessor_0_hdl_pkg::CP0_STATUS][coprocessor_0_hdl_pkg::CP0_STATUS_ERL_BIT] = 1'b1;
        // Random = N-1 at reset so TLBWR begins at the top of the unwired range
        shadow_regs[coprocessor_0_hdl_pkg::CP0_RANDOM] = (tlb_n - 1);
        // Config.K0 resets to 3 (kseg0 cacheable); the shadow holds K0 only (FEAT-044)
        shadow_regs[coprocessor_0_hdl_pkg::CP0_CONFIG] = {29'd0, coprocessor_0_hdl_pkg::CP0_CONFIG_K0_RESET};
        // The monitor's first sample follows the first clock edge out of
        // reset (the bench releases reset on a negedge), and Random has
        // already decremented once on that edge.
        random_step(shadow_regs[coprocessor_0_hdl_pkg::CP0_RANDOM],
                    shadow_regs[coprocessor_0_hdl_pkg::CP0_WIRED], 1'b0);
    end
    endfunction : build_phase

    // Index/Random/Wired width: clog2(N)
    virtual function int unsigned idx_mask();
        int unsigned iw = (tlb_n <= 2) ? 1 : (tlb_n <= 4) ? 2 : (tlb_n <= 8) ? 3 : (tlb_n <= 16) ? 4 : 5;
        return (1 << iw) - 1;
    endfunction

    //-------------------------------------------------------------------------
    // Random auto-decrement, wrapping at the Wired boundary. Uses pre-clock
    // Random and Wired values, as the DUT does.
    //-------------------------------------------------------------------------
    virtual function void random_step(logic [31:0] random_pre, logic [31:0] wired_pre,
                                      bit wired_written);
    logic [31:0] tlb_top_idx;
    begin
        tlb_top_idx = (tlb_n > 0) ? (tlb_n - 1) : 0;
        if (wired_written || (random_pre <= wired_pre))
            shadow_regs[coprocessor_0_hdl_pkg::CP0_RANDOM] = tlb_top_idx;
        else
            shadow_regs[coprocessor_0_hdl_pkg::CP0_RANDOM] = random_pre - 32'd1;
    end
    endfunction : random_step

    //-------------------------------------------------------------------------
    // Slots the DUT implements. MTC0 to any other {rd, sel} is ignored, so the
    // slot keeps reading as zero.
    //-------------------------------------------------------------------------
    virtual function bit is_implemented(logic [7:0] addr);
        case (addr)
            coprocessor_0_hdl_pkg::CP0_INDEX,    coprocessor_0_hdl_pkg::CP0_RANDOM,
            coprocessor_0_hdl_pkg::CP0_ENTRYLO0, coprocessor_0_hdl_pkg::CP0_WIRED,
            coprocessor_0_hdl_pkg::CP0_ENTRYLO1, coprocessor_0_hdl_pkg::CP0_CONTEXT,
            coprocessor_0_hdl_pkg::CP0_PAGEMASK,
            coprocessor_0_hdl_pkg::CP0_BADVADDR, coprocessor_0_hdl_pkg::CP0_COUNT,
            coprocessor_0_hdl_pkg::CP0_ENTRYHI,  coprocessor_0_hdl_pkg::CP0_COMPARE,
            coprocessor_0_hdl_pkg::CP0_STATUS,   coprocessor_0_hdl_pkg::CP0_INTCTL,
            coprocessor_0_hdl_pkg::CP0_CAUSE,    coprocessor_0_hdl_pkg::CP0_EPC,
            coprocessor_0_hdl_pkg::CP0_EBASE,    coprocessor_0_hdl_pkg::CP0_ERROREPC,
            coprocessor_0_hdl_pkg::CP0_PERFCTL0, coprocessor_0_hdl_pkg::CP0_PERFCNT0,
            coprocessor_0_hdl_pkg::CP0_PERFCTL1, coprocessor_0_hdl_pkg::CP0_PERFCNT1,
            coprocessor_0_hdl_pkg::CP0_CONFIG:
                                                 return 1'b1;
            default:                             return 1'b0;
        endcase
    endfunction : is_implemented

    //-------------------------------------------------------------------------
    // EBase composition — matches the DUT's read-mux output for {15, 1}:
    //   bits [31:30] = 2'b10 (architectural constant)
    //   bits [29:12] = software-writable Exception Base (mirrored in shadow)
    //   bits [11:10] = 2'b00 (reserved)
    //   bits [ 9: 0] = CPUNum, HW-tied to CORE_ID (read-only)
    //-------------------------------------------------------------------------
    virtual function logic [31:0] ebase_compose();
    logic [31:0] sw;
    begin
        sw = shadow_regs[coprocessor_0_hdl_pkg::CP0_EBASE];
        return {2'b10, sw[29:12], 2'b00, core_id[9:0]};
    end
    endfunction : ebase_compose

    virtual function void write(coprocessor_0_sequence_item t);
    coprocessor_0_sequence_item expected;
    logic [31:0] random_pre;
    logic [31:0] wired_pre;
    bit          wired_written;
    logic [31:0] m;
    begin
        if (!$cast(expected, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
            return;
        end

        // Snapshot pre-state for Random update semantics. The DUT decrements
        // Random every cycle using pre-clock values and wraps at Wired.
        random_pre = shadow_regs[coprocessor_0_hdl_pkg::CP0_RANDOM];
        wired_pre  = shadow_regs[coprocessor_0_hdl_pkg::CP0_WIRED];
        wired_written = t.cp0_en && t.cp0_we && (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_WIRED);

        // Compose the predicted read value from pre-clock state: the DUT's
        // read mux is combinational (PIPELINED_READ=0), so a read in the same
        // cycle as an MTC0 or a Random decrement returns the old value. EBase
        // needs the runtime composition so the HW-tied CPUNum field shows
        // through; everything else is a flat shadow lookup.
        if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_EBASE)
            expected.cp0_rdata = ebase_compose();
        // PerfCtl0/1: Event, IE, U, S, K, EXL in [10:0]; M (bit 31) reads 1 on PerfCtl0
        // (another pair follows) and 0 on PerfCtl1
        // FEAT-044: PRId is the package constant; Config is M=1, MT=1 (TLB), little-endian,
        // Release 2 (AR=1, FEAT-051) and the shadow K0; Config1 is MMUSize-1 = N-1, no caches (the bench's
        // CP0 has the defaults), PC=1, WR=1 and FP=1.
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_PRID)
            expected.cp0_rdata = coprocessor_0_hdl_pkg::CP0_PRID_VALUE;
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONFIG)
            expected.cp0_rdata = {1'b1, 15'd0, 1'b0, 2'd0, 3'd1, 3'd1, 3'd0, 1'b0,
                                  shadow_regs[t.cp0_addr][2:0]};
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONFIG1)
            expected.cp0_rdata = {1'b1, 6'(tlb_n - 1), 18'd0, 7'b0011001};   // WR = 1: one Watch pair (FEAT-051 step 5)
        // FEAT-051 step 4: Config2 (M=1) and Config3 (VInt=1) are constants; IntCtl reads
        // IPTI = IPPCI = 7 over the writable VS field
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONFIG2)
            expected.cp0_rdata = coprocessor_0_hdl_pkg::CP0_CONFIG2_VALUE;
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONFIG3)
            expected.cp0_rdata = coprocessor_0_hdl_pkg::CP0_CONFIG3_VALUE;
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_INTCTL)
            expected.cp0_rdata = coprocessor_0_hdl_pkg::CP0_INTCTL_RO | shadow_regs[t.cp0_addr];
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_PERFCTL0)
            expected.cp0_rdata = {1'b1, 20'd0, shadow_regs[t.cp0_addr][10:0]};
        else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_PERFCTL1)
            expected.cp0_rdata = {1'b0, 20'd0, shadow_regs[t.cp0_addr][10:0]};
        else
            expected.cp0_rdata = shadow_regs[t.cp0_addr];

        if (t.cp0_en && t.cp0_we && is_implemented(t.cp0_addr)) begin
            // Apply per-register write masks for fields the DUT enforces.
            if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_EBASE) begin
                // Only bits [29:12] are software-writable.
                shadow_regs[t.cp0_addr][29:12] = t.cp0_wdata[29:12];
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONFIG) begin
                // Only Config.K0 is writable.
                shadow_regs[t.cp0_addr][2:0] = t.cp0_wdata[2:0];
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_RANDOM) begin
                // Random is read-only
            end else if ((t.cp0_addr == coprocessor_0_hdl_pkg::CP0_INDEX)
                         || (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_CONTEXT)) begin
                // Index: P is read-only; Context: BadVPN2 is written by TLB exceptions
                m = (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_INDEX) ? idx_mask() : 32'hFF80_0000;
                shadow_regs[t.cp0_addr] = (t.cp0_wdata & m) | (shadow_regs[t.cp0_addr] & ~m);
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_WIRED) begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata & idx_mask();
            end else if ((t.cp0_addr == coprocessor_0_hdl_pkg::CP0_ENTRYLO0)
                         || (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_ENTRYLO1)) begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata & 32'h03FF_FFFF;
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_STATUS) begin
                // SR [20] and NMI [19] are clear-only (FEAT-051 step 4)
                m = t.cp0_wdata;
                m[20:19] = shadow_regs[t.cp0_addr][20:19] & t.cp0_wdata[20:19];
                shadow_regs[t.cp0_addr] = m;
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_INTCTL) begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata & coprocessor_0_hdl_pkg::CP0_INTCTL_WMASK;
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_PAGEMASK) begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata & 32'h1FFF_E000;
            end else if (t.cp0_addr == coprocessor_0_hdl_pkg::CP0_ENTRYHI) begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata & 32'hFFFF_E0FF;
            end else begin
                shadow_regs[t.cp0_addr] = t.cp0_wdata;
            end
        end

        // Random auto-decrement, wrapping at Wired boundary.
        random_step(random_pre, wired_pre, wired_written);

        expected_port.write(expected);
    end
    endfunction : write

endclass : coprocessor_0_predictor
`endif // __COPROCESSOR_0_PREDICTOR__SVH
