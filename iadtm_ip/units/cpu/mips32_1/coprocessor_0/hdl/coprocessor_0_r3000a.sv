//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     coprocessor_0_r3000a
// Description:     mips32_1's coprocessor 0 in the R3000A mode (R3000A = 1, FEAT-051 step 6),
//                  with or without the R3000's TLB (TLB_ENABLE; the PS1's CW33300 has
//                  none). mips32_1 instantiates it in place of coprocessor_0, so the
//                  default build carries none of this logic.
//
//                  Registers, addressed by rd alone (the sel field is ignored):
//                      0  Index     TLB_ENABLE: P [31] (set by a TLBP that finds no
//                                   entry, cleared by one that does; MTC0 keeps it),
//                                   Index [13:8]
//                      1  Random    TLB_ENABLE: [13:8], 63 at reset, one less every
//                                   clock, 8 after 63... 63 after 8; MTC0 ignored
//                      2  EntryLo   TLB_ENABLE: PFN [31:12], N, D, V, G [11:8]
//                      4  Context   TLB_ENABLE: PTEBase [31:21] (R/W), BadVPN [20:2]
//                      3  BPC       breakpoint PC (R/W)
//                      5  BDA       breakpoint data address (R/W)
//                      6  TAR       branch target, captured on an exception in the delay
//                                   slot of a taken branch (Cause.BT); MTC0 ignored
//                      7  DCIC      debug control, MTC0 through the mask 0xFF80F03F;
//                                   bits 5-0 also set by dbg_status_set
//                      8  BadVAddr  captured on an address error; MTC0 ignored
//                      9  BDAM      breakpoint data address mask (R/W)
//                      10 EntryHi   TLB_ENABLE: VPN [31:12], PID [11:6]
//                      11 BPCM      breakpoint PC mask (R/W)
//                      12 SR        CU3-0, BEV, SwC, IsC, IM7-0, KUo/IEo/KUp/IEp/KUc/IEc;
//                                   MTC0 writes through the mask 0xF27FFF3F; with
//                                   TLB_ENABLE, TS [21] is read-only, set when a lookup
//                                   matches two entries (tlb_multi) until reset
//                      13 Cause     BD, BT, CE, IP7-2 (hw_irq, read live), IP1-0
//                                   (writable), ExcCode
//                      14 EPC       MTC0 ignored
//                      15 PRId      the PRID parameter
//                  Every other number reads 0 and ignores writes (without TLB_ENABLE the
//                  core raises Reserved Instruction for 0-2, 4 and 10 before they get
//                  here). A TLB exception (exc_tlb: Mod, TLBL, TLBS) loads BadVAddr,
//                  Context.BadVPN (vaddr[30:12]) and EntryHi.VPN (vaddr[31:12]) and keeps
//                  EntryHi.PID; an address error loads BadVAddr only (the manual leaves
//                  the other two undefined). TLBR loads EntryHi and EntryLo from the
//                  entry Index names; TLBP loads Index. The
//                  breakpoint compare is in the core (mips32_1.sv), which reads BPC, BPCM,
//                  BDA, BDAM and DCIC from the o_dbg_* ports.
//
//                  Exception entry pushes the KU/IE stack (old <- previous <- current,
//                  current <- kernel with interrupts off) and vectors to 0x80000080, or
//                  0xBFC00180 with SR.BEV set; a COP0 breakpoint (exc_debug) to
//                  0x80000040 or 0xBFC00140; a UTLB miss (exc_utlb: no entry for a kuseg
//                  address) to 0x80000000 or 0xBFC00100. RFE pops it (previous -> current,
//                  old -> previous; old keeps its value). An interrupt is pending while
//                  SR.IEc is set and an IP bit is set with its IM bit.
//
//                  Reference: IDT 79R3081 manual, chapters 5 and 6 (the R3081E's TLB); psx-spx "COP0 - Debug Registers" (LSI
//                  LR33300 datasheet, chapter 4); the PS1 reference model
//                  (consoles/ps1/sw/tools/ps1_mips_ref.py), which follows DuckStation.
//---------------------------------------------------------------------------------------
`default_nettype none
module coprocessor_0_r3000a
#(  //------------------------------------------//------------------------------------
    // Parameters                               // Description(s)
    //------------------------------------------//------------------------------------
    parameter int          D    = 32,           // Data width
    parameter logic [31:0] PRID = 32'h0000_0230, // PRId read value (R3000A Rev 3.0)
    parameter bit          TLB_ENABLE = 1'b0,   // 1: Index, Random, EntryLo, Context, EntryHi, SR.TS
    parameter bit          CACHES = 1'b0        // 1: SR.CM and SR.PE report the caches outside the core
)  (//------------------------------------------//------------------------------------
    // Global signals                           // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          i_clk,                 // Core clock
    input  wire          i_rst_n,               // Active-low reset
    //------------------------------------------//------------------------------------
    // MFC0 / MTC0 / RFE                        // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          cp0_we,                // MTC0 commits this cycle
    input  wire  [  4:0] cp0_addr,              // Register number (rd) of the COP0 instruction in EX
    input  wire  [D-1:0] cp0_wdata,             // MTC0 data (GPR[rt])
    output logic [D-1:0] cp0_rdata,             // MFC0 data for cp0_addr (combinational)
    input  wire          rfe_req,               // RFE commits this cycle
    //------------------------------------------//------------------------------------
    // Interrupts                               // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [  5:0] hw_irq,                // Interrupt lines -> Cause.IP7-2
    output logic         interrupt_pending,     // An enabled interrupt is pending
    //------------------------------------------//------------------------------------
    // Exception entry                          // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          exception_req,         // Take an exception this cycle
    input  wire  [  4:0] exc_code,              // Cause.ExcCode
    input  wire  [  1:0] exc_ce,                // Cause.CE (Coprocessor Unusable)
    input  wire  [D-1:0] exc_epc,               // EPC (the branch when in a delay slot)
    input  wire          exc_bd,                // Cause.BD
    input  wire          exc_bad_vaddr_we,      // Capture exc_bad_vaddr in BadVAddr
    input  wire  [D-1:0] exc_bad_vaddr,         // Faulting address
    input  wire          exc_bt,                // Cause.BT: in the delay slot of a taken branch
    input  wire  [D-1:0] exc_tar,               // TAR: that branch's target
    input  wire          exc_debug,             // A COP0 breakpoint: the debug vector
    input  wire          exc_tlb,               // TLB_ENABLE: Mod, TLBL or TLBS (Context, EntryHi)
    input  wire          exc_utlb,              // TLB_ENABLE: UTLB miss (vector offset 0x000)
    output logic [D-1:0] exception_vector,      // Exception target
    output logic         exception_taken,       // Redirect the PC to exception_vector now
    //------------------------------------------//------------------------------------
    // Status outputs                           // Description(s)
    //------------------------------------------//------------------------------------
    output logic         o_user_mode,           // SR.KUc: user mode
    output logic [  3:0] o_status_cu,           // SR.CU3-0
    output logic         o_status_isc,          // SR.IsC: stores go to the cache only
    output logic         o_status_swc,          // SR.SwC: the caches are swapped
    output logic         o_status_pz,           // SR.PZ: the caches store zero parity
    input  wire          cache_cm_we,           // CACHES: a data load looked its cache up...
    input  wire          cache_cm,              // ...and missed (SR.CM)
    input  wire          cache_perr,            // CACHES: a cache parity error (sets SR.PE)
    output logic         o_ip5_enabled,         // SR.IEc and SR.IM5: an R3010 trap is taken
    //------------------------------------------//------------------------------------
    // Debug registers (COP0 breakpoints)       // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [  5:0] dbg_status_set,        // DCIC bits 5-0 to set (a breakpoint matched)
    output logic [D-1:0] o_dbg_bpc,             // BPC
    output logic [D-1:0] o_dbg_bpcm,            // BPCM
    output logic [D-1:0] o_dbg_bda,             // BDA
    output logic [D-1:0] o_dbg_bdam,            // BDAM
    output logic [D-1:0] o_dbg_dcic,            // DCIC
    //------------------------------------------//------------------------------------
    // TLB (TLB_ENABLE)                         // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          tlbr_req,              // TLBR commits: load EntryHi, EntryLo
    input  wire          tlbp_req,              // TLBP commits: load Index
    input  wire          tlb_multi,             // A lookup matched two entries: set SR.TS
    input  wire  [ 31:0] tlb_read_hi,           // Entry Index as EntryHi
    input  wire  [ 31:0] tlb_read_lo,           // Entry Index as EntryLo
    input  wire          tlb_probe_hit,         // TLBP: EntryHi matches an entry
    input  wire  [  5:0] tlb_probe_index,       // TLBP: ...this one
    output logic [ 31:0] o_entry_hi,            // EntryHi (PID; TLBWI/TLBWR data; TLBP key)
    output logic [ 31:0] o_entry_lo,            // EntryLo (TLBWI/TLBWR data)
    output logic [  5:0] o_index,               // Index (TLBWI, TLBR)
    output logic [  5:0] o_random               // Random (TLBWR)
);

    // CACHES: CM [19] is read-only and a 1 written to PE [20] clears it
    localparam logic [31:0] SR_WRITE_MASK = (TLB_ENABLE ? 32'hF25F_FF3F : 32'hF27F_FF3F)
                                            & (CACHES ? 32'hFFE7_FFFF : 32'hFFFF_FFFF);
    localparam int          SR_TS         = 21;
    localparam logic [31:0] SR_RESET      = 32'h0040_0000;   // BEV
    localparam int          SR_BEV        = 22;
    localparam logic [31:0] DCIC_WRITE_MASK = 32'hFF80_F03F;

    logic [D-1:0] r_sr;                 // Status register
    logic         r_cause_bd;           // Cause.BD
    logic [  1:0] r_cause_ce;           // Cause.CE
    logic [  1:0] r_cause_ip;           // Cause.IP1-0 (software interrupts)
    logic [  4:0] r_cause_exccode;      // Cause.ExcCode
    logic [D-1:0] r_epc;                // EPC
    logic [D-1:0] r_badvaddr;           // BadVAddr
    logic         r_cause_bt;           // Cause.BT
    logic [D-1:0] r_tar;                // TAR
    logic [D-1:0] r_bpc, r_bpcm;        // BPC, BPCM
    logic [D-1:0] r_bda, r_bdam;        // BDA, BDAM
    logic [D-1:0] r_dcic;               // DCIC
    logic [ 5:0]  r_index, r_random;    // TLB_ENABLE: Index, Random
    logic         r_index_p;            // TLB_ENABLE: Index.P
    logic [31:0]  r_entry_hi, r_entry_lo; // TLB_ENABLE: EntryHi, EntryLo
    logic [10:0]  r_pte_base;           // TLB_ENABLE: Context.PTEBase
    logic [18:0]  r_bad_vpn;            // TLB_ENABLE: Context.BadVPN
    logic         r_ts;                 // TLB_ENABLE: SR.TS
    logic         r_cm, r_pe;           // CACHES: SR.CM, SR.PE

    wire  [D-1:0] w_cause = {r_cause_bd, r_cause_bt, r_cause_ce, 12'd0, hw_irq, r_cause_ip,
                             1'b0, r_cause_exccode, 2'b00};

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_sr            <= SR_RESET;
            r_cause_bd      <= 1'b0;
            r_cause_ce      <= 2'd0;
            r_cause_ip      <= 2'd0;
            r_cause_exccode <= 5'd0;
            r_epc           <= '0;
            r_badvaddr      <= '0;
            r_cause_bt      <= 1'b0;
            r_tar           <= '0;
        end else if (exception_req) begin
            r_epc           <= exc_epc;
            r_cause_bd      <= exc_bd;
            r_cause_bt      <= exc_bt && !CACHES;   // the PS1's core has BT; an R2000 or R3000 reads 0
            if (exc_bt) r_tar <= exc_tar;
            r_cause_ce      <= exc_ce;
            r_cause_exccode <= exc_code;
            if (exc_bad_vaddr_we) r_badvaddr <= exc_bad_vaddr;
            r_sr[5:0]       <= {r_sr[3:0], 2'b00};
        end else if (rfe_req) begin
            r_sr[3:0]       <= r_sr[5:2];
        end else if (cp0_we) begin
            case (cp0_addr)
                5'd12: r_sr       <= (r_sr & ~SR_WRITE_MASK) | (cp0_wdata & SR_WRITE_MASK);
                5'd13: r_cause_ip <= cp0_wdata[9:8];
                default: ;                      // read-only or absent
            endcase
        end
    end

    // SR.CM follows the last load that looked a data cache up, or the last MTC0 to SR (SGI's
    // 4D1-3.1 PROM sizes the I-cache after a miss and expects a clear CM). SR.PE stays set until
    // software writes a 1 to it (an error in the same clock wins).
    generate
        if (CACHES) begin : g_cache_status
            always_ff @(posedge i_clk or negedge i_rst_n) begin
                if (!i_rst_n) begin
                    r_cm <= 1'b0;
                    r_pe <= 1'b0;
                end else begin
                    if (cp0_we && (cp0_addr == 5'd12)) r_cm <= cp0_wdata[19];
                    else if (cache_cm_we)              r_cm <= cache_cm;
                    if (cache_perr)  r_pe <= 1'b1;
                    else if (cp0_we && (cp0_addr == 5'd12) && cp0_wdata[20]) r_pe <= 1'b0;
                end
            end
        end else begin : g_no_cache_status
            assign r_cm = 1'b0;
            assign r_pe = 1'b0;
        end
    endgenerate

    // The TLB registers (TLB_ENABLE). Random counts every clock, 63 down to 8 and round
    // again (IDT 79R3081 manual, 5-9). A TLB exception loads the faulting VPN into
    // Context and EntryHi (6-33 to 6-35); cp0_we, tlbr_req and tlbp_req are low then.
    // SR.TS (r_ts) is set by a lookup that matches two entries and cleared only by reset.
    generate
        if (TLB_ENABLE) begin : g_tlb
            always_ff @(posedge i_clk or negedge i_rst_n) begin
                if (!i_rst_n) begin
                    r_index    <= '0;
                    r_index_p  <= 1'b0;
                    r_random   <= 6'd63;
                    r_entry_hi <= '0;
                    r_entry_lo <= '0;
                    r_pte_base <= '0;
                    r_bad_vpn  <= '0;
                    r_ts       <= 1'b0;
                end else begin
                    r_random <= (r_random == 6'd8) ? 6'd63 : r_random - 6'd1;
                    if (tlb_multi) r_ts <= 1'b1;
                    if (exception_req) begin
                        if (exc_tlb) begin
                            r_bad_vpn         <= exc_bad_vaddr[30:12];
                            r_entry_hi[31:12] <= exc_bad_vaddr[31:12];
                        end
                    end else if (tlbr_req) begin
                        r_entry_hi <= tlb_read_hi;
                        r_entry_lo <= tlb_read_lo;
                    end else if (tlbp_req) begin
                        r_index_p <= !tlb_probe_hit;
                        if (tlb_probe_hit) r_index <= tlb_probe_index;
                    end else if (cp0_we) begin
                        case (cp0_addr)
                            5'd0:  r_index    <= cp0_wdata[13:8];
                            5'd2:  r_entry_lo <= cp0_wdata & 32'hFFFF_FF00;
                            5'd4:  r_pte_base <= cp0_wdata[31:21];
                            5'd10: r_entry_hi <= cp0_wdata & 32'hFFFF_FFC0;
                            default: ;
                        endcase
                    end
                end
            end
        end else begin : g_no_tlb
            assign r_index    = '0;
            assign r_index_p  = 1'b0;
            assign r_random   = '0;
            assign r_entry_hi = '0;
            assign r_entry_lo = '0;
            assign r_pte_base = '0;
            assign r_bad_vpn  = '0;
            assign r_ts       = 1'b0;
        end
    endgenerate
    assign o_entry_hi = r_entry_hi;
    assign o_entry_lo = r_entry_lo;
    assign o_index    = r_index;
    assign o_random   = r_random;

    // The debug registers. A breakpoint match sets DCIC bits 5-0 (also when it traps); an
    // MTC0 to DCIC by the same instruction (one that matched without trapping) wins, as
    // DuckStation orders them. cp0_we is low on an exception.
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_bpc  <= '0;
            r_bpcm <= '0;
            r_bda  <= '0;
            r_bdam <= '0;
            r_dcic <= '0;
        end else begin
            r_dcic[5:0] <= r_dcic[5:0] | dbg_status_set;
            if (cp0_we) begin
                case (cp0_addr)
                    5'd3:  r_bpc  <= cp0_wdata;
                    5'd5:  r_bda  <= cp0_wdata;
                    5'd7:  r_dcic <= (r_dcic & ~DCIC_WRITE_MASK) | (cp0_wdata & DCIC_WRITE_MASK);
                    5'd9:  r_bdam <= cp0_wdata;
                    5'd11: r_bpcm <= cp0_wdata;
                    default: ;
                endcase
            end
        end
    end

    always_comb begin
        case (cp0_addr)
            5'd3:    cp0_rdata = r_bpc;
            5'd5:    cp0_rdata = r_bda;
            5'd6:    cp0_rdata = r_tar;
            5'd7:    cp0_rdata = r_dcic;
            5'd8:    cp0_rdata = r_badvaddr;
            5'd9:    cp0_rdata = r_bdam;
            5'd11:   cp0_rdata = r_bpcm;
            5'd12:   cp0_rdata = r_sr | (D'(r_ts) << SR_TS) | (D'({r_pe, r_cm}) << 19);
            5'd13:   cp0_rdata = w_cause;
            5'd14:   cp0_rdata = r_epc;
            5'd15:   cp0_rdata = PRID;
            5'd0:    cp0_rdata = TLB_ENABLE ? {r_index_p, 17'd0, r_index, 8'd0} : '0;
            5'd1:    cp0_rdata = TLB_ENABLE ? {18'd0, r_random, 8'd0} : '0;
            5'd2:    cp0_rdata = TLB_ENABLE ? r_entry_lo : '0;
            5'd4:    cp0_rdata = TLB_ENABLE ? {r_pte_base, r_bad_vpn, 2'b00} : '0;
            5'd10:   cp0_rdata = TLB_ENABLE ? r_entry_hi : '0;
            default: cp0_rdata = '0;
        endcase
    end

    assign interrupt_pending = r_sr[0] && (|({hw_irq, r_cause_ip} & r_sr[15:8]));
    assign exception_vector  = {r_sr[SR_BEV] ? 32'hBFC0_0100 : 32'h8000_0000}
                             | (exc_debug ? 32'h40 : (TLB_ENABLE && exc_utlb) ? 32'h00 : 32'h80);
    assign exception_taken   = exception_req;
    assign o_user_mode       = r_sr[1];
    assign o_status_cu       = r_sr[31:28];
    assign o_status_isc      = r_sr[16];
    assign o_status_swc      = r_sr[17];
    assign o_status_pz       = r_sr[18];
    assign o_ip5_enabled     = r_sr[0] && r_sr[13];
    assign o_dbg_bpc         = r_bpc;
    assign o_dbg_bpcm        = r_bpcm;
    assign o_dbg_bda         = r_bda;
    assign o_dbg_bdam        = r_bdam;
    assign o_dbg_dcic        = r_dcic;

endmodule : coprocessor_0_r3000a
`default_nettype wire
