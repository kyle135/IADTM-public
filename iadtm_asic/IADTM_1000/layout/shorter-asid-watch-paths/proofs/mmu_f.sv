
//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     memory_management_unit
// Description:     MIPS32 Memory Management Unit (MMU) with a MIPS 4KEc-format TLB
//                  (FEAT-051 step 3).
//
// OVERVIEW
//   The MMU translates 32-bit virtual addresses to 32-bit physical addresses.
//   It is instantiated twice in mips32_1:
//
//     u_immu — translates instruction fetch addresses (PC → i_HADDR)
//     u_dmmu — translates data load/store addresses  (EA → d_HADDR)
//
//   Both instances get the same CP0 TLB management signals, so their TLB arrays are
//   always written in lockstep.
//
//   The TLB is software-managed. On a miss the MMU raises tlb_miss; the OS refill
//   handler installs the entry with TLBWI or TLBWR and returns with ERET, and the
//   access runs again.
//
//═══════════════════════════════════════════════════════════════════════════════════════
// THE 4KEc TLB (MIPS32 PRA chapter 4, MIPS32 4KEc datasheet)
//
//   N dual entries (16 by default; Config1.MMUSize-1 = N-1). Each entry maps a PAIR
//   of pages, an even and an odd one, that share one tag:
//
//   ┌───────────────────────────────── tag ─────────────────────┬─────── even page ───────┬─────── odd page ────────┐
//   │ VPN2[31:13] │ Mask (PageMask[28:13]) │ ASID[7:0] │ G       │ PFN0 │ C0 │ D0 │ V0     │ PFN1 │ C1 │ D1 │ V1     │
//   └─────────────┴────────────────────────┴───────────┴─────────┴──────┴────┴────┴────────┴──────┴────┴────┴────────┘
//
//   Page size per entry, from PageMask (bits 28:13, set in pairs):
//
//     PageMask       Page   VPN2 compared   Even/odd select   Offset from vaddr
//     0x0000_0000    4 KB   vaddr[31:13]    vaddr[12]         [11:0]
//     0x0000_6000   16 KB   vaddr[31:15]    vaddr[14]         [13:0]
//     0x0001_E000   64 KB   vaddr[31:17]    vaddr[16]         [15:0]
//     0x0007_E000  256 KB   vaddr[31:19]    vaddr[18]         [17:0]
//     0x001F_E000    1 MB   vaddr[31:21]    vaddr[20]         [19:0]
//     0x007F_E000    4 MB   vaddr[31:23]    vaddr[22]         [21:0]
//     0x01FF_E000   16 MB   vaddr[31:25]    vaddr[24]         [23:0]
//     0x07FF_E000   64 MB   vaddr[31:27]    vaddr[26]         [25:0]
//     0x1FFF_E000  256 MB   vaddr[31:29]    vaddr[28]         [27:0]
//
//   The mask is stored as one bit per pair of PageMask bits (pair k = bits 13+2k and
//   14+2k, stored from bit 14+2k). Other PageMask values are UNDEFINED in the PRA;
//   here a pair counts when its upper bit is set, and TLBR returns both bits.
//
//   1 KB PAGES (SMALL_PAGES = 1, FEAT-051 step 12; MIPS32 PRA, PageGrain)
//   With PageGrain.ESP set (i_esp) the formats reach two bits lower: EntryHi.VPN2X[12:11]
//   extends VPN2, PageMask.MaskX[12:11] is one more pair below Mask, and EntryLo's PFN
//   holds PA[31:10] in bits [27:6].
//
//     PageMask       Page   VPN2 compared   Even/odd select   Offset from vaddr
//     0x0000_0000    1 KB   vaddr[31:11]    vaddr[10]         [9:0]
//     0x0000_1800    4 KB   vaddr[31:13]    vaddr[12]         [11:0]
//     0x0000_7800   16 KB   vaddr[31:15]    vaddr[14]         [13:0]      (and so on)
//
//   Every entry holds the wider form: a write with ESP clear stores the MaskX pair set and
//   VPN2X 0, so its smallest page is 4 KB, and a lookup does not need ESP. Without
//   SMALL_PAGES the extra bits are constants.
//
//   Match for entry i:
//     tlb_valid[i]                                       (written since reset)
//     AND (VPN2[i] XOR vaddr[31:11]) == 0 outside Mask[i]
//     AND (G[i] OR ASID[i] == current ASID)
//   The page within the pair is the even/odd select bit above; its PFN, C, D and V
//   are used. physical = PFN with the page-offset bits taken from vaddr.
//
//   C (cache attribute): 2 is uncached; any other value is cacheable (as Config.K0).
//   G is stored once per entry: the AND of EntryLo0.G and EntryLo1.G at the write.
//
//   TWO MATCHING ENTRIES (Machine Check, ExcCode 24)
//   A TLBWI or TLBWR whose entry would match an address that another entry already
//   matches (the tags overlap outside both masks, and G is set in either or the
//   ASIDs are equal) is refused: o_tlb_wdup goes high, the pipeline takes a Machine
//   Check on the instruction and sets Status.TS, and the TLB is not written. The
//   entry being overwritten is left out of the check. Since no write can create two
//   matching entries, a lookup never finds two, so lookups need no check of their
//   own. The R3000-format TLB this replaced is in git history up to FEAT-051 step 2.
//
//═══════════════════════════════════════════════════════════════════════════════════════
// SEGMENTS (vaddr[31:29])
//
//   ┌─────────┬────────────────┬────────────────────────────────────────────┐
//   │ seg     │ Region         │ Translation                                │
//   ├─────────┼────────────────┼────────────────────────────────────────────┤
//   │ 0xx     │ kuseg (user)   │ TLB (unmapped and uncached while ERL = 1)  │
//   │ 100     │ kseg0          │ paddr = {1'b0, vaddr[30:0]}, Config.K0     │
//   │ 101     │ kseg1          │ paddr = {3'b0, vaddr[28:0]}, uncached      │
//   │ 110     │ ksseg/kseg2    │ TLB                                        │
//   │ 111     │ kseg3          │ TLB                                        │
//   └─────────┴────────────────┴────────────────────────────────────────────┘
//   In user mode any address with bit 31 set is an address error, ahead of the TLB.
//
// TLB EXCEPTIONS (mapped segments, in priority order)
//   tlb_miss     — no entry matches            → TLBL/TLBS, refill vector (EXL = 0)
//   tlb_invalid  — the page's V = 0            → TLBL/TLBS, general vector
//   tlb_modified — a store to a page with D = 0 → Mod, general vector
//
// CP0 FORMATS (MIPS32 Release 2, 32-bit physical addresses)
//   EntryHi   VPN2[31:13] | 0[12:8] | ASID[7:0]
//   EntryLo0  0[31:26] | PFN[25:6] | C[5:3] | D[2] | V[1] | G[0]     (even page)
//   EntryLo1  as EntryLo0                                            (odd page)
//   PageMask  0[31:29] | Mask[28:13] | 0[12:0]
//   Index     P[31] | Index[4:0]  (the low clog2(N) bits)
//
//═══════════════════════════════════════════════════════════════════════════════════════
// TLB WRITE (TLBWI / TLBWR)
//   tlb_we is a one-cycle pulse from the pipeline while the TLBWI or TLBWR commits in
//   EX (the pipeline drops it on any exception, the Machine Check included). The entry
//   comes from the CP0 registers EntryHi, EntryLo0, EntryLo1 and PageMask, which the
//   preceding MTC0s have written. VPN2 is stored with the masked bits cleared.
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module memory_management_unit
#(  //-----------------------------------//----------------------------------------------
    // Parameter(s)                      // Descriptions
    //-----------------------------------//----------------------------------------------
    parameter int A = 32,                // Address width in bits (must be 32 for MIPS32)
    parameter int N = 16,                // Dual TLB entries (1..32; the 4KEc has 16 or 32)
    parameter bit SMALL_PAGES = 1'b0,    // 1: 1 KB pages while i_esp is set (FEAT-051 step 12)
    parameter bit WRITE_PIPE = 1'b0,     // 1: o_tlb_wdup answers for the CP0 entry of the clock before
    parameter bit ASID_PIPE = 1'b0       // 1: the lookup reads registered ASID matches (i_asid_we, i_asid_d)
)  (//-----------------------------------//----------------------------------------------
    // Global Signals                    // Descriptions
    //-----------------------------------//----------------------------------------------
    input  wire          i_clk,            // Core clock
    input  wire          i_rst_n,          // Active-low asynchronous reset
    //-----------------------------------//----------------------------------------------
    // Translation Request               // Descriptions (combinational: results in the
    //-----------------------------------// same cycle as vaddr)
    input  wire  [A-1:0] vaddr,          // Virtual address to translate
    input  wire          vaddr_valid,    // 1 = valid request this cycle
    input  wire          is_store,       // 1 = store operation (enables dirty-bit check)
    input  wire          i_erl,          // CP0 Status.ERL: kuseg unmapped and uncached
    input  wire          i_kseg0_cacheable, // CP0 Config.K0 != 2: kseg0 is cacheable (FEAT-044)
    input  wire          i_user,         // CP0 user mode: kseg0-kseg3 are an address error (BUG-055)
    input  wire  [  7:0] asid,           // Current ASID, CP0 EntryHi[7:0]
    input  wire          i_asid_we,      // asid changes at this clock edge (read with ASID_PIPE only)
    input  wire  [  7:0] i_asid_d,       // ...to this value
    input  wire          i_esp,          // CP0 PageGrain.ESP: TLB writes and TLBR use the 1 KB formats
    //-----------------------------------//----------------------------------------------
    // Translation Result                // Descriptions
    //-----------------------------------//----------------------------------------------
    output wire f_ok,
    output logic [A-1:0] paddr,          // Physical address (valid when paddr_valid=1)
    output logic         paddr_valid,    // 1 = paddr is valid; 0 = exception raised
    output logic         paddr_cacheable,// 1 = cacheable: kseg0 (K0 != 2), or a mapped page with C != 2
    //-----------------------------------//----------------------------------------------
    // Exception Outputs (at most one)   // Descriptions
    //-----------------------------------//----------------------------------------------
    output logic        addr_error,      // User-mode access to a kernel address (0x8000_0000 up)
    output logic        tlb_miss,        // No matching TLB entry
    output logic        tlb_invalid,     // Entry found but the page's V = 0
    output logic        tlb_modified,    // Store to a page with D = 0
    //-----------------------------------//----------------------------------------------
    // TLBR / TLBP / write check         // Descriptions
    //-----------------------------------//----------------------------------------------
    input  wire         tlb_re,          // TLBR: read entry tlb_index
    input  wire         tlb_probe,       // TLBP: probe with tlb_entry_hi (VPN2, ASID)
    output logic [31:0] tlb_read_entry_hi,  // TLBR → EntryHi
    output logic [31:0] tlb_read_entry_lo0, // TLBR → EntryLo0
    output logic [31:0] tlb_read_entry_lo1, // TLBR → EntryLo1
    output logic [31:0] tlb_read_page_mask, // TLBR → PageMask
    output logic        tlb_probe_hit,   // TLBP: an entry matched
    output logic [ 4:0] tlb_probe_index, // TLBP: the matching entry
    output logic        o_tlb_wdup,      // A write of the CP0 entry at tlb_index would make two entries match
    //-----------------------------------//----------------------------------------------
    // TLB Management from CP0           // Descriptions
    //-----------------------------------//----------------------------------------------
    input  wire         tlb_we,          // Write-enable pulse (TLBWI/TLBWR commits)
    input  wire  [ 4:0] tlb_index,       // Entry to write or read (Index, or Random for TLBWR)
    input  wire  [31:0] tlb_entry_hi,    // CP0 EntryHi:  VPN2[31:13], VPN2X[12:11], ASID[7:0]
    input  wire  [31:0] tlb_entry_lo0,   // CP0 EntryLo0: PFN[25:6], C[5:3], D, V, G (even page)
    input  wire  [31:0] tlb_entry_lo1,   // CP0 EntryLo1: as EntryLo0 (odd page)
    input  wire  [31:0] tlb_page_mask    // CP0 PageMask: Mask[28:13], MaskX[12:11]
);

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    // PageMask[28:11] → one bit per pair (pair k = bits 11+2k, 12+2k; taken from 12+2k).
    // Pair 0 is MaskX: set, so 4 KB at least, unless 1 KB pages are on
    function automatic logic [8:0] mask_pack(input logic [31:0] pm, input logic esp);
        for (int k = 1; k < 9; k++) mask_pack[k] = pm[12 + 2*k];
        mask_pack[0] = esp ? pm[12] : 1'b1;
    endfunction
    // Pair bits → the VPN2 bits (vaddr[31:11]) that the entry does not compare
    function automatic logic [20:0] mask_ignore(input logic [8:0] m);
        mask_ignore = '0;
        for (int k = 0; k < 9; k++) begin
            mask_ignore[2*k]     = m[k];
            mask_ignore[2*k + 1] = m[k];
        end
    endfunction
    // Pair bits → the physical bits [31:10] that come from vaddr (the page offset above bit 9)
    function automatic logic [21:0] mask_offset(input logic [8:0] m);
        mask_offset = '0;
        for (int k = 0; k < 9; k++) begin
            mask_offset[2*k]     = m[k];
            mask_offset[2*k + 1] = m[k];
        end
    endfunction
    // Even/odd select: vaddr[10] for 1 KB pages, vaddr[12+2k] for the largest pair k set
    function automatic logic odd_select(input logic [31:0] va, input logic [8:0] m);
        odd_select = va[10];
        for (int k = 0; k < 9; k++) if (m[k]) odd_select = va[12 + 2*k];
    endfunction
    // EntryLo → PA[31:10] of the page: PFN[25:6] is PA[31:12], or PFN[27:6] is PA[31:10]
    function automatic logic [21:0] pfn_of(input logic [31:0] lo, input logic esp);
        pfn_of = esp ? lo[27:6] : {lo[25:6], 2'b00};
    endfunction
    function automatic logic [21:0] pfn_field(input logic [21:0] pfn, input logic esp);
        pfn_field = esp ? pfn : {2'b00, pfn[21:2]};
    endfunction

    wire w_esp = SMALL_PAGES && i_esp;

    //-----------------------------------------------------------------------------------
    // TLB storage (structure of arrays, one element per dual entry)
    //-----------------------------------------------------------------------------------
    logic [20:0] tlb_vpn2  [0:N-1];  // VPN2 and VPN2X (EntryHi[31:11]), masked bits cleared
    logic [ 8:0] tlb_mask  [0:N-1];  // Page size: one bit per PageMask pair (pair 0 = MaskX)
    logic [ 7:0] tlb_asid  [0:N-1];  // ASID (EntryHi[7:0])
    logic        tlb_g     [0:N-1];  // Global (EntryLo0.G & EntryLo1.G)
    logic [21:0] tlb_pfn0  [0:N-1];  // Even page: PA[31:10] from EntryLo0's PFN
    logic [ 2:0] tlb_c0    [0:N-1];  //            C   (EntryLo0[5:3])
    logic        tlb_d0    [0:N-1];  //            D   (EntryLo0[2])
    logic        tlb_v0    [0:N-1];  //            V   (EntryLo0[1])
    logic [21:0] tlb_pfn1  [0:N-1];  // Odd page:  PA[31:10] from EntryLo1's PFN
    logic [ 2:0] tlb_c1    [0:N-1];  //            C   (EntryLo1[5:3])
    logic        tlb_d1    [0:N-1];  //            D   (EntryLo1[2])
    logic        tlb_v1    [0:N-1];  //            V   (EntryLo1[1])
    logic        tlb_valid [0:N-1];  // Written since reset (hardware only, not architectural)

    localparam int TLB_IW = (N <= 1) ? 1 : clog2(N);
    logic [TLB_IW-1:0] idx;
    assign idx = tlb_index[TLB_IW-1:0];
    wire  idx_ok = ({1'b0, tlb_index} < N[5:0]);

    // The entry a write would install
    wire [ 8:0] w_mask = mask_pack(tlb_page_mask, w_esp);
    wire [20:0] w_vpn2 = tlb_entry_hi[31:11] & ~mask_ignore(w_mask);
    wire [ 7:0] w_asid = tlb_entry_hi[7:0];
    wire        w_g    = tlb_entry_lo0[0] & tlb_entry_lo1[0];

    //-----------------------------------------------------------------------------------
    // Lookup (fully associative, combinational)
    //   Each entry's selected page is ORed into the result through its match bit; at
    //   most one entry matches (see TWO MATCHING ENTRIES above).
    //
    //   Under XILINX_ISE the block has an explicit sensitivity list, not always_comb:
    //   XST 14.7 fails with "Unexpected <array> event in always block sensitivity list"
    //   when a memory array is read in an expanded list (found bringing up
    //   ml505_xc5vlx50t). The arrays are left out of the list; this cone is re-evaluated
    //   on every access, so the short list only risks delta-cycle staleness in other
    //   simulators, never wrong synthesis. The one-loop form (fields ORed straight into
    //   the results, no intermediate masked vectors) is what XST synthesizes correctly:
    //   a two-loop form came out with the PFN stuck at 0 (ML505, 2026-11-27).
    //-----------------------------------------------------------------------------------
    logic        hit;
    logic [21:0] hit_pfn;
    logic [ 2:0] hit_c;
    logic        hit_v;
    logic        hit_d;
    logic [ 8:0] hit_mask;
    logic [N-1:0] hit_match;
    wire  [N-1:0] w_asid_ok;             // ASID_PIPE: entry i is global or has the current ASID

`ifdef XILINX_ISE
    always @(vaddr or asid) begin
`else
    always_comb begin
`endif
        logic odd;
        hit_match = '0;
        hit_pfn   = '0;
        hit_c     = '0;
        hit_v     = 1'b0;
        hit_d     = 1'b0;
        hit_mask  = {8'd0, !SMALL_PAGES};             // pair 0 is constant without 1 KB pages
        for (int i = 0; i < N; i++) begin
            hit_match[i] = tlb_valid[i]
                        && (((tlb_vpn2[i] ^ vaddr[31:11]) & ~mask_ignore(tlb_mask[i])) == 21'd0)
                        && (ASID_PIPE ? w_asid_ok[i] : (tlb_g[i] || (tlb_asid[i] == asid)));
            odd      = odd_select(vaddr, tlb_mask[i]);
            hit_pfn  = hit_pfn  | ((odd ? tlb_pfn1[i] : tlb_pfn0[i]) & {22{hit_match[i]}});
            hit_c    = hit_c    | ((odd ? tlb_c1[i]   : tlb_c0[i])   & {3{hit_match[i]}});
            hit_v    = hit_v    | ((odd ? tlb_v1[i]   : tlb_v0[i])   & hit_match[i]);
            hit_d    = hit_d    | ((odd ? tlb_d1[i]   : tlb_d0[i])   & hit_match[i]);
            hit_mask = hit_mask | (tlb_mask[i] & {9{hit_match[i]}});
        end
        hit = |hit_match;
    end

    //-----------------------------------------------------------------------------------
    // Translation result
    //-----------------------------------------------------------------------------------
    wire [21:0] hit_offm = mask_offset(hit_mask);
    wire [21:0] rd_offm  = mask_offset(tlb_mask[idx]);   // TLBR: PageMask[28:11] = rd_offm[17:0]

    always_comb begin
        paddr           = '0;
        paddr_valid     = 1'b0;
        paddr_cacheable = 1'b0;
        addr_error      = 1'b0;
        tlb_miss        = 1'b0;
        tlb_invalid     = 1'b0;
        tlb_modified    = 1'b0;

        if (!vaddr_valid) begin
            paddr_valid = 1'b0;
        end else if (i_user && vaddr[31]) begin
            // User mode reaches only kuseg (MIPS32 PRA 4.3): an address error, ahead of
            // the TLB, and nothing is translated (BUG-055).
            addr_error = 1'b1;
        end else begin
            case (vaddr[31:29])
                3'b100: begin                                   // kseg0
                    paddr           = {1'b0, vaddr[30:0]};
                    paddr_valid     = 1'b1;
                    paddr_cacheable = i_kseg0_cacheable;        // Config.K0 (FEAT-044)
                end
                3'b101: begin                                   // kseg1
                    paddr       = {3'b000, vaddr[28:0]};
                    paddr_valid = 1'b1;
                end
                default: begin                                  // kuseg, kseg2, kseg3
                    if (i_erl && !vaddr[31]) begin
                        // kuseg while Status.ERL is set: unmapped and uncached (PRA 4.3.3)
                        paddr       = vaddr;
                        paddr_valid = 1'b1;
                    end else if (!hit) begin
                        tlb_miss     = 1'b1;
                    end else if (!hit_v) begin
                        tlb_invalid  = 1'b1;
                    end else if (is_store && !hit_d) begin
                        tlb_modified = 1'b1;
                    end else begin
                        paddr           = {(hit_pfn & ~hit_offm) | (vaddr[31:10] & hit_offm), vaddr[9:0]};
                        paddr_valid     = 1'b1;
                        paddr_cacheable = (hit_c != 3'd2);
                    end
                end
            endcase
        end
    end

    reg  [N-1:0] w_overlap;              // The CP0 entry overlaps entry i
    wire [N-1:0] w_overlap_sel;          // ...now, or one clock ago (WRITE_PIPE)

    //-----------------------------------------------------------------------------------
    // TLBR readback, TLBP probe and the write check. Explicit sensitivity list under
    // XILINX_ISE for the reason given at the lookup. The probe and the check gate each
    // entry inside the loop (XST 14.7 rejects a loop nested in an `if` here).
    //-----------------------------------------------------------------------------------
`ifdef XILINX_ISE
    always @(tlb_index or tlb_re or tlb_probe or tlb_entry_hi or tlb_entry_lo0
             or tlb_entry_lo1 or tlb_page_mask or rd_offm or idx or idx_ok
             or w_vpn2 or w_g or w_asid or w_esp or w_mask) begin
`else
    always_comb begin
`endif
        tlb_read_entry_hi  = 32'd0;
        tlb_read_entry_lo0 = 32'd0;
        tlb_read_entry_lo1 = 32'd0;
        tlb_read_page_mask = 32'd0;
        tlb_probe_hit      = 1'b0;
        tlb_probe_index    = 5'd0;
        w_overlap          = '0;

        if (tlb_re && idx_ok && tlb_valid[idx]) begin
            tlb_read_entry_hi  = {tlb_vpn2[idx][20:2], tlb_vpn2[idx][1:0] & {2{w_esp}}, 3'd0, tlb_asid[idx]};
            tlb_read_entry_lo0 = {4'd0, pfn_field(tlb_pfn0[idx], w_esp), tlb_c0[idx], tlb_d0[idx], tlb_v0[idx], tlb_g[idx]};
            tlb_read_entry_lo1 = {4'd0, pfn_field(tlb_pfn1[idx], w_esp), tlb_c1[idx], tlb_d1[idx], tlb_v1[idx], tlb_g[idx]};
            tlb_read_page_mask = {3'd0, rd_offm[17:2], rd_offm[1:0] & {2{w_esp}}, 11'd0};
        end

        for (int i = 0; i < N; i++) begin
            // TLBP: EntryHi against each entry, with the entry's own mask
            if (tlb_probe
                && tlb_valid[i]
                && (((tlb_vpn2[i] ^ tlb_entry_hi[31:11]) & ~mask_ignore(tlb_mask[i])) == 21'd0)
                && (tlb_g[i] || (tlb_asid[i] == tlb_entry_hi[7:0]))) begin
                tlb_probe_hit   = 1'b1;
                tlb_probe_index = i[4:0];
            end
            // Write check: the new entry overlaps entry i
            if (tlb_valid[i]
                && (((tlb_vpn2[i] ^ w_vpn2) & ~(mask_ignore(tlb_mask[i]) | mask_ignore(w_mask))) == 21'd0)
                && (tlb_g[i] || w_g || (tlb_asid[i] == w_asid)))
                w_overlap[i] = 1'b1;
        end
    end

    // ...other than the one replaced. With WRITE_PIPE the overlaps are registered and the index
    // is not, as TLBWR's Random moves in every clock.
    generate
        if (WRITE_PIPE) begin : g_write_pipe
            reg [N-1:0] r_overlap;
            always_ff @(posedge i_clk) r_overlap <= w_overlap;
            assign w_overlap_sel = r_overlap;
        end else begin : g_no_write_pipe
            assign w_overlap_sel = w_overlap;
        end
    endgenerate
    always_comb begin
        o_tlb_wdup = 1'b0;
        for (int i = 0; i < N; i++)
            if (w_overlap_sel[i] && !(idx_ok && (i[TLB_IW-1:0] == idx))) o_tlb_wdup = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // TLB write (synchronous). All entries are unpopulated at reset.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int i = 0; i < N; i++) begin
                tlb_vpn2 [i] <= '0;
                tlb_mask [i] <= 9'd1;               // 4 KB (a constant pair 0 without SMALL_PAGES)
                tlb_asid [i] <= '0;
                tlb_g    [i] <= 1'b0;
                tlb_pfn0 [i] <= '0;
                tlb_c0   [i] <= '0;
                tlb_d0   [i] <= 1'b0;
                tlb_v0   [i] <= 1'b0;
                tlb_pfn1 [i] <= '0;
                tlb_c1   [i] <= '0;
                tlb_d1   [i] <= 1'b0;
                tlb_v1   [i] <= 1'b0;
                tlb_valid[i] <= 1'b0;
            end
        end else if (tlb_we && idx_ok) begin
            tlb_vpn2 [idx] <= w_vpn2;
            tlb_mask [idx] <= w_mask;
            tlb_asid [idx] <= w_asid;
            tlb_g    [idx] <= w_g;
            tlb_pfn0 [idx] <= pfn_of(tlb_entry_lo0, w_esp);
            tlb_c0   [idx] <= tlb_entry_lo0[5:3];
            tlb_d0   [idx] <= tlb_entry_lo0[2];
            tlb_v0   [idx] <= tlb_entry_lo0[1];
            tlb_pfn1 [idx] <= pfn_of(tlb_entry_lo1, w_esp);
            tlb_c1   [idx] <= tlb_entry_lo1[5:3];
            tlb_d1   [idx] <= tlb_entry_lo1[2];
            tlb_v1   [idx] <= tlb_entry_lo1[1];
            tlb_valid[idx] <= 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Registered ASID matches (ASID_PIPE). The ASID changes seldom and the fetch address
    // changes every clock, so each entry keeps its G bit or ASID match in a register, worked
    // out again when the ASID or the entry is written. Each match is the one the comparison
    // in the lookup would give in the same clock: no instruction sees a difference. All
    // entries and the ASID are 0 at reset, which is a match.
    //-----------------------------------------------------------------------------------
    generate
        if (ASID_PIPE) begin : g_asid_pipe
            reg [N-1:0] r_asid_ok;
            always_ff @(posedge i_clk or negedge i_rst_n)
                if (!i_rst_n) r_asid_ok <= '1;
                else
                    for (int i = 0; i < N; i++)
                        if (tlb_we && idx_ok && (i[TLB_IW-1:0] == idx))
                            r_asid_ok[i] <= w_g || (w_asid == (i_asid_we ? i_asid_d : asid));
                        else if (i_asid_we)
                            r_asid_ok[i] <= tlb_g[i] || (tlb_asid[i] == i_asid_d);
            assign w_asid_ok = r_asid_ok;
            wire [N-1:0] f_e; genvar gi; for (gi=0;gi<N;gi=gi+1) begin : f assign f_e[gi] = r_asid_ok[gi] == (tlb_g[gi] || (tlb_asid[gi]==asid)); end
            assign f_ok = &f_e;
`ifndef SYNTHESIS
            always_ff @(posedge i_clk)
                if (i_rst_n)
                    for (int i = 0; i < N; i++)
                        if (r_asid_ok[i] != (tlb_g[i] || (tlb_asid[i] == asid)))
                            $error("memory_management_unit: the registered ASID match of entry %0d is wrong", i);
`endif
        end else begin : g_no_asid_pipe
            assign w_asid_ok = '0;
        end
    endgenerate

`ifndef SYNTHESIS
    // The pipeline drops tlb_we when the write check fails (Machine Check)
    always_ff @(posedge i_clk)
        if (i_rst_n && tlb_we && o_tlb_wdup)
            $error("memory_management_unit: TLB write would make two entries match (Machine Check not taken)");
`endif

endmodule : memory_management_unit
`default_nettype wire
