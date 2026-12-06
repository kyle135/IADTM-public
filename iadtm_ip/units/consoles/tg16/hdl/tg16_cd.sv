//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_cd.sv
//  Module:      tg16_cd
//  Description:
//      The CD-ROM² interface's registers at $FF:$1800-$1BFF and the Super System Card's
//      signature, as the TurboDuo has them (after Mednafen's pcecd.cpp), with the drive
//      (tg16_cd_drive) on its SCSI bus and the disc image behind the drive's image port
//      (FEAT-049 phase 2). There is no CD audio output, subchannel data or ADPCM yet.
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
//        5, 6  R: CD audio sample, low and high byte (0 without a drive)
//        7  R: subchannel FIFO (empty: 0).  W: bit 7 set unlocks the backup RAM
//        8  R: SCSI data; in the data-in phase with REQ up, the read also raises ACK,
//              which drops 45 clocks later (the BIOS's fast sector loop)
//        A  R: ADPCM read buffer (0)
//        B  R/W: ADPCM DMA control
//        C  R: ADPCM status (0: not playing, nothing pending)
//        D  R/W: ADPCM command (bit 7 set: reset, which reads back 0)
//        9, E, F  R: 0
//      Signature: A & $0C0 == $0C0 (with A3:A2 = 0) reads $00 $AA $55 $03 by A1:A0 (the
//      Super System Card); the rest of that range reads $FF.
//      IRQ2 is asserted while (register 2 & register 3 & $7C) is not 0.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_cd #(
    parameter int SECTOR_CLKS = 349091,         // The drive's pace (see tg16_cd_drive)
    parameter int FRAME_CLKS  = 286364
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
    output wire  [19:0]   o_play_lba
);

    localparam int ACK_CLKS = 45;               // $1808's automatic ACK pulse

    logic [7:0] r_db;                           // Register 1: the host's byte
    logic [7:0] r_port2;                        // Interrupt enables (bit 7 is r_ack)
    logic [7:0] r_port3;                        // Interrupt status, channel select
    logic [7:0] r_port4;                        // SCSI RST
    logic [7:0] r_port_b;                       // ADPCM DMA control
    logic [7:0] r_adpcm_cmd;                    // ADPCM command
    logic       r_bram_ena;
    logic       r_ack;                          // The ACK line
    logic       r_sel;                          // SEL, one clock per $1800 write
    logic [5:0] r_ack_cnt;                      // Automatic ACK: clocks left

    wire        w_bsy, w_req, w_msg, w_cd, w_io;
    wire  [7:0] w_tdb;
    wire        w_ready_set, w_ready_clr, w_done_set, w_done_clr;

    wire        w_sig = (i_adr[7:6] == 2'b11);  // A & $18C0 == $18C0 (A12:A10 by the decode)
    wire  [7:0] w_bus = w_io ? w_tdb : r_db;    // The SCSI data lines, by who drives them

    tg16_cd_drive #(
        .SECTOR_CLKS (SECTOR_CLKS),
        .FRAME_CLKS  (FRAME_CLKS)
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
        .o_play_lba    (o_play_lba)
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
                4'h3:    o_rdat = r_port3;
                4'h4:    o_rdat = r_port4;
                4'h8:    o_rdat = w_bus;
                4'hB:    o_rdat = r_port_b;
                4'hD:    o_rdat = r_adpcm_cmd;
                default: o_rdat = 8'h00;
            endcase
    end : READ

    assign o_irq2_n   = ~|(r_port2 & r_port3 & 8'h7C);
    assign o_bram_ena = r_bram_ena;

    //-----------------------------------------------------------------------------------
    //  Writes, read side effects and the drive's interrupts
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGS
        if (!i_rst_n) begin
            r_db <= '0; r_port2 <= '0; r_port3 <= '0; r_port4 <= '0; r_port_b <= '0;
            r_adpcm_cmd <= '0; r_bram_ena <= 1'b0; r_ack <= 1'b0; r_sel <= 1'b0;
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
                        4'hD: r_adpcm_cmd <= i_wdata[7] ? 8'h00 : i_wdata;
                        default: ;
                    endcase
            end
        end
    end : REGS

endmodule
`default_nettype wire
