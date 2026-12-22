//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     memory_management_unit_r3000
// Description:     The R3000's MMU, for mips32_1's R3000A mode with TLB_ENABLE = 1
//                  (FEAT-051): a fully associative TLB of 64 entries, each mapping one 4 KB
//                  page, with an instruction-fetch and a data lookup port.
//
//                  Entry (64 bits): VPN[19:0], PID[5:0] | PFN[19:0], N, D, V, G, the
//                  EntryHi/EntryLo layouts:
//                      EntryHi  VPN [31:12]  PID [11:6]
//                      EntryLo  PFN [31:12]  N [11]  D [10]  V [9]  G [8]
//
//                  Segments (IDT 79R3081 manual, chapter 5, "extended versions"):
//                      0x0000_0000 kuseg  mapped, cacheable unless N
//                      0x8000_0000 kseg0  physical = vaddr[28:0], cacheable
//                      0xA000_0000 kseg1  physical = vaddr[28:0], uncached
//                      0xC000_0000 kseg2  mapped, cacheable unless N
//                  In user mode an address with bit 31 set is an address error, with no
//                  lookup.
//
//                  A mapped address matches entry i when VPN[i] = vaddr[31:12] and either
//                  G[i] or PID[i] = the current PID (EntryHi). No match: tlb_miss (UTLB miss
//                  in kuseg, TLB miss in kseg2; the core picks the vector). A match with V
//                  clear: tlb_invalid. A store matching an entry with D clear:
//                  tlb_modified. A lookup that matches more than one entry raises
//                  o_*_multi, which sets SR.TS ("TLB shutdown"; the manual leaves the
//                  translation undefined, here the lowest-numbered entry wins).
//
//                  The manual leaves the entries undefined at reset. Here entry i resets to
//                  VPN 0x80000 + i (a kseg0 page, never looked up), PID 0 and EntryLo 0, so
//                  no lookup matches an entry software has not written and the reference
//                  model can start from the same contents.
//
//                  TLBR reads entry tlb_rindex; TLBP compares EntryHi (VPN, and PID unless
//                  the entry is global) against every entry; TLBWI/TLBWR write entry
//                  tlb_windex when tlb_we is high (the core raises it as the instruction
//                  commits).
//---------------------------------------------------------------------------------------
`default_nettype none
module memory_management_unit_r3000
#(  //------------------------------------------//------------------------------------
    // Parameters                               // Description(s)
    //------------------------------------------//------------------------------------
    parameter int A = 32                        // Address width
)  (//------------------------------------------//------------------------------------
    // Global signals                           // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          i_clk,                 // Core clock
    input  wire          i_rst_n,               // Active-low reset
    input  wire          i_user,                // SR.KUc: user mode
    input  wire  [  5:0] i_pid,                 // EntryHi.PID: the current process
    //------------------------------------------//------------------------------------
    // Instruction fetch lookup                 // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [A-1:0] i_vaddr,               // Fetch address (the PC)
    output logic [A-1:0] i_paddr,               // Physical address
    output logic         i_cacheable,           // kseg0, or mapped with N clear
    output logic         i_addr_error,          // User-mode fetch from a kernel address
    output logic         i_tlb_miss,            // Mapped, no matching entry
    output logic         i_tlb_invalid,         // Matching entry with V clear
    output logic         i_multi,               // More than one entry matched
    //------------------------------------------//------------------------------------
    // Data lookup                              // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [A-1:0] d_vaddr,               // Load/store address
    input  wire          d_valid,               // A load or store is in EX
    input  wire          d_store,               // ...and it is a store
    output logic [A-1:0] d_paddr,               // Physical address
    output logic         d_cacheable,           // kseg0, or mapped with N clear
    output logic         d_addr_error,          // User-mode access to a kernel address
    output logic         d_tlb_miss,            // Mapped, no matching entry
    output logic         d_tlb_invalid,         // Matching entry with V clear
    output logic         d_tlb_modified,        // Store to a matching entry with D clear
    output logic         d_multi,               // More than one entry matched
    //------------------------------------------//------------------------------------
    // TLBR / TLBWI / TLBWR / TLBP              // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          tlb_we,                // Write entry tlb_windex (TLBWI/TLBWR commits)
    input  wire  [  5:0] tlb_windex,            // Index (TLBWI) or Random (TLBWR)
    input  wire  [ 31:0] tlb_entry_hi,          // EntryHi: written, and probed by TLBP
    input  wire  [ 31:0] tlb_entry_lo,          // EntryLo: written
    input  wire  [  5:0] tlb_rindex,            // Index: the entry TLBR reads
    output logic [ 31:0] tlb_read_hi,           // Entry tlb_rindex as EntryHi
    output logic [ 31:0] tlb_read_lo,           // Entry tlb_rindex as EntryLo
    output logic         tlb_probe_hit,         // TLBP: an entry matches EntryHi
    output logic [  5:0] tlb_probe_index        // TLBP: the lowest such entry
);

    localparam int N = 64;

    logic [19:0] r_vpn [N];
    logic [ 5:0] r_pid [N];
    logic [19:0] r_pfn [N];
    logic [N-1:0] r_n, r_d, r_v, r_g;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int i = 0; i < N; i++) begin
                r_vpn[i] <= 20'h80000 + 20'(i);
                r_pid[i] <= '0;
                r_pfn[i] <= '0;
            end
            r_n <= '0;
            r_d <= '0;
            r_v <= '0;
            r_g <= '0;
        end else if (tlb_we) begin
            r_vpn[tlb_windex] <= tlb_entry_hi[31:12];
            r_pid[tlb_windex] <= tlb_entry_hi[11:6];
            r_pfn[tlb_windex] <= tlb_entry_lo[31:12];
            r_n[tlb_windex]   <= tlb_entry_lo[11];
            r_d[tlb_windex]   <= tlb_entry_lo[10];
            r_v[tlb_windex]   <= tlb_entry_lo[9];
            r_g[tlb_windex]   <= tlb_entry_lo[8];
        end
    end

    // The entries matching a VPN and PID
    function automatic logic [N-1:0] match(input logic [19:0] vpn, input logic [5:0] pid);
        logic [N-1:0] m;
        for (int i = 0; i < N; i++)
            m[i] = (r_vpn[i] == vpn) && (r_g[i] || (r_pid[i] == pid));
        return m;
    endfunction

    // The lowest matching entry's contents, by a binary tree: 6 levels, where a search from
    // entry 63 down to 0 was a 64-level chain. Node k's children are 2k (the lower entries)
    // and 2k+1; the leaves are 64-127. With no match the contents are entry 0's.
    typedef struct packed {
        logic        any;                       // An entry matched
        logic        multi;                     // More than one did
        logic [ 5:0] index;
        logic [19:0] pfn;
        logic        n, d, v;
    } hit_t;
    function automatic hit_t lookup(input logic [N-1:0] m);
        hit_t [2*N-1:0] t;
        t[0] = '0;
        for (int i = 0; i < N; i++)
            t[N+i] = {m[i], 1'b0, 6'(i), r_pfn[i], r_n[i], r_d[i], r_v[i]};
        for (int k = N - 1; k >= 1; k--) begin
            t[k]       = (t[2*k+1].any && !t[2*k].any) ? t[2*k+1] : t[2*k];
            t[k].multi = t[2*k].multi || t[2*k+1].multi || (t[2*k].any && t[2*k+1].any);
        end
        return t[1];
    endfunction

    // kuseg and kseg2 are mapped; kseg0 and kseg1 drop the top three bits
    function automatic logic mapped(input logic [A-1:0] va);
        return !va[31] || (va[31:30] == 2'b11);
    endfunction

    // ── Instruction fetch ──────────────────────────────────────────────────────────────
    hit_t        w_ih;
    always_comb  w_ih = lookup(match(i_vaddr[31:12], i_pid));
    wire         w_imap = mapped(i_vaddr);
    always_comb begin
        i_addr_error  = i_user && i_vaddr[31];
        i_tlb_miss    = !i_addr_error && w_imap && !w_ih.any;
        i_tlb_invalid = !i_addr_error && w_imap && w_ih.any && !w_ih.v;
        i_multi       = !i_addr_error && w_imap && w_ih.multi;
        i_paddr       = w_imap ? {w_ih.pfn, i_vaddr[11:0]} : {3'b000, i_vaddr[28:0]};
        i_cacheable   = w_imap ? !w_ih.n : (i_vaddr[31:29] == 3'b100);
    end

    // ── Data ───────────────────────────────────────────────────────────────────────────
    hit_t        w_dh;
    always_comb  w_dh = lookup(match(d_vaddr[31:12], i_pid));
    wire         w_dmap = d_valid && mapped(d_vaddr);
    always_comb begin
        d_addr_error   = d_valid && i_user && d_vaddr[31];
        d_tlb_miss     = !d_addr_error && w_dmap && !w_dh.any;
        d_tlb_invalid  = !d_addr_error && w_dmap && w_dh.any && !w_dh.v;
        d_tlb_modified = !d_addr_error && w_dmap && w_dh.any && w_dh.v && d_store
                         && !w_dh.d;
        d_multi        = !d_addr_error && w_dmap && w_dh.multi;
        d_paddr        = mapped(d_vaddr) ? {w_dh.pfn, d_vaddr[11:0]} : {3'b000, d_vaddr[28:0]};
        d_cacheable    = mapped(d_vaddr) ? !w_dh.n : (d_vaddr[31:29] == 3'b100);
    end

    // ── TLBR / TLBP ────────────────────────────────────────────────────────────────────
    hit_t        w_ph;
    always_comb  w_ph = lookup(match(tlb_entry_hi[31:12], tlb_entry_hi[11:6]));
    assign tlb_read_hi     = {r_vpn[tlb_rindex], r_pid[tlb_rindex], 6'd0};
    assign tlb_read_lo     = {r_pfn[tlb_rindex], r_n[tlb_rindex], r_d[tlb_rindex],
                              r_v[tlb_rindex], r_g[tlb_rindex], 8'd0};
    assign tlb_probe_hit   = w_ph.any;
    assign tlb_probe_index = w_ph.index;

endmodule : memory_management_unit_r3000
`default_nettype wire
