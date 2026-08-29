//---------------------------------------------------------------------------------------
// File Name: ps1_cpu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 CPU
//      MIPS R3000A-compatible 32-bit RISC core (LSI CoreWare CW33300),
//      5-stage pipeline, 32 general-purpose registers (R0 hardwired to
//      zero) plus HI/LO multiply-divide registers. MIPS I ISA, with COP0
//      (system control) and COP2 (GTE, see ps1_cpu_coprocessor_2.sv).
//      There is no data cache; the 1 KB normally reserved for one is
//      mapped at a fixed address as scratchpad (fast SRAM) instead. The
//      scratchpad and the 4 KB instruction cache are both private to this
//      module and are not exposed on the external system bus.
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cpu
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // CPU clock (33.8688 MHz)
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // System bus (master)              // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire  [31:0] o_bus_adr,      // Physical address (post KUSEG/KSEG0/KSEG1 translation)
    output wire  [31:0] o_bus_wdat,     // Write data
    input  wire  [31:0] i_bus_rdat,     // Read data
    output wire  [ 3:0] o_bus_byte_en,  // Byte-lane enables (LB/LH/LW, SB/SH/SW)
    output wire         o_bus_we,       // Write enable
    output wire         o_bus_re,       // Read enable
    input  wire         i_bus_ack,      // Access-complete strobe from addressed slave
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_irq,          // Aggregate external interrupt request (active high)
    //----------------------------------//-----------------------------------------------
    // COP2 (GTE) interface             // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire  [ 4:0] o_cop2_reg_adr, // Register index (0-31)
    output wire         o_cop2_cn,      // 0 = data register file, 1 = control register file
    output wire         o_cop2_wr,      // Register write strobe
    output wire         o_cop2_rd,      // Register read strobe
    output wire  [31:0] o_cop2_wdat,    // Write data
    input  wire  [31:0] i_cop2_rdat,    // Read data
    output wire  [24:0] o_cop2_cmd,     // GTE command opcode field
    output wire         o_cop2_cmd_valid, // Command issue strobe
    input  wire         i_cop2_busy     // GTE executing a command
);

    //-----------------------------------------------------------------------------------
    // Internal memory sizing (scratchpad + instruction cache; private to this module)
    //-----------------------------------------------------------------------------------
    localparam SCRATCHPAD_ADDR         = 32'h1F800000;
    localparam SCRATCHPAD_ADDR_MASK    = 32'h7FFFFC00;
    localparam SCRATCHPAD_OFFSET_MASK  = 32'h000003FF;
    localparam SCRATCHPAD_SIZE         = 32'h00000400;  // 1 KB
    localparam ICACHE_SIZE             = 32'h00001000;  // 4 KB
    localparam ICACHE_SLOTS            = ICACHE_SIZE / 4;
    localparam ICACHE_LINE_SIZE        = 16;
    localparam ICACHE_LINES            = ICACHE_SIZE / ICACHE_LINE_SIZE;
    localparam ICACHE_WORDS_PER_LINE   = ICACHE_LINE_SIZE / 4;
    localparam ICACHE_TAG_ADDRESS_MASK = 32'hFFFFFFF0;
    localparam ICACHE_INVALID_BITS     = 32'h0000000F;

endmodule : ps1_cpu
`default_nettype wire
