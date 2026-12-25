//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scsp.sv
//  Module:      ss_scsp
//  Description:
//      Sound subsystem: the SCSP (YMF292: 32 slots, DSP, timers, DMA) and its sound CPU,
//      the 68EC000, here mot_68000. Sound RAM (512 KB) is outside the module on one
//      memory port (the board puts it in DDR); the 68000, the slots, the DSP and the
//      B-bus all reach it through the SCSP.
//
//      The 68000 is held in reset until the SMPC's SNDON (i_snd_on), as on the console,
//      and again at SNDOFF.
//
//      Gate 7 step 1 (doc/SS_GATE7.md): the 68000's bus. A cycle starts when /AS and a
//      data strobe are low and ends with /DTACK once the data is there (no fixed wait
//      states). Manual 1.1, table 1.1: A20 = 0 is sound RAM (H'000000-H'07FFFF; A19 is
//      not decoded, so H'080000 mirrors it), A20 = 1 the registers (H'100000-H'100EE3,
//      mirrored every 4 KB as from the B-bus). A21-A23 are not decoded (VERIFY: the
//      manual gives only the two windows).
//
//      Gate 7 step 2: ss_scsp_ctl gives the common registers their behaviour (the
//      timers, the interrupts, the DMA, MIDI; see there). The 68000's /IPL is its
//      level; an interrupt acknowledge (FC = 7) is answered with /VPA, an autovector
//      (manual 4.2.12: "an auto vector interrupt from level 1 to 7"). o_irq is the
//      main side's request to the SCU. Sound RAM and the registers each have three
//      masters, the B-bus, the 68000 and the DMA, granted round-robin by ss_arb. The
//      B-bus's longwords are two sound RAM cycles, so another master's cycle may come
//      between their halves.
//
//      Gate 7 step 3: ss_scsp_slot plays the 32 slots and mixes them (o_l, o_r once a
//      sample with o_smp_ce). It is sound RAM's fourth master, for reads. Writes to the
//      slot registers and MVOL (H'000-H'403) also go to its queue, which they wait on
//      when it is full; they take effect at the next sample. KYONEX reads 0; H'408
//      reads CA for the slot MSLC names; H'600-H'67F read the sound stack.
//
//      Gate 7 step 5: ss_scsp_dsp, the effect DSP, is sound RAM's fifth master. Writes
//      to H'400 (RBL / RBP) and to the DSP's H'700-H'EDF go through the slot engine's
//      queue too, and wait there while the DSP runs; H'C00-H'EDF read TEMP, MEMS, MIXS
//      and EFREG from it. The slots feed MIXS (ISEL, IMXL); after its mix the slot
//      engine starts a run and adds the last run's EFREG and the CD's audio (EXTS) with
//      EFSDL / EFPAN. Its instruction layout is ours (VERIFY), so with DSP = 0, the
//      default, it never runs and EFREG stays out of the mix.
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers. H'000-H'FFF (the slots, the
//      common registers H'400-H'42F, the DSP H'700-H'EE3; mirrored every 4 KB) are an
//      ss_regfile that keeps what is written, so a program reads back what it wrote
//      (the BIOS's H'0200 to H'400 among it). No register has behaviour until Gate 7.
//      Gate 3 step 5: the B-bus reaches sound RAM through ss_b16 (the BIOS writes it
//      and reads it back); the 68000, the slots and the DSP do not yet (Gate 7).
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp
#(  parameter bit DSP = 1'b0                    // the effect DSP runs (ss_scsp_dsp)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce_scsp,            // SCSP clock enable (22.5792 MHz)
    input  wire           i_ce_68k,             // 68000 bus state (22.5792 MHz: 11.2896 MHz CPU)
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_snd_on,             // SMPC SNDON: release the 68000
    //------------------------------------------//---------------------------------------
    // B-bus (sound RAM, registers)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire           i_b_sel,              // 0 sound RAM, 1 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Sound RAM port                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [18:0]   o_mem_adr,            // Byte address
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // CD audio in (EXTS)                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cdda_ce,            // One stereo sample
    input  wire  [15:0]   i_cdda_l,             // Left
    input  wire  [15:0]   i_cdda_r,             // Right
    //------------------------------------------//---------------------------------------
    // Audio out and interrupt                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_smp_ce,             // One 44.1 kHz stereo sample
    output logic [15:0]   o_l,                  // Left
    output logic [15:0]   o_r,                  // Right
    output logic          o_irq                 // Sound request to the SCU
);
    //-----------------------------------------------------------------------------------
    // Sound CPU
    //-----------------------------------------------------------------------------------
    tri   [15:0] w_dat;                         // 68000 data bus
    wire         w_halt_n;                      // /HALT: only the 68000 drives it
    logic        w_as_n, w_rd_wr_n, w_uds_n, w_lds_n;
    logic [23:1] w_adr;
    logic [2:0]  w_fc;
    logic        r_c_done;                      // the cycle's data is there: /DTACK
    logic        w_c_vpa;                       // an interrupt acknowledge: /VPA
    logic [2:0]  w_ipl;                         // the SCSP's level to the 68000
    logic [15:0] r_c_rdat;                      // read data, held until /AS rises

    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 #(.HALT_INPUT(0)) u_mot_68000      // no tri1: Vivado builds it as 0
    (   .i_clk      ( i_clk               ),
        .i_rst_n    ( i_rst_n && i_snd_on ),
        .i_ce       ( i_ce_68k            ),
        .o_rst_n    (                     ),
        .o_as_n     ( w_as_n              ),
        .o_rd_wr_n  ( w_rd_wr_n           ),
        .o_uds_n    ( w_uds_n             ),
        .o_lds_n    ( w_lds_n             ),
        .i_dtack_n  ( !r_c_done           ),
        .o_adr      ( w_adr               ),
        .t_dat      ( w_dat               ),
        .o_fc       ( w_fc                ),
        .i_ipl_n    ( ~w_ipl              ),
        .i_berr_n   ( 1'b1                ),
        .t_halt_n   ( w_halt_n            ),
        .i_br_n     ( 1'b1                ),
        .o_bg_n     (                     ),
        .i_bgack_n  ( 1'b1                ),
        .o_e        (                     ),
        .o_vma_n    (                     ),
        .i_vpa_n    ( !w_c_vpa            ),
        .o_clk      (                     ),
        .o_bus_oe_n (                     ),
        .o_adr_oe_n (                     ),
        .o_halted   (                     ));
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // The 68000's cycles
    //-----------------------------------------------------------------------------------
    wire  w_c_strobe = !w_as_n && !(w_uds_n && w_lds_n);
    wire  w_c_iack   = w_fc == 3'b111;
    wire  w_c_act    = w_c_strobe && !r_c_done && !w_c_iack;
    wire  w_c_ram    = w_c_act && !w_adr[20];   // A20 = 0: sound RAM
    wire  w_c_reg    = w_c_act &&  w_adr[20];   // A20 = 1: the registers
    wire  [1:0] w_c_be = {!w_uds_n, !w_lds_n};  // D15-D8, D7-D0

    logic        w_cr_ready, w_cm_ready;        // the two ports, for the 68000
    logic [31:0] w_rdat;                        // the registers' read data, live fields in
    logic [15:0] w_cm_rdat;

    assign w_c_vpa = !w_as_n && w_c_iack;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || w_as_n) r_c_done <= 1'b0;
        else if (w_c_strobe && !r_c_done) begin
            if (w_c_reg && w_cr_ready) begin
                r_c_done <= 1'b1;
                r_c_rdat <= w_adr[1] ? w_rdat[15:0] : w_rdat[31:16];
            end else if (w_c_ram && w_cm_ready) begin
                r_c_done <= 1'b1;
                r_c_rdat <= w_cm_rdat;
            end
        end
    end

    assign w_dat = (!w_as_n && w_rd_wr_n && r_c_done) ? r_c_rdat : 16'hzzzz;

    //-----------------------------------------------------------------------------------
    // Registers: the B-bus, the 68000 or the DMA (masters 0, 1, 2)
    //-----------------------------------------------------------------------------------
    wire         w_br_req = i_b_req && i_b_sel;
    logic        w_dr_req, w_dr_we;
    logic [9:0]  w_dr_idx;
    logic [3:0]  w_dr_be;
    logic [31:0] w_dr_wdat;
    logic [2:0]  w_rg;                          // the grant
    logic        w_rf_req, w_rf_we, w_rf_ready;
    logic [9:0]  w_rf_idx, r_ridx;
    logic [3:0]  w_rf_be;
    logic [31:0] w_rf_wdat, w_rf_rdat, w_rf_rdat0;

    ss_arb #(.N(3)) u_rarb
    (   .i_clk   ( i_clk                         ),
        .i_rst_n ( i_rst_n                       ),
        .i_req   ( {w_dr_req, w_c_reg, w_br_req} ),
        .i_ready ( w_rf_ready                    ),
        .o_gnt   ( w_rg                          ));

    logic        w_q_full;                      // the slot engine's write queue
    logic        w_q_idx;                       // it takes this register
    // H'000-H'403 and the DSP's H'700-H'EDF
    assign w_q_idx = w_rf_idx <= 10'h100 || (w_rf_idx >= 10'h1C0 && w_rf_idx <= 10'h3B7);

    always_comb begin
        w_rf_idx  = i_b_ofs[11:2];
        w_rf_we   = i_b_we;
        w_rf_be   = i_b_be;
        w_rf_wdat = i_b_wdat;
        if (w_rg[1]) begin
            w_rf_idx  = w_adr[11:2];
            w_rf_we   = !w_rd_wr_n;
            w_rf_be   = w_adr[1] ? {2'b00, w_c_be} : {w_c_be, 2'b00};
            w_rf_wdat = {w_dat, w_dat};
        end else if (w_rg[2]) begin
            w_rf_idx  = w_dr_idx;
            w_rf_we   = w_dr_we;
            w_rf_be   = w_dr_be;
            w_rf_wdat = w_dr_wdat;
        end
        // a write to the slots, H'400 or the DSP waits while the slot engine's queue
        // is full
        w_rf_req  = |(w_rg & {w_dr_req, w_c_reg, w_br_req}) &&
                    !(w_rf_we && w_q_idx && w_q_full);
    end

    ss_regfile #(.WORDS(1024)) u_regs
    (   .i_clk   ( i_clk      ),
        .i_req   ( w_rf_req   ),
        .i_idx   ( w_rf_idx   ),
        .i_we    ( w_rf_we    ),
        .i_be    ( w_rf_be    ),
        .i_wdat  ( w_rf_wdat  ),
        .o_ready ( w_rf_ready ),
        .o_rdat  ( w_rf_rdat0 ));

    // ss_regfile takes a cycle when it is asked and not answering
    wire w_rf_take = w_rf_req && !w_rf_ready;
    always_ff @(posedge i_clk) if (w_rf_take) r_ridx <= w_rf_idx;

    assign w_cr_ready = w_rg[1] && w_rf_ready;

    // what the slot engine adds to the registers' reads
    logic [4:0]  r_mslc;
    logic [3:0]  w_ca;
    logic [31:0] w_sous;
    logic [31:0] w_dsp_rdat;                    // TEMP, MEMS, MIXS, EFREG
    always_ff @(posedge i_clk)
        if (!i_rst_n) r_mslc <= '0;
        else if (w_rf_take && w_rf_we && w_rf_idx == 10'h102 && w_rf_be[3])
            r_mslc <= w_rf_wdat[31:27];
    always_comb begin
        w_rf_rdat = w_rf_rdat0;
        if (r_ridx < 10'h100 && r_ridx[2:0] == 3'd0) w_rf_rdat[28] = 1'b0;     // KYONEX
        if (r_ridx == 10'h102) w_rf_rdat[31:16] = {5'd0, w_ca, 7'd0};         // MSLC, CA
        if (r_ridx[9:5] == 5'b01100) w_rf_rdat = w_sous;                      // H'600-H'67F
        if (r_ridx >= 10'h300 && r_ridx <= 10'h3B7) w_rf_rdat = w_dsp_rdat;   // H'C00-H'EDF
    end

    //-----------------------------------------------------------------------------------
    // The common registers' behaviour
    //-----------------------------------------------------------------------------------
    logic        w_dm_req, w_dm_we;
    logic [18:0] w_dm_adr;
    logic [15:0] w_dm_wdat;
    logic [4:0]  w_mg;                          // sound RAM's grant
    logic        w_smp;                         // a sample: the slots' pace (step 3)

    ss_scsp_ctl u_ctl
    (   .i_clk      ( i_clk                       ),
        .i_rst_n    ( i_rst_n                     ),
        .i_ce_scsp  ( i_ce_scsp                   ),
        .i_wr       ( w_rf_take && w_rf_we        ),
        .i_idx      ( w_rf_idx                    ),
        .i_be       ( w_rf_be                     ),
        .i_wdat     ( w_rf_wdat                   ),
        .i_ridx     ( r_ridx                      ),
        .i_rf_rdat  ( w_rf_rdat                   ),
        .o_rdat     ( w_rdat                      ),
        .o_dr_req   ( w_dr_req                    ),
        .o_dr_idx   ( w_dr_idx                    ),
        .o_dr_we    ( w_dr_we                     ),
        .o_dr_be    ( w_dr_be                     ),
        .o_dr_wdat  ( w_dr_wdat                   ),
        .i_dr_ready ( w_rg[2] && w_rf_ready       ),
        .o_dm_req   ( w_dm_req                    ),
        .o_dm_adr   ( w_dm_adr                    ),
        .o_dm_we    ( w_dm_we                     ),
        .o_dm_wdat  ( w_dm_wdat                   ),
        .i_dm_ready ( w_mg[2] && i_mem_ready      ),
        .i_dm_rdat  ( i_mem_rdat                  ),
        .o_ipl      ( w_ipl                       ),
        .o_mc_irq   ( o_irq                       ),
        .o_smp      ( w_smp                       ));

    //-----------------------------------------------------------------------------------
    // Sound RAM: the B-bus (through ss_b16), the 68000 or the DMA (masters 0, 1, 2)
    //-----------------------------------------------------------------------------------
    logic        w_ram_ready;
    logic [31:0] w_ram_rdat;
    logic        w_bm_req, w_bm_we, w_bm_ready;
    logic [18:0] w_bm_adr;
    logic [1:0]  w_bm_be;
    logic [15:0] w_bm_wdat;

    ss_b16 #(.AW(19)) u_b16
    (   .i_clk       ( i_clk               ),
        .i_rst_n     ( i_rst_n             ),
        .i_req       ( i_b_req && !i_b_sel ),
        .i_adr       ( i_b_ofs             ),
        .i_we        ( i_b_we              ),
        .i_be        ( i_b_be              ),
        .i_wdat      ( i_b_wdat            ),
        .o_ready     ( w_ram_ready         ),
        .o_rdat      ( w_ram_rdat          ),
        .o_mem_req   ( w_bm_req            ),
        .o_mem_adr   ( w_bm_adr            ),
        .o_mem_we    ( w_bm_we             ),
        .o_mem_be    ( w_bm_be             ),
        .o_mem_wdat  ( w_bm_wdat           ),
        .i_mem_ready ( w_bm_ready          ),
        .i_mem_rdat  ( i_mem_rdat          ));

    logic        w_sm_req;                      // the slot engine (master 3)
    logic [18:0] w_sm_adr;
    logic        w_xm_req, w_xm_we;             // the DSP (master 4)
    logic [18:0] w_xm_adr;
    logic [15:0] w_xm_wdat;

    ss_arb #(.N(5)) u_marb
    (   .i_clk   ( i_clk                                             ),
        .i_rst_n ( i_rst_n                                           ),
        .i_req   ( {w_xm_req, w_sm_req, w_dm_req, w_c_ram, w_bm_req} ),
        .i_ready ( i_mem_ready                                       ),
        .o_gnt   ( w_mg                                              ));

    always_comb begin
        o_mem_req  = |(w_mg & {w_xm_req, w_sm_req, w_dm_req, w_c_ram, w_bm_req});
        o_mem_adr  = w_bm_adr;
        o_mem_we   = w_bm_we;
        o_mem_be   = w_bm_be;
        o_mem_wdat = w_bm_wdat;
        if (w_mg[1]) begin
            o_mem_adr  = {w_adr[18:1], 1'b0};
            o_mem_we   = !w_rd_wr_n;
            o_mem_be   = w_c_be;
            o_mem_wdat = w_dat;
        end else if (w_mg[2]) begin
            o_mem_adr  = w_dm_adr;
            o_mem_we   = w_dm_we;
            o_mem_be   = 2'b11;
            o_mem_wdat = w_dm_wdat;
        end else if (w_mg[3]) begin
            o_mem_adr  = w_sm_adr;
            o_mem_we   = 1'b0;
            o_mem_be   = 2'b11;
        end else if (w_mg[4]) begin
            o_mem_adr  = w_xm_adr;
            o_mem_we   = w_xm_we;
            o_mem_be   = 2'b11;
            o_mem_wdat = w_xm_wdat;
        end
    end
    assign w_bm_ready = w_mg[0] && i_mem_ready;
    assign w_cm_ready = w_mg[1] && i_mem_ready;
    assign w_cm_rdat  = i_mem_rdat;

    assign o_b_ready  = i_b_sel ? (w_rg[0] && w_rf_ready) : w_ram_ready;
    assign o_b_rdat   = i_b_sel ? w_rdat : w_ram_rdat;

    //-----------------------------------------------------------------------------------
    // The slots and the direct mix
    //-----------------------------------------------------------------------------------
    logic [7:0]  w_ovr;
    logic        w_dw, w_dsp_busy, w_dsp_start;
    logic [9:0]  w_dw_idx;
    logic [3:0]  w_dw_be, w_ef_idx;
    logic [31:0] w_dw_wdat, w_exts;
    logic [319:0] w_mixs;
    logic [15:0] w_ef;

    ss_scsp_slot #(.DSP(DSP)) u_slot
    (   .i_clk     ( i_clk                                            ),
        .i_rst_n   ( i_rst_n                                          ),
        .i_smp     ( w_smp                                            ),
        .i_wr      ( w_rf_take && w_rf_we && w_q_idx                  ),
        .i_idx     ( w_rf_idx                                         ),
        .i_be      ( w_rf_be                                          ),
        .i_wdat    ( w_rf_wdat                                        ),
        .o_full    ( w_q_full                                         ),
        .o_dw      ( w_dw                                             ),
        .o_dw_idx  ( w_dw_idx                                         ),
        .o_dw_be   ( w_dw_be                                          ),
        .o_dw_wdat ( w_dw_wdat                                        ),
        .i_dsp_busy( w_dsp_busy                                       ),
        .o_dsp_start( w_dsp_start                                     ),
        .o_mixs    ( w_mixs                                           ),
        .o_exts    ( w_exts                                           ),
        .o_ef_idx  ( w_ef_idx                                         ),
        .i_ef      ( w_ef                                             ),
        .i_cdda_ce ( i_cdda_ce                                        ),
        .i_cdda_l  ( i_cdda_l                                         ),
        .i_cdda_r  ( i_cdda_r                                         ),
        .o_m_req   ( w_sm_req                                         ),
        .o_m_adr   ( w_sm_adr                                         ),
        .i_m_ready ( w_mg[3] && i_mem_ready                           ),
        .i_m_rdat  ( i_mem_rdat                                       ),
        .i_mslc    ( r_mslc                                           ),
        .o_ca      ( w_ca                                             ),
        .i_sidx    ( r_ridx[4:0]                                      ),
        .o_sous    ( w_sous                                           ),
        .o_smp_ce  ( o_smp_ce                                         ),
        .o_l       ( o_l                                              ),
        .o_r       ( o_r                                              ),
        .o_ovr     ( w_ovr                                            ));

    //-----------------------------------------------------------------------------------
    // The effect DSP (step 5): sound RAM's fifth master
    //-----------------------------------------------------------------------------------
    ss_scsp_dsp #(.ON(DSP)) u_dsp
    (   .i_clk     ( i_clk                 ),
        .i_rst_n   ( i_rst_n               ),
        .i_start   ( w_dsp_start           ),
        .i_mixs    ( w_mixs                ),
        .i_exts    ( w_exts                ),
        .o_busy    ( w_dsp_busy            ),
        .i_wr      ( w_dw                  ),
        .i_idx     ( w_dw_idx              ),
        .i_be      ( w_dw_be               ),
        .i_wdat    ( w_dw_wdat             ),
        .i_ridx    ( r_ridx                ),
        .o_rdat    ( w_dsp_rdat            ),
        .i_ef_idx  ( w_ef_idx              ),
        .o_ef      ( w_ef                  ),
        .o_m_req   ( w_xm_req              ),
        .o_m_adr   ( w_xm_adr              ),
        .o_m_we    ( w_xm_we               ),
        .o_m_wdat  ( w_xm_wdat             ),
        .i_m_ready ( w_mg[4] && i_mem_ready ),
        .i_m_rdat  ( i_mem_rdat            ));

    wire unused = &{1'b0, w_adr[23:21], w_adr[19], w_halt_n, w_ovr};
endmodule
`default_nettype wire
