//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16.sv
//  Module:      tg16
//  Description:
//      The TurboGrafx-16 (PC Engine) console on one 21.477 MHz master clock: HuC6280 CPU
//      and PSG (tg16_system, with 8 KB work RAM and the HuCard ROM in block RAM), HuC6270
//      VDC with 64 KB of VRAM (tg16_vdc), HuC6260 VCE (tg16_vce) and one standard pad.
//      The board supplies the clock (no PLL here) and a reset synchronous to it.
//
//      Video: line-doubled to VGA from the same clock, 682 clocks a line (31.5 kHz), 526
//      lines a frame (59.9 Hz); o_vga_de marks the 512 x 480 picture (the display window
//      centered in it, overscan color around). Sync and color are aligned and registered.
//      TurboDuo (CD_ENA): the HuCard ROM holds the Super System Card 3.0, with its Super
//      RAM, CD RAM and backup RAM (tg16_system) and the CD interface (tg16_cd); the input
//      port's bit 7 reads 0 (a CD unit attached). With AC_ENA too, the Arcade Card:
//      registers at $FF:$1A00-$1AFF, its four ports also at banks $40-$43, its 2 MB RAM
//      in block RAM or (EXTERNAL_CART_ENA) on o_cart_* with o_cart_ac.
//      Pad: i_pad is the buttons, pressed = 1; with i_pad6_ena it is a six-button pad and
//      i_pad6 its III-VI. The input port reads bit 7 = 1 (no CD-ROM),
//      bit 6 = 0 (a TurboGrafx, not a PC Engine), bits 5:4 = 1, bits 3:0 the pad.
//      SuperGrafx (SGX_ENA): a second VDC with its own 64 KB of VRAM and the HuC6202
//      (tg16_vpc) mixing the two; 32 KB of work RAM. With i_sgx high the video page
//      repeats every 32 bytes: VDC 1 at $00-$07, the HuC6202 at $08-$0F, VDC 2 at
//      $10-$17, $18-$1F reads $FF; IRQ1 is either VDC's. With i_sgx low (PC Engine mode)
//      VDC 1 fills the page as on a PC Engine and is shown alone.
//      HuCard: CARTRIDGE_HEX fills the ROM at configuration; i_cart_we writes it (a loader
//      holds i_rst_n low meanwhile). With CARTRIDGE_ENA = 0, ROM_HEX is an 8 KB boot ROM
//      at bank $00 instead. With EXTERNAL_CART_ENA the HuCard (and with CD_ENA the Super
//      RAM and CD RAM) are outside, on o_cart_*: the CPU holds the address through its
//      cycle and waits while i_cart_ready is low; o_cart_ena marks the clock it would end
//      the cycle in (it ends it if i_cart_ready is high then), so a write is done once.
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter         ROM_HEX       = "",       // Boot ROM (CARTRIDGE_ENA = 0)
    parameter bit     CARTRIDGE_ENA = 1'b1,     // A HuCard ROM at banks $00-$7F
    parameter         CARTRIDGE_HEX = "",       // Its contents
    parameter integer CART_BYTES    = 1048576,  // Its size: a power of two to 1 MB, or 393216
    parameter bit     CD_ENA        = 1'b0,     // A TurboDuo: the HuCard is the System Card
    parameter bit     EXTERNAL_CART_ENA = 1'b0, // HuCard (and with CD_ENA Super RAM and CD
                                                // RAM) on the o_cart_* bus, not block RAM
    parameter bit     AC_ENA        = 1'b0,     // With CD_ENA, the Arcade Card (tg16_arcade);
                                                // its 2 MB RAM on o_cart_* with o_cart_ac
                                                // when EXTERNAL_CART_ENA
    parameter bit     SGX_ENA       = 1'b0,     // The SuperGrafx: a second VDC, the HuC6202
                                                // (tg16_vpc), 32 KB of work RAM; i_sgx is
                                                // its PC Engine / SuperGrafx switch
    localparam integer CART_A = (CART_BYTES == 393216) ? 19 : $clog2(CART_BYTES)
) ( //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // 21.477 MHz
    input  wire              i_rst_n,           // Active low, synchronous to i_clk
    //------------------------------------------//---------------------------------------
    // Pad and cartridge loader                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]       i_pad,             // Pressed = 1: Run Sel II I Left Down Right Up
    input  wire  [3:0]       i_pad6,            // Six-button pad, pressed = 1: VI V IV III
    input  wire              i_pad6_ena,        // The pad is a six-button one (its 2/6 switch)
    input  wire              i_sgx,             // SGX_ENA: 1 SuperGrafx mode, 0 PC Engine mode
    input  wire              i_hucard,          // CD_ENA: a plain HuCard, not the System Card, is in
                                                // the slot: no Super RAM, no Arcade Card
    input  wire              i_cart_we,         // HuCard ROM write
    input  wire  [CART_A-1:0] i_cart_wadr,      // Its byte address
    input  wire  [7:0]       i_cart_wdat,       // Its data
    //------------------------------------------//---------------------------------------
    // External cartridge bus (EXTERNAL_CART_ENA) // Descriptions
    //------------------------------------------//---------------------------------------
    output wire              o_cart_cs,         // A HuCard, Super RAM or CD RAM address
    output wire              o_cart_wr,         // It is a write
    output wire  [20:0]      o_cart_adr,        // Physical address
    output wire  [7:0]       o_cart_wdat,       // Write data
    input  wire  [7:0]       i_cart_rdat,       // Read data, when i_cart_ready
    input  wire              i_cart_ready,      // Low: the CPU waits
    output wire              o_cart_ena,        // The CPU ends its cycle here if ready
    output wire              o_cart_ac,         // The cycle is the Arcade Card's RAM:
                                                // o_cart_adr is its byte (AC_ENA)
    //------------------------------------------//---------------------------------------
    // Disc image, with CD_ENA (tg16_cd_drive)  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_cd_img_present,  // A disc is in the drive
    output wire              o_cd_img_req,      // One clock: read the header or a sector
    output wire              o_cd_img_hdr,      // With it: the 512-byte header
    output wire  [19:0]      o_cd_img_lba,      // With it: the sector (2352 bytes)
    input  wire              i_cd_img_valid,    // One byte of it, in order
    input  wire  [7:0]       i_cd_img_data,
    output wire  [1:0]       o_cd_play_state,   // CD audio: 0 playing, 2 paused, 3 stopped
    output wire  [19:0]      o_cd_play_lba,     // Its position
    output wire signed [11:0] o_cd_adpcm,       // ADPCM sound (after the fader; in the mix)
    output wire signed [15:0] o_cd_left,        // CD audio (after the fader; in the mix)
    output wire signed [15:0] o_cd_right,
    //------------------------------------------//---------------------------------------
    // Video, audio, status                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_vga_hsync,       // Active low
    output logic             o_vga_vsync,       // Active low
    output logic             o_vga_de,          // Inside the 512 x 480 picture
    output wire  [7:0]       o_vga_r,
    output wire  [7:0]       o_vga_g,
    output wire  [7:0]       o_vga_b,
    output wire  [9:0]       o_audio,           // PSG, unsigned
    output wire signed [15:0] o_audio_left,     // PSG left, signed (+/-24,575 at full volume);
                                                // with CD_ENA, (PSG + CD audio + 8 ADPCM) / 2
    output wire signed [15:0] o_audio_right,    // Right
    output wire              o_frame,           // Toggles at each vertical blank
    output wire  [7:0]       o_gpio             // CPU output port
);

    //-----------------------------------------------------------------------------------
    //  Signals
    //-----------------------------------------------------------------------------------
    wire        w_irq1_n, w_irq2_n;
    wire        w_cart_cs_n, w_cart_wr_n;
    assign o_cart_cs = !w_cart_cs_n;
    assign o_cart_wr = !w_cart_wr_n;
    wire signed [15:0] w_psg_left, w_psg_right;
    wire        w_cd_acc, w_cd_wr, w_bram_ena;
    wire [9:0]  w_cd_adr;
    wire [7:0]  w_cd_wdat, w_cd_rdat;
    wire [3:0]  w_pad_n;
    wire        w_video_acc, w_video_vdc_sel, w_video_wr;
    wire [2:0]  w_video_adr;
    wire [7:0]  w_video_wdat, w_vdc_rdat, w_vce_rdat;
    wire [1:0]  w_video_blk;
    wire        w_video_st;
    wire [7:0]  w_vdc1_rdat, w_vdc2_rdat, w_vpc_rdat;
    wire        w_irq1a_n, w_irq1b_n, w_st_vdc2;
    wire [8:0]  w_pixel1, w_pixel2;
    // SuperGrafx mode: which chip of the video page the access is for
    wire        w_sgx_on = SGX_ENA && i_sgx;
    wire        w_sel1   = !w_sgx_on || (w_video_st ? !w_st_vdc2 : (w_video_blk == 2'd0));
    wire        w_sel2   =  w_sgx_on && (w_video_st ?  w_st_vdc2 : (w_video_blk == 2'd2));
    wire        w_selp   =  w_sgx_on && !w_video_st && (w_video_blk == 2'd1);
    assign w_vdc_rdat = w_sel1 ? w_vdc1_rdat : w_sel2 ? w_vdc2_rdat : w_selp ? w_vpc_rdat : 8'hFF;
    assign w_irq1_n   = w_irq1a_n && (!SGX_ENA || w_irq1b_n);
    wire [1:0]  w_dot_div;
    wire [8:0]  w_pixel;
    wire        w_pixel_active, w_hsync, w_vsync;
    logic [1:0] r_hs, r_vs, r_de;               // Through the VCE's two clocks

    //-----------------------------------------------------------------------------------
    //  System: CPU, PSG, work RAM, HuCard
    //-----------------------------------------------------------------------------------
    tg16_system
    #(  .ROM_HEX            ( ROM_HEX           ),
        .CARTRIDGE_ENA      ( CARTRIDGE_ENA     ),
        .EXTERNAL_CART_ENA  ( EXTERNAL_CART_ENA ),
        .CARTRIDGE_HEX      ( CARTRIDGE_HEX     ),
        .CART_BYTES         ( CART_BYTES        ),
        .CD_ENA             ( CD_ENA            ),
        .AC_ENA             ( AC_ENA            ),
        .SGX_ENA            ( SGX_ENA           ))
    u_system
    (   .i_clk              ( i_clk             ),
        .i_rst_n            ( i_rst_n           ),
        .i_ready            ( 1'b1              ),
        .i_irq1_n           ( w_irq1_n          ),
        .i_irq2_n           ( w_irq2_n          ),
        .i_nmi_n            ( 1'b1              ),
        .i_controller       ( {!CD_ENA, 1'b0, 2'b11, w_pad_n} ),
        .i_video_rdat       ( w_video_vdc_sel ? w_vdc_rdat : w_vce_rdat ),
        .o_gpio             ( o_gpio            ),
        .o_phy_adr          (                   ),
        .o_rd_n             (                   ),
        .o_wr_n             (                   ),
        .o_video_acc        ( w_video_acc       ),
        .o_video_vdc_sel    ( w_video_vdc_sel   ),
        .o_video_wr         ( w_video_wr        ),
        .o_video_adr        ( w_video_adr       ),
        .o_video_wdat       ( w_video_wdat      ),
        .o_video_blk        ( w_video_blk       ),
        .o_video_st         ( w_video_st        ),
        .o_cart_adr         ( o_cart_adr        ),
        .o_cart_cs_n        ( w_cart_cs_n       ),
        .o_cart_rd_n        (                   ),
        .o_cart_wr_n        ( w_cart_wr_n       ),
        .o_cart_wdat        ( o_cart_wdat       ),
        .i_cart_rdat        ( i_cart_rdat       ),
        .i_cart_ready       ( i_cart_ready      ),
        .o_cart_ena         ( o_cart_ena        ),
        .o_cart_ac          ( o_cart_ac         ),
        .i_hucard           ( i_hucard          ),
        .i_cart_we          ( i_cart_we         ),
        .i_cart_wadr        ( i_cart_wadr       ),
        .i_cart_wdat        ( i_cart_wdat       ),
        .o_cd_acc           ( w_cd_acc          ),
        .o_cd_wr            ( w_cd_wr           ),
        .o_cd_adr           ( w_cd_adr          ),
        .o_cd_wdat          ( w_cd_wdat         ),
        .i_cd_rdat          ( w_cd_rdat         ),
        .i_bram_ena         ( w_bram_ena        ),
        .o_sync             (                   ),
        .o_high_speed       (                   ),
        .o_audio            ( o_audio           ),
        .o_audio_left       ( w_psg_left        ),
        .o_audio_right      ( w_psg_right       ),
        .o_debug_wram0      (                   ),
        .o_debug_wram1      (                   ));

    //-----------------------------------------------------------------------------------
    //  Sound: the PSG alone, or with CD_ENA (PSG + CD audio + 8 x ADPCM) / 2, saturated
    //-----------------------------------------------------------------------------------
    function automatic logic signed [15:0] f_mix(input logic signed [15:0] psg,
                                                 input logic signed [15:0] cd,
                                                 input logic signed [11:0] ad);
        logic signed [18:0] v;
        v = (19'(psg) + 19'(cd) + 19'(ad) * 19'sd8) >>> 1;
        return (v > 19'sd32767) ? 16'sd32767 : (v < -19'sd32768) ? -16'sd32768 : 16'(v);
    endfunction
    assign o_audio_left  = CD_ENA ? f_mix(w_psg_left,  o_cd_left,  o_cd_adpcm) : w_psg_left;
    assign o_audio_right = CD_ENA ? f_mix(w_psg_right, o_cd_right, o_cd_adpcm) : w_psg_right;

    generate
        if (CD_ENA) begin : GEN_CD
            tg16_cd u_cd
            (   .i_clk      ( i_clk             ),
                .i_rst_n    ( i_rst_n           ),
                .i_cs       ( w_cd_acc          ),
                .i_write    ( w_cd_wr           ),
                .i_adr      ( w_cd_adr          ),
                .i_wdata    ( w_cd_wdat         ),
                .o_rdat     ( w_cd_rdat         ),
                .o_irq2_n   ( w_irq2_n          ),
                .o_bram_ena ( w_bram_ena        ),
                .i_img_present ( i_cd_img_present ),
                .o_img_req     ( o_cd_img_req     ),
                .o_img_hdr     ( o_cd_img_hdr     ),
                .o_img_lba     ( o_cd_img_lba     ),
                .i_img_valid   ( i_cd_img_valid   ),
                .i_img_data    ( i_cd_img_data    ),
                .o_play_state  ( o_cd_play_state  ),
                .o_play_lba    ( o_cd_play_lba    ),
                .o_adpcm       ( o_cd_adpcm       ),
                .o_cd_left     ( o_cd_left        ),
                .o_cd_right    ( o_cd_right       ));
        end else begin : GEN_NO_CD
            assign w_cd_rdat  = 8'hFF;
            assign w_irq2_n   = 1'b1;
            assign w_bram_ena = 1'b0;
            assign o_cd_img_req = 1'b0;
            assign o_cd_img_hdr = 1'b0;
            assign o_cd_img_lba = '0;
            assign o_cd_play_state = 2'd3;
            assign o_cd_play_lba = '0;
            assign o_cd_adpcm = '0;
            assign o_cd_left  = '0;
            assign o_cd_right = '0;
            wire unused_cd = &{1'b0, w_cd_acc, w_cd_wr, w_cd_adr, w_cd_wdat, i_cd_img_present,
                               i_cd_img_valid, i_cd_img_data};
        end
    endgenerate

    tg16_controller_port u_pad
    (   .i_clk              ( i_clk             ),
        .i_rst_n            ( i_rst_n           ),
        .i_buttons          ( i_pad             ),
        .i_buttons6         ( i_pad6            ),
        .i_six              ( i_pad6_ena        ),
        .i_sel              ( o_gpio[0]         ),
        .i_clr              ( o_gpio[1]         ),
        .o_data_n           ( w_pad_n           ));

    //-----------------------------------------------------------------------------------
    //  Video
    //-----------------------------------------------------------------------------------
    tg16_vdc u_vdc
    (   .i_clk              ( i_clk             ),
        .i_rst_n            ( i_rst_n           ),
        .i_cs               ( w_video_acc && w_video_vdc_sel && w_sel1 ),
        .i_write            ( w_video_wr        ),
        .i_adr              ( w_video_adr[1:0]  ),
        .i_wdata            ( w_video_wdat      ),
        .o_rdat             ( w_vdc1_rdat       ),
        .o_irq1_n           ( w_irq1a_n         ),
        .i_dot_div          ( w_dot_div         ),
        .o_pixel            ( w_pixel1          ),
        .o_pixel_active     ( w_pixel_active    ),
        .o_hsync            ( w_hsync           ),
        .o_vsync            ( w_vsync           ),
        .o_frame            ( o_frame           ));

    generate
        if (SGX_ENA) begin : GEN_SGX
            // The second VDC: the same timing from the same clock and reset, so its
            // syncs equal the first's (not used)
            tg16_vdc u_vdc2
            (   .i_clk          ( i_clk             ),
                .i_rst_n        ( i_rst_n           ),
                .i_cs           ( w_video_acc && w_video_vdc_sel && w_sel2 ),
                .i_write        ( w_video_wr        ),
                .i_adr          ( w_video_adr[1:0]  ),
                .i_wdata        ( w_video_wdat      ),
                .o_rdat         ( w_vdc2_rdat       ),
                .o_irq1_n       ( w_irq1b_n         ),
                .i_dot_div      ( w_dot_div         ),
                .o_pixel        ( w_pixel2          ),
                .o_pixel_active (                   ),
                .o_hsync        (                   ),
                .o_vsync        (                   ),
                .o_frame        (                   ));

            tg16_vpc u_vpc
            (   .i_clk          ( i_clk             ),
                .i_rst_n        ( i_rst_n           ),
                .i_sgx          ( i_sgx             ),
                .i_cs           ( w_video_acc && w_video_vdc_sel && w_selp ),
                .i_write        ( w_video_wr        ),
                .i_adr          ( w_video_adr       ),
                .i_wdata        ( w_video_wdat      ),
                .o_rdat         ( w_vpc_rdat        ),
                .o_st_vdc2      ( w_st_vdc2         ),
                .i_dot_div      ( w_dot_div         ),
                .i_hsync        ( w_hsync           ),
                .i_pix1         ( w_pixel1          ),
                .i_pix2         ( w_pixel2          ),
                .o_pixel        ( w_pixel           ));
        end else begin : GEN_NO_SGX
            assign w_vdc2_rdat = 8'hFF;
            assign w_vpc_rdat  = 8'hFF;
            assign w_irq1b_n   = 1'b1;
            assign w_st_vdc2   = 1'b0;
            assign w_pixel2    = '0;
            assign w_pixel     = w_pixel1;
            wire unused_sgx = &{1'b0, i_sgx, w_video_blk, w_video_st, w_pixel2};
        end
    endgenerate

    tg16_vce u_vce
    (   .i_clk              ( i_clk             ),
        .i_rst_n            ( i_rst_n           ),
        .i_cpu_acc          ( w_video_acc && !w_video_vdc_sel ),
        .i_cpu_wr           ( w_video_wr        ),
        .i_cpu_adr          ( w_video_adr       ),
        .i_cpu_wdat         ( w_video_wdat      ),
        .o_cpu_rdat         ( w_vce_rdat        ),
        .o_dot_div          ( w_dot_div         ),
        .i_pixel            ( w_pixel           ),
        .i_active           ( w_pixel_active    ),
        .o_red              ( o_vga_r           ),
        .o_green            ( o_vga_g           ),
        .o_blue             ( o_vga_b           ));

    always_ff @(posedge i_clk) begin : SYNC_DELAY
        if (!i_rst_n) begin
            r_hs <= 2'b11; r_vs <= 2'b11; r_de <= 2'b00;
        end else begin
            r_hs <= {r_hs[0], w_hsync};
            r_vs <= {r_vs[0], w_vsync};
            r_de <= {r_de[0], w_pixel_active};
        end
    end : SYNC_DELAY

    assign o_vga_hsync = r_hs[1];
    assign o_vga_vsync = r_vs[1];
    assign o_vga_de    = r_de[1];

endmodule : tg16
`default_nettype wire
