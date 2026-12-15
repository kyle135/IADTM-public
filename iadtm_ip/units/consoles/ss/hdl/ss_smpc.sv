//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_smpc.sv
//  Module:      ss_smpc
//  Description:
//      System manager and peripheral control, at the level of its command interface
//      (decision D3): the registers at 0x010_0000 (IREG0-6, COMREG, OREG0-31, SR, SF,
//      PDR/DDR, IOSEL, EXLE), the commands MSHON, SSHON/SSHOFF, SNDON/SNDOFF, CDON/CDOFF,
//      SYSRES, CKCHG320/352, NMIREQ, RESENAB/RESDISA, INTBACK, SETTIME and SETSMEM, the
//      two pad ports and the RTC. Registers sit on odd byte addresses (i_ofs[6:1]).
//
//      Sources: Sega's SMPC User's Manual (1997): figure 1.3 (the registers, byte access
//      only), section 2.2 and tables 2.1-2.3 (the commands). See doc/SS_GATE3.md.
//
//      Commands: the SH-2 sets SF (a write sets bit 0; it can't clear it), writes the
//      IREGs, then COMREG. The command starts at once: OREG31 takes its code. When it
//      has run (CMD_CLOCKS of i_ce, the manual's 30 us minimum at the SMPC's 4 MHz) the
//      SMPC clears SF. A COMREG write while a command runs is ignored.
//
//      Gate 3 step 1: SSHON and SSHOFF hold the slave SH-2's reset (the slave is off
//      after power-on); every other command only sets OREG31 and SF. The rest of the
//      commands are step 2; INTBACK's peripheral data is Gate 9.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_smpc
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // SMPC clock enable (4 MHz class)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU port (C-bus, SMPC region)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [6:0]    i_ofs,                // Byte offset in the window
    input  wire           i_we,                 // Write
    input  wire  [7:0]    i_wdat,               // Write data (the odd byte)
    output logic          o_ready,              // Cycle done
    output logic [7:0]    o_rdat,               // Read data
    //------------------------------------------//---------------------------------------
    // System control                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_slave_on,           // SSHON/SSHOFF: slave SH-2 out of reset
    output logic          o_snd_on,             // SNDON/SNDOFF: 68000 out of reset
    output logic          o_cd_on,              // CDON/CDOFF
    output logic          o_clk352,             // CKCHG352 (1) / CKCHG320 (0)
    output logic          o_sys_reset,          // SYSRES / CKCHG: reset the system
    output logic          o_nmi,                // NMI request (1 pulls the master's pin low)
    output logic          o_irq,                // SMPC interrupt to the SCU
    output logic          o_pad_irq,            // Pad interrupt to the SCU
    //------------------------------------------//---------------------------------------
    // Peripherals                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_pad1,               // Port 1 standard pad, active-high
    input  wire  [15:0]   i_pad2,               // Port 2 standard pad, active-high
    input  wire           i_reset_btn           // Console reset button
);
    localparam int CMD_CLOCKS = 120;            // 30 us at 4 MHz

    // Register index: the byte offset's bits 6-1 (the registers sit on odd bytes).
    localparam logic [5:0] A_COMREG = 6'h0F;    // H'1F
    localparam logic [5:0] A_OREG0  = 6'h10;    // H'21, OREG0-31 to H'5F
    localparam logic [5:0] A_SR     = 6'h30;    // H'61
    localparam logic [5:0] A_SF     = 6'h31;    // H'63
    localparam logic [7:0] C_SSHON  = 8'h02;
    localparam logic [7:0] C_SSHOFF = 8'h03;

    logic [7:0]  r_ireg [7];
    logic [7:0]  r_oreg [32];
    logic        r_sf, r_busy, r_slave_on;
    logic [7:0]  r_cmd, r_sr;
    logic [7:0]  r_cnt;

    wire [5:0] w_idx = i_ofs[6:1];
    wire       w_wr  = i_req && i_we && i_ofs[0];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            for (int n = 0; n < 7; n++)  r_ireg[n] <= '0;
            for (int n = 0; n < 32; n++) r_oreg[n] <= '0;
            r_sf <= 1'b0; r_busy <= 1'b0; r_slave_on <= 1'b0;
            r_cmd <= '0; r_sr <= '0; r_cnt <= '0;
        end else begin
            if (w_wr && w_idx < 6'd7) r_ireg[w_idx[2:0]] <= i_wdat;
            if (w_wr && w_idx == A_SF) r_sf <= r_sf | i_wdat[0];
            if (w_wr && w_idx == A_COMREG && !r_busy) begin
                r_cmd      <= i_wdat;
                r_oreg[31] <= i_wdat;
                r_busy     <= 1'b1;
                r_cnt      <= 8'(CMD_CLOCKS - 1);
            end else if (r_busy && i_ce) begin
                if (r_cnt != '0) begin
                    r_cnt <= r_cnt - 8'd1;
                end else begin
                    case (r_cmd)
                        C_SSHON:  r_slave_on <= 1'b1;
                        C_SSHOFF: r_slave_on <= 1'b0;
                        default:  ;
                    endcase
                    r_busy <= 1'b0;
                    r_sf   <= 1'b0;
                end
            end
        end
    end

    always_comb begin
        o_rdat = '0;
        if (i_ofs[0]) begin
            if (w_idx >= A_OREG0 && w_idx < A_SR) o_rdat = r_oreg[5'(w_idx - A_OREG0)];
            else if (w_idx == A_SR)               o_rdat = r_sr;
            else if (w_idx == A_SF)               o_rdat = {7'd0, r_sf};
        end
    end

    assign o_ready     = i_req;
    assign o_slave_on  = r_slave_on;
    assign o_snd_on    = 1'b0;
    assign o_cd_on     = 1'b0;
    assign o_clk352    = 1'b0;
    assign o_sys_reset = 1'b0;
    assign o_nmi       = 1'b1;          // the NMI pin idles high: low as reset ends is a manual reset (HM 4.2)
    assign o_irq       = 1'b0;
    assign o_pad_irq   = 1'b0;

    wire unused = &{1'b0, i_pad1, i_pad2, i_reset_btn, r_ireg[0]};
endmodule
`default_nettype wire
