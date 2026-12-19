//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_zed_mem.sv
//  Module:      ng_zed_mem
//  Description:
//      The Neo Geo's cartridge ROMs and system ROM in the Zynq PS DDR, for ng's six ROM
//      ports, over one AXI3 HP port (64 bits).
//
//      Clocks: ng runs on i_sclk (the master clock, 24.17 MHz); the caches, the arbiter
//      and the AXI port on i_fclk, exactly four times faster and from the same MMCM, so
//      every crossing is between related clocks and timed. i_fclk sees which of its
//      edges follows an i_sclk edge from a register toggled on i_sclk ("fresh"): a
//      request is sampled there, and an acknowledge is changed only there, so that ng
//      sees it for exactly one master clock. The M ROM's address comes straight out of the
//      Z80's logic, too long a path for one fast clock, so that port's request and
//      address are registered on i_sclk first.
//
//      DDR layout (from BASE; make program writes it with xsdb, from ng_cart_image.py):
//        +0x0000_0000  C ROM, 64 MB: one 8-byte beat per sprite tile row, as ng_sprite
//                      takes it (128 bytes a tile)
//        +0x0400_0000  P ROM, 16 MB: big-endian words, P1 then P2
//        +0x0500_0000  V ROM, 16 MB: bytes (ADPCM-A and ADPCM-B both read it)
//        +0x0600_0000  S ROM of an image made before 2026-12-19 (flag 8 clear): 128 KB
//        +0x0602_0000  M ROM, 512 KB
//        +0x0610_0000  system ROM (BIOS), 128 KB: big-endian words
//        +0x0620_0000  descriptor, 32 bytes: "IADTM-NG", then big-endian 32-bit masks:
//                      P words - 1, C tiles - 1, V bytes - 1, M bytes - 1, S tiles - 1,
//                      then the flags: D1-D0 ng's i_cart_type, D4 i_fix_banked, D8 the S
//                      ROM is at +0x0630_0000. Older images have 0 there
//        +0x0630_0000  S ROM, up to 512 KB: one 4-byte word per fix tile row, as ng_fix
//                      takes it
//      Each ROM is padded to a power of two, so its mask wraps the addresses.
//
//      Boot (after reset, the caches' tag clear and the SD card's copy, i_loading): the
//      descriptor is read; without its
//      marker o_no_rom is set and ng stays in reset. Otherwise the system ROM is copied
//      into block RAM (ng reads it with no wait), then o_run rises.
//
//      Caches (ng_zed_cache): C 64 KB of whole tiles (16-beat WRAP bursts: the row asked
//      for comes first), S 8 KB, P 16 KB, M 4 KB, ADPCM-A 4 KB, ADPCM-B 4 KB (4-beat
//      lines). A hit answers two master clocks after the request, and one later for the
//      M ROM, which costs the Z80 no time (ng_zmc allows for it).
//      Arbiter: fixed priority C, S, ADPCM-A, ADPCM-B, M, P, boot; up to four bursts
//      outstanding, all with ID 0, so the beats come back in order and go to the cache
//      whose burst is oldest.
//      Reset: i_frst_n must not fall while a burst is outstanding (its beats would reach
//      the new state): the board raises i_hold, waits for o_idle, then resets.
//      Errors: an AXI read response other than OKAY sets o_err (sticky). A port that
//      never answers (ps7_init not run) leaves o_run low.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_zed_mem
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] BASE = 32'h1000_0000
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sclk,               // [CLK] Master clock
    input  wire           i_fclk,               // [CLK] 4 x i_sclk, in phase
    input  wire           i_frst_n,             // On i_fclk: configuration and the PS
    output logic          o_run,                // On i_sclk: the system ROM is in, ng may run
    output logic          o_no_rom,             // On i_sclk: no descriptor
    output logic          o_err,                // On i_sclk: AXI error
    output logic [1:0]    o_cart_type,          // On i_sclk: ng's i_cart_type
    output logic          o_fix_banked,         // On i_sclk: ng's i_fix_banked
    input  wire           i_hold,               // On i_fclk: start no more bursts
    output logic          o_idle,               // On i_fclk: no burst outstanding
    input  wire           i_loading,            // On i_fclk: the DDR is still being written
    //------------------------------------------//---------------------------------------
    // ng's ROM ports (i_sclk)                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_prom_req,
    input  wire  [23:1]   i_prom_adr,
    output logic          o_prom_ack,
    output logic [15:0]   o_prom_dat,
    input  wire  [16:1]   i_srom_adr,           // System ROM: data one clock later
    output logic [15:0]   o_srom_dat,
    input  wire           i_mrom_req,
    input  wire  [18:0]   i_mrom_adr,
    output logic          o_mrom_ack,
    output logic [7:0]    o_mrom_dat,
    input  wire           i_fix_req,
    input  wire  [16:0]   i_fix_adr,
    output logic          o_fix_ack,
    output logic [31:0]   o_fix_dat,
    input  wire           i_crom_req,
    input  wire  [23:0]   i_crom_adr,
    output logic          o_crom_ack,
    output logic [63:0]   o_crom_dat,
    input  wire           i_vrom_req,
    input  wire  [23:0]   i_vrom_adr,
    output logic          o_vrom_ack,
    output logic [7:0]    o_vrom_dat,
    input  wire           i_vromb_req,
    input  wire  [23:0]   i_vromb_adr,
    output logic          o_vromb_ack,
    output logic [7:0]    o_vromb_dat,
    //------------------------------------------//---------------------------------------
    // AXI3 master read channels (i_fclk)       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready
);

    localparam logic [31:0] C_BASE = BASE + 32'h0000_0000;
    localparam logic [31:0] P_BASE = BASE + 32'h0400_0000;
    localparam logic [31:0] V_BASE = BASE + 32'h0500_0000;
    localparam logic [31:0] S_BASE = BASE + 32'h0600_0000;
    localparam logic [31:0] M_BASE = BASE + 32'h0602_0000;
    localparam logic [31:0] B_BASE = BASE + 32'h0610_0000;
    localparam logic [31:0] D_BASE = BASE + 32'h0620_0000;
    localparam int          NP     = 7;          // Arbiter ports: C S VA VB M P boot
    localparam logic [63:0] MARK   = 64'h474E_2D4D_5444_4149;  // "IADTM-NG", byte 0 low

    //-----------------------------------------------------------------------------------
    // Clock phase: "fresh" is the fast clock cycle that follows a master clock edge
    //-----------------------------------------------------------------------------------
    logic                 r_stog = 1'b0;
    logic [1:0]           r_ftog;
    always_ff @(posedge i_sclk) r_stog <= !r_stog;
    always_ff @(posedge i_fclk) r_ftog <= {r_ftog[0], r_stog};
    wire                  w_fresh = r_ftog[0] ^ r_ftog[1];

    //-----------------------------------------------------------------------------------
    // Boot state and the descriptor's masks (fast clock; static once running)
    //-----------------------------------------------------------------------------------
    logic [22:0]          r_pmask;              // P words - 1
    logic [18:0]          r_cmask;              // C tiles - 1
    logic [23:0]          r_vmask;
    logic [18:0]          r_mmask;
    logic [13:0]          r_smask;              // S tiles - 1
    logic [1:0]           r_cart_type;          // The flags
    logic                 r_fix_banked;
    logic                 r_s_high;

    //-----------------------------------------------------------------------------------
    // The ports: requests sampled when fresh, acknowledges changed when fresh
    //-----------------------------------------------------------------------------------
    // Requests and their addresses, as sampled
    logic                 q_preq, q_mreq, q_freq, q_creq, q_areq, q_breq;
    logic [23:1]          q_padr;
    logic [18:0]          q_madr;
    logic [16:0]          q_fadr;
    logic [23:0]          q_cadr, q_aadr, q_badr;
    // The M ROM request, first on the master clock: its address is the Z80's, combinational
    logic                 r_mreq = 1'b0;
    logic [18:0]          r_madr;
    always_ff @(posedge i_sclk) begin : MROM_REQ
        r_mreq <= i_mrom_req;  r_madr <= i_mrom_adr;
    end : MROM_REQ
    always_ff @(posedge i_fclk) begin : SAMPLE
        q_preq <= i_prom_req;  q_padr <= i_prom_adr;
        q_mreq <= r_mreq;      q_madr <= r_madr;
        q_freq <= i_fix_req;   q_fadr <= i_fix_adr;
        q_creq <= i_crom_req;  q_cadr <= i_crom_adr;
        q_areq <= i_vrom_req;  q_aadr <= i_vrom_adr;
        q_breq <= i_vromb_req; q_badr <= i_vromb_adr;
    end : SAMPLE

    // Byte addresses in each region
    wire  [23:0]          w_p_adr = {q_padr & r_pmask, 1'b0};
    wire  [18:0]          w_m_adr = q_madr & r_mmask;
    wire  [18:0]          w_s_adr = {q_fadr[16:3] & r_smask, q_fadr[2:0], 2'b00};
    wire  [18:0]          w_c_tile = q_cadr[22:4] & r_cmask;   // Tiles beyond 2^19: wrapped
    wire  [25:0]          w_c_adr  = {w_c_tile, q_cadr[3:0], 3'b000};
    wire  [23:0]          w_a_adr = q_aadr & r_vmask;
    wire  [23:0]          w_b_adr = q_badr & r_vmask;

    // Cache side
    wire  [NP-1:0]        w_ar_req, w_ar_ack, w_r_valid, w_ready;
    wire  [31:0]          w_ar_addr  [NP];
    wire  [3:0]           w_ar_len   [NP];
    wire  [1:0]           w_ar_burst [NP];
    wire  [5:0]           w_ack;
    wire  [63:0]          w_beat [6];
    logic                 r_running;            // Fast side: ng may make requests

    // Each cache's request and address
    wire  [5:0]           w_req = {q_preq, q_mreq, q_breq, q_areq, q_freq, q_creq} &
                                  {6{w_fresh && r_running}};

    ng_zed_cache #( .AW(26), .LINE_LG(7), .IDX_W(9), .BASE(C_BASE), .WRAP(1'b1) ) u_c (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[0] ),
        .i_req ( w_req[0] ), .i_adr ( w_c_adr ), .o_ack ( w_ack[0] ), .o_beat ( w_beat[0] ),
        .o_ar_req ( w_ar_req[0] ), .o_ar_addr ( w_ar_addr[0] ), .o_ar_len ( w_ar_len[0] ),
        .o_ar_burst ( w_ar_burst[0] ), .i_ar_ack ( w_ar_ack[0] ),
        .i_r_valid ( w_r_valid[0] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));
    // The S ROM's region starts 3 MB further up unless the image is an old one
    wire  [31:0]          w_s_ar_addr;
    assign w_ar_addr[1] = w_s_ar_addr | (r_s_high ? 32'h0030_0000 : 32'd0);
    ng_zed_cache #( .AW(19), .LINE_LG(5), .IDX_W(8), .BASE(S_BASE) ) u_s (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[1] ),
        .i_req ( w_req[1] ), .i_adr ( w_s_adr ), .o_ack ( w_ack[1] ), .o_beat ( w_beat[1] ),
        .o_ar_req ( w_ar_req[1] ), .o_ar_addr ( w_s_ar_addr ), .o_ar_len ( w_ar_len[1] ),
        .o_ar_burst ( w_ar_burst[1] ), .i_ar_ack ( w_ar_ack[1] ),
        .i_r_valid ( w_r_valid[1] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));
    ng_zed_cache #( .AW(24), .LINE_LG(5), .IDX_W(7), .BASE(V_BASE) ) u_va (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[2] ),
        .i_req ( w_req[2] ), .i_adr ( w_a_adr ), .o_ack ( w_ack[2] ), .o_beat ( w_beat[2] ),
        .o_ar_req ( w_ar_req[2] ), .o_ar_addr ( w_ar_addr[2] ), .o_ar_len ( w_ar_len[2] ),
        .o_ar_burst ( w_ar_burst[2] ), .i_ar_ack ( w_ar_ack[2] ),
        .i_r_valid ( w_r_valid[2] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));
    ng_zed_cache #( .AW(24), .LINE_LG(5), .IDX_W(7), .BASE(V_BASE) ) u_vb (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[3] ),
        .i_req ( w_req[3] ), .i_adr ( w_b_adr ), .o_ack ( w_ack[3] ), .o_beat ( w_beat[3] ),
        .o_ar_req ( w_ar_req[3] ), .o_ar_addr ( w_ar_addr[3] ), .o_ar_len ( w_ar_len[3] ),
        .o_ar_burst ( w_ar_burst[3] ), .i_ar_ack ( w_ar_ack[3] ),
        .i_r_valid ( w_r_valid[3] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));
    ng_zed_cache #( .AW(19), .LINE_LG(5), .IDX_W(7), .BASE(M_BASE) ) u_m (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[4] ),
        .i_req ( w_req[4] ), .i_adr ( w_m_adr ), .o_ack ( w_ack[4] ), .o_beat ( w_beat[4] ),
        .o_ar_req ( w_ar_req[4] ), .o_ar_addr ( w_ar_addr[4] ), .o_ar_len ( w_ar_len[4] ),
        .o_ar_burst ( w_ar_burst[4] ), .i_ar_ack ( w_ar_ack[4] ),
        .i_r_valid ( w_r_valid[4] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));
    ng_zed_cache #( .AW(24), .LINE_LG(5), .IDX_W(9), .BASE(P_BASE) ) u_p (
        .i_clk ( i_fclk ), .i_rst_n ( i_frst_n ), .o_ready ( w_ready[5] ),
        .i_req ( w_req[5] ), .i_adr ( w_p_adr ), .o_ack ( w_ack[5] ), .o_beat ( w_beat[5] ),
        .o_ar_req ( w_ar_req[5] ), .o_ar_addr ( w_ar_addr[5] ), .o_ar_len ( w_ar_len[5] ),
        .o_ar_burst ( w_ar_burst[5] ), .i_ar_ack ( w_ar_ack[5] ),
        .i_r_valid ( w_r_valid[5] ), .i_r_data ( i_rdata ), .i_r_last ( i_rlast ));

    // The unit each port wants out of its beat. The low address bits stay as sampled:
    // the port holds its address until the acknowledge, and the next request comes after.
    logic [2:0]           r_p_off, r_m_off, r_a_off, r_b_off;
    logic                 r_s_half;
    always_ff @(posedge i_fclk) begin : OFFSETS
        if (w_req[1]) r_s_half <= w_s_adr[2];
        if (w_req[2]) r_a_off  <= w_a_adr[2:0];
        if (w_req[3]) r_b_off  <= w_b_adr[2:0];
        if (w_req[4]) r_m_off  <= w_m_adr[2:0];
        if (w_req[5]) r_p_off  <= w_p_adr[2:0];
    end : OFFSETS

    function automatic logic [15:0] be_word(input logic [63:0] b, input logic [2:0] off);
        be_word = {b[8*off +: 8], b[8*(off + 3'd1) +: 8]};
    endfunction

    // Acknowledges: kept until the next fresh cycle, then shown for one master clock
    logic [5:0]           r_pend;
    logic [63:0]          r_cdat;
    logic [31:0]          r_fdat;
    logic [15:0]          r_pdat;
    logic [7:0]           r_mdat, r_adat, r_bdat;
    logic [5:0]           r_sack;
    always_ff @(posedge i_fclk) begin : ACKS
        if (w_ack[0]) r_cdat <= w_beat[0];
        if (w_ack[1]) r_fdat <= w_beat[1][32*r_s_half +: 32];
        if (w_ack[2]) r_adat <= w_beat[2][8*r_a_off +: 8];
        if (w_ack[3]) r_bdat <= w_beat[3][8*r_b_off +: 8];
        if (w_ack[4]) r_mdat <= w_beat[4][8*r_m_off +: 8];
        if (w_ack[5]) r_pdat <= be_word(w_beat[5], r_p_off);
        if (!i_frst_n) begin
            r_pend <= '0; r_sack <= '0;
        end
        else if (w_fresh) begin
            r_sack <= r_pend | w_ack;
            r_pend <= '0;
        end
        else
            r_pend <= r_pend | w_ack;
    end : ACKS

    assign o_crom_ack  = r_sack[0]; assign o_crom_dat  = r_cdat;
    assign o_fix_ack   = r_sack[1]; assign o_fix_dat   = r_fdat;
    assign o_vrom_ack  = r_sack[2]; assign o_vrom_dat  = r_adat;
    assign o_vromb_ack = r_sack[3]; assign o_vromb_dat = r_bdat;
    assign o_mrom_ack  = r_sack[4]; assign o_mrom_dat  = r_mdat;
    assign o_prom_ack  = r_sack[5]; assign o_prom_dat  = r_pdat;

    //-----------------------------------------------------------------------------------
    // Boot: the descriptor, then the system ROM into block RAM
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { B_WAIT, B_DESC_AR, B_DESC, B_BIOS_AR, B_BIOS, B_RUN, B_NONE } boot_t;
    boot_t                r_boot;
    logic [1:0]           r_dbeat;
    logic                 r_mark_ok;
    logic [13:0]          r_bios_beat;          // 16,384 beats of 8 bytes
    logic [63:0]          r_bios [0:16383];

    assign w_ar_req[6]   = (r_boot == B_DESC_AR) || (r_boot == B_BIOS_AR);
    assign w_ar_addr[6]  = (r_boot == B_DESC_AR) ? D_BASE : B_BASE + 32'({r_bios_beat, 3'd0});
    assign w_ar_len[6]   = (r_boot == B_DESC_AR) ? 4'd3 : 4'd15;
    assign w_ar_burst[6] = 2'b01;
    assign w_ready[6]    = 1'b1;

    function automatic logic [31:0] be32(input logic [31:0] le);
        be32 = {le[7:0], le[15:8], le[23:16], le[31:24]};
    endfunction

    always_ff @(posedge i_fclk) begin : BIOS_WRITE
        if (r_boot == B_BIOS && w_r_valid[6]) r_bios[r_bios_beat] <= i_rdata;
    end : BIOS_WRITE

    always_ff @(posedge i_fclk) begin : BOOT
        if (!i_frst_n) begin
            r_boot      <= B_WAIT;
            r_dbeat     <= '0;
            r_mark_ok   <= 1'b0;
            r_bios_beat <= '0;
            r_running   <= 1'b0;
            r_pmask <= '0; r_cmask <= '0; r_vmask <= '0; r_mmask <= '0; r_smask <= '0;
            r_cart_type <= '0; r_fix_banked <= 1'b0; r_s_high <= 1'b0;
        end
        else case (r_boot)
            B_WAIT:    if (&w_ready && !i_loading) r_boot <= B_DESC_AR;
            B_DESC_AR: if (w_ar_ack[6]) r_boot <= B_DESC;
            B_DESC:    if (w_r_valid[6]) begin
                r_dbeat <= r_dbeat + 2'd1;
                case (r_dbeat)
                    2'd0: r_mark_ok <= (i_rdata == MARK);
                    2'd1: begin r_pmask <= 23'(be32(i_rdata[31:0])); r_cmask <= 19'(be32(i_rdata[63:32])); end
                    2'd2: begin r_vmask <= 24'(be32(i_rdata[31:0])); r_mmask <= 19'(be32(i_rdata[63:32])); end
                    default: begin
                        r_smask      <= 14'(be32(i_rdata[31:0]));
                        r_cart_type  <= i_rdata[57:56];     // The flags' last byte
                        r_fix_banked <= i_rdata[60];
                        r_s_high     <= i_rdata[48];        // ... and the one before
                    end
                endcase
                if (i_rlast) r_boot <= r_mark_ok ? B_BIOS_AR : B_NONE;
            end
            B_BIOS_AR: if (w_ar_ack[6]) r_boot <= B_BIOS;
            B_BIOS:    if (w_r_valid[6]) begin
                r_bios_beat <= r_bios_beat + 1'b1;
                if (i_rlast) r_boot <= (r_bios_beat == 14'h3FFF) ? B_RUN : B_BIOS_AR;
            end
            B_RUN:     r_running <= 1'b1;
            default:   ;
        endcase
    end : BOOT

    // ng's side of the system ROM: the word one master clock after its address
    logic [63:0]          r_bios_q;
    logic [1:0]           r_srom_sel;
    always_ff @(posedge i_sclk) begin : BIOS_READ
        r_bios_q   <= r_bios[i_srom_adr[16:3]];
        r_srom_sel <= i_srom_adr[2:1];
    end : BIOS_READ
    assign o_srom_dat = be_word(r_bios_q, {r_srom_sel, 1'b0});

    //-----------------------------------------------------------------------------------
    // Arbiter
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_ar_id;
    logic [2:0]           r_fifo [0:3];          // Ports of the bursts outstanding
    logic [1:0]           r_wp, r_rp;
    logic [2:0]           r_out;                // Bursts outstanding
    logic                 r_rerr;

    // The lowest port asking
    logic [2:0]           c_pick;
    logic                 c_any;
    always_comb begin
        c_any = 1'b0; c_pick = '0;
        for (int i = NP - 1; i >= 0; i--)
            if (w_ar_req[i]) begin c_any = 1'b1; c_pick = 3'(i); end
    end

    wire                  w_ar_hs = o_arvalid && i_arready;
    wire                  w_r_hs  = i_rvalid && o_rready;
    wire  [2:0]           w_head  = r_fifo[r_rp];

    for (genvar i = 0; i < NP; i++) begin : g_route
        assign w_ar_ack[i]  = w_ar_hs && (r_ar_id == 3'(i));
        assign w_r_valid[i] = w_r_hs && (w_head == 3'(i));
    end

    assign o_rready = 1'b1;

    always_ff @(posedge i_fclk) begin : ARBITER
        if (!i_frst_n) begin
            o_arvalid <= 1'b0;
            r_wp <= '0; r_rp <= '0; r_out <= '0; r_rerr <= 1'b0;
        end
        else begin
            // A new burst once the last address is taken (that port's request has
            // dropped by then) and fewer than four are outstanding
            if (w_ar_hs) o_arvalid <= 1'b0;
            else if (!o_arvalid && c_any && r_out < 3'd4 && !i_hold) begin
                o_arvalid <= 1'b1;
                r_ar_id   <= c_pick;
                o_araddr  <= w_ar_addr[c_pick];
                o_arlen   <= w_ar_len[c_pick];
                o_arburst <= w_ar_burst[c_pick];
            end
            if (w_ar_hs) begin
                r_fifo[r_wp] <= r_ar_id;
                r_wp         <= r_wp + 2'd1;
            end
            if (w_r_hs && i_rlast) r_rp <= r_rp + 2'd1;
            r_out <= r_out + 3'(w_ar_hs) - 3'(w_r_hs && i_rlast);
            if (w_r_hs && i_rresp != 2'b00) r_rerr <= 1'b1;
        end
    end : ARBITER

    assign o_idle = (r_out == 3'd0) && !o_arvalid;

    //-----------------------------------------------------------------------------------
    // Status to the master clock
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_sclk) begin : STATUS
        o_run    <= r_running;
        o_no_rom <= (r_boot == B_NONE);
        o_err    <= r_rerr;
        o_cart_type  <= r_cart_type;
        o_fix_banked <= r_fix_banked;
    end : STATUS

endmodule : ng_zed_mem
`default_nettype wire
