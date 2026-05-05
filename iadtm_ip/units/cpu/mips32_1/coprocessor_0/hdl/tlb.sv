
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     tlb_hdl_pkg
// Description:     Type definitions for the MIPS32 Translation Lookaside Buffer.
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

    // CP0 EntryHi register layout (used by TLBWI/TLBWR/MTC0 EntryHi)
    typedef union packed {
        logic [31:0] entry;
        struct packed {
            logic [19:0] VPN;    // Virtual Page Number  [31:12]
            logic [ 5:0] PID;    // Process ID / ASID    [11:6]
            logic [ 5:0] RSRVD;  // Reserved             [5:0]
        } fields;
    } TLB_EntryHi_t;

    // CP0 EntryLo register layout (used by TLBWI/TLBWR/MTC0 EntryLo)
    typedef union packed {
        logic [31:0] entry;
        struct packed {
            logic [19:0] PFN;    // Physical Frame Number [31:12]
            logic        N;      // Non-cacheable         [11]
            logic        D;      // Dirty                 [10]
            logic        V;      // Valid                 [9]
            logic        G;      // Global                [8]
            logic [ 7:0] RSRVD;  // Reserved              [7:0]
        } fields;
    } TLB_EntryLo_t;

    // CP0 Index register layout
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic        P;       // Probe failure  [31]
            logic [17:0] RSRVD1;  // Reserved       [30:13]
            logic [ 5:0] INDEX;   // TLB index      [13:8]
            logic [ 7:0] RSRVD2;  // Reserved       [7:0]
        } fields;
    } TLB_Index_t;

    // CP0 Random register layout
    typedef union packed {
        logic [31:0] word;
        struct packed {
            logic [17:0] RSRVD1;  // Reserved       [31:14]
            logic [ 5:0] RANDOM;  // Random index   [13:8]
            logic [ 7:0] RSRVD3;  // Reserved       [7:0]
        } fields;
    } TLB_Random_t;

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
