//---------------------------------------------------------------------------------------
//  Module:  mips32_1x4
//  Description: Quad-Core (4×) MIPS32 CPU Complex
//
//  Architecture:
//    - 4× mips32_1 cores, each with AHB instruction and data ports
//    - Instruction-bus AHB arbiter (4 cores → single i_* master port)
//    - Data-bus AHB arbiter (4 cores → single d_* master port)
//    - Private 4KB I-cache per core (reduces SDRAM contention)
//    - Shared boot ROM (64 KB @ 0x1FC0_0000)
//    - Shared SDRAM controller window
//    - Priority: CPU0 > CPU1 > CPU2 > CPU3 (staggered boot)
//
//  Boot Sequence:
//    - All CPUs fetch from 0x1FC0_0000 (boot ROM)
//    - CPU0 runs bootloader, sets up CPU1-3 via 0x1FFE_0000 control register
//    - Each CPU can be started independently by writing its control reg
//
//  Memory Map (as seen by each CPU):
//    0x0000_0000 .. 0x0FFF_FFFF   256 MB SDRAM (cacheable)
//    0x1000_0000 .. 0x1000_00FF   Peripherals (64 bytes/core window)
//    0x1FC0_0000 .. 0x1FCF_FFFF   Boot ROM (64 KB)
//    0x1FFE_0000 .. 0x1FFE_000F   CPU Control Regs (startup control)
//
//  Date: 2026-07-03
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module mips32_1x4 #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32,
    parameter NUM_CORES = 4
) (
    // Global signals
    input  wire                   clk,
    input  wire                   rst_n,

    // Instruction AHB master (to shared instruction bus)
    output wire                   i_HSEL,
    output wire [ADDR_BITS-1:0]   i_HADDR,
    output wire                   i_HWRITE,
    output wire [2:0]             i_HSIZE,
    output wire [1:0]             i_HTRANS,
    output wire [3:0]             i_HPROT,
    output wire [DATA_BITS-1:0]   i_HWDATA,
    input  wire [DATA_BITS-1:0]   i_HRDATA,
    input  wire                   i_HREADY,

    // Data AHB master (to shared data bus / SDRAM)
    output wire                   d_HSEL,
    output wire [ADDR_BITS-1:0]   d_HADDR,
    output wire                   d_HWRITE,
    output wire [2:0]             d_HSIZE,
    output wire [1:0]             d_HTRANS,
    output wire [3:0]             d_HPROT,
    output wire [DATA_BITS-1:0]   d_HWDATA,
    input  wire [DATA_BITS-1:0]   d_HRDATA,
    input  wire                   d_HREADY,

    // Interrupt signals (broadcast to all cores)
    input  wire [5:0]             hw_irq
);

    //-----------------------------------------------------------------------------------
    // Local nets: Per-core AHB signals (before I-cache)
    //-----------------------------------------------------------------------------------

    // Instruction ports (cores → I-caches)
    wire                   w_cpu_i_HSEL  [NUM_CORES-1:0];
    wire [ADDR_BITS-1:0]   w_cpu_i_HADDR [NUM_CORES-1:0];
    wire                   w_cpu_i_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_cpu_i_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_cpu_i_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_cpu_i_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_i_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_i_HRDATA[NUM_CORES-1:0];
    wire                   w_cpu_i_HREADY[NUM_CORES-1:0];

    // Data ports (cores → arbiter)
    wire                   w_cpu_d_HSEL  [NUM_CORES-1:0];
    wire [ADDR_BITS-1:0]   w_cpu_d_HADDR [NUM_CORES-1:0];
    wire                   w_cpu_d_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_cpu_d_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_cpu_d_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_cpu_d_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_d_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_cpu_d_HRDATA[NUM_CORES-1:0];
    wire                   w_cpu_d_HREADY[NUM_CORES-1:0];

    // I-cache outputs (to instruction arbiter)
    wire [ADDR_BITS-1:0]   w_ic_HADDR [NUM_CORES-1:0];
    wire                   w_ic_HWRITE[NUM_CORES-1:0];
    wire [2:0]             w_ic_HSIZE [NUM_CORES-1:0];
    wire [1:0]             w_ic_HTRANS[NUM_CORES-1:0];
    wire [3:0]             w_ic_HPROT [NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_ic_HWDATA[NUM_CORES-1:0];
    wire [DATA_BITS-1:0]   w_ic_HRDATA[NUM_CORES-1:0];
    wire                   w_ic_HREADY[NUM_CORES-1:0];

    //-----------------------------------------------------------------------------------
    // CPU Core Instantiation Loop
    //-----------------------------------------------------------------------------------

    genvar core_id;
    
    generate
        for (core_id = 0; core_id < NUM_CORES; core_id++) begin : CPU_CORES

            // Instantiate mips32_1 core
            mips32_1 #(
                .A(ADDR_BITS),
                .D(DATA_BITS),
                .CORE_ID(core_id)
            ) u_cpu (
                .i_clk          (clk),
                .i_rst_n         (rst_n),
                .ll_invalidate  (d_HSEL && d_HWRITE && d_HTRANS[1] && d_HREADY),
                
                // Instruction port (to I-cache)
                .i_HSEL         (w_cpu_i_HSEL[core_id]),
                .i_HWRITE       (w_cpu_i_HWRITE[core_id]),
                .i_HTRANS       (w_cpu_i_HTRANS[core_id]),
                .i_HSIZE        (w_cpu_i_HSIZE[core_id]),
                .i_HPROT        (w_cpu_i_HPROT[core_id]),
                .i_HADDR        (w_cpu_i_HADDR[core_id]),
                .i_HWDATA       (w_cpu_i_HWDATA[core_id]),
                .i_HRDATA       (w_cpu_i_HRDATA[core_id]),
                .i_HREADY       (w_cpu_i_HREADY[core_id]),
                
                // Data port (to arbiter/bus)
                .d_HSEL         (w_cpu_d_HSEL[core_id]),
                .d_HWRITE       (w_cpu_d_HWRITE[core_id]),
                .d_HTRANS       (w_cpu_d_HTRANS[core_id]),
                .d_HSIZE        (w_cpu_d_HSIZE[core_id]),
                .d_HPROT        (w_cpu_d_HPROT[core_id]),
                .d_HADDR        (w_cpu_d_HADDR[core_id]),
                .d_HWDATA       (w_cpu_d_HWDATA[core_id]),
                .d_HRDATA       (w_cpu_d_HRDATA[core_id]),
                .d_HREADY       (w_cpu_d_HREADY[core_id]),
                
                // Interrupts
                .hw_irq         (hw_irq[5:0])
            );

            // Private 4KB I-cache per core
            icache_4kb #(
                .ADDR_BITS(ADDR_BITS),
                .DATA_BITS(DATA_BITS),
                .LINE_BYTES(16),
                .NUM_LINES(256)
            ) u_icache (
                .clk            (clk),
                .rst_n           (rst_n),
                .i_invalidate   (1'b0),
                
                // From CPU
                .i_HADDR        (w_cpu_i_HADDR[core_id]),
                .i_HWRITE       (w_cpu_i_HWRITE[core_id]),
                .i_HSIZE        (w_cpu_i_HSIZE[core_id]),
                .i_HTRANS       (w_cpu_i_HTRANS[core_id]),
                .i_HPROT        (w_cpu_i_HPROT[core_id]),
                .i_HWDATA       (w_cpu_i_HWDATA[core_id]),
                .i_HRDATA       (w_cpu_i_HRDATA[core_id]),
                .i_HREADY       (w_cpu_i_HREADY[core_id]),
                
                // To instruction arbiter
                .o_HADDR        (w_ic_HADDR[core_id]),
                .o_HWRITE       (w_ic_HWRITE[core_id]),
                .o_HSIZE        (w_ic_HSIZE[core_id]),
                .o_HTRANS       (w_ic_HTRANS[core_id]),
                .o_HPROT        (w_ic_HPROT[core_id]),
                .o_HWDATA       (w_ic_HWDATA[core_id]),
                .o_HRDATA       (w_ic_HRDATA[core_id]),
                .o_HREADY       (w_ic_HREADY[core_id])
            );

        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Instruction Bus Arbiter (4 I-caches → 1 instruction port)
    //-----------------------------------------------------------------------------------

    ahb_4_to_1_arbiter #(
        .ADDR_BITS(ADDR_BITS),
        .DATA_BITS(DATA_BITS)
    ) u_i_arbiter (
        .clk        (clk),
        .rst_n       (rst_n),
        
        // Slave port (to external instruction bus)
        .s_HSEL     (i_HSEL),
        .s_HADDR    (i_HADDR),
        .s_HWRITE   (i_HWRITE),
        .s_HSIZE    (i_HSIZE),
        .s_HTRANS   (i_HTRANS),
        .s_HPROT    (i_HPROT),
        .s_HWDATA   (i_HWDATA),
        .s_HRDATA   (i_HRDATA),
        .s_HREADY   (i_HREADY),
        
        // Master ports (from cores 0-3)
        .m0_HADDR   (w_ic_HADDR[0]),
        .m0_HWRITE  (w_ic_HWRITE[0]),
        .m0_HSIZE   (w_ic_HSIZE[0]),
        .m0_HTRANS  (w_ic_HTRANS[0]),
        .m0_HPROT   (w_ic_HPROT[0]),
        .m0_HWDATA  (w_ic_HWDATA[0]),
        .m0_HRDATA  (w_ic_HRDATA[0]),
        .m0_HREADY  (w_ic_HREADY[0]),
        
        .m1_HADDR   (w_ic_HADDR[1]),
        .m1_HWRITE  (w_ic_HWRITE[1]),
        .m1_HSIZE   (w_ic_HSIZE[1]),
        .m1_HTRANS  (w_ic_HTRANS[1]),
        .m1_HPROT   (w_ic_HPROT[1]),
        .m1_HWDATA  (w_ic_HWDATA[1]),
        .m1_HRDATA  (w_ic_HRDATA[1]),
        .m1_HREADY  (w_ic_HREADY[1]),
        
        .m2_HADDR   (w_ic_HADDR[2]),
        .m2_HWRITE  (w_ic_HWRITE[2]),
        .m2_HSIZE   (w_ic_HSIZE[2]),
        .m2_HTRANS  (w_ic_HTRANS[2]),
        .m2_HPROT   (w_ic_HPROT[2]),
        .m2_HWDATA  (w_ic_HWDATA[2]),
        .m2_HRDATA  (w_ic_HRDATA[2]),
        .m2_HREADY  (w_ic_HREADY[2]),
        
        .m3_HADDR   (w_ic_HADDR[3]),
        .m3_HWRITE  (w_ic_HWRITE[3]),
        .m3_HSIZE   (w_ic_HSIZE[3]),
        .m3_HTRANS  (w_ic_HTRANS[3]),
        .m3_HPROT   (w_ic_HPROT[3]),
        .m3_HWDATA  (w_ic_HWDATA[3]),
        .m3_HRDATA  (w_ic_HRDATA[3]),
        .m3_HREADY  (w_ic_HREADY[3])
    );

    //-----------------------------------------------------------------------------------
    // Data Bus Arbiter (4 cores → 1 data port)
    //-----------------------------------------------------------------------------------

    ahb_4_to_1_arbiter #(
        .ADDR_BITS(ADDR_BITS),
        .DATA_BITS(DATA_BITS)
    ) u_d_arbiter (
        .clk        (clk),
        .rst_n       (rst_n),
        
        // Slave port (to external data bus)
        .s_HSEL     (d_HSEL),
        .s_HADDR    (d_HADDR),
        .s_HWRITE   (d_HWRITE),
        .s_HSIZE    (d_HSIZE),
        .s_HTRANS   (d_HTRANS),
        .s_HPROT    (d_HPROT),
        .s_HWDATA   (d_HWDATA),
        .s_HRDATA   (d_HRDATA),
        .s_HREADY   (d_HREADY),
        
        // Master ports (from cores 0-3)
        .m0_HADDR   (w_cpu_d_HADDR[0]),
        .m0_HWRITE  (w_cpu_d_HWRITE[0]),
        .m0_HSIZE   (w_cpu_d_HSIZE[0]),
        .m0_HTRANS  (w_cpu_d_HTRANS[0]),
        .m0_HPROT   (w_cpu_d_HPROT[0]),
        .m0_HWDATA  (w_cpu_d_HWDATA[0]),
        .m0_HRDATA  (w_cpu_d_HRDATA[0]),
        .m0_HREADY  (w_cpu_d_HREADY[0]),
        
        .m1_HADDR   (w_cpu_d_HADDR[1]),
        .m1_HWRITE  (w_cpu_d_HWRITE[1]),
        .m1_HSIZE   (w_cpu_d_HSIZE[1]),
        .m1_HTRANS  (w_cpu_d_HTRANS[1]),
        .m1_HPROT   (w_cpu_d_HPROT[1]),
        .m1_HWDATA  (w_cpu_d_HWDATA[1]),
        .m1_HRDATA  (w_cpu_d_HRDATA[1]),
        .m1_HREADY  (w_cpu_d_HREADY[1]),
        
        .m2_HADDR   (w_cpu_d_HADDR[2]),
        .m2_HWRITE  (w_cpu_d_HWRITE[2]),
        .m2_HSIZE   (w_cpu_d_HSIZE[2]),
        .m2_HTRANS  (w_cpu_d_HTRANS[2]),
        .m2_HPROT   (w_cpu_d_HPROT[2]),
        .m2_HWDATA  (w_cpu_d_HWDATA[2]),
        .m2_HRDATA  (w_cpu_d_HRDATA[2]),
        .m2_HREADY  (w_cpu_d_HREADY[2]),
        
        .m3_HADDR   (w_cpu_d_HADDR[3]),
        .m3_HWRITE  (w_cpu_d_HWRITE[3]),
        .m3_HSIZE   (w_cpu_d_HSIZE[3]),
        .m3_HTRANS  (w_cpu_d_HTRANS[3]),
        .m3_HPROT   (w_cpu_d_HPROT[3]),
        .m3_HWDATA  (w_cpu_d_HWDATA[3]),
        .m3_HRDATA  (w_cpu_d_HRDATA[3]),
        .m3_HREADY  (w_cpu_d_HREADY[3])
    );

endmodule : mips32_1x4
`default_nettype wire
