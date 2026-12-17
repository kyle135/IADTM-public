// Author: Kyle D. Gilsdorf


localparam integer AXI =  1; // Read address ID
 // Address bus
 `ifndef AXA
    // Address bus width in bits
    `define AXA 32
`endif
// Data bus
`ifndef AXD 
    // Data bus width in bits
    `define AXD 32
`endif
// Burst length flag
`ifndef AXL
    // Burst length flags bus width in bits
    `define AXL 8
`endif
// Burst size flags
`ifndef AXS         
    `define AXS 3
`endif
// Burst type flags
`ifndef AXT
    // Burst type flags bus width in bits.
    `define AXT 2
    // Reads the same address repeatedly. Useful for FIFOs. 
    `define AXT_FIXED `AXT'b00
    // Incrementing burst. The slave increments the address for each transfer in the 
    // burst from the  address for the previous transfer. The incremental value depends
    // on the size of the transfer, as defined by the AxSIZE attribute. 1-256 
    `define AXT_INCR `AXT'b01
    // Wrapping burst. Similar to an incrementing burst, except that if an upper address 
    // limit is reached, the address wraps around to a lower address. Commonly used for 
    // cache line accesses. 
    `define AXT_WRAP `AXT'b10
    // RESERVED Not for use
    `define AXT_RESERVED `AXT'b11
`endif
// Protection type flags
`ifndef AXP
    // Protection flags bus width
    `define AXP 3
    // AxPROT Values
    `define AXP_UNPRIVILEDGED_ACCESS `AXP'b000
    `define AXP_PRIVILEDGED_ACCESS `AXP'b001
    // Privileged access
    `define AXP_SECURE_ACCESS `AXP'b000
    `define AXP_NON_SECURE_ACCESS `AXP'b010
    // Non-secure access
    `define AXP_DATA_ACCESS `AXP'b000
    `define AXP_INSTRUCTION_ACCESS `AXP'b000
`endif

`ifdef AXC
    `define AXC 3
    //
    `define AXC_AxCACHE_BUFFERABLE `AXC'b001
    // Cacheable bit in AXI3, or the modifiable bit in AXI4.
    `define AXC_AxCACHE_CACHABLE `AXC'b010
     // RA bit. The RA bit indicates that on a read, the allocation of the transaction is
     // recommended, but not mandatory.
    `define AXC_AxCACHE_READ_ALLOCATE `AXC'b100
`endif

// AxLOCK


// RRESP and BRESP encoding                             //---------------------------
localparam reg [R-1:0] OKAY                 = 2'b00;    //
localparam reg [R-1:0] EXOKAY               = 2'b01;    //
localparam reg [R-1:0] SLVERR               = 2'b10;    //
localparam reg [R-1:0] DECER                = 2'b11;    //