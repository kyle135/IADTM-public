
// Translation Lookaside Buffer (TLB)


typedef union packed {
    logic [31:0] entry;
    struct packed {
        logic [19:0] VPN;                  // Virtual Page Number
        logic [ 5:0] PID;                  // Process Identifier
        logic [ 5:0] RSRVD;                // Reserved bits
} TLB_EntryHi_Register_t;

typedef union packed {
    logic [31:0] entry;
    struct packed {
        logic [19:0] PFN;                   // Page Frame Number
        logic        N;                     // Non Cacheable
        logic        D;                     // Dirty bit
        logic        V;                     // Valid bit
        logic        G;                     // Global bit
        logic [ 7:0] RSRVD;                 // Reserved Bits
    } TLB_EntryLo_Register_t;

typdef union packed {
    logic [31:0] index;
    struct packed {
        logic P;                        // Probe bit
        logic [16:0] RSRVD1;            // Reserved Bits
        logic [ 5:0] INDEX;             // TLB Index
        logic [ 7:0] RSRVD2;            // Reserved Bits
    } TLB_Index_Register_t;

typedef union packed {                  //
    logic [31:0] index;                 //
    struct packed {                     //
        logic [17:0] RSRVD1;            // Reserved Bits
        logic [ 5:0] RANDOM;            // Random TLB Index
        logic [ 7:0] RSRVD3;            // Reserved Bits
} TLB_Random_Register_t;            //



    //      Virtual
    //           .-------------.
    // ffff_ffff |       kseg2 |
    //           |    Kernal   |
    //           |   Mapped    |
    //           |  Cacheable  |
    // c000_0000 |             |
    //           :-------------:
    // bfff_ffff |       kseg1 |
    //           |    Kernal   |
    //           |   Unmapped  |
    // a000_0000 |  Uncached   |
    //           :-------------:
    // 9fff_ffff |       kseg0 |
    //           |  Kernal     |
    //           | Unmapped    |
    // 8000_0000 |  Cached     |
    //           :-------------:
    // 7fff_ffff |       kuseg |
    //           |             |
    //           |    User     |
    //           |   Mapped    |
    // 0000_0000 |  Cacheable  |
    //           '-------------'
    //
typedef union packed {
    logic [31:0] virtual_address;
    struct packed {
        logic [2:0] segment;   // Segment selector
        logic [19:0] vpn;      // Virtual Page Number
        logic [11:0] offset;   // Page Offset
    } virtual_address_fields_t;