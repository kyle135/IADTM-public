
//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     tlb_hdl_pkg
// Description:     Type definitions for the MIPS32 4KEc Translation Lookaside Buffer.
//
//   Virtual Address Space
//        .-------------.
//  ffff_ffff           |  kseg3 — Kernel Mapped (TLB, cacheable)
//  e000_0000           |
//        :-------------:
//  dfff_ffff           |  sseg  — Supervisor Mapped (TLB)
//  c000_0000           |
//        :-------------:
//  bfff_ffff           |  kseg1 — Kernel Unmapped Uncached  (direct, strip [31:29])
//  a000_0000           |
//        :-------------:
//  9fff_ffff           |  kseg0 — Kernel Unmapped Cached    (direct, strip bit 31)
//  8000_0000           |
//        :-------------:
//  7fff_ffff           |  kuseg — User Mapped (TLB, cacheable)
//  0000_0000           |
//        '-------------'
//---------------------------------------------------------------------------------------
package tlb_hdl_pkg;

    // Register layouts of the 4KEc TLB (MIPS32 Release 2, FEAT-051 step 3): 16 dual
    // entries, each mapping an even/odd pair of pages of 4 KB to 256 MB. Nothing imports
    // these types today; they document the formats memory_management_unit.sv and
    // coprocessor_0.sv use.

    // CP0 EntryHi (reg 10): TLBWI/TLBWR source, TLBR destination, TLBP key
    typedef union packed {
        logic [31:0] entry;
        struct packed {
            logic [18:0] VPN2;   // Virtual page pair number [31:13]
            logic [ 4:0] RSRVD;  // Reserved, read as 0      [12:8]
            logic [ 7:0] ASID;   // Address space ID         [7:0]
        } fields;
    } TLB_EntryHi_t;

    // CP0 EntryLo0 (reg 2, even page) and EntryLo1 (reg 3, odd page)
    typedef union packed {
        logic [31:0] entry;
        struct packed {
            logic [ 5:0] RSRVD;  // Reserved, read as 0      [31:26]
            logic [19:0] PFN;    // Physical frame (PA >> 12) [25:6]
            logic [ 2:0] C;      // Cache attribute, 2 = uncached [5:3]
            logic        D;      // Dirty (writable)         [2]
            logic        V;      // Valid                    [1]
            logic        G;      // Global (entry G = G0 & G1) [0]
        } fields;
    } TLB_EntryLo_t;

    // CP0 PageMask (reg 5): pairs of ones from bit 13 up; 0 = 4 KB, 0x1FFFE000 = 256 MB
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic [ 2:0] RSRVD1; // Reserved                 [31:29]
            logic [15:0] MASK;   // Page size mask           [28:13]
            logic [12:0] RSRVD2; // Reserved                 [12:0]
        } fields;
    } TLB_PageMask_t;

    // CP0 Index (reg 0)
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic        P;       // Probe failure  [31]
            logic [25:0] RSRVD;   // Reserved       [30:5]
            logic [ 4:0] INDEX;   // TLB entry      [4:0] (16 entries use [3:0])
        } fields;
    } TLB_Index_t;

    // CP0 Random (reg 1): counts down from 15 to Wired
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic [26:0] RSRVD;   // Reserved       [31:5]
            logic [ 4:0] RANDOM;  // Random entry   [4:0]
        } fields;
    } TLB_Random_t;

    // CP0 Context (reg 4): PTEBase written by software, BadVPN2 by TLB exceptions
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic [ 8:0] PTEBASE; // Page table base [31:23]
            logic [18:0] BADVPN2; // Faulting VPN2   [22:4]
            logic [ 3:0] RSRVD;   // Reserved        [3:0]
        } fields;
    } TLB_Context_t;

    // Virtual address decomposition for segment decode
    typedef union packed {
        logic [31:0] virtual_address;
        struct packed {
            logic [ 2:0] segment;  // Segment selector  [31:29]
            logic [16:0] vpn;      // VPN within segment [28:12]
            logic [11:0] offset;   // Page offset        [11:0]
        } fields;
    } VirtualAddress_t;

endpackage : tlb_hdl_pkg
