//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss.sv
//  Module:      ss
//  Description:
//      Sega Saturn system board (Gate 0: structural sketch). Two hit_sh2 (master and
//      slave) and the SCU's DMA share the C-bus through ss_cbus; ss_map decodes the
//      address. The C-bus memories (BIOS, WRAM-L, WRAM-H, backup RAM) leave the core on
//      one memory port, as do the cartridge (A-bus CS0/CS1/dummy), the VDP1's VRAM and
//      framebuffers and sound RAM, so a board can put them in DDR. CD audio comes in from
//      the board, which has the disc and its sector buffer.
//      The SMPC sits on the C-bus; ss_scu carries every A-bus and B-bus cycle to the
//      CD block, the cartridge, the SCSP, VDP1 and VDP2. A MINIT or SINIT write pulls
//      the other CPU's FTI pin (FRT input capture) low for one SH-2 clock: the pin idles
//      high, and the FRT's reset edge is the falling one.
//
//      The C-bus masters run on i_ce_sys; ss_cbus holds a device's answer until an
//      i_ce_sys clock takes it, so the devices may answer on any fabric clock.
//
//      Every port uses the req/ready handshake described in ss_cbus. Clock enables come
//      from the board: the system clock (26.8465 or 28.6364 MHz, o_clk352 tells which),
//      the VDP2 dot clock, the SCSP clock (22.5792 MHz), the 68000's bus states and the
//      SMPC's clock. The CD block keeps its time on the SMPC's clock too (CD_PERIOD
//      between status reports, CD_CMD_CLOCKS for a command).
//
//      Resets: i_rst_n resets everything; the slave SH-2 and the 68000 also wait for the
//      SMPC (SSHON, SNDON). The SMPC's SYSRES resets the master and every device but the
//      CD block (o_sys_reset); SYSRES and CKCHG reset the SCU, VDP1, VDP2 and the SCSP
//      (w_dev_reset). The C-bus memories, the SMPC's RTC and SMEM keep their contents.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss
#(  parameter int          SMPC_HZ          = 4_000_000, // SMPC clocks per RTC second
    parameter int          SMPC_LONG_CLOCKS = 400_000,   // SYSRES and CKCHG (100 ms)
    parameter int          CD_PERIOD        = 66_667,    // CD status report (16.7 ms)
    parameter int          CD_CMD_CLOCKS    = 200,       // CD command time (50 us)
    parameter bit          CD_FIRMWARE      = 1'b0,      // The board's CD block (ss_cdblock's
                                                         // o_cdb_*, i_cdb_*), else no disc
    parameter bit          SCSP_DSP         = 1'b0       // the SCSP's DSP runs (VERIFY layout)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_sys,             // System clock enable (SH-2s, SCU, VDP1)
    input  wire           i_ce_dot,             // VDP2 dot clock enable
    input  wire           i_ce_scsp,            // SCSP clock enable
    input  wire           i_ce_68k,             // 68000 bus-state enable
    input  wire           i_ce_smpc,            // SMPC clock enable
    output logic          o_clk352,             // System clock: 1 28.6364, 0 26.8465 MHz
    //------------------------------------------//---------------------------------------
    // C-bus memories: BIOS, WRAM-L/H, backup   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cmem_req,           // Cycle request
    output logic [4:0]    o_cmem_rgn,           // SS_RGN_BIOS/WRAML/WRAMH/BACKUP
    output logic [19:0]   o_cmem_ofs,           // Byte offset in the memory
    output logic          o_cmem_we,            // Write
    output logic [3:0]    o_cmem_be,            // Byte enables
    output logic [31:0]   o_cmem_wdat,          // Write data
    output logic          o_cmem_burst,         // Part of a line fill (see ss_ddr)
    input  wire           i_cmem_ready,         // Cycle done
    input  wire  [31:0]   i_cmem_rdat,          // Read data
    //------------------------------------------//---------------------------------------
    // Cartridge (A-bus CS0, CS1, dummy)        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cart_req,           // Cycle request
    output logic [4:0]    o_cart_rgn,           // SS_RGN_CS0/CS1/DUMMY
    output logic [24:0]   o_cart_ofs,           // Offset in the region
    output logic          o_cart_we,            // Write
    output logic [3:0]    o_cart_be,            // Byte enables
    output logic [31:0]   o_cart_wdat,          // Write data
    input  wire           i_cart_ready,         // Cycle done
    input  wire  [31:0]   i_cart_rdat,          // Read data
    //------------------------------------------//---------------------------------------
    // VDP1 VRAM and framebuffers               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_v1mem_req,          // Command (see ss_v1_axi)
    output logic          o_v1mem_we,           // Write
    output logic [19:3]   o_v1mem_adr,          // Byte address of the first beat
    output logic [3:0]    o_v1mem_len,          // Beats - 1
    output logic [63:0]   o_v1mem_wdat,         // Write data, lowest address on top
    output logic [7:0]    o_v1mem_wstrb,        // Byte strobes, likewise
    input  wire           i_v1mem_gnt,          // Command taken
    input  wire           i_v1mem_rvalid,       // Read beat
    input  wire           i_v1mem_rlast,        // Last beat of its read
    input  wire  [63:0]   i_v1mem_rdat,         // Read data, lowest address on top
    //------------------------------------------//---------------------------------------
    // Sound RAM                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_smem_req,           // Cycle request
    output logic [18:0]   o_smem_adr,           // Byte address
    output logic          o_smem_we,            // Write
    output logic [1:0]    o_smem_be,            // Byte enables
    output logic [15:0]   o_smem_wdat,          // Write data
    input  wire           i_smem_ready,         // Cycle done
    input  wire  [15:0]   i_smem_rdat,          // Read data
    //------------------------------------------//---------------------------------------
    // CD audio, from the CD block's sectors    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cdda_ce,            // One stereo sample, 44.1 kHz
    input  wire  [15:0]   i_cdda_l,             // Left
    input  wire  [15:0]   i_cdda_r,             // Right
    //------------------------------------------//---------------------------------------
    // The CD block's firmware (ss_cdblock)     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cdb_on,             // It runs (the SMPC's CDON); 0: reset
    output wire           o_cdb_cmd,            // A command waits for its response
    output wire  [63:0]   o_cdb_cr,             // {CR1, CR2, CR3, CR4}
    input  wire           i_cdb_set,            // Response, report, causes
    input  wire           i_cdb_resp,
    input  wire           i_cdb_peri,
    input  wire  [63:0]   i_cdb_cr,
    input  wire  [15:0]   i_cdb_hirq,
    input  wire           i_cdb_rd_more,        // The data port, block to host
    input  wire           i_cdb_rd_valid,
    input  wire  [15:0]   i_cdb_rd_data,
    output wire           o_cdb_rd_take,
    output wire           o_cdb_wr_valid,       // and host to block
    output wire  [15:0]   o_cdb_wr_data,
    input  wire           i_cdb_wr_ready,
    //------------------------------------------//---------------------------------------
    // Video and audio out                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // One pixel
    output logic [7:0]    o_r,                  // Red
    output logic [7:0]    o_g,                  // Green
    output logic [7:0]    o_b,                  // Blue
    output logic          o_hs,                 // Horizontal sync
    output logic          o_vs,                 // Vertical sync
    output logic          o_de,                 // Active picture
    output logic          o_smp_ce,             // One 44.1 kHz stereo sample
    output logic [15:0]   o_snd_l,              // Left
    output logic [15:0]   o_snd_r,              // Right
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_pad1,               // Port 1 standard pad (ss_smpc): [15:8] Right,
                                                // Left, Down, Up, Start, A, C, B; [7:3] R, X,
                                                // Y, Z, L; [0] connected. 1 = pressed
    input  wire  [15:0]   i_pad2,               // Port 2, the same
    input  wire           i_reset_btn,          // Console reset button
    input  wire  [3:0]    i_area,               // INTBACK's area code (ss_smpc)
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_m_pc,               // Master SH-2 last retired PC
    output logic [31:0]   o_s_pc,               // Slave SH-2 last retired PC
    output logic [1:0]    o_bus_owner           // C-bus owner (0 DMA, 1 master, 2 slave)
);
    `include "ss_defs.svh"

    //-----------------------------------------------------------------------------------
    // Wires
    //-----------------------------------------------------------------------------------
    // C-bus masters: 0 SCU DMA, 1 master SH-2, 2 slave SH-2
    logic [2:0]  w_m_req, w_m_we, w_m_ready;
    logic [26:0] w_m_adr  [3];
    logic [3:0]  w_m_be   [3];
    logic [31:0] w_m_wdat [3];
    logic [31:0] w_m_rdat;
    logic [2:1]  w_m_burst;                 // line fills
    logic        w_dma_burst, w_dma_busy;   // the DMA's reads of WRAM-H; a transfer runs or waits

    // C-bus device side
    logic        w_c_req, w_c_we, w_c_ready;
    logic [26:0] w_c_adr;
    logic [3:0]  w_c_be;
    logic [31:0] w_c_wdat, w_c_rdat;
    logic [4:0]  w_rgn;
    logic [24:0] w_ofs;

    // Interrupts and system control
    logic [3:0]  w_irl;
    logic        w_iack, w_ivec_ready;
    logic [3:0]  w_iack_lvl;
    logic [7:0]  w_ivec;
    logic        w_fti_m, w_fti_s;
    logic        w_slave_on, w_snd_on, w_cd_on, w_sys_reset, w_dev_reset, w_nmi;
    wire         w_dev_rst_n = i_rst_n && !w_dev_reset;   // SCU, VDP1, VDP2, SCSP
    logic        w_smpc_irq, w_pad_irq, w_scsp_irq, w_cd_irq, w_draw_end;
    logic        w_vblank_in, w_vblank_out, w_hblank_in, w_vblank, w_hblank, w_hres352;
    logic        w_v1_change, w_v1_vberase;

    // SMPC port
    logic        w_smpc_ready;
    logic [7:0]  w_smpc_rdat;

    // SCU CPU side, A-bus and B-bus
    logic        w_scu_ready;
    logic [31:0] w_scu_rdat;
    logic        w_a_req, w_a_we, w_a_ready;
    logic [4:0]  w_a_rgn;
    logic [24:0] w_a_ofs;
    logic [3:0]  w_a_be;
    logic [31:0] w_a_wdat, w_a_rdat;
    logic        w_b_req, w_b_we, w_b_ready;
    logic [4:0]  w_b_rgn;
    logic [24:0] w_b_ofs;
    logic [3:0]  w_b_be;
    logic [31:0] w_b_wdat, w_b_rdat;

    // B-bus and A-bus devices
    logic        w_v1_ready, w_v2_ready, w_sc_ready, w_cd_ready;
    logic [31:0] w_v1_rdat, w_v2_rdat, w_sc_rdat, w_cd_rdat;
    logic        w_spr_load, w_spr_half, w_spr_b8;
    logic        w_spr_fine, w_spr_turn;
    logic [1:0][19:0] w_spr_beg;
    logic [1:0][11:0] w_spr_stp;
    logic [8:0]  w_spr_line;
    logic [9:0]  w_spr_x;
    logic [15:0] w_spr_dat;

    //-----------------------------------------------------------------------------------
    // The SH-2s' inputs other than the bus (which ss_cbus stages), registered on
    // i_ce_sys clocks (D7): they change only on the clocks the SH-2s act on, so their
    // paths into an SH-2 have two fabric clocks, like the SH-2's own. Each arrives one
    // system clock later; FTI and NMI last at least until an i_ce_sys clock, so none is
    // lost. The SCU's vector answer holds i_ivec_ready until o_iack drops.
    // The other way, the master's vector fetch (o_iack, o_iack_lvl) is registered the
    // same way before the SCU sees it: an SH-2's outputs have two fabric clocks to a
    // device (the board's XDC), and the SCU acts on the fetch's first clock.
    // A reset is told to ss_cbus (r_m_on, r_s_on) one system clock before it reaches the
    // SH-2, so the bus is taken away before the SH-2's outputs change; its end reaches
    // both at once. Both resets last far longer than a system clock (ss_smpc).
    //-----------------------------------------------------------------------------------
    logic       r_m_on, r_s_on, r_m_rst_n, r_s_rst_n, r_nmi_n, r_fti_m, r_fti_s, r_ivec_ready, r_iack;
    logic [3:0] r_irl, r_irl_s, r_iack_lvl;
    logic [7:0] r_ivec;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_m_on <= 1'b0; r_s_on <= 1'b0;
            r_m_rst_n <= 1'b0; r_s_rst_n <= 1'b0; r_nmi_n <= 1'b1;
            r_fti_m <= 1'b1; r_fti_s <= 1'b1; r_ivec_ready <= 1'b0;
            r_irl <= '0; r_irl_s <= '0; r_ivec <= '0; r_iack <= 1'b0; r_iack_lvl <= '0;
        end else if (i_ce_sys) begin
            r_m_on       <= !w_sys_reset;
            r_s_on       <= !w_sys_reset && w_slave_on;
            r_m_rst_n    <= r_m_on || !w_sys_reset;
            r_s_rst_n    <= r_s_on || (!w_sys_reset && w_slave_on);
            r_nmi_n      <= !w_nmi;     // the pin idles high: low at reset is a manual reset (HM 4.2)
            r_fti_m      <= w_fti_m;
            r_fti_s      <= w_fti_s;
            r_irl        <= w_irl;
            r_irl_s      <= w_vblank ? 4'd6 : w_hblank ? 4'd2 : 4'd0;
            r_ivec_ready <= w_ivec_ready;
            r_ivec       <= w_ivec;
            r_iack       <= w_iack;
            r_iack_lvl   <= w_iack_lvl;
        end
    end

    //-----------------------------------------------------------------------------------
    // CPUs
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    hit_sh2 #(.MASTER(1'b1), .WBUF(1'b1)) u_sh2_master
    (   .i_clk        ( i_clk         ),
        .i_ce         ( i_ce_sys      ),
        .i_rst_n      ( r_m_rst_n     ),
        .o_bus_req    ( w_m_req[1]    ),
        .o_bus_adr    ( w_m_adr[1]    ),
        .o_bus_we     ( w_m_we[1]     ),
        .o_bus_be     ( w_m_be[1]     ),
        .o_bus_wdat   ( w_m_wdat[1]   ),
        .o_bus_burst  ( w_m_burst[1]  ),
        .i_bus_ready  ( w_m_ready[1]  ),
        .i_bus_rdat   ( w_m_rdat      ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( r_irl         ),
        .o_iack       ( w_iack        ),
        .o_iack_lvl   ( w_iack_lvl    ),
        .i_ivec_ready ( r_ivec_ready  ),
        .i_ivec       ( r_ivec        ),
        .i_nmi        ( r_nmi_n       ),
        .i_fti        ( r_fti_m       ),
        .i_dreq       ( 2'b11         ),    // inactive until Gate 3 checks the board
        .i_rxd        ( 1'b1          ), .i_sck ( 1'b1 ),         // no SCI pins wired
        .o_txd        (               ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( o_m_pc        ),
        .o_retire     (               ));

    // Slave: from outside it has V-blank IN, level 6, and H-blank IN, level 2, for as long as
    // the blank lasts, with the SH-2's own vectors H'43 and H'41 (Sega's STN-28, 2.3)
    hit_sh2 #(.MASTER(1'b0), .WBUF(1'b1)) u_sh2_slave
    (   .i_clk        ( i_clk         ),
        .i_ce         ( i_ce_sys      ),
        .i_rst_n      ( r_s_rst_n     ),
        .o_bus_req    ( w_m_req[2]    ),
        .o_bus_adr    ( w_m_adr[2]    ),
        .o_bus_we     ( w_m_we[2]     ),
        .o_bus_be     ( w_m_be[2]     ),
        .o_bus_wdat   ( w_m_wdat[2]   ),
        .o_bus_burst  ( w_m_burst[2]  ),
        .i_bus_ready  ( w_m_ready[2]  ),
        .i_bus_rdat   ( w_m_rdat      ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( r_irl_s       ),
        .o_iack       (               ),
        .o_iack_lvl   (               ),
        .i_ivec_ready ( 1'b0          ),
        .i_ivec       ( 8'd0          ),
        .i_nmi        ( 1'b1          ),    // idle high: a power-on reset, vectors 0 and 1
        .i_fti        ( r_fti_s       ),
        .i_dreq       ( 2'b11         ),    // inactive until Gate 3 checks the board
        .i_rxd        ( 1'b1          ), .i_sck ( 1'b1 ),         // no SCI pins wired
        .o_txd        (               ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( o_s_pc        ),
        .o_retire     (               ));
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // C-bus
    //-----------------------------------------------------------------------------------
    ss_cbus u_cbus
    (   .i_clk     ( i_clk     ),
        .i_ce      ( i_ce_sys  ),
        .i_rst_n   ( i_rst_n   ),
        .i_m_req   ( w_m_req   ),
        .i_m_adr   ( w_m_adr   ),
        .i_m_we    ( w_m_we    ),
        .i_m_be    ( w_m_be    ),
        .i_m_wdat  ( w_m_wdat  ),
        .i_m_burst ( {w_m_burst, 1'b0} ),   // the DMA doesn't lock the bus
        .i_dma_busy( w_dma_busy ),
        .i_m_off   ( {!r_s_on, !r_m_on, 1'b0} ),
        .o_m_ready ( w_m_ready ),
        .o_m_rdat  ( w_m_rdat  ),
        .o_req     ( w_c_req   ),
        .o_adr     ( w_c_adr   ),
        .o_we      ( w_c_we    ),
        .o_be      ( w_c_be    ),
        .o_wdat    ( w_c_wdat  ),
        .o_owner   ( o_bus_owner ),
        .i_ready   ( w_c_ready ),
        .i_rdat    ( w_c_rdat  ));

    ss_map u_map
    (   .i_adr ( w_c_adr ),
        .o_rgn ( w_rgn   ),
        .o_ofs ( w_ofs   ));

    wire sel_cmem = (w_rgn == SS_RGN_BIOS)  || (w_rgn == SS_RGN_WRAML) ||
                    (w_rgn == SS_RGN_WRAMH) || (w_rgn == SS_RGN_BACKUP);
    wire sel_smpc = (w_rgn == SS_RGN_SMPC);
    wire sel_init = (w_rgn == SS_RGN_MINIT) || (w_rgn == SS_RGN_SINIT);
    wire sel_none = (w_rgn == SS_RGN_NONE);
    wire sel_scu  = !sel_cmem && !sel_smpc && !sel_init && !sel_none;

    assign o_cmem_req  = w_c_req && sel_cmem;
    assign o_cmem_rgn  = w_rgn;
    assign o_cmem_ofs  = w_ofs[19:0];
    assign o_cmem_we   = w_c_we;
    assign o_cmem_be   = w_c_be;
    assign o_cmem_wdat = w_c_wdat;
    wire [2:0] w_burst3 = {w_m_burst, w_dma_burst};     // by master; ss_ddr answers from its line buffer
    assign o_cmem_burst = w_c_req && sel_cmem && w_burst3[o_bus_owner];

    // MINIT, written by the master, pulls the slave's FTI low, and SINIT, written by the
    // slave, the master's (Sega's ST-202, 2.2 and 5), until the next i_ce_sys
    // clock has sampled it (the write's ready comes at once, so it lasts one clock).
    logic r_fti_m_low, r_fti_s_low;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_fti_m_low <= 1'b0; r_fti_s_low <= 1'b0;
        end else begin
            if (w_c_req && w_c_we && (w_rgn == SS_RGN_SINIT)) r_fti_m_low <= 1'b1;
            else if (i_ce_sys)                                r_fti_m_low <= 1'b0;
            if (w_c_req && w_c_we && (w_rgn == SS_RGN_MINIT)) r_fti_s_low <= 1'b1;
            else if (i_ce_sys)                                r_fti_s_low <= 1'b0;
        end
    end
    assign w_fti_m = !r_fti_m_low;
    assign w_fti_s = !r_fti_s_low;

    always_comb begin
        if (sel_cmem) begin
            w_c_ready = i_cmem_ready;  w_c_rdat = i_cmem_rdat;
        end else if (sel_smpc) begin    // SMPC bytes sit on odd addresses
            w_c_ready = w_smpc_ready;  w_c_rdat = {8'h00, w_smpc_rdat, 8'h00, w_smpc_rdat};
        end else if (sel_scu) begin
            w_c_ready = w_scu_ready;   w_c_rdat = w_scu_rdat;
        end else begin                  // MINIT/SINIT and unmapped
            w_c_ready = w_c_req;       w_c_rdat = '0;
        end
    end

    //-----------------------------------------------------------------------------------
    // SMPC
    //-----------------------------------------------------------------------------------
    ss_smpc #(.SMPC_HZ(SMPC_HZ), .LONG_CLOCKS(SMPC_LONG_CLOCKS)) u_smpc
    (   .i_clk       ( i_clk       ),
        .i_ce        ( i_ce_smpc   ),
        .i_rst_n     ( i_rst_n     ),
        .i_req       ( w_c_req && sel_smpc ),
        .i_ofs       ( w_ofs[6:0]  ),
        .i_we        ( w_c_we      ),
        .i_wdat      ( w_c_be[2] ? w_c_wdat[23:16] : w_c_wdat[7:0] ),
        .o_ready     ( w_smpc_ready ),
        .o_rdat      ( w_smpc_rdat ),
        .o_slave_on  ( w_slave_on  ),
        .o_snd_on    ( w_snd_on    ),
        .o_cd_on     ( w_cd_on     ),
        .o_clk352    ( o_clk352    ),
        .o_sys_reset ( w_sys_reset ),
        .o_dev_reset ( w_dev_reset ),
        .o_nmi       ( w_nmi       ),
        .o_irq       ( w_smpc_irq  ),
        .o_pad_irq   ( w_pad_irq   ),
        .i_vblank_in ( w_vblank_in ),
        .i_pad1      ( i_pad1      ),
        .i_pad2      ( i_pad2      ),
        .i_reset_btn ( i_reset_btn ), .i_area ( i_area ));

    //-----------------------------------------------------------------------------------
    // SCU
    //-----------------------------------------------------------------------------------
    ss_scu u_scu
    (   .i_clk        ( i_clk        ),
        .i_ce         ( i_ce_sys     ),
        .i_rst_n      ( w_dev_rst_n  ),
        .i_cpu_req    ( w_c_req && sel_scu ),
        .i_cpu_rgn    ( w_rgn        ),
        .i_cpu_ofs    ( w_ofs        ),
        .i_cpu_we     ( w_c_we       ),
        .i_cpu_be     ( w_c_be       ),
        .i_cpu_wdat   ( w_c_wdat     ),
        .o_cpu_ready  ( w_scu_ready  ),
        .o_cpu_rdat   ( w_scu_rdat   ),
        .o_dma_req    ( w_m_req[0]   ),
        .o_dma_adr    ( w_m_adr[0]   ),
        .o_dma_we     ( w_m_we[0]    ),
        .o_dma_be     ( w_m_be[0]    ),
        .o_dma_wdat   ( w_m_wdat[0]  ),
        .o_dma_burst  ( w_dma_burst  ),
        .o_dma_busy   ( w_dma_busy   ),
        .i_dma_ready  ( w_m_ready[0] ),
        .i_dma_rdat   ( w_m_rdat     ),
        .o_a_req      ( w_a_req      ),
        .o_a_rgn      ( w_a_rgn      ),
        .o_a_ofs      ( w_a_ofs      ),
        .o_a_we       ( w_a_we       ),
        .o_a_be       ( w_a_be       ),
        .o_a_wdat     ( w_a_wdat     ),
        .i_a_ready    ( w_a_ready    ),
        .i_a_rdat     ( w_a_rdat     ),
        .o_b_req      ( w_b_req      ),
        .o_b_rgn      ( w_b_rgn      ),
        .o_b_ofs      ( w_b_ofs      ),
        .o_b_we       ( w_b_we       ),
        .o_b_be       ( w_b_be       ),
        .o_b_wdat     ( w_b_wdat     ),
        .i_b_ready    ( w_b_ready    ),
        .i_b_rdat     ( w_b_rdat     ),
        .i_vblank_in  ( w_vblank_in  ),
        .i_vblank_out ( w_vblank_out ),
        .i_hblank_in  ( w_hblank_in  ),
        .i_vdp1_end   ( w_draw_end   ),
        .i_scsp_irq   ( w_scsp_irq   ),
        .i_smpc_irq   ( w_smpc_irq   ),
        .i_pad_irq    ( w_pad_irq    ),
        .i_abus_irq   ( w_cd_irq     ),
        .i_abus_ivec  ( 16'h0001     ),   // the CD block: external interrupt 0 (decision C)
        .o_irl        ( w_irl        ),
        .i_iack       ( r_iack       ),
        .i_iack_lvl   ( r_iack_lvl   ),
        .o_ivec_ready ( w_ivec_ready ),
        .o_ivec       ( w_ivec       ));

    //-----------------------------------------------------------------------------------
    // A-bus: CD block on CS2, the rest to the cartridge port
    //-----------------------------------------------------------------------------------
    wire a_cd = (w_a_rgn == SS_RGN_CS2);

    assign o_cart_req  = w_a_req && !a_cd;
    assign o_cart_rgn  = w_a_rgn;
    assign o_cart_ofs  = w_a_ofs;
    assign o_cart_we   = w_a_we;
    assign o_cart_be   = w_a_be;
    assign o_cart_wdat = w_a_wdat;
    assign w_a_ready   = a_cd ? w_cd_ready : i_cart_ready;
    assign w_a_rdat    = a_cd ? w_cd_rdat  : i_cart_rdat;

    ss_cdblock #(.PERIOD(CD_PERIOD), .CMD_CLOCKS(CD_CMD_CLOCKS), .FIRMWARE(CD_FIRMWARE)) u_cdblock
    (   .i_clk          ( i_clk          ),
        .i_ce           ( i_ce_smpc      ),
        .i_rst_n        ( i_rst_n        ),
        .i_cd_on        ( w_cd_on        ),
        .i_req          ( w_a_req && a_cd ),
        .i_ofs          ( w_a_ofs[19:0]  ),
        .i_we           ( w_a_we         ),
        .i_be           ( w_a_be         ),
        .i_wdat         ( w_a_wdat       ),
        .o_ready        ( w_cd_ready     ),
        .o_rdat         ( w_cd_rdat      ),
        .o_irq          ( w_cd_irq       ),
        .o_fw_cmd       ( o_cdb_cmd      ),
        .o_fw_cr        ( o_cdb_cr       ),
        .i_fw_set       ( i_cdb_set      ),
        .i_fw_resp      ( i_cdb_resp     ),
        .i_fw_peri      ( i_cdb_peri     ),
        .i_fw_cr        ( i_cdb_cr       ),
        .i_fw_hirq      ( i_cdb_hirq     ),
        .i_rd_more      ( i_cdb_rd_more  ),
        .i_rd_valid     ( i_cdb_rd_valid ),
        .i_rd_data      ( i_cdb_rd_data  ),
        .o_rd_take      ( o_cdb_rd_take  ),
        .o_wr_valid     ( o_cdb_wr_valid ),
        .o_wr_data      ( o_cdb_wr_data  ),
        .i_wr_ready     ( i_cdb_wr_ready ));
    assign o_cdb_on = i_rst_n && w_cd_on;

    //-----------------------------------------------------------------------------------
    // B-bus: SCSP, VDP1, VDP2
    //-----------------------------------------------------------------------------------
    wire b_sc = (w_b_rgn == SS_RGN_SNDRAM) || (w_b_rgn == SS_RGN_SCSP);
    wire b_v1 = (w_b_rgn == SS_RGN_VDP1_VRAM) || (w_b_rgn == SS_RGN_VDP1_FB) ||
                (w_b_rgn == SS_RGN_VDP1_REG);
    wire b_v2 = (w_b_rgn == SS_RGN_VDP2_VRAM) || (w_b_rgn == SS_RGN_VDP2_CRAM) ||
                (w_b_rgn == SS_RGN_VDP2_REG);

    always_comb begin
        if      (b_sc) begin w_b_ready = w_sc_ready; w_b_rdat = w_sc_rdat; end
        else if (b_v1) begin w_b_ready = w_v1_ready; w_b_rdat = w_v1_rdat; end
        else if (b_v2) begin w_b_ready = w_v2_ready; w_b_rdat = w_v2_rdat; end
        else           begin w_b_ready = w_b_req;    w_b_rdat = '0;        end
    end

    ss_scsp #(.DSP(SCSP_DSP)) u_scsp
    (   .i_clk       ( i_clk       ),
        .i_ce_scsp   ( i_ce_scsp   ),
        .i_ce_68k    ( i_ce_68k    ),
        .i_rst_n     ( w_dev_rst_n ),
        .i_snd_on    ( w_snd_on    ),
        .i_b_req     ( w_b_req && b_sc ),
        .i_b_sel     ( w_b_rgn == SS_RGN_SCSP ),
        .i_b_ofs     ( w_b_ofs[18:0] ),
        .i_b_we      ( w_b_we      ),
        .i_b_be      ( w_b_be      ),
        .i_b_wdat    ( w_b_wdat    ),
        .o_b_ready   ( w_sc_ready  ),
        .o_b_rdat    ( w_sc_rdat   ),
        .o_mem_req   ( o_smem_req  ),
        .o_mem_adr   ( o_smem_adr  ),
        .o_mem_we    ( o_smem_we   ),
        .o_mem_be    ( o_smem_be   ),
        .o_mem_wdat  ( o_smem_wdat ),
        .i_mem_ready ( i_smem_ready ),
        .i_mem_rdat  ( i_smem_rdat ),
        .i_cdda_ce   ( i_cdda_ce   ),
        .i_cdda_l    ( i_cdda_l    ),
        .i_cdda_r    ( i_cdda_r    ),
        .o_smp_ce    ( o_smp_ce    ),
        .o_l         ( o_snd_l     ),
        .o_r         ( o_snd_r     ),
        .o_irq       ( w_scsp_irq  ));

    ss_vdp1 u_vdp1
    (   .i_clk       ( i_clk        ),
        .i_ce        ( i_ce_sys     ),
        .i_rst_n     ( w_dev_rst_n  ),
        .i_mem_rst_n ( i_rst_n      ),
        .i_b_req     ( w_b_req && b_v1 ),
        .i_b_sel     ( (w_b_rgn == SS_RGN_VDP1_VRAM) ? 2'd0 :
                       (w_b_rgn == SS_RGN_VDP1_FB)   ? 2'd1 : 2'd2 ),
        .i_b_ofs     ( w_b_ofs[18:0] ),
        .i_b_we      ( w_b_we       ),
        .i_b_be      ( w_b_be       ),
        .i_b_wdat    ( w_b_wdat     ),
        .o_b_ready   ( w_v1_ready   ),
        .o_b_rdat    ( w_v1_rdat    ),
        .o_mem_req   ( o_v1mem_req  ),
        .o_mem_we    ( o_v1mem_we   ),
        .o_mem_adr   ( o_v1mem_adr  ),
        .o_mem_len   ( o_v1mem_len  ),
        .o_mem_wdat  ( o_v1mem_wdat ),
        .o_mem_wstrb ( o_v1mem_wstrb ),
        .i_mem_gnt   ( i_v1mem_gnt  ),
        .i_mem_rvalid( i_v1mem_rvalid ),
        .i_mem_rlast ( i_v1mem_rlast ),
        .i_mem_rdat  ( i_v1mem_rdat ),
        .i_change    ( w_v1_change  ),
        .i_vberase   ( w_v1_vberase ),
        .i_spr_load  ( w_spr_load   ),
        .i_spr_line  ( w_spr_line   ),
        .i_spr_turn  ( w_spr_turn   ),
        .i_spr_beg   ( w_spr_beg    ),
        .i_spr_stp   ( w_spr_stp    ),
        .i_spr_half  ( w_spr_half   ),
        .i_spr_x     ( w_spr_x      ),
        .i_spr_fine  ( w_spr_fine   ),
        .o_spr_dat   ( w_spr_dat    ),
        .o_spr_b8    ( w_spr_b8     ),
        .o_draw_end  ( w_draw_end   ));

    ss_vdp2 u_vdp2
    (   .i_clk        ( i_clk        ),
        .i_ce_dot     ( i_ce_dot     ),
        .i_rst_n      ( w_dev_rst_n  ),
        .i_b_req      ( w_b_req && b_v2 ),
        .i_b_sel      ( (w_b_rgn == SS_RGN_VDP2_VRAM) ? 2'd0 :
                        (w_b_rgn == SS_RGN_VDP2_CRAM) ? 2'd1 : 2'd2 ),
        .i_b_ofs      ( w_b_ofs[18:0] ),
        .i_b_we       ( w_b_we       ),
        .i_b_be       ( w_b_be       ),
        .i_b_wdat     ( w_b_wdat     ),
        .o_b_ready    ( w_v2_ready   ),
        .o_b_rdat     ( w_v2_rdat    ),
        .o_spr_load   ( w_spr_load   ),
        .o_spr_line   ( w_spr_line   ),
        .o_spr_turn   ( w_spr_turn   ),
        .o_spr_beg    ( w_spr_beg    ),
        .o_spr_stp    ( w_spr_stp    ),
        .o_spr_half   ( w_spr_half   ),
        .o_spr_x      ( w_spr_x      ),
        .o_spr_fine   ( w_spr_fine   ),
        .i_spr_dat    ( w_spr_dat    ),
        .i_spr_b8     ( w_spr_b8     ),
        .o_vblank_in  ( w_vblank_in  ),
        .o_vblank_out ( w_vblank_out ),
        .o_hblank_in  ( w_hblank_in  ),
        .o_vblank     ( w_vblank     ),
        .o_hblank     ( w_hblank     ),
        .o_v1_change  ( w_v1_change  ),
        .o_v1_vberase ( w_v1_vberase ),
        .o_hres352    ( w_hres352    ),
        .o_pix_ce     ( o_pix_ce     ),
        .o_r          ( o_r          ),
        .o_g          ( o_g          ),
        .o_b          ( o_b          ),
        .o_hs         ( o_hs         ),
        .o_vs         ( o_vs         ),
        .o_de         ( o_de         ));

    wire unused = &{1'b0, w_hres352, w_ofs[24:20], w_b_ofs[24:19],
                    w_a_ofs[24:20]};
endmodule
`default_nettype wire
