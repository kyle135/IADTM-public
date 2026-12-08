//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_ym2610.sv
//  Module:      ng_ym2610
//  Description:
//      YM2610: the two register files, the status ports and the two timers with their
//      IRQ (Gate 3), and in Gate 8 the SSG (ng_ssg), which takes the port A writes to
//      $00-$0F, and ADPCM-A (ng_adpcma), which takes the port B writes and port A $1C
//      and reads the V ROM, ADPCM-B (ng_adpcmb), which takes port A $10-$1C and reads
//      its own ROM port, and FM (ng_fm), which takes the FM registers of both ports
//      ($22, $28 and $30-$B6 of port A, $30-$B6 of port B) and $27's mode bits, starts
//      a sample at each timer A count and keys channel 2 on at a timer A overflow in
//      CSM mode.
//
//        Z80 port  A1-A0  Write                    Read
//        $04       0      port A address           status 0: {busy (0), 0, 0, 0, 0, 0,
//                                                  timer B flag, timer A flag}
//        $05       1      port A data              port A register, if its address is
//                                                  an SSG register ($00-$0F); else $00
//        $06       2      port B address           status 1: D7 the ADPCM-B end flag,
//                                                  D5-D0 the ADPCM-A end flags
//        $07       3      port B data              $00
//
//      Timers. The timers count on the sample clock, i_ce (8 MHz) divided by 144: one
//      timer A count is 18 us, as the NeoGeo Development Wiki gives it (72 x (1024 - N)
//      / 4 MHz). Timer B counts once per 16 timer A counts. The prescalers run freely
//      from reset, so the first period after a load is up to one count short.
//
//        Register  Bits
//        $24       timer A value N A, bits 9-2
//        $25       timer A value N A, bits 1-0 (D1-D0)
//        $26       timer B value N B
//        $27       D7-D6 mode (to ng_fm: 1 multi-frequency, 2 CSM), D5 reset
//                  flag B, D4 reset flag A, D3 enable B, D2 enable A, D1 load B,
//                  D0 load A
//
//      A load bit at 1 runs its timer: the counter starts from N when the bit goes from
//      0 to 1, and on each overflow past its top (1023 for A, 255 for B) reloads N and,
//      if the timer's enable bit is set, sets its flag. A load bit at 0 stops the
//      timer. A reset bit written as 1 clears its flag. /IRQ is low while either flag
//      is set. The registers keep the value last written; reset clears them all.
//
//      The bus is the Z80's through ng_zmc: i_wr is a one-clock pulse at the start of
//      a write to $04-$07, with the data. Reads are combinational from i_a and have no
//      side effects. The chip is never busy here: a write takes effect at once.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_ym2610
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // YM2610 clock enable, 8 MHz
    //------------------------------------------//---------------------------------------
    // Z80 port                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse to $04-$07
    input  wire  [ 1:0]   i_a,                  // A1-A0: the port
    input  wire  [ 7:0]   i_dat,                // Write data
    output logic [ 7:0]   o_dat,                // Read data of port i_a
    output logic          o_irq_n,              // /IRQ to the Z80 /INT
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 1:0]   o_flags,              // {timer B flag, timer A flag}
    output logic          o_tick_a,             // Pulse: a timer A count (sample clock)
    output logic [ 7:0]   o_mode,               // Register $27, as written
    //------------------------------------------//---------------------------------------
    // Sound                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ssg_tick,           // Pulse: an SSG clock (2 MHz)
    output logic [15:0]   o_ssg,                // SSG output, the sum of its 3 channels
    output logic          o_adpcma_tick,        // Pulse: an ADPCM-A sample (18.5 kHz)
    output logic signed [18:0] o_adpcma_l,      // ADPCM-A left sum
    output logic signed [18:0] o_adpcma_r,      // ADPCM-A right sum
    //------------------------------------------//---------------------------------------
    // V ROM (ADPCM-A)                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vrom_req,           // Pulse: read the byte at o_vrom_adr
    output logic [23:0]   o_vrom_adr,           // Byte address, held until the ack
    input  wire           i_vrom_ack,           // Pulse: i_vrom_dat holds the byte
    input  wire  [ 7:0]   i_vrom_dat,           // Byte, valid with i_vrom_ack
    output logic          o_adpcma_late,        // Pulse: an ADPCM-A sample's reads were late
    //------------------------------------------//---------------------------------------
    // ADPCM-B                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vromb_req,          // Pulse: read the byte at o_vromb_adr
    output logic [23:0]   o_vromb_adr,          // Byte address, held until the ack
    input  wire           i_vromb_ack,          // Pulse: i_vromb_dat holds the byte
    input  wire  [ 7:0]   i_vromb_dat,          // Byte, valid with i_vromb_ack
    output logic          o_adpcmb_late,        // Pulse: an ADPCM-B sample's read was late
    output logic          o_adpcmb_tick,        // Pulse: an ADPCM-B sample (55.5 kHz)
    output logic signed [15:0] o_adpcmb_l,      // ADPCM-B left
    output logic signed [15:0] o_adpcmb_r,      // ADPCM-B right
    //------------------------------------------//---------------------------------------
    // FM                                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_fm_tick,            // Pulse: an FM sample (55.5 kHz)
    output logic signed [17:0] o_fm_l,          // FM left, the sum of the channels
    output logic signed [17:0] o_fm_r           // FM right
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer    SAMPLE_DIV = 144;     // i_ce pulses per timer A count
    localparam integer    B_DIV      = 16;      // Timer A counts per timer B count
    localparam logic [7:0] REG_TA_HI = 8'h24;
    localparam logic [7:0] REG_TA_LO = 8'h25;
    localparam logic [7:0] REG_TB    = 8'h26;
    localparam logic [7:0] REG_MODE  = 8'h27;
    localparam logic [7:0] SSG_LAST  = 8'h0F;   // Port A $00-$0F read back
    localparam logic [7:0] REG_FLAGS = 8'h1C;   // ADPCM flag mask and reset

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 7:0]  r_adr_a;                      // Port A address
    logic [ 7:0]  r_adr_b;                      // Port B address
    logic [ 7:0]  r_reg_a [0:255];              // Port A registers
    /* verilator lint_off UNUSEDSIGNAL */
    logic [ 7:0]  r_reg_b [0:255];              // Port B registers (ADPCM; read at Gate 8)
    /* verilator lint_on UNUSEDSIGNAL */
    logic [ 9:0]  r_na;                         // Timer A value
    logic [ 7:0]  r_nb;                         // Timer B value
    logic [ 7:0]  r_mode;                       // Register $27
    logic [ 7:0]  r_pre;                        // Sample-clock prescaler
    logic [ 3:0]  r_pre_b;                      // Timer B prescaler
    logic [ 9:0]  r_cnt_a;                      // Timer A counter
    logic [ 7:0]  r_cnt_b;                      // Timer B counter
    logic [ 1:0]  r_flag;                       // {B, A}

    // Combinational signals
    logic         c_wr_a;                       // Data write to port A
    logic         c_mode_wr;                    // Write to $27
    logic [ 7:0]  c_mode;                       // $27 after this clock's write
    logic         c_tick_a;                     // A timer A count this clock
    logic         c_tick_b;                     // A timer B count this clock
    logic         c_start_a;                    // Load A goes 0 to 1
    logic         c_start_b;                    // Load B goes 0 to 1
    logic         c_over_a;                     // Timer A overflows
    logic         c_over_b;                     // Timer B overflows
    wire  [ 5:0]  w_adpcma_flags;               // ADPCM-A end flags
    wire          w_adpcmb_flag;                // ADPCM-B end flag

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_wr_a    = i_wr && (i_a == 2'd1);
    assign c_mode_wr = c_wr_a && (r_adr_a == REG_MODE);
    assign c_mode    = c_mode_wr ? i_dat : r_mode;
    assign c_tick_a  = i_ce && (r_pre == 8'(SAMPLE_DIV - 1));
    assign c_tick_b  = c_tick_a && (r_pre_b == 4'(B_DIV - 1));
    assign c_start_a = c_mode[0] && !r_mode[0];
    assign c_start_b = c_mode[1] && !r_mode[1];
    assign c_over_a  = r_mode[0] && c_mode[0] && c_tick_a && (r_cnt_a == 10'h3FF);
    assign c_over_b  = r_mode[1] && c_mode[1] && c_tick_b && (r_cnt_b == 8'hFF);

    always_comb begin : READ
        case (i_a)
            2'd0:    o_dat = {6'd0, r_flag};
            2'd2:    o_dat = {w_adpcmb_flag, 1'b0, w_adpcma_flags};
            2'd1:    o_dat = (r_adr_a <= SSG_LAST) ? r_reg_a[r_adr_a] : 8'h00;
            default: o_dat = 8'h00;
        endcase
    end : READ

    assign o_irq_n  = !(r_flag != 2'b00);
    assign o_flags  = r_flag;
    assign o_tick_a = c_tick_a;
    assign o_mode   = r_mode;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORTS
        if (!i_rst_n) begin
            r_adr_a <= 8'd0;
            r_adr_b <= 8'd0;
            r_na    <= 10'd0;
            r_nb    <= 8'd0;
            r_mode  <= 8'd0;
        end
        else begin
            if (i_wr && (i_a == 2'd0)) r_adr_a <= i_dat;
            if (i_wr && (i_a == 2'd2)) r_adr_b <= i_dat;
            if (c_wr_a && (r_adr_a == REG_TA_HI)) r_na[9:2] <= i_dat;
            if (c_wr_a && (r_adr_a == REG_TA_LO)) r_na[1:0] <= i_dat[1:0];
            if (c_wr_a && (r_adr_a == REG_TB))    r_nb      <= i_dat;
            r_mode <= c_mode;
        end
    end : PORTS

    // The register files have no reset in hardware terms that software can see before
    // writing them; they are cleared here so a read-back is never X.
    always_ff @(posedge i_clk) begin : REGISTER_FILES
        if (!i_rst_n) begin
            for (int i = 0; i < 256; i++) begin
                r_reg_a[i] <= 8'd0;
                r_reg_b[i] <= 8'd0;
            end
        end
        else begin
            if (c_wr_a) r_reg_a[r_adr_a] <= i_dat;
            if (i_wr && (i_a == 2'd3)) r_reg_b[r_adr_b] <= i_dat;
        end
    end : REGISTER_FILES

    always_ff @(posedge i_clk) begin : TIMERS
        if (!i_rst_n) begin
            r_pre   <= 8'd0;
            r_pre_b <= 4'd0;
            r_cnt_a <= 10'd0;
            r_cnt_b <= 8'd0;
            r_flag  <= 2'b00;
        end
        else begin
            if (i_ce)
                r_pre <= c_tick_a ? 8'd0 : r_pre + 8'd1;
            if (c_tick_a)
                r_pre_b <= r_pre_b + 4'd1;

            if (c_start_a || c_over_a)
                r_cnt_a <= r_na;
            else if (c_mode[0] && c_tick_a)
                r_cnt_a <= r_cnt_a + 10'd1;

            if (c_start_b || c_over_b)
                r_cnt_b <= r_nb;
            else if (c_mode[1] && c_tick_b)
                r_cnt_b <= r_cnt_b + 8'd1;

            // Flags: an overflow with its enable sets, a reset bit clears; set wins.
            if (c_over_a && c_mode[2])
                r_flag[0] <= 1'b1;
            else if (c_mode_wr && i_dat[4])
                r_flag[0] <= 1'b0;
            if (c_over_b && c_mode[3])
                r_flag[1] <= 1'b1;
            else if (c_mode_wr && i_dat[5])
                r_flag[1] <= 1'b0;
        end
    end : TIMERS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    ng_ssg u_ng_ssg                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_ce               ( i_ce              ), // [I][1]  8 MHz
        .i_wr               ( c_wr_a && (r_adr_a <= SSG_LAST) ), // [I][1] Port A $00-$0F
        .i_adr              ( r_adr_a[3:0]      ), // [I][4]  Register
        .i_dat              ( i_dat             ), // [I][8]  Data
        .o_tick             ( o_ssg_tick        ), // [O][1]  SSG clock
        .o_out              ( o_ssg             ), // [O][16] Output
        .o_env              (                   )); // [O][5]  Envelope level
    /* verilator lint_on PINCONNECTEMPTY */

    ng_adpcma u_ng_adpcma                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_ce               ( i_ce              ), // [I][1]  8 MHz
        .i_wr_b             ( i_wr && (i_a == 2'd3) ), // [I][1] Port B data write
        .i_adr_b            ( r_adr_b           ), // [I][8]  Port B register
        .i_wr_flag          ( c_wr_a && (r_adr_a == REG_FLAGS) ), // [I][1] Port A $1C
        .i_dat              ( i_dat             ), // [I][8]  Data
        .o_flags            ( w_adpcma_flags    ), // [O][6]  End flags
        .o_vrom_req         ( o_vrom_req        ), // [O][1]  V ROM read request
        .o_vrom_adr         ( o_vrom_adr        ), // [O][24] V ROM address
        .i_vrom_ack         ( i_vrom_ack        ), // [I][1]  V ROM byte ready
        .i_vrom_dat         ( i_vrom_dat        ), // [I][8]  V ROM data
        .o_late             ( o_adpcma_late     ), // [O][1]  Late sample
        .o_tick             ( o_adpcma_tick     ), // [O][1]  New sample
        .o_l                ( o_adpcma_l        ), // [O][19] Left
        .o_r                ( o_adpcma_r        )); // [O][19] Right

    ng_adpcmb u_ng_adpcmb                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_ce               ( i_ce              ), // [I][1]  8 MHz
        .i_wr               ( c_wr_a            ), // [I][1]  Port A data write
        .i_adr              ( r_adr_a           ), // [I][8]  Port A register
        .i_dat              ( i_dat             ), // [I][8]  Data
        .o_flag             ( w_adpcmb_flag     ), // [O][1]  End flag
        .o_rom_req          ( o_vromb_req       ), // [O][1]  ROM read request
        .o_rom_adr          ( o_vromb_adr       ), // [O][24] ROM address
        .i_rom_ack          ( i_vromb_ack       ), // [I][1]  ROM byte ready
        .i_rom_dat          ( i_vromb_dat       ), // [I][8]  ROM data
        .o_late             ( o_adpcmb_late     ), // [O][1]  Late sample
        .o_tick             ( o_adpcmb_tick     ), // [O][1]  New sample
        .o_l                ( o_adpcmb_l        ), // [O][16] Left
        .o_r                ( o_adpcmb_r        )); // [O][16] Right

    ng_fm u_ng_fm                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_sample           ( c_tick_a          ), // [I][1]  A sample: a timer A count
        .i_wr               ( c_wr_a || (i_wr && (i_a == 2'd3)) ), // [I][1] Data write
        .i_port             ( i_a[1]            ), // [I][1]  Port B
        .i_adr              ( i_a[1] ? r_adr_b : r_adr_a ), // [I][8] Register
        .i_dat              ( i_dat             ), // [I][8]  Data
        .i_mode             ( r_mode[7:6]       ), // [I][2]  Multi-frequency, CSM
        .i_csm              ( c_over_a          ), // [I][1]  Timer A overflow
        .o_tick             ( o_fm_tick         ), // [O][1]  New sample
        .o_l                ( o_fm_l            ), // [O][18] Left
        .o_r                ( o_fm_r            )); // [O][18] Right

endmodule : ng_ym2610
`default_nettype wire
