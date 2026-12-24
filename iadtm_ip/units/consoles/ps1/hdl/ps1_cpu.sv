//---------------------------------------------------------------------------------------
// File Name: ps1_cpu.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 CPU
//      MIPS R3000A-compatible 32-bit RISC core (LSI CoreWare CW33300),
//      5-stage pipeline, 32 general-purpose registers (R0 hardwired to
//      zero) plus HI/LO multiply-divide registers. MIPS I ISA, with COP0
//      (system control) and COP2 (GTE, see ps1_cpu_coprocessor_2.sv).
//      The CW33300 has no data cache; the 1 KB normally reserved for one is
//      mapped at a fixed address as scratchpad (fast SRAM) instead. The
//      scratchpad and the 4 KB instruction cache are both private to this
//      module and are not exposed on the external system bus.
//
//      The core is the repository's mips32_1 in its R3000A mode (FEAT-051): MIPS I only,
//      the R3000 COP0 with RFE, the load delay slot (MFC0 and MFC2/CFC2 included), cache
//      isolation, no TLB (TLB_ENABLE = 1 adds the R3000's TLB for the cpu_trace_tlb bench
//      only), no FPU (COP1 raises Coprocessor Unusable; FPU_ENABLE = 1 adds
//      the core's R3010 FPA for the cpu_trace_fpa bench only), PRId 2, and the CP2
//      port to the GTE (SR.CU2 set). This module adds what the CW33300 has around it:
//        * the instruction cache (ICACHE_KB, 4 on the PS1: 256 lines of four words, physical
//          tags above the index),
//          answering the core's line port for fetches through kuseg and kseg0 while
//          cache-control bit 11 is set, and filled by the core's line refills;
//        * the cache-control register at 0xFFFE0130 (bit 11 cache on, bit 2 tag test:
//          with SR.IsC set, a store invalidates the line its address selects);
//        * the 1 KB scratchpad at physical 0x1F800000;
//        * the bridge from the core's two AHB-Lite masters (fetch and data) to the PS1's
//          one-word, acknowledged system bus, data side first. The data master's write
//          strobes (WRITE_STROBES) become the byte enables, so SWL/SWR are one bus store
//          as on the R3000A. A store is posted: the core goes on while the bus takes it,
//          and later accesses wait their turn. A read starts in its address phase. While
//          the core refills a cache line, the rest of the line is read ahead: two words an
//          access from a memory that gives both (i_bus_pair), else one;
//        * a data cache the PS1 does not have (DCACHE, DCACHE_KB): for main RAM only, kept
//          true by the DMA's writes (i_snoop_*), so that programs cannot see it.
//      A board whose main RAM is slow may make both caches bigger (4 to 32 KB, powers of
//      two). An isolated invalidate then clears every line whose index has the same low
//      eight bits, so the BIOS's flush of 4 KB still empties the whole cache. A program
//      that writes code without flushing the cache could see the old code for longer
//      than on a PS1.
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//---------------------------------------------------------------------------------------
`default_nettype none
// mips32_1's POSTED_STORES, for builds that do not set the parameter (the benches)
`ifndef PS1_POSTED_STORES
`define PS1_POSTED_STORES 0
`endif
// mips32_1's LOAD_SLOT, likewise
`ifndef PS1_LOAD_SLOT
`define PS1_LOAD_SLOT 0
`endif
module ps1_cpu
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter bit FPU_ENABLE = 1'b0,    // 1: the R3010 FPA (a test build; the PS1 has none)
    parameter bit TLB_ENABLE = 1'b0,    // 1: the R3000's TLB (a test build; the PS1 has none)
    parameter int POSTED_STORES = `PS1_POSTED_STORES,    // mips32_1's: stores that do not hold the pipeline (1; 2 needs overlapped transfers)
    parameter bit LOAD_SLOT  = `PS1_LOAD_SLOT,          // mips32_1's: GPR loads that do not hold the pipeline
    parameter bit DCACHE     = 1'b1,    // 1: the main RAM data cache (the PS1 has none)
    parameter int DCACHE_KB  = 4,       // its size: 4, 8, 16 or 32 KB
    parameter int ICACHE_KB  = 4        // the instruction cache: 4 KB on the PS1; 8, 16, 32
)  (//----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // CPU clock (33.8688 MHz)
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // System bus (master)              // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [31:0] o_bus_adr,      // Physical address
    output logic [31:0] o_bus_wdat,     // Write data
    input  wire  [31:0] i_bus_rdat,     // Read data
    output logic [ 3:0] o_bus_byte_en,  // Byte-lane enables
    output logic        o_bus_we,       // Write enable
    output logic        o_bus_re,       // Read enable
    input  wire  [31:0] i_bus_rdat_hi,  // The upper word of the doubleword read ...
    input  wire         i_bus_pair,     // ... which this memory gives, with i_bus_ack
    input  wire         i_bus_ack,      // Access-complete strobe
    input  wire         i_snoop_we,     // The DMA writes main RAM ...
    input  wire  [20:0] i_snoop_adr,    // ... at this byte address
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_irq,          // Aggregate external interrupt request
    //----------------------------------//-----------------------------------------------
    // COP2 (GTE) interface             // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [ 4:0] o_cop2_reg_adr, // Register index (0-31)
    output logic        o_cop2_cn,      // 0 = data register file, 1 = control register file
    output logic        o_cop2_wr,      // Register write strobe
    output logic        o_cop2_rd,      // Register read strobe
    output logic [31:0] o_cop2_wdat,    // Write data
    input  wire  [31:0] i_cop2_rdat,    // Read data
    output logic [24:0] o_cop2_cmd,     // GTE command opcode field
    output logic        o_cop2_cmd_valid, // Command issue strobe
    input  wire         i_cop2_busy,    // GTE executing a command
    //----------------------------------//-----------------------------------------------
    // Performance counters (FEAT-087)  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_bus_fetch     // The bus access is an instruction fetch
);

    localparam logic [31:0] SCRATCHPAD_BASE = 32'h1F80_0000;   // 1 KB data scratchpad
    localparam logic [31:0] CACHE_CONTROL   = 32'hFFFE_0130;   // kseg2, untranslated

    //-----------------------------------------------------------------------------------
    // Core
    //-----------------------------------------------------------------------------------
    // Fetch master
    logic        w_i_hsel;
    logic [ 1:0] w_i_htrans;
    logic [ 2:0] w_i_hsize;
    logic [ 3:0] w_i_hprot;
    logic [31:0] w_i_haddr;
    logic [31:0] w_i_hrdata;
    logic        w_i_hready;
    // Data master
    logic        w_d_hsel;
    logic        w_d_hwrite;
    logic [ 1:0] w_d_htrans;
    logic [ 2:0] w_d_hsize;
    logic [ 3:0] w_d_hprot;
    logic [31:0] w_d_haddr;
    logic [31:0] w_d_hwdata;
    logic [ 3:0] w_d_hwstrb;
    logic [31:0] w_d_hrdata;
    logic        w_d_hready;
    // Line port (the instruction cache)
    logic         w_iline_req;
    logic [31:0]  w_iline_addr;
    logic         w_iline_cacheable;
    logic         r_iline_hit;
    logic [127:0] r_iline_data;
    // Cache isolation
    logic         w_isc_store;
    logic         w_store_pending;      // A posted store is still in the core: no fetch may pass it
    logic [31:0]  w_isc_addr;

    mips32_1 #(
        .FPU_ENABLE          ( FPU_ENABLE             ),
        .COP2_ENABLE         ( 1'b1                   ),
        .LINE_PORT           ( 1'b1                   ),
        .R3000A              ( 1'b1                   ),
        .R3000A_PRID         ( 32'h0000_0002          ),
        .TLB_ENABLE          ( TLB_ENABLE             ),
        .WRITE_STROBES       ( 1'b1                   ),
        .POSTED_STORES       ( POSTED_STORES          ),
        .LOAD_SLOT           ( LOAD_SLOT              )
    ) u_cpu (
        .i_clk               ( i_clk                  ),
        .i_rst_n             ( i_rst_n                ),
        .ll_invalidate       ( 1'b0                   ),
        .i_HSEL              ( w_i_hsel               ),
        .i_HWRITE            (                        ),
        .i_HTRANS            ( w_i_htrans             ),
        .i_HSIZE             ( w_i_hsize              ),
        .i_HPROT             ( w_i_hprot              ),
        .i_HADDR             ( w_i_haddr              ),
        .i_HWDATA            (                        ),
        .i_HRDATA            ( w_i_hrdata             ),
        .i_HREADY            ( w_i_hready             ), .i_HRESP(1'b0),
        .d_HSEL              ( w_d_hsel               ),
        .d_HWRITE            ( w_d_hwrite             ),
        .d_HTRANS            ( w_d_htrans             ),
        .d_HSIZE             ( w_d_hsize              ),
        .d_HPROT             ( w_d_hprot              ),
        .d_HADDR             ( w_d_haddr              ),
        .d_HWDATA            ( w_d_hwdata             ),
        .d_HWSTRB            ( w_d_hwstrb             ),
        .d_HRDATA            ( w_d_hrdata             ),
        .d_HREADY            ( w_d_hready             ), .d_HRESP(1'b0),
        .hw_irq              ( {5'b00000, i_irq}      ), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .nmi                 ( 1'b0                   ), // R3000A mode: no NMI
        .dint                ( 1'b0                   ), // R3000A mode: no EJTAG
        .soft_reset          ( 1'b0                   ), // R3000A mode: no soft reset
        .eic_ss              ( 4'd0                   ), // R3000A mode: no interrupt controller
        .eic_local           (                        ),
        .eic_ack             (                        ),
        .perf_ext            ( 4'd0                   ),
        .o_icache_invalidate (                        ),
        .o_dcache_invalidate (                        ),
        .o_iline_req         ( w_iline_req            ),
        .o_iline_addr        ( w_iline_addr           ),
        .o_iline_cacheable   ( w_iline_cacheable      ),
        .i_iline_hit         ( r_iline_hit            ),
        .i_iline_data        ( r_iline_data           ),
        .o_cop2_reg_adr      ( o_cop2_reg_adr         ),
        .o_cop2_cn           ( o_cop2_cn              ),
        .o_cop2_wr           ( o_cop2_wr              ),
        .o_cop2_rd           ( o_cop2_rd              ),
        .o_cop2_wdat         ( o_cop2_wdat            ),
        .i_cop2_rdat         ( i_cop2_rdat            ),
        .o_cop2_cmd          ( o_cop2_cmd             ),
        .o_cop2_cmd_valid    ( o_cop2_cmd_valid       ),
        .i_cop2_busy         ( i_cop2_busy            ),
        .i_cop2_cond         ( 8'd0                   ),
        .o_store_pending     ( w_store_pending        ),
        .o_isc_store         ( w_isc_store            ),
        .o_isc_addr          ( w_isc_addr             ),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    //-----------------------------------------------------------------------------------
    // AHB-Lite completers, one per core master
    //-----------------------------------------------------------------------------------
    // Neither master overlaps transfers (each beat's data phase ends before the next
    // address phase), so each port is idle (HREADY high) or holds one transfer until the
    // bus engine answers it: a registered response raises HREADY for one cycle.
    logic        r_i_busy, r_i_issued, r_i_resp;
    logic [31:0] r_i_adr;
    logic        r_i_cacheable;
    logic [31:0] r_i_rdat;
    logic        r_d_busy, r_d_issued;
    logic [31:0] r_d_adr;
    logic        r_d_we;
    logic [ 2:0] r_d_size;

    localparam logic [1:0] S_IDLE     = 2'd0;
    localparam logic [1:0] S_ISSUE    = 2'd1;
    localparam logic [1:0] S_WAIT_ACK = 2'd2;

    logic [ 1:0] r_bus_state;
    logic        r_bus_we;
    logic        r_bus_is_d;            // The access in progress is the data port's
    logic        r_internal;
    logic [31:0] r_cache_control;
    // Read-ahead in a cache line: while the core takes one word of a line, the bus engine
    // reads what comes next into a buffer of one doubleword. An access to a doubleword's lower
    // word also brings its upper word if the memory gives it (i_bus_pair).
    logic        r_pf_want;             // Read the word at r_pf_adr when the bus is free
    logic        r_pf_busy;             // The access in progress is the read-ahead's
    logic        r_pf_claim;            // ... and the core is waiting for it
    logic [31:0] r_pf_adr;              // The read-ahead's word
    logic [ 1:0] r_pb_v;                // The buffer holds its lower, its upper word
    logic [31:3] r_pb_adr;              // ... of this doubleword
    logic [31:0] r_pb_dat [0:1];
    wire         w_i_start  = !r_i_busy && w_i_hsel && w_i_htrans[1];
    wire         w_pf_match = w_i_hprot[3] && (w_i_haddr[31:2] == r_pf_adr[31:2]);
    wire         w_pf_hit   = w_i_start && w_i_hprot[3] && (w_i_haddr[31:3] == r_pb_adr) &&
                              r_pb_v[w_i_haddr[2]] && !w_store_pending;
    // After a hit: the line's next word is neither in the buffer nor on its way
    wire         w_pf_more  = (w_i_haddr[3:2] != 2'd3) && !r_pf_busy &&
                              (w_i_haddr[2] || !r_pb_v[1]);
    wire         w_pf_join  = w_i_start && w_pf_match && r_pf_busy && !w_store_pending;
    assign w_i_hready = !r_i_busy || r_i_resp;
    assign w_i_hrdata = r_i_rdat;
    // The first cycle of a data phase: the memories below were read in the address phase
    logic        r_d_first;
    logic        r_d_spad;              // The transfer is the scratchpad's
    logic        r_d_ram;               // ... or main RAM's
    logic [31:0] r_spad_rdat;
    logic [31:0] r_dc_rdat;
    wire         w_dc_match;            // The data cache holds the word addressed
    wire         w_dc_hit = DCACHE && r_d_first && r_d_ram && !r_d_we && w_dc_match;
    // A store is handed to the bus engine and the core goes on (posted); a scratchpad access
    // and a data cache hit take one cycle; other reads end with the bus's acknowledge
    wire         w_d_post = r_d_busy && !r_d_spad && !r_d_issued && r_d_we &&
                            (r_bus_state == S_IDLE) && !i_snoop_we;
    wire         w_d_read = (r_bus_state == S_WAIT_ACK) && r_bus_is_d && !r_bus_we &&
                            (r_internal || i_bus_ack);
    wire         w_d_done = w_d_post || w_d_read || w_dc_hit || (r_d_busy && r_d_spad);
    assign w_d_hready = !r_d_busy || w_d_done;
    assign w_d_hrdata = r_d_spad ? r_spad_rdat : w_dc_hit ? r_dc_rdat :
                        r_internal ? r_cache_control : i_bus_rdat;

    function automatic logic [3:0] lanes(input logic [2:0] size, input logic [1:0] adr);
        case (size)
            3'b000:  return 4'b0001 << adr;
            3'b001:  return adr[1] ? 4'b1100 : 4'b0011;
            default: return 4'b1111;
        endcase
    endfunction

    // The PS1 reaches the scratchpad only through kuseg and kseg0; a kseg1 access goes to
    // the bus, but the core hands over physical addresses (kuseg, kseg0 and kseg1 masked
    // to 29 bits), which cannot tell kseg1 apart, so here it reaches the scratchpad too.
    function automatic logic is_scratchpad(input logic [31:0] adr);
        return adr[31:10] == SCRATCHPAD_BASE[31:10];
    endfunction

    function automatic logic is_ram(input logic [31:0] adr);
        return adr[31:23] == 9'd0;      // 2 MB, mirrored four times
    endfunction

    function automatic logic is_internal(input logic [31:0] adr);
        return {adr[31:2], 2'b00} == CACHE_CONTROL;
    endfunction

    //-----------------------------------------------------------------------------------
    // Bus engine: one access at a time, the data side first
    //-----------------------------------------------------------------------------------
    logic [31:0] r_bus_adr;
    logic [31:0] r_bus_wdat;
    logic [ 3:0] r_bus_byte_en;
    logic        r_bus_re;
    // The access brings a line's lower word and, beside it, its upper word
    wire         w_pair       = i_bus_pair && !r_bus_adr[2] && (r_pf_busy || r_i_cacheable);
    // A store may be to a word read ahead: the buffer is dropped
    wire         w_pb_drop    = w_store_pending || (r_d_busy && r_d_we) || (w_d_start && w_d_hwrite);
    wire         w_d_start    = !r_d_busy && w_d_hsel && w_d_htrans[1];
    wire         w_d_want     = r_d_busy && !r_d_issued && !r_d_spad && !w_dc_hit &&
                                !(r_d_we && i_snoop_we);
    wire         w_cancel     = (r_bus_state == S_ISSUE) && r_bus_is_d && !r_bus_we && w_dc_hit;
    wire         w_i_want     = r_i_busy && !r_i_issued;
    wire         w_bus_active = (r_bus_state == S_ISSUE) || (r_bus_state == S_WAIT_ACK);
    wire         w_ctrl_write = (r_bus_state == S_ISSUE) && r_internal && r_bus_we;
    wire [31:0]  w_lane_mask  = {{8{r_bus_byte_en[3]}}, {8{r_bus_byte_en[2]}},
                                 {8{r_bus_byte_en[1]}}, {8{r_bus_byte_en[0]}}};
    wire         w_done       = (r_bus_state == S_WAIT_ACK) && (i_bus_ack || r_internal);

    assign o_bus_adr     = r_bus_adr;
    assign o_bus_wdat    = r_bus_wdat;
    assign o_bus_byte_en = r_bus_byte_en;
    assign o_bus_we      = r_bus_we && !r_internal && w_bus_active;
    assign o_bus_re      = r_bus_re && !r_internal && w_bus_active && !w_cancel;
    assign o_bus_fetch   = !r_bus_is_d;

    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_i_busy        <= 1'b0;
            r_i_issued      <= 1'b0;
            r_i_resp        <= 1'b0;
            r_i_adr         <= 32'd0;
            r_i_cacheable   <= 1'b0;
            r_i_rdat        <= 32'd0;
            r_pf_want       <= 1'b0;
            r_pf_busy       <= 1'b0;
            r_pf_claim      <= 1'b0;
            r_pf_adr        <= 32'd0;
            r_pb_v          <= 2'b00;
            r_pb_adr        <= 29'd0;
            r_pb_dat[0]     <= 32'd0;
            r_pb_dat[1]     <= 32'd0;
            r_d_busy        <= 1'b0;
            r_d_issued      <= 1'b0;
            r_d_first       <= 1'b0;
            r_d_spad        <= 1'b0;
            r_d_ram         <= 1'b0;
            r_d_adr         <= 32'd0;
            r_d_we          <= 1'b0;
            r_d_size        <= 3'd0;
            r_bus_state     <= S_IDLE;
            r_bus_adr       <= 32'd0;
            r_bus_wdat      <= 32'd0;
            r_bus_byte_en   <= 4'd0;
            r_bus_we        <= 1'b0;
            r_bus_re        <= 1'b0;
            r_bus_is_d      <= 1'b0;
            r_internal      <= 1'b0;
            r_cache_control <= 32'd0;
        end else begin
            r_i_resp <= 1'b0;
            r_d_first <= w_d_start;
            if (r_bus_state == S_IDLE) r_pf_want <= 1'b0;       // now or not at all

            // Address phases
            if (w_i_start) begin
                r_i_busy      <= 1'b1;
                r_i_issued    <= w_pf_hit || w_pf_join;
                r_pf_claim    <= w_pf_join;
                if (w_pf_hit) begin
                    r_i_resp  <= 1'b1;
                    r_i_rdat  <= r_pb_dat[w_i_haddr[2]];
                    r_pb_v[w_i_haddr[2]] <= 1'b0;
                    if (w_pf_more) begin
                        r_pf_want <= 1'b1;
                        r_pf_adr  <= {w_i_haddr[31:4], w_i_haddr[3:2] + 2'd1, 2'b00};
                    end
                end else begin
                    r_pb_v    <= 2'b00;
                end
                r_i_adr       <= w_i_haddr;
                r_i_cacheable <= w_i_hprot[3];
            end else if (r_i_resp) begin
                r_i_busy      <= 1'b0;
            end
            if (w_d_start) begin
                r_d_busy   <= 1'b1;
                r_d_issued <= 1'b0;
                r_d_adr    <= w_d_haddr;
                r_d_we     <= w_d_hwrite;
                r_d_size   <= w_d_hsize;
                r_d_spad   <= is_scratchpad(w_d_haddr);
                r_d_ram    <= is_ram(w_d_haddr);
            end else if (w_d_done) begin
                r_d_busy   <= 1'b0;
            end

            case (r_bus_state)
                S_IDLE: begin
                    if (w_d_want) begin
                        r_d_issued    <= 1'b1;
                        r_bus_is_d    <= 1'b1;
                        r_bus_adr     <= {r_d_adr[31:2], 2'b00};
                        r_bus_wdat    <= w_d_hwdata;          // data phase: HWDATA is valid
                        r_bus_byte_en <= r_d_we ? w_d_hwstrb : lanes(r_d_size, r_d_adr[1:0]);
                        r_bus_we      <= r_d_we;
                        r_bus_re      <= !r_d_we;
                        r_internal    <= is_internal(r_d_adr);
                        r_bus_state   <= S_ISSUE;
                    end else if (w_d_start && !w_d_hwrite && !is_scratchpad(w_d_haddr)) begin
                        // a read's address phase: start at once (a cache hit cancels it)
                        r_d_issued    <= 1'b1;
                        r_bus_is_d    <= 1'b1;
                        r_bus_adr     <= {w_d_haddr[31:2], 2'b00};
                        r_bus_byte_en <= lanes(w_d_hsize, w_d_haddr[1:0]);
                        r_bus_we      <= 1'b0;
                        r_bus_re      <= 1'b1;
                        r_internal    <= is_internal(w_d_haddr);
                        r_bus_state   <= S_ISSUE;
                    end else if (w_i_start && !w_pf_hit && !w_store_pending) begin
                        r_i_issued    <= 1'b1;
                        r_bus_is_d    <= 1'b0;
                        r_bus_adr     <= {w_i_haddr[31:2], 2'b00};
                        r_bus_byte_en <= 4'b1111;
                        r_bus_we      <= 1'b0;
                        r_bus_re      <= 1'b1;
                        r_internal    <= 1'b0;
                        r_bus_state   <= S_ISSUE;
                    end else if (w_i_want && !w_store_pending) begin
                        r_i_issued    <= 1'b1;
                        r_bus_is_d    <= 1'b0;
                        r_bus_adr     <= {r_i_adr[31:2], 2'b00};
                        r_bus_byte_en <= 4'b1111;
                        r_bus_we      <= 1'b0;
                        r_bus_re      <= 1'b1;
                        r_internal    <= 1'b0;
                        r_bus_state   <= S_ISSUE;
                    end else if (r_pf_want && !w_store_pending) begin
                        r_pf_busy     <= 1'b1;
                        r_bus_is_d    <= 1'b0;
                        r_bus_adr     <= r_pf_adr;
                        r_bus_byte_en <= 4'b1111;
                        r_bus_we      <= 1'b0;
                        r_bus_re      <= 1'b1;
                        r_internal    <= 1'b0;
                        r_bus_state   <= S_ISSUE;
                    end
                end
                S_ISSUE: begin
                    if (w_ctrl_write)
                        r_cache_control <= (r_cache_control & ~w_lane_mask) | (r_bus_wdat & w_lane_mask);
                    r_bus_state <= S_WAIT_ACK;
                    if (w_cancel) begin
                        r_bus_re    <= 1'b0;
                        r_bus_state <= S_IDLE;
                    end
                end
                S_WAIT_ACK: begin
                    if (w_done) begin
                        if (r_bus_is_d) begin
                            // w_d_read ends a read; a store was posted
                        end else if (r_pf_busy && !r_pf_claim && !w_pf_join) begin
                            r_pb_adr <= r_bus_adr[31:3];       // nobody asked for it yet
                            r_pb_dat[r_bus_adr[2]] <= i_bus_rdat;
                            if (w_pair) r_pb_dat[1] <= i_bus_rdat_hi;
                            r_pb_v   <= (w_i_start && !w_pf_hit) ? 2'b00 :
                                        {w_pair || r_bus_adr[2], !r_bus_adr[2]};
                        end else begin
                            r_i_rdat  <= i_bus_rdat;
                            r_i_resp  <= 1'b1;
                            r_pb_adr    <= r_bus_adr[31:3];
                            r_pb_dat[1] <= i_bus_rdat_hi;
                            r_pb_v      <= {w_pair, 1'b0};
                            r_pf_want <= (r_pf_busy || r_i_cacheable) && (r_bus_adr[3:2] != 2'd3) &&
                                         !(w_pair && r_bus_adr[3]);
                            r_pf_adr  <= {r_bus_adr[31:4], r_bus_adr[3:2] + (w_pair ? 2'd2 : 2'd1), 2'b00};
                        end
                        r_pf_busy   <= 1'b0;
                        r_pf_claim  <= 1'b0;
                        r_bus_we    <= 1'b0;
                        r_bus_re    <= 1'b0;
                        r_internal  <= 1'b0;
                        r_bus_state <= S_IDLE;
                    end
                end
                default: r_bus_state <= S_IDLE;
            endcase
            if (w_pb_drop) r_pb_v <= 2'b00;
        end
    end

    // Scratchpad: read in the address phase, written in the data phase (the core leaves a
    // cycle between one transfer's data phase and the next address phase). One byte-write
    // memory, unreset, so it is one block RAM.
    logic [31:0] r_spad [0:255];
    wire  [ 3:0] w_spad_we = (r_d_busy && r_d_spad && r_d_we) ? w_d_hwstrb : 4'h0;
    always_ff @(posedge i_clk) begin
        for (int k = 0; k < 4; k++)
            if (w_spad_we[k]) r_spad[r_d_adr[9:2]][8*k +: 8] <= w_d_hwdata[8*k +: 8];
        r_spad_rdat <= r_spad[w_d_haddr[9:2]];
    end

    //-----------------------------------------------------------------------------------
    // Data cache
    //-----------------------------------------------------------------------------------
    // The PS1 has none: this one makes up for a main RAM in DDR that is slower than the
    // PS1's. DCACHE_KB x 256 lines of one word (1024 at 4 KB), write through, for main RAM through any segment. A read
    // from the bus fills its line; a store updates the line it hits, and a whole word also
    // takes the line over. A DMA write clears the line at its index, whatever it holds, and
    // has the write port first: a store waits, and a fill in the same cycle is dropped.
    localparam int DL = $clog2(DCACHE_KB * 256);    // index bits (10 at 4 KB): address DL+1:2
    localparam int DT = 21 - (DL + 2);              // tag bits: address 20:DL+2
    logic [31:0]   r_dc_data [0:(1 << DL)-1];
    logic [DT:0]   r_dc_tag  [0:(1 << DL)-1];       // {valid, address bits 20:DL+2}
    logic [DT:0]   r_dc_tag_q;
    logic [DL:0]   r_dc_clear;          // After reset: the line being cleared; bit DL: done
    logic        r_dc_fill;
    logic [31:0] r_dc_fill_dat;

    assign w_dc_match = r_dc_clear[DL] && (r_dc_tag_q == {1'b1, r_d_adr[20:DL+2]});
    wire         w_dc_store    = w_d_post && r_d_ram && r_dc_clear[DL];
    wire         w_dc_take     = w_dc_store && (w_d_hwstrb == 4'hF);
    wire  [ 3:0] w_dc_we       = r_dc_fill ? {4{!i_snoop_we}} :
                                 (w_dc_take || (w_dc_store && w_dc_match)) ? w_d_hwstrb : 4'h0;
    wire         w_dc_tag_we   = !r_dc_clear[DL] || i_snoop_we || r_dc_fill || w_dc_take;
    wire [DL-1:0] w_dc_tag_adr = !r_dc_clear[DL] ? r_dc_clear[DL-1:0] :
                                 i_snoop_we ? i_snoop_adr[DL+1:2] : r_d_adr[DL+1:2];
    wire   [DT:0] w_dc_tag_dat = {r_dc_clear[DL] && !i_snoop_we, r_d_adr[20:DL+2]};
    wire  [31:0] w_dc_wdat     = r_dc_fill ? r_dc_fill_dat : w_d_hwdata;
    wire [DL-1:0] w_dc_read_adr = r_d_busy ? r_d_adr[DL+1:2] : w_d_haddr[DL+1:2];

    // A line written in the cycle it is read is read as written (fill, store or DMA clear):
    // a store whose address phase follows a fill at once (the core's load slot) compares
    // with the fill's tag, not the one before (which hit wrongly and wrote the store into
    // the line just filled for another address).
    // The choice is made after the read registers, which take the RAM's word as it is: a mux
    // in front of them keeps Vivado from using block RAM (rev 1.30's first build put the
    // 32 KB data cache in LUTs and did not fit).
    wire         w_dc_data_fwd = (r_d_adr[DL+1:2] == w_dc_read_adr);
    wire         w_dc_tag_fwd  = w_dc_tag_we && (w_dc_tag_adr == w_dc_read_adr);
    logic [31:0] r_dc_ram_q;
    logic [31:0] r_dc_fwd_dat;
    logic [ 3:0] r_dc_fwd_be;
    always_ff @(posedge i_clk) begin
        for (int k = 0; k < 4; k++)
            if (w_dc_we[k]) r_dc_data[r_d_adr[DL+1:2]][8*k +: 8] <= w_dc_wdat[8*k +: 8];
        r_dc_ram_q <= r_dc_data[w_dc_read_adr];
    end
    always_ff @(posedge i_clk) begin
        r_dc_fwd_be  <= w_dc_data_fwd ? w_dc_we : 4'h0;
        r_dc_fwd_dat <= w_dc_wdat;
    end
    always_comb
        for (int k = 0; k < 4; k++)
            r_dc_rdat[8*k +: 8] = r_dc_fwd_be[k] ? r_dc_fwd_dat[8*k +: 8] : r_dc_ram_q[8*k +: 8];

    logic [DT:0] r_dc_tag_ram_q;
    logic [DT:0] r_dc_tag_fwd_dat;
    logic        r_dc_tag_fwd_q;
    always_ff @(posedge i_clk) begin
        if (w_dc_tag_we) r_dc_tag[w_dc_tag_adr] <= w_dc_tag_dat;
        r_dc_tag_ram_q <= r_dc_tag[w_dc_read_adr];
    end
    always_ff @(posedge i_clk) begin
        r_dc_tag_fwd_q   <= w_dc_tag_fwd;
        r_dc_tag_fwd_dat <= w_dc_tag_dat;
    end
    assign r_dc_tag_q = r_dc_tag_fwd_q ? r_dc_tag_fwd_dat : r_dc_tag_ram_q;

    // The fill is written the cycle after the acknowledge, before the next address phase
    // can come; r_d_adr still holds its address
    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_dc_clear <= '0;
            r_dc_fill  <= 1'b0;
        end else begin
            if (!r_dc_clear[DL]) r_dc_clear <= r_dc_clear + 1'b1;
            r_dc_fill <= w_d_read && r_d_ram && r_dc_clear[DL] && !i_snoop_we;
        end
    end
    always_ff @(posedge i_clk) r_dc_fill_dat <= i_bus_rdat;

    //-----------------------------------------------------------------------------------
    // Instruction cache
    //-----------------------------------------------------------------------------------
    // The core asks for a whole line on its line port when a cacheable fetch misses its
    // line buffer; the answer comes the next cycle. A miss makes the core refill the line
    // over its fetch port, four words in order, and those words fill the cache line (its
    // tag at the first word, valid after the fourth) while bit 11 is set. An isolated store
    // with tag test (bit 2) set invalidates the line its address selects, including one
    // being filled. Isolated stores with bit 2 clear write the cache's data on the PS1;
    // nothing relies on that, so they are ignored here.
    // With ICACHE_KB above 4 the line index has IL bits: its low eight are the row a 4 KB
    // cache would use, the bits above (the alias) tell apart the lines an invalidate clears
    // together. The valid bits are in LUT RAM, a row of NA bits per row; two copies, one
    // written by fills (port F), one by invalidates (port I), the bit their exclusive OR,
    // so both can write in one cycle as the flip-flops they replace did. After reset the
    // rows are cleared, 256 cycles, before the cache answers.
    localparam int IL = $clog2(ICACHE_KB * 64);     // line index bits (8 at 4 KB)
    localparam int NA = 1 << (IL - 8);              // lines in a row
    localparam int IT = 32 - (IL + 4);              // tag bits: address 31:IL+4
    logic [IT-1:0] r_tag [0:(1 << IL)-1];
    logic [31:0]  r_ic_word0 [0:(1 << IL)-1];
    logic [31:0]  r_ic_word1 [0:(1 << IL)-1];
    logic [31:0]  r_ic_word2 [0:(1 << IL)-1];
    logic [31:0]  r_ic_word3 [0:(1 << IL)-1];
    logic [IT-1:0] r_lookup_tag;
    logic [IL-1:0] r_lookup_index;
    logic         r_lookup;
    logic         r_filling;
    logic         r_fill_poison;
    logic [IL-1:0] r_fill_index;
    logic [ 8:0]  r_vclr;               // After reset: the row being cleared; bit 8: done
    wire          w_vclr_done = r_vclr[8];

    wire          w_cache_on   = r_cache_control[11];
    wire [IL-1:0] w_look_index = w_iline_addr[IL+3:4];
    wire          w_fill_word  = r_i_resp && r_i_cacheable && w_cache_on && w_vclr_done;
    wire [IL-1:0] w_fill_index = r_i_adr[IL+3:4];
    wire [ 1:0]   w_fill_widx  = r_i_adr[3:2];
    wire          w_invalidate = w_isc_store && r_cache_control[2] && w_vclr_done;
    wire [ 7:0]   w_inv_row    = w_isc_addr[11:4];

    // Data and tag arrays: one write port, one registered read port each (block RAM)
    always_ff @(posedge i_clk) begin
        if (w_fill_word && (w_fill_widx == 2'd0)) r_tag[w_fill_index]      <= r_i_adr[31:IL+4];
        if (w_fill_word && (w_fill_widx == 2'd0)) r_ic_word0[w_fill_index] <= r_i_rdat;
        if (w_fill_word && (w_fill_widx == 2'd1)) r_ic_word1[w_fill_index] <= r_i_rdat;
        if (w_fill_word && (w_fill_widx == 2'd2)) r_ic_word2[w_fill_index] <= r_i_rdat;
        if (w_fill_word && (w_fill_widx == 2'd3)) r_ic_word3[w_fill_index] <= r_i_rdat;
        r_lookup_tag <= r_tag[w_look_index];
        r_iline_data <= {r_ic_word3[w_look_index], r_ic_word2[w_look_index],
                         r_ic_word1[w_look_index], r_ic_word0[w_look_index]};
    end

    // Valid bits. A fill's first word clears its line's bit, its last sets it (unless an
    // invalidate met the line meanwhile); an invalidate clears its row, and wins over a
    // fill of the same row in the same cycle.
    wire          w_fill_start = w_fill_word && (w_fill_widx == 2'd0);
    wire          w_fill_end   = w_fill_word && (w_fill_widx == 2'd3) && r_filling;
    wire          w_f_we       = w_fill_start || w_fill_end;
    wire [ 7:0]   w_f_row      = w_fill_index[7:0];
    wire          w_f_bit      = w_fill_end && !r_fill_poison && (r_fill_index == w_fill_index) &&
                                 !(w_invalidate && (w_inv_row == w_f_row));
    wire [ 7:0]   w_v_look_row = r_lookup_index[7:0];
    logic [NA-1:0] w_v_look, w_vf_at_i, w_vi_at_f, w_f_sel, w_i_we, w_fp_we;
    genvar ga;
    generate
        for (ga = 0; ga < NA; ga++) begin : g_valid
            logic r_vf [0:255];         // port F's copy
            logic r_vi [0:255];         // port I's copy
            if (NA == 1) begin : g_one
                assign w_f_sel[ga] = 1'b1;
            end else begin : g_sel
                assign w_f_sel[ga] = (w_fill_index[IL-1:8] == (IL-8)'(ga));
            end
            // the alias port F writes is left to it when both write its row
            assign w_fp_we[ga] = !w_vclr_done || (w_f_we && w_f_sel[ga]);
            assign w_i_we[ga]  = !w_vclr_done || (w_invalidate &&
                                 !(w_f_we && w_f_sel[ga] && (w_f_row == w_inv_row)));
            assign w_vf_at_i[ga] = r_vf[w_inv_row];
            assign w_vi_at_f[ga] = r_vi[w_f_row];
            assign w_v_look[ga]  = r_vf[w_v_look_row] ^ r_vi[w_v_look_row];
            always_ff @(posedge i_clk) begin
                if (w_fp_we[ga]) r_vf[w_vclr_done ? w_f_row : r_vclr[7:0]] <=
                                     w_vclr_done && (w_f_bit ^ w_vi_at_f[ga]);
                if (w_i_we[ga])  r_vi[w_vclr_done ? w_inv_row : r_vclr[7:0]] <=
                                     w_vclr_done && w_vf_at_i[ga];
            end
        end
    endgenerate
    wire          w_look_valid;
    generate
        if (NA == 1) begin : g_look_one
            assign w_look_valid = w_v_look[0];
        end else begin : g_look_sel
            assign w_look_valid = w_v_look[r_lookup_index[IL-1:8]];
        end
    endgenerate

    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_vclr         <= '0;
            r_lookup       <= 1'b0;
            r_lookup_index <= '0;
            r_filling      <= 1'b0;
            r_fill_poison  <= 1'b0;
            r_fill_index   <= '0;
        end else begin
            if (!w_vclr_done) r_vclr <= r_vclr + 9'd1;
            r_lookup       <= w_iline_req && w_iline_cacheable && w_cache_on && w_vclr_done;
            r_lookup_index <= w_look_index;
            if (w_fill_start) begin
                r_filling             <= 1'b1;
                r_fill_poison         <= 1'b0;
                r_fill_index          <= w_fill_index;
            end else if (w_fill_end) begin
                r_filling             <= 1'b0;
            end
            if (w_invalidate && r_filling && (r_fill_index[7:0] == w_inv_row)) r_fill_poison <= 1'b1;
        end
    end

    // The tag compare needs the registered tag, so the hit is worked out from the lookup
    // registered last cycle; an invalidation or a fill of that line since then misses.
    logic [IT-1:0] r_lookup_want;
    always_ff @(posedge i_clk) r_lookup_want <= w_iline_addr[31:IL+4];
    assign r_iline_hit = r_lookup && w_look_valid && (r_lookup_tag == r_lookup_want);

endmodule : ps1_cpu
`default_nettype wire
