//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_smpc.sv
//  Module:      ss_smpc
//  Description:
//      System manager and peripheral control, at the level of its command interface
//      (decision D3): the registers at 0x010_0000 (IREG0-6, COMREG, OREG0-31, SR, SF),
//      the commands of the manual's tables 2.1-2.3, the RTC, SMEM and the reset button.
//      Registers sit on odd byte addresses (i_ofs[6:1]). The pad ports (PDR, DDR,
//      IOSEL, EXLE) and INTBACK's peripheral data are Gate 9.
//
//      Sources: Sega's SMPC User's Manual (1997): figure 1.3 (the registers, byte access
//      only), section 2.2 (issuing a command), sections 2.3-2.5 (each command, its time
//      and its result) and figure 3.13 (SR). See doc/SS_GATE3.md, step 2.
//
//      Commands: the SH-2 sets SF (a write sets bit 0; it can't clear it), writes the
//      IREGs, then COMREG. The command starts at once: OREG31 takes its code. When it
//      has run (the manual's minimum time, counted on i_ce at the SMPC's 4 MHz) the
//      SMPC clears SF. A COMREG write while a command runs is ignored.
//
//        H'00 MSHON     30 us   nothing to do (the master is on)
//        H'02 SSHON     30 us   the slave SH-2 out of reset (at the end)
//        H'03 SSHOFF    30 us   the slave SH-2 into reset (at the end)
//        H'06 SNDON     30 us   the 68000 out of reset
//        H'07 SNDOFF    30 us   the 68000 into reset
//        H'08 CDON      40 us   o_cd_on (the CD block is on after power-on)
//        H'09 CDOFF     40 us
//        H'0D SYSRES    LONG    o_sys_reset and o_dev_reset for the whole command; the
//                               slave and the 68000 are off from its start; the master
//                               starts again from its power-on vector at its end
//        H'0E CKCHG352  LONG    the slave and the 68000 off and o_dev_reset from its
//        H'0F CKCHG320          start; at its end o_clk352 changes and the master gets
//                               an NMI (decision C). The master is not reset.
//        H'10 INTBACK   300 us  with IREG0 bit 0, the status in OREG0-15 and SR = H'40
//                               with RESB; then the SMPC interrupt (o_irq, one i_ce)
//        H'16 SETTIME   70 us   the RTC from IREG0-6; STE set
//        H'17 SETSMEM   40 us   SMEM1-4 from IREG0-3
//        H'18 NMIREQ    30 us   an NMI to the master at the end
//        H'19 RESENAB   30 us   the reset button's NMI enabled
//        H'1A RESDISA   30 us   disabled (the power-on state, decision E)
//        other          30 us   OREG31 and SF only
//
//      LONG is the manual's "100 ms + alpha" (LONG_CLOCKS; a bench shortens it).
//
//      INTBACK's status (manual section 2.4): OREG0 = STE, RESD; OREG1-7 = the RTC;
//      OREG8 = 0 (no cartridge code); OREG9 = AREA; OREG10 = DOTSEL, 1, 1, MSHNMI (0),
//      1, SYSRES (0), SNDRES (1 = the 68000 runs); OREG11 = CDRES (1 = the CD is on);
//      OREG12-15 = SMEM1-4. An INTBACK without IREG0 bit 0 changes no OREG but OREG31.
//
//      The RTC counts seconds (SMPC_HZ clocks of i_ce each) from the cold-reset time,
//      Friday 1993-12-31 23:59:59, in BCD (the month and the day of the week in hex),
//      with leap years by the Gregorian rule. SETTIME restarts the second. SMEM and
//      the RTC keep their values over SYSRES (only i_rst_n, the cold reset, clears
//      them).
//
//      The reset button: SR's RESB is the button at the last V-blank start. With the
//      NMI enabled (RESENAB), the button held for 3 V-blank starts gives one NMI.
//
//      o_nmi lasts one SMPC clock (from one i_ce to the next), so every i_ce_sys clock
//      the master's pin is sampled in sees it for long enough.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_smpc
#(  parameter int          SMPC_HZ     = 4_000_000, // i_ce per RTC second
    parameter int          LONG_CLOCKS = 400_000,   // SYSRES and CKCHG (100 ms)
    parameter logic [3:0]  AREA        = 4'h4       // OREG9: H'4 North America
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // SMPC clock enable (4 MHz class)
    input  wire           i_rst_n,              // Active-low synchronous reset (cold)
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
    output logic          o_sys_reset,          // SYSRES: the master and every device
    output logic          o_dev_reset,          // SYSRES, CKCHG: SCU, VDP1, VDP2, SCSP
    output logic          o_nmi,                // NMI request (1 pulls the master's pin low)
    output logic          o_irq,                // SMPC interrupt to the SCU (one i_ce)
    output logic          o_pad_irq,            // Pad interrupt to the SCU
    //------------------------------------------//---------------------------------------
    // Peripherals and video timing             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank_in,          // VDP2: V-blank start (one clock)
    input  wire  [15:0]   i_pad1,               // Port 1 standard pad, active-high
    input  wire  [15:0]   i_pad2,               // Port 2 standard pad, active-high
    input  wire           i_reset_btn           // Console reset button, 1 = pressed
);
    localparam int T_SHORT   = 120;             // 30 us at 4 MHz
    localparam int T_40US    = 160;
    localparam int T_70US    = 280;
    localparam int T_INTBACK = 1200;            // "about 300 us" (manual 2.2)

    // Register index: the byte offset's bits 6-1 (the registers sit on odd bytes).
    localparam logic [5:0] A_COMREG = 6'h0F;    // H'1F
    localparam logic [5:0] A_OREG0  = 6'h10;    // H'21, OREG0-31 to H'5F
    localparam logic [5:0] A_SR     = 6'h30;    // H'61
    localparam logic [5:0] A_SF     = 6'h31;    // H'63

    localparam logic [7:0] C_MSHON    = 8'h00, C_SSHON   = 8'h02, C_SSHOFF   = 8'h03;
    localparam logic [7:0] C_SNDON    = 8'h06, C_SNDOFF  = 8'h07;
    localparam logic [7:0] C_CDON     = 8'h08, C_CDOFF   = 8'h09;
    localparam logic [7:0] C_SYSRES   = 8'h0D, C_CKCHG352 = 8'h0E, C_CKCHG320 = 8'h0F;
    localparam logic [7:0] C_INTBACK  = 8'h10, C_SETTIME = 8'h16, C_SETSMEM  = 8'h17;
    localparam logic [7:0] C_NMIREQ   = 8'h18, C_RESENAB = 8'h19, C_RESDISA  = 8'h1A;

    // The command's time in i_ce clocks, less one (the counter's last value is 0).
    function automatic logic [19:0] f_time(input logic [7:0] c);
        case (c)
            C_CDON, C_CDOFF, C_SETSMEM:       return 20'(T_40US - 1);
            C_SETTIME:                        return 20'(T_70US - 1);
            C_INTBACK:                        return 20'(T_INTBACK - 1);
            C_SYSRES, C_CKCHG352, C_CKCHG320: return 20'(LONG_CLOCKS - 1);
            default:                          return 20'(T_SHORT - 1);
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // The RTC: BCD, the month and the day of the week in hex
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [15:0] year;                      // 4 BCD digits
        logic [3:0]  wday;                      // 0 Sunday .. 6 Saturday
        logic [3:0]  month;                     // 1 .. 12, hex
        logic [7:0]  day, hour, min, sec;       // BCD
    } rtc_t;

    localparam rtc_t RTC_COLD = '{year: 16'h1993, wday: 4'h5, month: 4'hC,
                                  day: 8'h31, hour: 8'h23, min: 8'h59, sec: 8'h59};

    // One BCD byte plus one, 0 past the limit (also BCD).
    function automatic logic [7:0] f_bcd_inc(input logic [7:0] v);
        return (v[3:0] == 4'h9) ? {v[7:4] + 4'h1, 4'h0} : {v[7:4], v[3:0] + 4'h1};
    endfunction

    function automatic logic f_leap(input logic [15:0] y);
        int c, t;
        c = 2 * int'(y[15:12]) + int'(y[11:8]);  // the century, mod 4 (10 = 2 mod 4)
        t = 2 * int'(y[7:4])   + int'(y[3:0]);   // the last two digits, mod 4
        return (y[7:0] == 8'h00) ? ((c % 4) == 0) : ((t % 4) == 0);
    endfunction

    function automatic logic [7:0] f_last_day(input logic [3:0] m, input logic [15:0] y);
        case (m)
            4'h2:                   return f_leap(y) ? 8'h29 : 8'h28;
            4'h4, 4'h6, 4'h9, 4'hB: return 8'h30;
            default:                return 8'h31;
        endcase
    endfunction

    function automatic rtc_t f_tick(input rtc_t t);
        rtc_t n = t;
        if (t.sec != 8'h59) begin n.sec = f_bcd_inc(t.sec); return n; end
        n.sec = 8'h00;
        if (t.min != 8'h59) begin n.min = f_bcd_inc(t.min); return n; end
        n.min = 8'h00;
        if (t.hour != 8'h23) begin n.hour = f_bcd_inc(t.hour); return n; end
        n.hour = 8'h00;
        n.wday = (t.wday >= 4'h6) ? 4'h0 : t.wday + 4'h1;
        if (t.day != f_last_day(t.month, t.year)) begin n.day = f_bcd_inc(t.day); return n; end
        n.day = 8'h01;
        if (t.month != 4'hC) begin n.month = t.month + 4'h1; return n; end
        n.month = 4'h1;
        n.year[7:0] = f_bcd_inc(t.year[7:0]);
        if (t.year[7:0] == 8'h99) begin
            n.year[7:0]  = 8'h00;
            n.year[15:8] = f_bcd_inc(t.year[15:8]);
        end
        return n;
    endfunction

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_ireg [7];
    logic [7:0]  r_oreg [32];
    logic [7:0]  r_smem [4];
    rtc_t        r_rtc;
    logic [31:0] r_pre;                         // i_ce clocks into the second
    logic        r_sf, r_busy, r_slave_on, r_snd_on, r_cd_on, r_clk352;
    logic        r_ste, r_resd, r_resb;
    logic [7:0]  r_cmd, r_sr;
    logic [19:0] r_cnt;
    logic        r_nmi, r_nmi_pend, r_irq;
    logic [1:0]  r_btn_cnt;                     // V-blank starts with the button held
    logic        r_btn_done;                    // this press has given its NMI

    wire [5:0] w_idx = i_ofs[6:1];
    wire       w_wr  = i_req && i_we && i_ofs[0];
    wire       w_go  = w_wr && (w_idx == A_COMREG) && !r_busy;
    wire       w_end = r_busy && i_ce && (r_cnt == '0);
    wire       w_long = (r_cmd == C_SYSRES) || (r_cmd == C_CKCHG352) || (r_cmd == C_CKCHG320);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            for (int n = 0; n < 7; n++)  r_ireg[n] <= '0;
            for (int n = 0; n < 32; n++) r_oreg[n] <= '0;
            for (int n = 0; n < 4; n++)  r_smem[n] <= '0;
            r_rtc <= RTC_COLD; r_pre <= '0;
            r_sf <= 1'b0; r_busy <= 1'b0; r_slave_on <= 1'b0; r_snd_on <= 1'b0;
            r_cd_on <= 1'b1; r_clk352 <= 1'b0;
            r_ste <= 1'b0; r_resd <= 1'b1; r_resb <= 1'b0;
            r_cmd <= '0; r_sr <= '0; r_cnt <= '0;
            r_nmi <= 1'b0; r_nmi_pend <= 1'b0; r_irq <= 1'b0;
            r_btn_cnt <= '0; r_btn_done <= 1'b0;
        end else begin
            //---------------------------------------------------------------------------
            // Register writes
            //---------------------------------------------------------------------------
            if (w_wr && w_idx < 6'd7) r_ireg[w_idx[2:0]] <= i_wdat;
            if (w_wr && w_idx == A_SF) r_sf <= r_sf | i_wdat[0];

            //---------------------------------------------------------------------------
            // The RTC
            //---------------------------------------------------------------------------
            if (i_ce) begin
                if (r_pre == 32'(SMPC_HZ - 1)) begin
                    r_pre <= '0;
                    r_rtc <= f_tick(r_rtc);
                end else begin
                    r_pre <= r_pre + 32'd1;
                end
            end

            //---------------------------------------------------------------------------
            // Commands
            //---------------------------------------------------------------------------
            if (w_go) begin
                r_cmd      <= i_wdat;
                r_oreg[31] <= i_wdat;
                r_busy     <= 1'b1;
                r_cnt      <= f_time(i_wdat);
                // SYSRES and CKCHG turn the slave and the 68000 off as they start.
                if (i_wdat == C_SYSRES || i_wdat == C_CKCHG352 || i_wdat == C_CKCHG320) begin
                    r_slave_on <= 1'b0;
                    r_snd_on   <= 1'b0;
                end
            end else if (r_busy && i_ce && r_cnt != '0) begin
                r_cnt <= r_cnt - 20'd1;
            end else if (w_end) begin
                case (r_cmd)
                    C_SSHON:    r_slave_on <= 1'b1;
                    C_SSHOFF:   r_slave_on <= 1'b0;
                    C_SNDON:    r_snd_on   <= 1'b1;
                    C_SNDOFF:   r_snd_on   <= 1'b0;
                    C_CDON:     r_cd_on    <= 1'b1;
                    C_CDOFF:    r_cd_on    <= 1'b0;
                    C_CKCHG352: begin r_clk352 <= 1'b1; r_nmi_pend <= 1'b1; end
                    C_CKCHG320: begin r_clk352 <= 1'b0; r_nmi_pend <= 1'b1; end
                    C_NMIREQ:   r_nmi_pend <= 1'b1;
                    C_RESENAB:  r_resd <= 1'b0;
                    C_RESDISA:  r_resd <= 1'b1;
                    C_SETSMEM:  for (int n = 0; n < 4; n++) r_smem[n] <= r_ireg[n];
                    C_SETTIME: begin
                        r_rtc <= '{year:  {r_ireg[0], r_ireg[1]},
                                   wday:  r_ireg[2][7:4], month: r_ireg[2][3:0],
                                   day:   r_ireg[3], hour: r_ireg[4],
                                   min:   r_ireg[5], sec:  r_ireg[6]};
                        r_pre <= '0;
                        r_ste <= 1'b1;
                    end
                    C_INTBACK: begin
                        if (r_ireg[0][0]) begin
                            r_oreg[0]  <= {r_ste, r_resd, 6'd0};
                            r_oreg[1]  <= r_rtc.year[15:8];
                            r_oreg[2]  <= r_rtc.year[7:0];
                            r_oreg[3]  <= {r_rtc.wday, r_rtc.month};
                            r_oreg[4]  <= r_rtc.day;
                            r_oreg[5]  <= r_rtc.hour;
                            r_oreg[6]  <= r_rtc.min;
                            r_oreg[7]  <= r_rtc.sec;
                            r_oreg[8]  <= 8'h00;
                            r_oreg[9]  <= {4'h0, AREA};
                            r_oreg[10] <= {1'b0, r_clk352, 2'b11, 1'b0, 1'b1, 1'b0, r_snd_on};
                            r_oreg[11] <= {1'b0, r_cd_on, 6'd0};
                            for (int n = 0; n < 4; n++) r_oreg[12 + n] <= r_smem[n];
                            r_sr <= {3'b010, r_resb, 4'd0};
                        end
                        r_irq <= 1'b1;
                    end
                    default: ;
                endcase
                r_busy <= 1'b0;
                r_sf   <= 1'b0;
            end
            if (r_irq && i_ce && !w_end) r_irq <= 1'b0;

            //---------------------------------------------------------------------------
            // The reset button, sampled at each V-blank start
            //---------------------------------------------------------------------------
            if (i_vblank_in) begin
                r_resb   <= i_reset_btn;
                r_sr[4]  <= i_reset_btn;
                if (!i_reset_btn) begin
                    r_btn_cnt <= '0; r_btn_done <= 1'b0;
                end else if (r_btn_cnt != 2'd2) begin
                    r_btn_cnt <= r_btn_cnt + 2'd1;
                end else if (!r_btn_done) begin
                    r_btn_done <= 1'b1;
                    if (!r_resd) r_nmi_pend <= 1'b1;
                end
            end

            //---------------------------------------------------------------------------
            // The NMI: one whole SMPC clock
            //---------------------------------------------------------------------------
            if (i_ce) begin
                if (r_nmi) r_nmi <= 1'b0;
                else if (r_nmi_pend) begin
                    r_nmi      <= 1'b1;
                    r_nmi_pend <= 1'b0;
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
    assign o_snd_on    = r_snd_on;
    assign o_cd_on     = r_cd_on;
    assign o_clk352    = r_clk352;
    assign o_sys_reset = r_busy && (r_cmd == C_SYSRES);
    assign o_dev_reset = r_busy && w_long;
    assign o_nmi       = r_nmi;
    assign o_irq       = r_irq;
    assign o_pad_irq   = 1'b0;

    wire unused = &{1'b0, i_pad1, i_pad2, C_MSHON};
endmodule
`default_nettype wire
