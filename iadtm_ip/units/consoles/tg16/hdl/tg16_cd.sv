//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_cd.sv
//  Module:      tg16_cd
//  Description:
//      The CD-ROM² interface's registers at $FF:$1800-$1BFF and the Super System Card's
//      signature, as the TurboDuo has them (after Mednafen's pcecd.cpp), with the drive
//      (tg16_cd_drive) on its SCSI bus and the disc image behind the drive's image port
//      (FEAT-049 phase 2), the ADPCM unit (tg16_cd_adpcm, phase 3), and the fader on the CD
//      audio and the ADPCM (phase 4). There is no subchannel data yet.
//
//      Registers (A3:A0; A9:A4 are not decoded, except for the signature):
//        0  R: SCSI status, BSY 7, REQ 6, MSG 5, C/D 4, I/O 3.   W: pulses SEL, and
//              clears status bits 5 and 6
//        1  R: SCSI data bus.  W: the byte the interface drives on it
//        2  R/W: the ACK line (bit 7) and the interrupt enables (bits 6:2)
//        3  R: interrupt status (6 data ready, 5 transfer done, 4 subchannel, 3 ADPCM
//              end, 2 ADPCM half) and bit 1, the CD audio channel $1805/$1806 read; a read
//              locks the backup RAM and toggles bit 1
//        4  R/W: bit 1 the SCSI RST line; writing it set clears status bits 6:4
//        5, 6  R: CD audio sample, low and high byte: the right channel with register 3
//              bit 1 set, else the left (which is which is not yet checked against hardware)
//        7  R: subchannel FIFO (empty: 0).  W: bit 7 set unlocks the backup RAM
//        8  R: SCSI data; in the data-in phase with REQ up, the read also raises ACK,
//              which drops 45 clocks later (the BIOS's fast sector loop)
//              W: ADPCM address, low byte (9: high byte)
//        A  R/W: ADPCM data (tg16_cd_adpcm)
//        B  R/W: ADPCM DMA control: bits 1:0 not 0, each data-in byte goes to the ADPCM
//              RAM (with the automatic ACK); bit 0 clears when the status phase comes
//        C  R: ADPCM status.  D  R/W: ADPCM command.  E  W: ADPCM rate
//        F  W: fader: bit 3 fades out (from full to silent over 6 s, bit 2 set 2.5 s),
//              bit 1 set fading the ADPCM, clear the CD audio; bit 3 clear is full volume
//        9, E, F  R: 0
//      Signature: A & $0C0 == $0C0 (with A3:A2 = 0) reads $00 $AA $55 $03 by A1:A0 (the
//      Super System Card); the rest of that range reads $FF.
//      IRQ2 is asserted while (register 2 & register 3 & $7C) is not 0.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_cd #(
    parameter int SECTOR_CLKS = 349091,         // The drive's pace (see tg16_cd_drive)
    parameter int SAMPLE_CLKS = 487
) ( //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU port                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cs,                 // One clock per CPU access to $1800-$1BFF
    input  wire           i_write,              // The access is a write
    input  wire  [9:0]    i_adr,                // A9:A0
    input  wire  [7:0]    i_wdata,              // Write data
    output logic [7:0]    o_rdat,               // Read data
    output wire           o_irq2_n,             // IRQ2, active low
    output wire           o_bram_ena,           // The backup RAM is unlocked
    //------------------------------------------//---------------------------------------
    // Disc image (see tg16_cd_drive)           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_img_present,
    output wire           o_img_req,
    output wire           o_img_hdr,
    output wire  [19:0]   o_img_lba,
    input  wire           i_img_valid,
    input  wire  [7:0]    i_img_data,
    output wire  [1:0]    o_play_state,         // CD audio: 0 playing, 2 paused, 3 stopped
    output wire  [19:0]   o_play_lba,
    output wire signed [11:0] o_adpcm,          // The ADPCM unit's sound, after the fader
    output wire signed [15:0] o_cd_left,        // CD audio, after the fader
    output wire signed [15:0] o_cd_right
);

    localparam int ACK_CLKS = 45;               // $1808's automatic ACK pulse

    logic [7:0] r_db;                           // Register 1: the host's byte
    logic [7:0] r_port2;                        // Interrupt enables (bit 7 is r_ack)
    logic [7:0] r_port3;                        // Interrupt status, channel select
    logic [7:0] r_port4;                        // SCSI RST
    logic [7:0] r_port_b;                       // ADPCM DMA control
    logic       r_bram_ena;
    logic       r_ack;                          // The ACK line
    logic       r_sel;                          // SEL, one clock per $1800 write
    logic [5:0] r_ack_cnt;                      // Automatic ACK: clocks left

    wire        w_bsy, w_req, w_msg, w_cd, w_io;
    wire  [7:0] w_tdb;
    wire signed [15:0] w_cd_left, w_cd_right;
    wire signed [11:0] w_adpcm;
    wire signed [15:0] w_cd_sel = r_port3[1] ? w_cd_right : w_cd_left;
    wire        w_ready_set, w_ready_clr, w_done_set, w_done_clr;
    wire  [7:0] w_ad_buf, w_ad_status, w_ad_cmd;
    wire        w_ad_half, w_ad_end, w_ad_busy;
    wire  [7:0] w_port3 = {r_port3[7:4], w_ad_end, w_ad_half, r_port3[1:0]};
    wire        w_sig = (i_adr[7:6] == 2'b11);  // A & $18C0 == $18C0 (A12:A10 by the decode)
    // (declared before w_reg_wr/w_reg_rd use it: Questa vlog-2730)
    wire        w_reg_wr = i_cs && !w_sig && i_write;
    wire        w_reg_rd = i_cs && !w_sig && !i_write;
    // DMA: a data-in byte with REQ up and no write pending goes to the ADPCM RAM
    wire        w_dma = (r_port_b[1:0] != 2'b00) && !w_ad_busy && w_req && !r_ack &&
                        !w_cd && w_io && !(w_reg_rd && i_adr[3:0] == 4'h8);

    wire  [7:0] w_bus = w_io ? w_tdb : r_db;    // The SCSI data lines, by who drives them

    tg16_cd_drive #(
        .SECTOR_CLKS (SECTOR_CLKS),
        .SAMPLE_CLKS (SAMPLE_CLKS)
    ) u_drive (
        .i_clk         (i_clk),
        .i_rst_n       (i_rst_n),
        .i_sel         (r_sel),
        .i_ack         (r_ack),
        .i_rst         (r_port4[1]),
        .i_db          (r_db),
        .o_bsy         (w_bsy),
        .o_req         (w_req),
        .o_msg         (w_msg),
        .o_cd          (w_cd),
        .o_io          (w_io),
        .o_db          (w_tdb),
        .o_ready_set   (w_ready_set),
        .o_ready_clr   (w_ready_clr),
        .o_done_set    (w_done_set),
        .o_done_clr    (w_done_clr),
        .i_img_present (i_img_present),
        .o_img_req     (o_img_req),
        .o_img_hdr     (o_img_hdr),
        .o_img_lba     (o_img_lba),
        .i_img_valid   (i_img_valid),
        .i_img_data    (i_img_data),
        .o_play_state  (o_play_state),
        .o_play_lba    (o_play_lba),
        .o_cd_left     (w_cd_left),
        .o_cd_right    (w_cd_right)
    );

    //-----------------------------------------------------------------------------------
    //  Fader: 65536 (full) down to 0, one step every 1966 clocks (6 s) or 819 (2.5 s)
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_fader;
    logic [16:0] r_fvol;
    logic [10:0] r_fcnt;
    always_ff @(posedge i_clk) begin : FADER
        if (!i_rst_n) begin
            r_fader <= '0; r_fvol <= 17'h10000; r_fcnt <= '0;
        end else begin
            if (!r_fader[3]) begin
                r_fvol <= 17'h10000; r_fcnt <= '0;
            end else if (r_fcnt != 11'd0)
                r_fcnt <= r_fcnt - 11'd1;
            else begin
                r_fcnt <= r_fader[2] ? 11'd818 : 11'd1965;
                if (r_fvol != 17'd0) r_fvol <= r_fvol - 17'd1;
            end
            if (i_cs && !w_sig && i_write && i_adr[3:0] == 4'hF) r_fader <= i_wdata;
        end
    end : FADER
    wire [16:0] w_cd_vol = (r_fader[3] && !r_fader[1]) ? r_fvol : 17'h10000;
    wire [16:0] w_ad_vol = (r_fader[3] &&  r_fader[1]) ? r_fvol : 17'h10000;
    wire signed [33:0] w_cdl_m = w_cd_left  * signed'({1'b0, w_cd_vol});
    wire signed [33:0] w_cdr_m = w_cd_right * signed'({1'b0, w_cd_vol});
    wire signed [29:0] w_ad_m  = w_adpcm    * signed'({1'b0, w_ad_vol});
    assign o_cd_left  = 16'(w_cdl_m >>> 16);
    assign o_cd_right = 16'(w_cdr_m >>> 16);
    assign o_adpcm    = 12'(w_ad_m >>> 16);

    tg16_cd_adpcm u_adpcm (
        .i_clk        (i_clk),
        .i_rst_n      (i_rst_n),
        .i_wr_adr_lo  (w_reg_wr && i_adr[3:0] == 4'h8),
        .i_wr_adr_hi  (w_reg_wr && i_adr[3:0] == 4'h9),
        .i_wr_data    (w_reg_wr && i_adr[3:0] == 4'hA),
        .i_wr_cmd     (w_reg_wr && i_adr[3:0] == 4'hD),
        .i_wr_rate    (w_reg_wr && i_adr[3:0] == 4'hE),
        .i_rd_data    (w_reg_rd && i_adr[3:0] == 4'hA),
        .i_wdata      (i_wdata),
        .o_read_buf   (w_ad_buf),
        .o_status     (w_ad_status),
        .o_cmd        (w_ad_cmd),
        .o_half       (w_ad_half),
        .o_end        (w_ad_end),
        .i_dma_we     (w_dma),
        .i_dma_data   (w_bus),
        .o_write_busy (w_ad_busy),
        .o_sample     (w_adpcm)
    );

    //-----------------------------------------------------------------------------------
    //  Reads
    //-----------------------------------------------------------------------------------
    always_comb begin : READ
        o_rdat = 8'h00;
        if (w_sig)
            o_rdat = (i_adr[3:2] != 2'b00) ? 8'hFF :
                     (i_adr[1:0] == 2'd0) ? 8'h00 : (i_adr[1:0] == 2'd1) ? 8'hAA :
                     (i_adr[1:0] == 2'd2) ? 8'h55 : 8'h03;
        else
            case (i_adr[3:0])
                4'h0:    o_rdat = {w_bsy, w_req, w_msg, w_cd, w_io, 3'b000};
                4'h1:    o_rdat = w_bus;
                4'h2:    o_rdat = {r_ack, r_port2[6:0]};
                4'h3:    o_rdat = w_port3;
                4'h4:    o_rdat = r_port4;
                4'h5:    o_rdat = w_cd_sel[7:0];
                4'h6:    o_rdat = w_cd_sel[15:8];
                4'h8:    o_rdat = w_bus;
                4'hA:    o_rdat = w_ad_buf;
                4'hB:    o_rdat = r_port_b;
                4'hC:    o_rdat = w_ad_status;
                4'hD:    o_rdat = w_ad_cmd;
                default: o_rdat = 8'h00;
            endcase
    end : READ

    assign o_irq2_n   = ~|(r_port2 & w_port3 & 8'h7C);
    assign o_bram_ena = r_bram_ena;

    //-----------------------------------------------------------------------------------
    //  Writes, read side effects and the drive's interrupts
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGS
        if (!i_rst_n) begin
            r_db <= '0; r_port2 <= '0; r_port3 <= '0; r_port4 <= '0; r_port_b <= '0;
            r_bram_ena <= 1'b0; r_ack <= 1'b0; r_sel <= 1'b0;
            r_ack_cnt <= '0;
        end else begin
            r_sel <= 1'b0;
            // The drive's interrupt events (a CPU write in the same clock wins below)
            if (w_ready_set) r_port3[6] <= 1'b1;
            if (w_ready_clr) r_port3[6] <= 1'b0;
            if (w_done_set)  r_port3[5] <= 1'b1;
            if (w_done_clr)  r_port3[5] <= 1'b0;
            // The automatic ACK drops
            if (r_ack_cnt != 0) begin
                r_ack_cnt <= r_ack_cnt - 1'b1;
                if (r_ack_cnt == 6'd1) begin
                    r_ack <= 1'b0;
                    if (w_cd) r_port_b[0] <= 1'b0;
                end
            end
            if (w_dma) begin                            // As a $1808 read
                r_ack     <= 1'b1;
                r_ack_cnt <= 6'(ACK_CLKS);
            end
            if (i_cs && !w_sig) begin
                if (!i_write)
                    case (i_adr[3:0])
                        4'h3: begin
                            r_bram_ena  <= 1'b0;
                            r_port3[1]  <= !r_port3[1];
                        end
                        4'h8: if (w_req && !r_ack && !w_cd && w_io) begin
                            r_ack     <= 1'b1;
                            r_ack_cnt <= 6'(ACK_CLKS);
                        end
                        default: ;
                    endcase
                else
                    case (i_adr[3:0])
                        4'h0: begin
                            r_sel        <= 1'b1;
                            r_port3[6:5] <= 2'b00;
                        end
                        4'h1: r_db <= i_wdata;
                        4'h2: begin
                            r_port2   <= i_wdata;
                            r_ack     <= i_wdata[7];
                            r_ack_cnt <= '0;
                        end
                        4'h4: begin
                            r_port4 <= i_wdata;
                            if (i_wdata[1]) r_port3[6:4] <= 3'b000;
                        end
                        4'h7: if (i_wdata[7]) r_bram_ena <= 1'b1;
                        4'hB: r_port_b <= i_wdata;
                        default: ;
                    endcase
            end
        end
    end : REGS

endmodule
`default_nettype wire
