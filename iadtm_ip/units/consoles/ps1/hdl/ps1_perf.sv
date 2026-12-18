//---------------------------------------------------------------------------------------
// File Name: ps1_perf.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Performance counters for a board build with its memories outside
//      (FEAT-087, step 1 of doc/PS1_FILM_SPEED_PLAN.md): where the clocks go while a film
//      plays. 32-bit counters, read through a 64-bit control and data pair such as the
//      Zynq's EMIO GPIO (xsdb mwr and mrd, no PS software):
//        * i_ctl (any clock; two flip-flops into i_clk): bits 7-0 pick a counter, bit 8
//          runs them. Its rise clears every counter and starts them; its fall stops them,
//          so they can be read at leisure. A window of 1 s at 33.854 MHz fits in 32 bits.
//        * o_dat: bits 31-0 the picked counter, 32 running, 47-40 the number of
//          counters, 63-56 the pick it answers (read until it matches what was written).
//      The counters (index: what it counts, in i_clk clocks unless a count):
//         0  clocks
//         1/2   main RAM or BIOS accesses (count / clocks) that are CPU fetches
//         3/4   CPU data reads          5/6   CPU data writes
//         7/8   DMA reads               9/10  DMA writes
//        11/12  of all those, BIOS reads
//        13  clocks a main RAM or BIOS access waited while a sound RAM transaction was in
//            flight
//        14  clocks a sound RAM transaction was in flight
//        15  clocks the DMA owned the bus; 16-22 the same for channels 0-6
//        23  clocks the CPU had an access waiting while the DMA owned the bus
//        24  clocks the CPU had an access on the bus (any slave, the DMA not owning it)
//        25  clocks the MDEC was busy
//        26  AXI read transactions (address handshakes), 27 AXI write transactions
//        28  main RAM or BIOS reads that hit ps1_ddr's read cache, 29 its line fills
//            (step 3; counted when the read is taken, so hits and fills add up to the
//            reads but for one at either end of the window)
//      VRAM in DDR (FEAT-091 step 4, ps1_vram_ddr; 0 on a build with VRAM on chip):
//        30  GPU VRAM reads taken (each a cache hit), 31 its line fills
//        32  clocks the GPU had a VRAM request it could not hand over (the wait)
//        33  scan-out lines late (i_vram_late_tgl, from the VGA clock, two flip-flops)
//        34  HP1 (VRAM) AXI read transactions, 35 write transactions
//      An access is counted when it is acknowledged; its clocks run from the first cycle
//      its request is seen to its acknowledgement, both included (so each access is at
//      least 2). The class is taken from the cycle of the acknowledgement and the
//      cycles before it, which do not change during an access.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_perf
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // PS1 clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // Control and readout              // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [63:0] i_ctl,          // [7:0] pick, [8] run (any clock domain)
    output logic [63:0] o_dat,          // {pick, 8'd0, count, 7'd0, running, counter}
    //----------------------------------//-----------------------------------------------
    // Events                           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_mem_req,      // A main RAM or BIOS access is on the port
    input  wire         i_mem_we,       // It is a write
    input  wire         i_mem_bios,     // It is the BIOS
    input  wire         i_mem_ack,      // It is acknowledged
    input  wire         i_dma_own,      // The DMA owns the bus
    input  wire  [ 2:0] i_dma_ch,       // The channel it runs
    input  wire         i_cpu_fetch,    // The CPU's bus access is a fetch
    input  wire         i_cpu_access,   // The CPU has an access on the bus
    input  wire         i_mdec_busy,    // MDEC status bit 29
    input  wire         i_spu_axi,      // A sound RAM AXI transaction is in flight
    input  wire         i_axi_ar,       // An AXI read address handshake
    input  wire         i_axi_aw,       // An AXI write address handshake
    input  wire         i_mc_hit,       // A read hits ps1_ddr's read cache
    input  wire         i_mc_fill,      // A read cache line fill starts
    input  wire         i_vram_hit,     // ps1_vram_ddr takes a GPU read
    input  wire         i_vram_fill,    // ps1_vram_ddr starts a line fill
    input  wire         i_vram_wait,    // The GPU's VRAM request is not taken
    input  wire         i_vram_late_tgl,// Toggles at each late scan-out line (any clock)
    input  wire         i_vram_ar,      // An HP1 read address handshake
    input  wire         i_vram_aw       // An HP1 write address handshake
);
    localparam int N = 36;

    (* ASYNC_REG = "TRUE" *) logic [8:0] r_ctl0, r_ctl1;
    logic        r_run, r_run_q;
    logic [31:0] r_cnt [0:N-1];
    logic [ 7:0] r_pick;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_late_s;
    logic        r_late_q;
    wire         w_late = r_late_s[1] != r_late_q;

    // What each counter adds this clock
    logic [N-1:0] w_inc;
    always_comb begin
        logic dma_r, dma_w, cpu_f, cpu_r, cpu_w;
        dma_r = i_dma_own && !i_mem_we;
        dma_w = i_dma_own &&  i_mem_we;
        cpu_f = !i_dma_own && i_cpu_fetch && !i_mem_we;
        cpu_r = !i_dma_own && !i_cpu_fetch && !i_mem_we;
        cpu_w = !i_dma_own && i_mem_we;
        w_inc     = '0;
        w_inc[0]  = 1'b1;
        w_inc[1]  = i_mem_ack && cpu_f;
        w_inc[2]  = i_mem_req && cpu_f;
        w_inc[3]  = i_mem_ack && cpu_r;
        w_inc[4]  = i_mem_req && cpu_r;
        w_inc[5]  = i_mem_ack && cpu_w;
        w_inc[6]  = i_mem_req && cpu_w;
        w_inc[7]  = i_mem_ack && dma_r;
        w_inc[8]  = i_mem_req && dma_r;
        w_inc[9]  = i_mem_ack && dma_w;
        w_inc[10] = i_mem_req && dma_w;
        w_inc[11] = i_mem_ack && i_mem_bios && !i_mem_we;
        w_inc[12] = i_mem_req && i_mem_bios && !i_mem_we;
        w_inc[13] = i_mem_req && i_spu_axi;
        w_inc[14] = i_spu_axi;
        w_inc[15] = i_dma_own;
        for (int c = 0; c < 7; c++) w_inc[16 + c] = i_dma_own && (i_dma_ch == 3'(c));
        w_inc[23] = i_cpu_access && i_dma_own;
        w_inc[24] = i_cpu_access && !i_dma_own;
        w_inc[25] = i_mdec_busy;
        w_inc[26] = i_axi_ar;
        w_inc[27] = i_axi_aw;
        w_inc[28] = i_mc_hit;
        w_inc[29] = i_mc_fill;
        w_inc[30] = i_vram_hit;
        w_inc[31] = i_vram_fill;
        w_inc[32] = i_vram_wait;
        w_inc[33] = w_late;
        w_inc[34] = i_vram_ar;
        w_inc[35] = i_vram_aw;
    end

    always_ff @(posedge i_clk) begin
        r_ctl0 <= i_ctl[8:0];
        r_ctl1 <= r_ctl0;
        r_late_s <= {r_late_s[0], i_vram_late_tgl};
        r_late_q <= r_late_s[1];
        if (!i_rst_n) begin
            r_run   <= 1'b0;
            r_run_q <= 1'b0;
            r_pick  <= 8'd0;
            o_dat   <= 64'd0;
            for (int c = 0; c < N; c++) r_cnt[c] <= 32'd0;
        end else begin
            r_run   <= r_ctl1[8];
            r_run_q <= r_run;
            r_pick  <= r_ctl1[7:0];
            for (int c = 0; c < N; c++)
                if (r_run && !r_run_q)  r_cnt[c] <= 32'd0;               // start: clear
                else if (r_run)         r_cnt[c] <= r_cnt[c] + 32'(w_inc[c]);
            o_dat <= {r_pick, 8'd0, 8'(N), 7'd0, r_run,
                      (r_pick < 8'(N)) ? r_cnt[r_pick[5:0]] : 32'd0};
        end
    end

    wire w_unused = &{1'b0, i_ctl[63:9]};

endmodule : ps1_perf
`default_nettype wire
