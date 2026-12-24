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
//      manual gives only the two windows). An interrupt acknowledge (FC = 7) answers at
//      once with 0 until step 2 gives the SCSP its interrupts (/IPL is held off).
//      Sound RAM and the registers each have two masters, the B-bus and the 68000; a
//      free port goes to whichever asks, and to the one not served last when both do.
//      The B-bus's longwords are two sound RAM cycles, so a 68000 cycle may come between
//      their halves.
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers. H'000-H'FFF (the slots, the
//      common registers H'400-H'42F, the DSP H'700-H'EE3; mirrored every 4 KB) are an
//      ss_regfile that keeps what is written, so a program reads back what it wrote
//      (the BIOS's H'0200 to H'400 among it). No register has behaviour until Gate 7.
//      Gate 3 step 5: the B-bus reaches sound RAM through ss_b16 (the BIOS writes it
//      and reads it back); the 68000, the slots and the DSP do not yet (Gate 7).
//  Date:        2026-12-23
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scsp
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
        .i_ipl_n    ( 3'b111              ),  // Gate 7 step 2: SCSP interrupts
        .i_berr_n   ( 1'b1                ),
        .t_halt_n   ( w_halt_n            ),
        .i_br_n     ( 1'b1                ),
        .o_bg_n     (                     ),
        .i_bgack_n  ( 1'b1                ),
        .o_e        (                     ),
        .o_vma_n    (                     ),
        .i_vpa_n    ( 1'b1                ),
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
    logic [31:0] w_rf_rdat;
    logic [15:0] w_cm_rdat;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || w_as_n) r_c_done <= 1'b0;
        else if (w_c_strobe && !r_c_done) begin
            if (w_c_iack) begin
                r_c_done <= 1'b1;
                r_c_rdat <= '0;
            end else if (w_c_reg && w_cr_ready) begin
                r_c_done <= 1'b1;
                r_c_rdat <= w_adr[1] ? w_rf_rdat[15:0] : w_rf_rdat[31:16];
            end else if (w_c_ram && w_cm_ready) begin
                r_c_done <= 1'b1;
                r_c_rdat <= w_cm_rdat;
            end
        end
    end

    assign w_dat = (!w_as_n && w_rd_wr_n && r_c_done) ? r_c_rdat : 16'hzzzz;

    //-----------------------------------------------------------------------------------
    // Registers: the B-bus or the 68000
    //-----------------------------------------------------------------------------------
    wire         w_br_req = i_b_req && i_b_sel;
    logic [1:0]  r_r_own;                       // 0 free, 1 B-bus, 2 68000
    logic        r_r_last;                      // the last served was the 68000
    logic        w_r_b, w_r_c;                  // who has the port this clock
    logic        w_rf_ready;

    always_comb begin
        w_r_b = 1'b0; w_r_c = 1'b0;
        case (r_r_own)
            2'd1:    w_r_b = 1'b1;
            2'd2:    w_r_c = 1'b1;
            default: if (w_br_req && w_c_reg) begin
                         w_r_b = r_r_last; w_r_c = !r_r_last;
                     end else begin
                         w_r_b = w_br_req; w_r_c = w_c_reg;
                     end
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_r_own <= '0; r_r_last <= 1'b0;
        end else if ((w_r_b || w_r_c) && w_rf_ready) begin
            r_r_own <= '0; r_r_last <= w_r_c;
        end else if (w_r_b && w_br_req) r_r_own <= 2'd1;
        else if (w_r_c && w_c_reg)      r_r_own <= 2'd2;
        else                            r_r_own <= '0;  // its request went away
    end

    ss_regfile #(.WORDS(1024)) u_regs
    (   .i_clk   ( i_clk                                                       ),
        .i_req   ( (w_r_b && w_br_req) || (w_r_c && w_c_reg)                   ),
        .i_idx   ( w_r_c ? w_adr[11:2] : i_b_ofs[11:2]                         ),
        .i_we    ( w_r_c ? !w_rd_wr_n : i_b_we                                 ),
        .i_be    ( w_r_c ? (w_adr[1] ? {2'b00, w_c_be} : {w_c_be, 2'b00}) : i_b_be ),
        .i_wdat  ( w_r_c ? {w_dat, w_dat} : i_b_wdat                           ),
        .o_ready ( w_rf_ready                                                  ),
        .o_rdat  ( w_rf_rdat                                                   ));

    assign w_cr_ready = w_r_c && w_rf_ready;

    //-----------------------------------------------------------------------------------
    // Sound RAM: the B-bus (through ss_b16) or the 68000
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

    logic [1:0]  r_m_own;                       // 0 free, 1 B-bus, 2 68000
    logic        r_m_last;
    logic        w_m_b, w_m_c;

    always_comb begin
        w_m_b = 1'b0; w_m_c = 1'b0;
        case (r_m_own)
            2'd1:    w_m_b = 1'b1;
            2'd2:    w_m_c = 1'b1;
            default: if (w_bm_req && w_c_ram) begin
                         w_m_b = r_m_last; w_m_c = !r_m_last;
                     end else begin
                         w_m_b = w_bm_req; w_m_c = w_c_ram;
                     end
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_m_own <= '0; r_m_last <= 1'b0;
        end else if ((w_m_b || w_m_c) && o_mem_req && i_mem_ready) begin
            r_m_own <= '0; r_m_last <= w_m_c;
        end else if (w_m_b && w_bm_req) r_m_own <= 2'd1;
        else if (w_m_c && w_c_ram)      r_m_own <= 2'd2;
        else                            r_m_own <= '0;  // its request went away (SNDOFF)
    end

    assign o_mem_req  = (w_m_b && w_bm_req) || (w_m_c && w_c_ram);
    assign o_mem_adr  = w_m_c ? {w_adr[18:1], 1'b0} : w_bm_adr;
    assign o_mem_we   = w_m_c ? !w_rd_wr_n : w_bm_we;
    assign o_mem_be   = w_m_c ? w_c_be : w_bm_be;
    assign o_mem_wdat = w_m_c ? w_dat : w_bm_wdat;
    assign w_bm_ready = w_m_b && i_mem_ready;
    assign w_cm_ready = w_m_c && i_mem_ready;
    assign w_cm_rdat  = i_mem_rdat;

    assign o_b_ready  = i_b_sel ? (w_r_b && w_rf_ready) : w_ram_ready;
    assign o_b_rdat   = i_b_sel ? w_rf_rdat  : w_ram_rdat;

    // Gate 7: the rest is idle
    //-----------------------------------------------------------------------------------
    assign o_smp_ce   = 1'b0;
    assign o_l        = '0;
    assign o_r        = '0;
    assign o_irq      = 1'b0;

    wire unused = &{1'b0, i_ce_scsp, i_cdda_ce, i_cdda_l, i_cdda_r, w_adr[23:21],
                    w_adr[19], w_halt_n};
endmodule
`default_nettype wire
