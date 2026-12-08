//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_vdc.sv
//  Module:      tg16_vdc
//  Description:
//      HuC6270 video display controller, on the 21.477 MHz master clock, with its picture
//      line-doubled for a VGA monitor (as snes_vga_out): one TG16 line of 1,364 clocks is
//      two VGA lines of 682, 31.5 kHz, 263 lines a frame (59.9 Hz), no second clock domain.
//
//      CPU side (as the real chip): A1:A0 = 0/1 register select (write) or status (read),
//      2 data low, 3 data high. Registers: 00 MAWR, 01 MARR, 02 VWR/VRR, 05 CR, 06 RCR,
//      07 BXR, 08 BYR, 09 MWR, 0A HSR, 0B HDR, 0C VPR, 0D VDW, 0E VCR, 0F DCR, 10 SOUR,
//      11 DESR, 12 LENR, 13 DVSSR. A high-byte write to VWR writes VRAM[MAWR] and steps
//      MAWR, to MARR reads VRAM[MARR] into the read latch, to LENR starts a VRAM-VRAM DMA of
//      LENR + 1 words, to DVSSR asks for a SATB DMA at the next vertical blank. A high-byte
//      read of VRR steps MARR and reads ahead. Steps are CR[12:11]: 1, 32, 64 or 128.
//      Status: bit 0 sprite 0 collision, 1 sprite overflow, 2 raster
//      compare, 3 SATB DMA done, 4 VRAM DMA done, 5 vertical blank, 6 busy (DMA). A flag is
//      set only when its interrupt is enabled (CR[3:0], DCR[1:0]); IRQ1 is their OR, and a
//      status read clears them.
//
//      Display: (HDR[6:0] + 1) x 8 dots wide at the VCE's dot clock (i_dot_div: 0 = /4,
//      1 = /3, 2/3 = /2), VDW + 1 lines tall, placed by the sync and start registers as the
//      chip places it: the first display line is VSW + VDS + 3 lines after vertical sync
//      (VPR[4:0], VPR[15:8]), the first dot (HSW + HDS + 2) x 8 dots after horizontal sync
//      (HSR[4:0], HSR[14:8]). The VCE ends the frame after 263 lines, so VCR and HDE do
//      not show, and the display ends at the frame's last line at the latest. The VGA
//      picture shows TG16 lines V_REF to V_REF + 239 after vertical sync and starts H_REF
//      master clocks after horizontal sync: the defaults put the power-on registers
//      (VPR $0F02, HSR $0202, 256 dots at /4) exactly on it. The rest of the picture
//      shows the overscan color (VCE entry $100). The raster counter is 64 on the first
//      display line and counts on through vertical blank to the next one. A display line is composed during the line before it,
//      so its raster compare interrupt is raised one line before that (the CPU then has a
//      line to change BXR, BYR or CR, which are latched when the line is composed).
//      Vertical blank starts after the last display line has been shown; a requested (or,
//      with DCR[4], repeated) SATB DMA runs then. BYR: the BG row counter is loaded with
//      BYR at the start of the frame and on a BYR write, and steps before each line, so
//      the first display line (or the next after a write) shows row BYR + 1.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vdc
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         V_REF = 20,           // First TG16 line in the VGA picture, after vsync
    parameter int         H_REF = 192           // Master clocks from hsync to the picture's left edge
) ( //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU port                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cs,                 // One clock per CPU access
    input  wire           i_write,              // The access is a write
    input  wire  [1:0]    i_adr,                // A1:A0
    input  wire  [7:0]    i_wdata,              // Write data
    output logic [7:0]    o_rdat,               // Read data
    output wire           o_irq1_n,             // IRQ1, active low
    //------------------------------------------//---------------------------------------
    // Video                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]    i_dot_div,            // VCE dot clock: 0 /4, 1 /3, 2/3 /2
    output wire  [8:0]    o_pixel,              // VCE palette index
    output wire           o_pixel_active,       // Inside the VGA picture area
    output wire           o_hsync,              // Active low, aligned with o_pixel
    output wire           o_vsync,              // Active low, aligned with o_pixel
    output wire           o_frame               // Toggles at each vertical blank
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [9:0] H_LAST     = 10'd681;    // VGA line: 682 clocks
    localparam logic [9:0] V_LAST     = 10'd525;    // 526 VGA lines = 263 TG16 lines
    localparam logic [9:0] VSYNC_LINE = 10'd490;    // VGA lines 490-491: vertical sync

    localparam logic [4:0] R_MAWR = 5'h00, R_MARR = 5'h01, R_VWR = 5'h02, R_CR = 5'h05,
                           R_RCR  = 5'h06, R_BXR  = 5'h07, R_BYR = 5'h08, R_MWR = 5'h09,
                           R_HSR  = 5'h0A, R_HDR  = 5'h0B, R_VPR = 5'h0C, R_VDW = 5'h0D,
                           R_VCR  = 5'h0E, R_DCR  = 5'h0F, R_SOUR = 5'h10, R_DESR = 5'h11,
                           R_LENR = 5'h12, R_DVSSR = 5'h13;

    //-----------------------------------------------------------------------------------
    //  Registers
    //-----------------------------------------------------------------------------------
    logic [4:0]  r_ar;                          // Register select
    logic [15:0] r_mawr, r_marr, r_vwr, r_vrr, r_cr, r_rcr, r_bxr, r_byr, r_mwr;
    logic [15:0] r_hsr, r_hdr, r_vpr, r_vdw, r_vcr, r_dcr, r_sour, r_desr, r_lenr, r_dvssr;
    logic [5:0]  r_status;                      // VD DV DS RR OR CR
    logic        r_satb_req;                    // DVSSR written: SATB DMA at the next vblank
    logic        r_byr_wr;                      // BYR written since the last line
    logic        r_frame;

    // VRAM port A (CPU and VRAM DMA)
    logic        r_pf_req;                      // A read-ahead of VRAM[MARR] is wanted
    logic        r_pf_q;                        // The port read last clock was a read-ahead
    logic        r_dma;                         // VRAM DMA running
    logic        r_dma_wr;                      // Its next step writes (else reads)
    logic        r_dma_q;                       // The port read last clock was a DMA read
    logic [15:0] r_dma_dat;
    logic [16:0] r_dma_left;                    // Words still to copy
    logic [14:0] w_a_adr;
    logic        w_a_we;
    logic [15:0] w_a_wdat;
    wire  [15:0] w_a_rdat;
    wire         w_cpu_vwr;                     // VWR high byte written this clock

    // Timing
    logic [9:0]  r_h;                           // Clock in the VGA line
    logic [9:0]  r_vl;                          // VGA line
    wire  [8:0]  w_t = r_vl[9:1];               // TG16 line
    wire         w_line_start = (r_h == 10'd0) && !r_vl[0];
    logic [9:0]  r_yoff;                        // BG row of the line being composed

    // Renderer
    wire  [14:0] w_b_adr;
    wire         w_b_en;
    wire  [15:0] w_b_rdat;
    wire         w_satb_done, w_overflow, w_collision;
    logic        r_satb_go, r_comp_go;
    logic [8:0]  r_comp_k;
    logic [9:0]  r_comp_y, r_comp_bxr;

    //-----------------------------------------------------------------------------------
    //  Display window
    //-----------------------------------------------------------------------------------
    // Vertical: TG16 line t (0 = the first line of the VGA picture) is line f_real(t) after
    // vertical sync; display line k is line w_vs + k after it, w_vd lines in all.
    function automatic logic [8:0] f_real(input logic [8:0] t);
        logic [9:0] u;
        u = {1'b0, t} + 10'(V_REF);
        return (u >= 10'd263) ? 9'(u - 10'd263) : u[8:0];
    endfunction
    function automatic logic [8:0] f_k(input logic [8:0] r, input logic [8:0] vs);
        return (r >= vs) ? 9'(r - vs) : 9'(r + 9'd263 - vs);   // Lines since display start
    endfunction
    wire  [9:0]  w_vs10   = {5'd0, r_vpr[4:0]} + {2'd0, r_vpr[15:8]} + 10'd3;
    wire  [8:0]  w_vs     = (w_vs10 > 10'd262) ? 9'd262 : w_vs10[8:0];  // First display line
    wire  [9:0]  w_vdw1   = {1'b0, r_vdw[8:0]} + 10'd1;
    wire  [8:0]  w_vlim   = 9'(9'd262 - w_vs);                 // Ends by the frame's last line
    wire  [8:0]  w_vd     = (w_vdw1 > {1'b0, w_vlim}) ? w_vlim : w_vdw1[8:0];  // Display lines
    wire  [8:0]  w_vend   = 9'(w_vs + w_vd);                   // First line after the display
    wire  [8:0]  w_t1     = (w_t == 9'd262) ? 9'd0 : w_t + 9'd1; // Next TG16 line
    wire  [8:0]  w_t2     = (w_t1 == 9'd262) ? 9'd0 : w_t1 + 9'd1;
    wire  [8:0]  w_k_show = f_k(f_real(w_t),  w_vs);           // Line shown now
    wire  [8:0]  w_k_comp = f_k(f_real(w_t1), w_vs);           // Line composed now
    wire  [8:0]  w_k_rcr  = f_k(f_real(w_t2), w_vs);           // Line whose RCR is checked now
    wire         w_disp   = (w_k_show < w_vd);                 // The line shown is a display line

    // Horizontal: the first dot is (HSW + HDS + 2) x 8 dots after hsync, at 4, 3 or 2 master
    // clocks a dot; a VGA clock is two master clocks.
    wire  [10:0] w_width  = ({4'd0, r_hdr[6:0]} + 11'd1) << 3;  // Dots
    wire  [10:0] w_hst    = ({6'd0, r_hsr[4:0]} + {4'd0, r_hsr[14:8]} + 11'd2) << 3;
    wire  [13:0] w_hst_m  = (i_dot_div == 2'd0) ? {1'b0, w_hst, 2'b00} :
                            (i_dot_div == 2'd1) ? 14'({w_hst, 1'b0} + {3'd0, w_hst}) : {2'b0, w_hst, 1'b0};
    wire  [13:0] w_x0_raw = 14'({1'b0, w_hst_m[13:1]} + 14'(123) - 14'(H_REF / 2));
    wire  [9:0]  w_x0     = (w_x0_raw > 14'd681) ? 10'd681 : (w_x0_raw < 14'd1) ? 10'd1 : w_x0_raw[9:0];
    // Only the dots that fit before the VGA line ends (clock 680) are composed: the rest are
    // never seen, and the scan-out must read every composed dot to clear its sprite pixel
    wire  [9:0]  w_avail  = (w_x0 >= 10'd680) ? 10'd0 : 10'(10'd680 - w_x0);  // VGA clocks
    wire  [20:0] w_avail3 = 21'({w_avail, 1'b0} * 11'd683);   // x 2/3 (683 / 1024, rounds down)
    wire  [10:0] w_fit    = (i_dot_div == 2'd0) ? {2'b0, w_avail[9:1]} :
                            (i_dot_div == 2'd1) ? {1'b0, w_avail3[19:10]} : {1'b0, w_avail};
    wire  [10:0] w_width_c = (w_width > w_fit) ? w_fit : w_width;
    wire  [15:0] w_inc    = (r_cr[12:11] == 2'd0) ? 16'd1  : (r_cr[12:11] == 2'd1) ? 16'd32 :
                            (r_cr[12:11] == 2'd2) ? 16'd64 : 16'd128;

    //-----------------------------------------------------------------------------------
    //  CPU reads
    //-----------------------------------------------------------------------------------
    always_comb begin : READ
        case (i_adr)
            2'd0, 2'd1: o_rdat = {1'b0, r_dma, r_status};
            2'd2:       o_rdat = (r_ar == R_VWR) ? r_vrr[7:0]  : 8'h00;
            default:    o_rdat = (r_ar == R_VWR) ? r_vrr[15:8] : 8'h00;
        endcase
    end : READ

    assign o_irq1_n = ~|r_status;
    assign o_frame  = r_frame;

    //-----------------------------------------------------------------------------------
    //  VRAM port A: a CPU write first, then a read-ahead, then the DMA
    //-----------------------------------------------------------------------------------
    assign w_cpu_vwr = i_cs && i_write && (i_adr == 2'd3) && (r_ar == R_VWR);

    always_comb begin : PORT_A
        w_a_adr  = r_marr[14:0];
        w_a_we   = 1'b0;
        w_a_wdat = r_dma_dat;
        if (w_cpu_vwr) begin
            w_a_adr = r_mawr[14:0]; w_a_we = 1'b1; w_a_wdat = {i_wdata, r_vwr[7:0]};
        end else if (r_pf_req) begin
            w_a_adr = r_marr[14:0];
        end else if (r_dma && !r_dma_wr) begin
            w_a_adr = r_sour[14:0];
        end else if (r_dma && r_dma_wr) begin
            w_a_adr = r_desr[14:0]; w_a_we = 1'b1;
        end
    end : PORT_A

    //-----------------------------------------------------------------------------------
    //  Registers, DMA, interrupts, timing
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGS
        if (!i_rst_n) begin
            r_ar <= '0; r_mawr <= '0; r_marr <= '0; r_vwr <= '0; r_vrr <= '0; r_cr <= '0;
            r_rcr <= '0; r_bxr <= '0; r_byr <= '0; r_mwr <= '0; r_hsr <= 16'h0202;
            r_hdr <= 16'h031F; r_vpr <= 16'h0F02; r_vdw <= 16'h00EF; r_vcr <= 16'h0004;
            r_dcr <= '0; r_sour <= '0; r_desr <= '0; r_lenr <= '0; r_dvssr <= '0;
            r_status <= '0; r_satb_req <= 1'b0; r_byr_wr <= 1'b0; r_frame <= 1'b0;
            r_pf_req <= 1'b0; r_pf_q <= 1'b0; r_dma <= 1'b0; r_dma_wr <= 1'b0; r_dma_q <= 1'b0;
            r_dma_dat <= '0; r_dma_left <= '0;
            r_h <= '0; r_vl <= '0; r_yoff <= '0;
            r_satb_go <= 1'b0; r_comp_go <= 1'b0; r_comp_k <= '0; r_comp_y <= '0; r_comp_bxr <= '0;
        end else begin
            r_satb_go <= 1'b0;
            r_comp_go <= 1'b0;

            //---------------------------------------------------------------------------
            // Port A results
            //---------------------------------------------------------------------------
            r_pf_q  <= !w_cpu_vwr && r_pf_req;
            r_dma_q <= !w_cpu_vwr && !r_pf_req && r_dma && !r_dma_wr;
            if (r_pf_q) r_vrr <= w_a_rdat;
            if (!w_cpu_vwr && r_pf_req) r_pf_req <= 1'b0;
            if (r_dma_q) r_dma_dat <= w_a_rdat;
            if (r_dma && !w_cpu_vwr && !r_pf_req) begin
                if (!r_dma_wr) begin
                    r_dma_wr <= 1'b1;
                    r_sour   <= r_dcr[2] ? r_sour - 16'd1 : r_sour + 16'd1;
                end else if (!r_dma_q) begin             // The read's data is in r_dma_dat
                    r_dma_wr   <= 1'b0;
                    r_desr     <= r_dcr[3] ? r_desr - 16'd1 : r_desr + 16'd1;
                    r_dma_left <= r_dma_left - 17'd1;
                    if (r_dma_left == 17'd1) begin
                        r_dma <= 1'b0;
                        if (r_dcr[1]) r_status[4] <= 1'b1;
                    end
                end
            end

            //---------------------------------------------------------------------------
            // CPU accesses
            //---------------------------------------------------------------------------
            if (i_cs && !i_write && (i_adr[1] == 1'b0))
                r_status <= '0;                         // (a flag raised this clock is lost)
            if (i_cs && !i_write && (i_adr == 2'd3) && (r_ar == R_VWR)) begin
                r_marr   <= r_marr + w_inc;
                r_pf_req <= 1'b1;
            end
            if (i_cs && i_write) begin
                if (i_adr[1] == 1'b0) r_ar <= i_wdata[4:0];
                else begin
                    if (r_ar == R_BYR) r_byr_wr <= 1'b1;
                    case (r_ar)
                        R_MAWR:  if (i_adr[0]) r_mawr[15:8] <= i_wdata; else r_mawr[7:0] <= i_wdata;
                        R_MARR:  if (i_adr[0]) begin r_marr[15:8] <= i_wdata; r_pf_req <= 1'b1; end
                                 else r_marr[7:0] <= i_wdata;
                        R_VWR:   if (i_adr[0]) begin r_vwr[15:8] <= i_wdata; r_mawr <= r_mawr + w_inc; end
                                 else r_vwr[7:0] <= i_wdata;
                        R_CR:    if (i_adr[0]) r_cr[15:8]   <= i_wdata; else r_cr[7:0]   <= i_wdata;
                        R_RCR:   if (i_adr[0]) r_rcr[15:8]  <= i_wdata; else r_rcr[7:0]  <= i_wdata;
                        R_BXR:   if (i_adr[0]) r_bxr[15:8]  <= i_wdata; else r_bxr[7:0]  <= i_wdata;
                        R_BYR:   if (i_adr[0]) r_byr[15:8]  <= i_wdata; else r_byr[7:0]  <= i_wdata;
                        R_MWR:   if (i_adr[0]) r_mwr[15:8]  <= i_wdata; else r_mwr[7:0]  <= i_wdata;
                        R_HSR:   if (i_adr[0]) r_hsr[15:8]  <= i_wdata; else r_hsr[7:0]  <= i_wdata;
                        R_HDR:   if (i_adr[0]) r_hdr[15:8]  <= i_wdata; else r_hdr[7:0]  <= i_wdata;
                        R_VPR:   if (i_adr[0]) r_vpr[15:8]  <= i_wdata; else r_vpr[7:0]  <= i_wdata;
                        R_VDW:   if (i_adr[0]) r_vdw[15:8]  <= i_wdata; else r_vdw[7:0]  <= i_wdata;
                        R_VCR:   if (i_adr[0]) r_vcr[15:8]  <= i_wdata; else r_vcr[7:0]  <= i_wdata;
                        R_DCR:   if (i_adr[0]) r_dcr[15:8]  <= i_wdata; else r_dcr[7:0]  <= i_wdata;
                        R_SOUR:  if (i_adr[0]) r_sour[15:8] <= i_wdata; else r_sour[7:0] <= i_wdata;
                        R_DESR:  if (i_adr[0]) r_desr[15:8] <= i_wdata; else r_desr[7:0] <= i_wdata;
                        R_LENR:  if (i_adr[0]) begin
                                     r_lenr[15:8] <= i_wdata;
                                     r_dma <= 1'b1; r_dma_wr <= 1'b0;
                                     r_dma_left <= {1'b0, i_wdata, r_lenr[7:0]} + 17'd1;
                                 end else r_lenr[7:0] <= i_wdata;
                        R_DVSSR: if (i_adr[0]) begin r_dvssr[15:8] <= i_wdata; r_satb_req <= 1'b1; end
                                 else r_dvssr[7:0] <= i_wdata;
                        default: ;
                    endcase
                end
            end

            //---------------------------------------------------------------------------
            // Timing: 682 clocks a VGA line, two VGA lines a TG16 line
            //---------------------------------------------------------------------------
            if (r_h == H_LAST) begin
                r_h  <= '0;
                r_vl <= (r_vl == V_LAST) ? 10'd0 : r_vl + 10'd1;
            end else
                r_h <= r_h + 10'd1;

            if (w_line_start) begin
                // Raster compare, one line ahead of the composition
                if (r_cr[2] && ({1'b0, w_k_rcr} + 10'd64 == r_rcr[9:0])) r_status[2] <= 1'b1;
                // Compose the next display line
                if (w_k_comp < w_vd) begin
                    r_comp_go  <= 1'b1;
                    r_comp_k   <= w_k_comp;
                    r_comp_bxr <= r_bxr[9:0];
                    if (w_k_comp == 9'd0 || r_byr_wr) r_comp_y <= r_byr[9:0] + 10'd1;
                    else                   r_comp_y <= r_comp_y + 10'd1;
                    r_byr_wr <= 1'b0;
                end
                // Vertical blank: after the last display line has been shown
                if (f_real(w_t) == w_vend) begin
                    r_frame <= !r_frame;
                    if (r_cr[3]) r_status[5] <= 1'b1;
                    if (r_satb_req || r_dcr[4]) begin
                        r_satb_go  <= 1'b1;
                        r_satb_req <= 1'b0;
                    end
                end
            end
            if (w_satb_done && r_dcr[0]) r_status[3] <= 1'b1;
            if (w_overflow  && r_cr[1])  r_status[1] <= 1'b1;
            if (w_collision && r_cr[0])  r_status[0] <= 1'b1;
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    //  VRAM: 32K words, port A for the CPU and DMA, port B for the renderer
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  .D          ( 16                ),
        .N          ( 32768             ),
        .A          ( 15                ),
        .REGISTERED ( 1'b1              ))
    u_vram
    (   .i_aclk     ( i_clk             ), .i_arst_n ( 1'b1 ),
        .i_aadr     ( w_a_adr           ), .i_aena   ( 1'b1 ), .i_awena ( w_a_we ),
        .i_awstrb   ( 2'b11             ), .i_awdat  ( w_a_wdat ), .o_ardat ( w_a_rdat ),
        .i_bclk     ( i_clk             ), .i_brst_n ( 1'b1 ),
        .i_badr     ( w_b_adr           ), .i_bena   ( w_b_en ), .i_bwena ( 1'b0 ),
        .i_bwstrb   ( 2'b00             ), .i_bwdat  ( 16'h0000 ), .o_brdat ( w_b_rdat ));

    //-----------------------------------------------------------------------------------
    //  Renderer and scan-out
    //-----------------------------------------------------------------------------------
    tg16_vdc_render u_render
    (   .i_clk          ( i_clk             ),
        .i_rst_n        ( i_rst_n           ),
        .i_comp_go      ( r_comp_go         ),
        .i_comp_k       ( r_comp_k          ),
        .i_comp_y       ( r_comp_y          ),
        .i_comp_bxr     ( r_comp_bxr        ),
        .i_mwr          ( r_mwr[6:4]        ),
        .i_bg_en        ( r_cr[7]           ),
        .i_spr_en       ( r_cr[6]           ),
        .i_width        ( w_width_c         ),
        .i_satb_go      ( r_satb_go         ),
        .i_satb_adr     ( r_dvssr[14:0]     ),
        .o_satb_done    ( w_satb_done       ),
        .o_overflow     ( w_overflow        ),
        .o_collision    ( w_collision       ),
        .o_vram_adr     ( w_b_adr           ),
        .o_vram_en      ( w_b_en            ),
        .i_vram_dat     ( w_b_rdat          ),
        .i_h            ( r_h               ),
        .i_vl           ( r_vl              ),
        .i_disp         ( w_disp            ),
        .i_x0           ( w_x0              ),
        .i_dot_div      ( i_dot_div         ),
        .i_vsync_line   ( VSYNC_LINE        ),
        .o_pixel        ( o_pixel           ),
        .o_pixel_active ( o_pixel_active    ),
        .o_hsync        ( o_hsync           ),
        .o_vsync        ( o_vsync           ));

endmodule
`default_nettype wire
