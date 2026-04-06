
// is incorporated on the CPU chip and supports the virtual memory system and exception 
// handling. CP0 is also referred to as the System Control Coprocessor.

// `default_nettype none
// module CP0
// #(


// )  (


// );


// localparam INDEX_REG    = 0;    // Index into the tlb array (MPU only).
// localparam RANDOM_REG   = 1;    // Randomly selected entry in the tlb array (MPU only).
// localparam ENTRYLO1_REG = 2;    // Entry Lo register (tlb)
// localparam ENTRYLO2_REG = 3;    // Entry Hi register (tlb)
// localparam CONTEXT_REG  = 4;    // Context register (tlb)
// localparam PAGEMASK_REG = 5;    // Page Mask register (tlb)
// localparam WIRED_REG    = 6;    // Wired register (MPU only)
// //  7
// localparam BADVADDR_REG = 8;    // Bad Virtual Address register (CP0)
// localparam COUNT_REG    = 9;    // Count register (CP0)
// localparam ENTRYHI_REG  = 10;   // Entry Hi register (tlb)
// localparam COMPARE_REG  = 11;   // compare register (CP0)
// localparam STATUS_REG   = 12;   // Status register (CP0)
// //  31 30   29    28  27 26  25  24 23   22   21   20   19   18    17   16   15  8 7   6   5
// // .-----.-----.-----.-----.----.-----.-----.----.----.----.----.-----.-----.-----.-----.-----.
// // | 0 0 | CU1 | CU0 | 0 0 | RE | 0 0 | BEV | TS | PE | CM | PZ | SwC | IsC | IM  | 0 0 | KUo | 
// // '-----'-----'-----'-----'----'-----'-----'----'----'----'----'-----'-----'-----'-----'-----'
// // CU1: Coprocessor 1 Usable
// // CU0: Coprocessor 0 Usable
// // RE:  Reverse Endianess
// // BEV: Boot Exception Vector
// // TS:  tlb Shutdown
// // PE: 
// // CM:
// // PZ: 

// localparam CAUSE_REG    = 13;   // cause register (CP0)
// //   31   29  29 28 27 16 15 8
// // .----.----.-----.-----.----.-----.-----.----.----.----.----.-----.-----.-----.-----.-----.
// // | BD |  0 | CE  | 0 0 | IP |
// // '----'----'-----'-----'----'
// // BD:     branch Delay
// // CE:     Coprocessor Error
// // IP:     Interrupt Pending
// // ExCode: 5-bit code that tells you which kind of exception happened.
// localparam EPC_REG      = 14;   // Exception Program counter register (CP0)
// localparam PRID_REG     = 15;   // Product ID register (CP0)
// localparam CONFIG_REG   = 16;   // Configuration register (CP0)
// localparam LLADDR_REG   = 17;   // Load Linked Address register (CP0)
// localparam WATCHLO_REG  = 18;   // Watch Low register (CP0)
// localparam WATCHHI_REG  = 19;   // Watch High register (CP0)    
// // 20
// // 21
// // 22
// // 23
// // 24
// // 25
// localparam ECC_REG      = 26;   // ecc register (CP0)
// localparam CACHEERR_REG = 27;   // Cache Error register (CP0)
// localparam TAGLO_REG    = 28;   // Tag Lo register (CP0)
// localparam TAGHI_REG    = 29;   // Tag Hi register (CP0)
// localparam ERROREPC_REG = 30;   // Error Exception Program counter register (CP0)


// // Control/Status Register (Read and Write)
// typedef union packed {
//     logic [31:0] data;
//     struct packed {
//         logic [7:0] RSRVD1;     // [31:24] Reserved Bits
//         logic       C;          // [23   ] Condition bit
//         logic [4:0] RSRVD2;     // [22:18] Reserved Bits
//         logic [5:0] EXCEPTIONS; // [17:12] Exception bits
//         logic [4:0] TRAPENABLE; // [11: 7] Trap Enable
//         logic [4:0] STICKY;     // [ 6: 2] Sticky bits
//         logic [1:0] RM;         // [ 1: 0] Round Mode
//     }
// } ctrl_stat_reg_t;

// // Implementation/Revision Register
// typedef union packed {          //
//     logic [31:0] data;           //
//     struct packed {              // Implementation/Revision Register
//         logic [15:0] RSRVD1;     // [31:16] Reserved Bits
//         logic [ 7:0] IMP;        // [15: 8] Implementation Revision
//         logic [ 7:0] REV;        // [ 7: 0] Revision
//     }
// } impl_rev_reg_t;

// endmodule : CP0
// `default_nettype wire
