//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_cdblock.sv
//  Module:      ss_cdblock
//  Description:
//      CD block (decision D2): the host interface the SH-2s see on A-bus CS2 (HIRQ,
//      HIRQ mask, CR1-CR4, the data transfer port), driven by our own firmware on
//      mips32_1, with sector movement from the disc image and CD audio in RTL. The disc
//      is a raw image on the SD card with a TOC header (as on the TurboDuo); the board
//      reads sectors for it. The 512 KB sector buffer is outside the module on one memory
//      port (the board puts it in DDR).
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the host registers answer as a drive with no
//      disc, in RTL; mips32_1 and the firmware replace this at Gate 10. The registers,
//      16 bits each at CS2 H'90000 (mirrored through H'9xxxx; the value is on both
//      halves of the read data):
//        DTR   H'00  data transfer: reads H'FFFF (there is no data)
//        HIRQ  H'08  interrupt flags: a write ANDs (writing 0 clears a flag)
//        HMASK H'0C  interrupt mask, read and write
//        CR1-4 H'18, H'1C, H'20, H'24: command and response
//      After reset CR1-CR4 hold "CDBLOCK" (H'0043 H'4442 H'4C4F H'434B), HIRQ and
//      HMASK H'FFFF; the signature stays until the host has read CR4 (no status report
//      before it: the BIOS checks for it after half a second; decision M, VERIFY). A
//      command: the host writes CR1-CR4 (a CR1 write marks a command
//      pending, a CR4 write starts it: CMOK clears); CMD_CLOCKS later the response is
//      in CR1-CR4 and CMOK (and the command's own flags) set; a CR4 read ends the
//      pending state. While no command is pending, every PERIOD clocks the drive
//      reports its status: CR1 = H'27FF (NODISC | PERI, repeat H'FF), CR2-CR4 = H'FFFF,
//      HIRQ |= SCDQ. The responses (status NODISC = 7; "report" = CR1 {status, H'FF},
//      CR2-CR4 H'FFFF):
//        00 get status    report
//        01 hardware info CR1 {status, 0}, CR2 H'0201, CR3 0, CR4 H'0400
//        02 get TOC       CR1 {status, 0}, CR2 H'00CC (words), CR3/4 0; DRDY
//        03 session info  CR1 {status, 0}; CR3/CR4 H'01FF/H'FFFF (CR1 low 0),
//                         H'0100/0 (1), else H'FFFF/H'FFFF; CR2 0
//        04 initialise    report; HIRQ &= H'FFE5, then ESEL
//        06 end transfer  CR1 {status, H'FF}, CR2 H'FFFF, CR3/4 0; EHST
//        48 reset select  report; ESEL
//        75 abort file    report; EFLS
//        E0 authenticate  report; EFLS
//        E1 auth status   CR1 {status, 0}, CR2 0 (not a Saturn disc), CR3/4 0
//        others           CR1 {REJECT H'FF, H'FF}, CR2-CR4 H'FFFF
//      SMPC CDOFF holds the block in reset. o_irq = |(HIRQ & HMASK).
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_cdblock
#(  parameter int PERIOD     = 66_667,           // i_ce per status report (16.7 ms at 4 MHz)
    parameter int CMD_CLOCKS = 200               // i_ce from CR4 to the response (VERIFY)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // Timing enable (the SMPC's 4 MHz)
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_cd_on,              // SMPC CDON
    //------------------------------------------//---------------------------------------
    // Host port (A-bus CS2)                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [19:0]   i_ofs,                // Offset in CS2
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables
    input  wire  [31:0]   i_wdat,               // Write data
    output logic          o_ready,              // Cycle done
    output logic [31:0]   o_rdat,               // Read data
    output logic          o_irq,                // A-bus interrupt (HIRQ & mask)
    //------------------------------------------//---------------------------------------
    // Disc image (sector reads, board side)    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_sec_req,            // Read one 2352-byte sector
    output logic [31:0]   o_sec_lba,            // Sector in the image
    input  wire           i_sec_ack,            // Request taken
    input  wire           i_sec_valid,          // One byte of the sector
    input  wire  [7:0]    i_sec_dat,            // Sector byte
    input  wire           i_sec_done,           // Sector complete
    input  wire           i_disc_present,       // An image with a valid header
    //------------------------------------------//---------------------------------------
    // Sector buffer port                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [18:0]   o_mem_adr,            // Byte address
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // CD audio out (to the SCSP's EXTS)        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cdda_ce,            // One 44.1 kHz stereo sample
    output logic [15:0]   o_cdda_l,             // Left
    output logic [15:0]   o_cdda_r              // Right
);
    localparam logic [15:0] CMOK = 16'h0001, DRDY = 16'h0002, ESEL = 16'h0040,
                            EHST = 16'h0080, EFLS = 16'h0200, SCDQ = 16'h0400;
    localparam logic [7:0]  ST_NODISC = 8'h07, ST_PERI = 8'h20, ST_REJECT = 8'hFF;
    localparam int          PW = $clog2(PERIOD + 1);
    localparam int          CW = $clog2(CMD_CLOCKS + 1);

    logic [15:0] r_hirq, r_mask, r_cr1, r_cr2, r_cr3, r_cr4, r_rd;
    logic        r_ack, r_pend, r_busy;
    logic [PW-1:0] r_per;
    logic [CW-1:0] r_cmd;
    logic [15:0] r_c1;                          // the command's CR1

    wire        w_on    = i_rst_n && i_cd_on;
    wire        w_first = i_req && !r_ack;
    wire        w_area  = (i_ofs[19:16] == 4'h9);
    wire  [3:0] w_reg   = i_ofs[5:2];
    wire [15:0] w_wd    = (i_be[3:2] != 2'b00) ? i_wdat[31:16] : i_wdat[15:0];

    // the response to the command in r_c1: {CR1, CR2, CR3, CR4, HIRQ bits}
    function automatic logic [79:0] f_resp(input logic [15:0] c1);
        logic [63:0] rep;
        rep = {ST_NODISC, 8'hFF, 16'hFFFF, 16'hFFFF, 16'hFFFF};
        unique case (c1[15:8])
            8'h00:   f_resp = {rep, 16'h0};
            8'h01:   f_resp = {ST_NODISC, 8'h00, 16'h0201, 16'h0000, 16'h0400, 16'h0};
            8'h02:   f_resp = {ST_NODISC, 8'h00, 16'h00CC, 16'h0000, 16'h0000, DRDY};
            8'h03:   f_resp = {ST_NODISC, 8'h00, 16'h0000,
                               (c1[7:0] == 8'd0) ? 32'h01FF_FFFF :
                               (c1[7:0] == 8'd1) ? 32'h0100_0000 : 32'hFFFF_FFFF, 16'h0};
            8'h04:   f_resp = {rep, ESEL};
            8'h06:   f_resp = {ST_NODISC, 8'hFF, 16'hFFFF, 16'h0000, 16'h0000, EHST};
            8'h48:   f_resp = {rep, ESEL};
            8'h75:   f_resp = {rep, EFLS};
            8'hE0:   f_resp = {rep, EFLS};
            8'hE1:   f_resp = {ST_NODISC, 8'h00, 16'h0000, 16'h0000, 16'h0000, 16'h0};
            default: f_resp = {ST_REJECT, 8'hFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'h0};
        endcase
    endfunction

    logic [79:0] w_resp;
    assign w_resp = f_resp(r_c1);

    always_ff @(posedge i_clk) begin
        if (!w_on) begin
            r_hirq <= 16'hFFFF; r_mask <= 16'hFFFF;
            r_cr1 <= 16'h0043; r_cr2 <= 16'h4442; r_cr3 <= 16'h4C4F; r_cr4 <= 16'h434B;
            // The signature counts as a result not yet read (decision M): no status
            // report overwrites it before the host's first CR4 read.
            r_ack <= 1'b0; r_pend <= 1'b1; r_busy <= 1'b0; r_rd <= '0;
            r_per <= '0; r_cmd <= '0; r_c1 <= '0;
        end else begin
            r_ack <= i_req && !r_ack;

            // the command's end and the status report, on the timing enable
            if (i_ce) begin
                if (r_busy) begin
                    if (r_cmd == CW'(CMD_CLOCKS - 1)) begin
                        r_busy <= 1'b0;
                        {r_cr1, r_cr2, r_cr3, r_cr4} <= w_resp[79:16];
                        r_hirq <= ((r_c1[15:8] == 8'h04) ? (r_hirq & 16'hFFE5) : r_hirq)
                                  | CMOK | w_resp[15:0];
                    end else
                        r_cmd <= r_cmd + CW'(1);
                end
                if (r_per == PW'(PERIOD - 1)) begin
                    r_per <= '0;
                    if (!r_pend && !r_busy) begin
                        r_cr1  <= {ST_NODISC | ST_PERI, 8'hFF};
                        r_cr2  <= 16'hFFFF; r_cr3 <= 16'hFFFF; r_cr4 <= 16'hFFFF;
                        r_hirq <= r_hirq | SCDQ;
                    end
                end else
                    r_per <= r_per + PW'(1);
            end

            // the host's cycle, on its first clock
            if (w_first) begin
                r_rd <= 16'hFFFF;
                if (w_area) begin
                    if (i_we) begin
                        unique case (w_reg)
                            4'd2: r_hirq <= r_hirq & w_wd;
                            4'd3: r_mask <= w_wd;
                            4'd6: begin r_cr1 <= w_wd; r_c1 <= w_wd; r_pend <= 1'b1; end
                            4'd7: r_cr2 <= w_wd;
                            4'd8: r_cr3 <= w_wd;
                            4'd9: begin
                                r_cr4  <= w_wd;
                                r_busy <= 1'b1;
                                r_cmd  <= '0;
                                r_hirq <= r_hirq & ~CMOK;
                            end
                            default: ;
                        endcase
                    end else begin
                        unique case (w_reg)
                            4'd2: r_rd <= r_hirq;
                            4'd3: r_rd <= r_mask;
                            4'd6: r_rd <= r_cr1;
                            4'd7: r_rd <= r_cr2;
                            4'd8: r_rd <= r_cr3;
                            4'd9: begin r_rd <= r_cr4; r_pend <= 1'b0; end
                            default: ;
                        endcase
                    end
                end
            end
        end
    end

    assign o_ready    = w_on ? r_ack : i_req;
    assign o_rdat     = w_on ? {r_rd, r_rd} : '0;
    assign o_irq      = w_on && |(r_hirq & r_mask);
    assign o_sec_req  = 1'b0;
    assign o_sec_lba  = '0;
    assign o_mem_req  = 1'b0;
    assign o_mem_adr  = '0;
    assign o_mem_we   = 1'b0;
    assign o_mem_be   = '0;
    assign o_mem_wdat = '0;
    assign o_cdda_ce  = 1'b0;
    assign o_cdda_l   = '0;
    assign o_cdda_r   = '0;

    wire unused = &{1'b0, i_ofs[15:6], i_ofs[1:0], i_be[1:0], i_sec_ack, i_sec_valid,
                    i_sec_dat, i_sec_done, i_disc_present, i_mem_ready, i_mem_rdat};
endmodule
`default_nettype wire
