//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_sh2_trace_tb.sv
//  Module:      ss_sh2_trace_tb
//  Description:
//      Saturn Gate 1 instruction-trace bench: hit_sh2 alone on a 1 MB memory at
//      physical address 0 (sh2_ref.py's default region; A19-A0, so the cache-through
//      area 0x2xxxxxxx reaches it too), with a pseudo-random number of wait states on
//      every bus cycle. ss_sh2_trace_monitor writes the trace that
//      sw/tools/run_sh2_trace.py compares with the reference's. The run ends when the
//      core sleeps with no interrupt event left to give it.
//
//      Interrupts: +IRL_AT=<n> raises IRL to +IRL_LVL=<level> once n instructions
//      have executed (I records, delay slots included) and answers the vector fetch
//      with +IRL_VEC=<vector> when ICR.VECMD = 1. IRL drops when the CPU takes the
//      interrupt (its exception stacking starts), standing in for the SCU, whose
//      request software acknowledges. +NMI_AT=<n> gives an NMI falling edge there.
//      An event not yet given when the core sleeps is given then (SLEEP waits for an
//      interrupt). +NMI_LOW holds the NMI pin low from reset: a manual reset (HM 4.2).
//      FRT input capture: the FTI pin starts high, falls once +FTI_FALL_AT=<n>
//      instructions have run and rises again at +FTI_RISE_AT=<n> (either also while
//      the CPU sleeps).
//      DMAC requests: DREQ0 and DREQ1 start high; +DREQ<n>_FALL_AT=<i> drives one low
//      once i instructions have run and +DREQ<n>_RISE_AT=<i> high again (either also
//      while the CPU sleeps). The run does not end while the DMAC is busy.
//
//      Cache line fills (o_bus_burst) are checked: four longword reads of the line
//      the CPU asks for, the wanted longword last (HM figure 8.4); the run fails
//      otherwise, and the SLEEP line counts the fills.
//
//      Writes: each one that the CPU or the DMAC was told is done comes out on the pins once,
//      in order, and no read is asked for before it has; the SLEEP line counts those for
//      which neither had to wait (WBUF = 1).
//
//      Timing: +ZERO_WAIT answers every access in the cycle it is requested (ready
//      and read data combinational), as the cache does on a hit, so each access takes
//      one state, an external vector fetch (iack) too; +TIMING=<file> writes "E <pc> <clock>" when each instruction's EX
//      ends, for sw/tools/sh2_timing.py to compare with its model of the manual's
//      pipeline.
//
//      Clock enable: i_ce is high every clock unless +CE_GAP=<n> puts 0 to n idle
//      clocks (random) after each enabled one, as a fabric clock faster than the SH-2's
//      would. The memory and the pins then move only on enabled clocks, as the
//      Saturn's bus will (Gate 2 step 5's clocking decision); not with +TIMING.
//
//      Plusargs: +IMAGE_HEX=<file> (required; one big-endian longword per line from
//                address 0), +SEED=<n>, +WAIT_MAX=<n> (0 = no wait states: an access
//                still takes two clocks), +ZERO_WAIT, +CE_GAP=<n>, +MAX_CYCLES=<n>,
//                +TIMING=<file>, and the monitor's +TRACE=<file>
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_sh2_trace_tb #(parameter bit SH1 = 1'b0,     // -GSH1=1: the SH-1 build
                         parameter bit FAST = 1'b0,    // -GFAST=1: hit_sh2's shorter paths
                         parameter bit PAIR = 1'b0,    // -GPAIR=1: a cache line in two reads of 8 bytes
                         parameter bit DSHIFT = 1'b0,  // -GDSHIFT=1: hit_sh2 with SHAD and SHLD
                         parameter bit DMAC = 1'b1,    // -GDMAC=0: hit_sh2 without its DMA controller
                         parameter bit WBUF = 1'b0);   // -GWBUF=1: hit_sh2 with its write buffer
    localparam int MEM_WORDS = (1024 * 1024) / 4;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        bus_req, bus_we, bus_burst, bus_ready, ready_q;
    logic [26:0] bus_adr;
    logic [3:0]  bus_be;
    logic [31:0] bus_wdat, bus_rdat, rdat_q, bus_mate, mate_q;
    logic [3:0]  irl;
    logic        iack, ivec_ready, ivec_q, nmi;
    logic [3:0]  iack_lvl;
    logic [7:0]  ivec;
    logic [31:0] dbg_pc;
    logic        dbg_retire;

    logic [31:0] mem [MEM_WORDS];

    string       image_hex;
    int          seed, wait_max, wait_cnt;
    longint      max_cycles, cycles;
    int          irl_at, irl_lvl, irl_vec, nmi_at, idle;
    int          fti_fall_at, fti_rise_at;
    logic        fti;
    int          dreq_fall_at [2], dreq_rise_at [2];
    logic [1:0]  dreq;
    int          icount, retired;
    bit          zero_wait;
    int          ce_gap, ce_wait;
    logic        ce = 1'b1;
    string       timing_file;
    int          timing_fd;

    always #5 clk = ~clk;

    // the clock enable: every clock, or after 0 to ce_gap idle clocks
    always @(posedge clk) begin
        if (ce_wait == 0) begin
            ce      <= 1'b1;
            ce_wait <= (ce_gap > 0) ? int'($urandom_range(0, ce_gap)) : 0;
        end else begin
            ce      <= 1'b0;
            ce_wait <= ce_wait - 1;
        end
    end

    hit_sh2 #(.MASTER(1'b1), .SH1(SH1), .FAST(FAST), .PAIR(PAIR), .DMAC(DMAC), .WBUF(WBUF), .DSHIFT(DSHIFT)) u_cpu (
        .i_clk        ( clk        ),
        .i_ce         ( ce         ),
        .i_rst_n      ( rst_n      ),
        .o_bus_req    ( bus_req    ),
        .o_bus_adr    ( bus_adr    ),
        .o_bus_we     ( bus_we     ),
        .o_bus_be     ( bus_be     ),
        .o_bus_wdat   ( bus_wdat   ),
        .o_bus_burst  ( bus_burst  ),
        .i_bus_ready  ( bus_ready  ),
        .i_bus_rdat   ( bus_rdat   ),
        .i_bus_rdat_mate ( bus_burst ? bus_mate : 32'hDEAD_BEEF ),
        .i_irl        ( irl        ),
        .o_iack       ( iack       ),
        .o_iack_lvl   ( iack_lvl   ),
        .i_ivec_ready ( ivec_ready ),
        .i_ivec       ( ivec       ),
        .i_nmi        ( nmi        ),
        .i_fti        ( fti        ),
        .i_dreq       ( dreq       ),
        .i_rxd        ( 1'b1       ), .i_sck ( 1'b1 ),
        .o_txd        (            ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( dbg_pc     ),
        .o_retire     ( dbg_retire )
    );

    ss_sh2_trace_monitor u_mon (
        .i_clk       ( clk                  ),
        .i_rst_n     ( rst_n                ),
        .i_i         ( u_cpu.u_core.w_tri   ),
        .i_i_fault   ( u_cpu.u_core.w_tri_fault ),
        .i_i_pc      ( u_cpu.u_core.w_tri_pc ),
        .i_i_ir      ( u_cpu.u_core.w_tri_ir ),
        .i_m_pc      ( u_cpu.u_core.w_trm_pc ),
        .i_m_g1_we   ( u_cpu.u_core.w_trm_g1_we ),
        .i_m_g1_wi   ( u_cpu.u_core.w_trm_g1_wi ),
        .i_m_g1_wd   ( u_cpu.u_core.w_trm_g1_wd ),
        .i_m_ctl_we  ( u_cpu.u_core.w_trm_ctl_we ),
        .i_m_ctl_wd  ( u_cpu.u_core.w_trm_ctl_wd ),
        .i_m_lh      ( u_cpu.u_core.w_trm_lh ),
        .i_m_g2_we   ( u_cpu.u_core.w_trm_g2_we ),
        .i_m_g2_wi   ( u_cpu.u_core.w_trm_g2_wi ),
        .i_m_g2_wd   ( u_cpu.u_core.w_trm_g2_wd ),
        .i_e_pc      ( u_cpu.u_core.w_tre_pc ),
        .i_e_g_we    ( u_cpu.u_core.w_tre_g_we ),
        .i_e_g_wi    ( u_cpu.u_core.w_tre_g_wi ),
        .i_e_g_wd    ( u_cpu.u_core.w_tre_g_wd ),
        .i_e_ctl_we  ( u_cpu.u_core.w_tre_ctl_we ),
        .i_e_ctl_wd  ( u_cpu.u_core.w_tre_ctl_wd ),
        .i_s         ( u_cpu.u_core.w_trs   ),
        .i_s_pc      ( u_cpu.u_core.w_trs_pc ),
        .i_bus_adr   ( u_cpu.e_adr          ),
        .i_bus_be    ( u_cpu.e_be           ),
        .i_bus_wdat  ( u_cpu.e_wdat         ),
        .i_x         ( u_cpu.u_core.w_trx   ),
        .i_xvec      ( u_cpu.u_core.r_xvec  ),
        .i_xpc       ( u_cpu.u_core.r_xpc   ),
        .i_sr        ( u_cpu.u_core.r_sr    ),
        .i_xint      ( u_cpu.u_core.r_xint  ),
        .i_xnmi      ( u_cpu.u_core.r_xnmi  ),
        .i_xlvl      ( u_cpu.u_core.r_xlvl  ),
        .i_xmod      ( u_cpu.u_core.r_xmod  ),
        .i_xsrc      ( u_cpu.u_core.r_xsrc  ),
        .i_v         ( u_cpu.u_core.w_trv   ),
        .i_v_adr     ( u_cpu.u_core.w_trv_adr ),
        .i_v_sz      ( u_cpu.u_core.w_trv_sz ),
        .i_v_val     ( u_cpu.u_core.w_trv_val ),
        .i_xdma      ( u_cpu.u_core.r_xdma  ),
        .i_d         ( u_cpu.trd            ),
        .i_d_ch      ( u_cpu.trd_ch         ),
        .i_d_adr     ( u_cpu.trd_adr        ),
        .i_d_sz      ( u_cpu.trd_sz         ),
        .i_d_val     ( u_cpu.trd_val        )
    );

    //-----------------------------------------------------------------------------------
    // Memory with wait states
    //-----------------------------------------------------------------------------------
    assign bus_ready = zero_wait ? bus_req : ready_q;
    assign bus_rdat  = zero_wait ? mem[bus_adr[19:2]] : rdat_q;
    assign bus_mate  = zero_wait ? mem[bus_adr[19:2] ^ 18'd1] : mate_q;
    assign ivec_ready = zero_wait ? iack : ivec_q;
    assign ivec       = 8'(irl_vec);

    always @(posedge clk) if (ce) begin
        ready_q <= 1'b0;
        if (rst_n && bus_req && (zero_wait || !ready_q)) begin
            if (zero_wait || wait_cnt == 0) begin
                automatic int w = int'(bus_adr[19:2]);
                ready_q   <= !zero_wait;
                rdat_q    <= mem[w];
                mate_q    <= mem[w ^ 1];
                if (bus_we) begin
                    if (bus_be[3]) mem[w][31:24] <= bus_wdat[31:24];
                    if (bus_be[2]) mem[w][23:16] <= bus_wdat[23:16];
                    if (bus_be[1]) mem[w][15:8]  <= bus_wdat[15:8];
                    if (bus_be[0]) mem[w][7:0]   <= bus_wdat[7:0];
                end
                wait_cnt <= (wait_max > 0) ? int'($urandom_range(0, wait_max)) : 0;
            end else begin
                wait_cnt <= wait_cnt - 1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Interrupt pins
    //-----------------------------------------------------------------------------------
    always @(posedge clk) if (dbg_retire) retired <= retired + 1;
    always @(posedge clk) if (ce) begin
        ivec_q <= 1'b0;
        if (rst_n && u_cpu.u_core.w_tri) icount <= icount + 1;
        if (irl_at >= 0 && (icount >= irl_at || u_cpu.u_core.w_sleeping)) begin
            irl    <= 4'(irl_lvl);
            irl_at <= -1;
        end
        if (fti_fall_at >= 0 && (icount >= fti_fall_at || u_cpu.u_core.w_sleeping)) begin
            fti         <= 1'b0;
            fti_fall_at <= -1;
        end
        if (fti_fall_at < 0 && fti_rise_at >= 0 &&
            (icount >= fti_rise_at || u_cpu.u_core.w_sleeping)) begin
            fti         <= 1'b1;
            fti_rise_at <= -1;
        end
        for (int c = 0; c < 2; c++) begin
            if (dreq_fall_at[c] >= 0 && (icount >= dreq_fall_at[c] || u_cpu.u_core.w_sleeping)) begin
                dreq[c]         <= 1'b0;
                dreq_fall_at[c] <= -1;
            end
            if (dreq_fall_at[c] < 0 && dreq_rise_at[c] >= 0 &&
                (icount >= dreq_rise_at[c] || u_cpu.u_core.w_sleeping)) begin
                dreq[c]         <= 1'b1;
                dreq_rise_at[c] <= -1;
            end
        end
        if (nmi_at >= 0 && (icount >= nmi_at || u_cpu.u_core.w_sleeping)) begin
            nmi    <= 1'b0;                                   // falling edge
            nmi_at <= -1;
        end
        if (iack && !ivec_q) ivec_q <= 1'b1;
        if (u_cpu.u_core.w_trx && u_cpu.u_core.r_xint && !u_cpu.u_core.r_xnmi && !u_cpu.u_core.r_xmod)
            irl <= 4'd0;
    end

    //-----------------------------------------------------------------------------------
    // Timing records: the clock at which each instruction's EX ends
    //-----------------------------------------------------------------------------------
    // Line fills (o_bus_burst): four longword reads of the line the CPU asks for, from
    // the longword after the one it wants, wrapping, so that the wanted one comes last
    // (HM 8.4.1, figure 8.4); never a write, never cut short. With PAIR two reads of 8
    // bytes, those with the wanted longword last.
    logic [1:0]  beat;
    int          fills;
    always @(posedge clk) begin
        if (!rst_n) begin
            beat <= 2'd0;
        end else if (ce && bus_req && bus_ready) begin
            if (bus_burst) begin
                if (bus_we || bus_adr[26:4] != u_cpu.c_adr[26:4] ||
                    bus_adr[3:2] != (PAIR ? {u_cpu.c_adr[3] ^ !beat[0], u_cpu.c_adr[2]} : 2'(u_cpu.c_adr[3:2] + 2'd1 + beat)))
                    $fatal(1, "ss_sh2_trace_tb: line fill beat %0d at %07x for %08x",
                           beat, bus_adr, u_cpu.c_adr);
                beat <= (beat == (PAIR ? 2'd1 : 2'd3)) ? 2'd0 : beat + 2'd1;
                if (beat == (PAIR ? 2'd1 : 2'd3)) fills <= fills + 1;
            end else if (beat != 2'd0) begin
                $fatal(1, "ss_sh2_trace_tb: line fill cut short after %0d beats", beat);
            end
        end
    end

    logic [62:0] wq [$];                        // writes accepted, not yet done outside
    int          posted;
    always @(posedge clk) begin
        if (!rst_n) posted <= 0;
        else if (ce) begin
            if (u_cpu.e_req && u_cpu.e_we && u_cpu.bus_rdy) begin
                wq.push_back({u_cpu.e_adr, u_cpu.e_be, u_cpu.e_wdat});
                if (!(bus_req && bus_ready)) posted <= posted + 1;
            end
            if (bus_req && bus_ready && bus_we) begin
                if (wq.size() == 0 || wq.pop_front() != {bus_adr, bus_be, bus_wdat})
                    $fatal(1, "ss_sh2_trace_tb: a write at %07x that was not asked for, or out of order", bus_adr);
            end
            if (bus_req && !bus_we && wq.size() != 0)
                $fatal(1, "ss_sh2_trace_tb: a read at %07x before the write in front of it", bus_adr);
        end
    end

    longint clock;
    always @(posedge clk) begin
        if (!rst_n) clock <= 0;
        else        clock <= clock + 1;
        if (rst_n && timing_fd != 0 && u_cpu.u_core.w_tm_ex)
            $fwrite(timing_fd, "E %08x %0d\n", u_cpu.u_core.w_tm_pc, clock);
    end

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin
        if (!$value$plusargs("IMAGE_HEX=%s", image_hex)) $fatal(1, "+IMAGE_HEX=<file> required");
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        if (!$value$plusargs("WAIT_MAX=%d", wait_max)) wait_max = 2;
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 2_000_000;
        if (!$value$plusargs("IRL_AT=%d", irl_at)) irl_at = -1;
        if (!$value$plusargs("IRL_LVL=%d", irl_lvl)) irl_lvl = 0;
        if (!$value$plusargs("IRL_VEC=%d", irl_vec)) irl_vec = 64;
        if (!$value$plusargs("NMI_AT=%d", nmi_at)) nmi_at = -1;
        if (!$value$plusargs("FTI_FALL_AT=%d", fti_fall_at)) fti_fall_at = -1;
        if (!$value$plusargs("FTI_RISE_AT=%d", fti_rise_at)) fti_rise_at = -1;
        fti = 1'b1;
        if (!$value$plusargs("DREQ0_FALL_AT=%d", dreq_fall_at[0])) dreq_fall_at[0] = -1;
        if (!$value$plusargs("DREQ0_RISE_AT=%d", dreq_rise_at[0])) dreq_rise_at[0] = -1;
        if (!$value$plusargs("DREQ1_FALL_AT=%d", dreq_fall_at[1])) dreq_fall_at[1] = -1;
        if (!$value$plusargs("DREQ1_RISE_AT=%d", dreq_rise_at[1])) dreq_rise_at[1] = -1;
        dreq = 2'b11;
        zero_wait = $test$plusargs("ZERO_WAIT");
        if (!$value$plusargs("CE_GAP=%d", ce_gap)) ce_gap = 0;
        ce_wait = 0;
        timing_fd = 0;
        if ($value$plusargs("TIMING=%s", timing_file)) timing_fd = $fopen(timing_file, "w");
        void'($urandom(seed));
        for (int i = 0; i < MEM_WORDS; i++) mem[i] = '0;
        $readmemh(image_hex, mem);
        irl = 4'd0; nmi = !$test$plusargs("NMI_LOW"); ivec_q = 1'b0; ready_q = 1'b0;
        rdat_q = '0; wait_cnt = 0; icount = 0; retired = 0; fills = 0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        idle = 0;
        for (cycles = 0; cycles < max_cycles; cycles++) begin
            @(posedge clk);
            idle = (u_cpu.u_core.w_sleeping && irl_at < 0 && nmi_at < 0 && fti_fall_at < 0 &&
                    fti_rise_at < 0 && dreq_fall_at[0] < 0 && dreq_rise_at[0] < 0 &&
                    dreq_fall_at[1] < 0 && dreq_rise_at[1] < 0 && !u_cpu.dm_busy)
                   ? idle + int'(ce) : 0;
            if (idle == 8) break;                   // asleep, nothing left to wake it
        end
        repeat (2) @(posedge clk);
        if (cycles >= max_cycles) begin
            $display("ss_sh2_trace_tb: FAIL: no SLEEP after %0d cycles (pc %08x)",
                     max_cycles, u_cpu.u_core.r_epc);
            $finish(1);
        end
        if (timing_fd != 0) $fclose(timing_fd);
        $display("ss_sh2_trace_tb: SLEEP after %0d cycles, %0d instructions, %0d retired, %0d line fills, %0d writes without waiting",
                 cycles, icount, retired, fills, posted);
        if (wq.size() != 0) $fatal(1, "ss_sh2_trace_tb: %0d writes never left", wq.size());
        $finish;
    end

    wire unused = &{1'b0, iack_lvl, dbg_pc};
endmodule
`default_nettype wire
