//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_zmc.sv
//  Module:      ng_zmc
//  Description:
//      Neo Geo Z80 memory and I/O decode: the NEO-ZMC bank latches of the cartridge,
//      the 2 KiB Z80 RAM select, the 68000 command and reply latches, and the NMI gate.
//
//        Z80 address   Device                                    M ROM byte address
//        $0000-$7FFF   M ROM, fixed                              A14-A0
//        $8000-$BFFF   M ROM window 3, 16 KiB, bank of port $0B  {bank3[4:0], A13-A0}
//        $C000-$DFFF   M ROM window 2,  8 KiB, bank of port $0A  {bank2[5:0], A12-A0}
//        $E000-$EFFF   M ROM window 1,  4 KiB, bank of port $09  {bank1[6:0], A11-A0}
//        $F000-$F7FF   M ROM window 0,  2 KiB, bank of port $08  {bank0[7:0], A10-A0}
//        $F800-$FFFF   Z80 RAM, A10-A0
//
//      The latches hold 8, 7, 6 and 5 bits for windows 0-3, as NEO-ZMC does, so every
//      window reaches the same 512 KiB of M ROM. The hardware leaves them undefined at
//      reset; here reset gives the banks that map $0000-$F7FF linearly (window 3 bank
//      2, window 2 bank 6, window 1 bank $0E, window 0 bank $1E).
//
//        Port (A7-A0)        Read                              Write
//        $00                 the 68000's command; clears the   clears the command
//                            pending NMI
//        $04-$07             YM2610 (i_ym_dat)                 YM2610 (o_ym_wr)
//        $x8-$xB (any x)     selects bank A15-A8 for window    ($08: enables NMI,
//                            A1-A0; reads $FF                  $18: disables it)
//        $0C                 $FF                               reply to the 68000
//        others              $FF                               ignored
//
//      NMI: a 68000 write to REG_SOUND stores the command and makes an NMI pending; a
//      read of port $00 clears it. /NMI is low while an NMI is pending and enabled, so
//      enabling NMI with one pending gives it at once. Reset disables NMI, clears the
//      pending NMI and both latches. A 68000 command in the same clock as a Z80 read of
//      port $00 leaves the NMI pending, so a command is never lost.
//
//      Bus: the Z80 runs on a clock enable, so its strobes last several master clocks.
//      Each device action happens once, in the first master clock of a strobe: an I/O
//      read or write (/IORQ with /RD or /WR, /M1 high), or a memory write (/MREQ with
//      /WR). Read data is combinational from the address, with the RAM data one master
//      clock behind its address (a registered memory), long before the Z80 samples it.
//      During an interrupt acknowledge (/M1 with /IORQ) the bus reads $FF, which IM 1
//      ignores.
//
//      M ROM port: the first master clock of an M ROM read (/MREQ with /RD below $F800)
//      pulses o_mrom_req with o_mrom_adr, which holds until the cycle ends. The system
//      answers with one i_mrom_ack pulse, 1 or more clocks after the request, with the
//      byte on i_mrom_dat in that clock; ng_zmc latches it and returns it until the next
//      request. /WAIT (o_wait_n) is low from the request until the clock after the
//      ack. zil_z80 drops its strobes at T2 and samples /WAIT and the opcode byte at the
//      clock enable that ends T2, 6 master clocks later, so an ack at most 4 clocks after
//      the request costs no time; each Z80 clock of wait adds 6 clocks to that budget.
//      An ack is required: without one the Z80 waits forever.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_zmc
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Z80 bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_adr,                // A15-A0
    input  wire  [ 7:0]   i_dat,                // Z80 write data
    input  wire           i_m1_n,               // /M1
    input  wire           i_mreq_n,             // /MREQ
    input  wire           i_iorq_n,             // /IORQ
    input  wire           i_rd_n,               // /RD
    input  wire           i_wr_n,               // /WR
    output logic [ 7:0]   o_dat,                // Read data to the Z80
    output logic          o_nmi_n,              // /NMI to the Z80
    //------------------------------------------//---------------------------------------
    // M ROM and Z80 RAM                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mrom_req,           // Pulse: an M ROM read starts
    output logic [18:0]   o_mrom_adr,           // M ROM byte address, held until the cycle ends
    input  wire           i_mrom_ack,           // Pulse: i_mrom_dat holds the byte
    input  wire  [ 7:0]   i_mrom_dat,           // M ROM data, valid with i_mrom_ack
    output logic          o_wait_n,             // /WAIT to the Z80: low until the ack
    output logic [10:0]   o_zram_adr,           // Z80 RAM address
    output logic          o_zram_wr,            // Z80 RAM write pulse
    input  wire  [ 7:0]   i_zram_dat,           // Z80 RAM data, one clock after the address
    //------------------------------------------//---------------------------------------
    // YM2610                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ym_wr,              // Write pulse to ports $04-$07
    output logic [ 1:0]   o_ym_a,               // A1-A0
    input  wire  [ 7:0]   i_ym_dat,             // Read data of port o_ym_a
    //------------------------------------------//---------------------------------------
    // 68000 side                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cmd_wr,             // Pulse: the 68000 wrote REG_SOUND
    input  wire  [ 7:0]   i_cmd,                // The command byte
    output logic [ 7:0]   o_reply,              // The reply, read from REG_SOUND
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 7:0]   o_cmd,                // Command latch
    output logic          o_nmi_en,             // NMI enabled
    output logic          o_nmi_pend,           // NMI pending
    output logic [31:0]   o_banks               // {bank3, bank2, bank1, bank0}, zero-padded
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0] PORT_CMD   = 8'h00;  // Command / clear
    localparam logic [7:0] PORT_REPLY = 8'h0C;  // Reply
    localparam logic [7:0] PORT_NMI_ON  = 8'h08;
    localparam logic [7:0] PORT_NMI_OFF = 8'h18;
    localparam logic [7:0] OPEN_BUS   = 8'hFF;
    // Reset banks: the linear map of $8000-$F7FF onto M ROM $8000-$F7FF
    localparam logic [4:0] RST_BANK3  = 5'h02;
    localparam logic [5:0] RST_BANK2  = 6'h06;
    localparam logic [6:0] RST_BANK1  = 7'h0E;
    localparam logic [7:0] RST_BANK0  = 8'h1E;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 7:0]  r_bank0;                      // $F000-$F7FF, 2 KiB banks
    logic [ 6:0]  r_bank1;                      // $E000-$EFFF, 4 KiB banks
    logic [ 5:0]  r_bank2;                      // $C000-$DFFF, 8 KiB banks
    logic [ 4:0]  r_bank3;                      // $8000-$BFFF, 16 KiB banks
    logic [ 7:0]  r_cmd;                        // Command from the 68000
    logic [ 7:0]  r_reply;                      // Reply to the 68000
    logic         r_nmi_en;                     // NMI enabled
    logic         r_nmi_pend;                   // NMI pending
    logic         r_io_rd_q;                    // I/O read strobe last clock
    logic         r_io_wr_q;                    // I/O write strobe last clock
    logic         r_mem_wr_q;                   // Memory write strobe last clock
    logic         r_mrom_rd_q;                  // M ROM read strobe last clock
    logic         r_mrom_ok;                    // This M ROM read has had its ack
    logic [ 7:0]  r_mrom_dat;                   // The byte of the last ack

    // Combinational signals
    logic         c_io_rd;                      // I/O read strobe
    logic         c_io_wr;                      // I/O write strobe
    logic         c_mem_rd;                     // Memory read strobe
    logic         c_mem_wr;                     // Memory write strobe
    logic         c_iack;                       // Interrupt acknowledge
    logic         c_io_rd_p;                    // First clock of an I/O read
    logic         c_io_wr_p;                    // First clock of an I/O write
    logic         c_mem_wr_p;                   // First clock of a memory write
    logic         c_mrom_rd;                    // M ROM read strobe
    logic [ 7:0]  c_port;                       // A7-A0
    logic         c_is_ram;                     // $F800-$FFFF
    logic         c_is_ym;                      // Ports $04-$07
    logic         c_is_bank;                    // Ports $x8-$xB
    logic [ 7:0]  c_io_dat;                     // I/O read data
    logic [18:0]  c_mrom_adr;                   // Banked M ROM address

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_io_rd    = !i_iorq_n && !i_rd_n && i_m1_n;
    assign c_io_wr    = !i_iorq_n && !i_wr_n && i_m1_n;
    assign c_mem_rd   = !i_mreq_n && !i_rd_n;
    assign c_mem_wr   = !i_mreq_n && !i_wr_n;
    assign c_iack     = !i_iorq_n && !i_m1_n;
    assign c_io_rd_p  = c_io_rd && !r_io_rd_q;
    assign c_io_wr_p  = c_io_wr && !r_io_wr_q;
    assign c_mem_wr_p = c_mem_wr && !r_mem_wr_q;
    assign c_port     = i_adr[7:0];
    assign c_is_ram   = (i_adr[15:11] == 5'b11111);
    assign c_is_ym    = (c_port[7:2] == 6'b000001);
    assign c_is_bank  = (c_port[3:2] == 2'b10);

    always_comb begin : MROM_MAP
        casez (i_adr[15:11])
            5'b0????: c_mrom_adr = {4'd0, i_adr[14:0]};
            5'b10???: c_mrom_adr = {r_bank3, i_adr[13:0]};
            5'b110??: c_mrom_adr = {r_bank2, i_adr[12:0]};
            5'b1110?: c_mrom_adr = {r_bank1, i_adr[11:0]};
            default:  c_mrom_adr = {r_bank0, i_adr[10:0]};
        endcase
    end : MROM_MAP

    always_comb begin : IO_READ
        if (c_port == PORT_CMD)
            c_io_dat = r_cmd;
        else if (c_is_ym)
            c_io_dat = i_ym_dat;
        else
            c_io_dat = OPEN_BUS;
    end : IO_READ

    always_comb begin : READ_MUX
        if (c_iack)
            o_dat = OPEN_BUS;
        else if (c_io_rd)
            o_dat = c_io_dat;
        else if (c_is_ram)
            o_dat = i_zram_dat;
        else
            o_dat = r_mrom_dat;
    end : READ_MUX

    assign o_nmi_n    = !(r_nmi_en && r_nmi_pend);
    assign c_mrom_rd  = c_mem_rd && !c_is_ram;
    assign o_mrom_req = c_mrom_rd && !r_mrom_rd_q;
    assign o_wait_n   = !(c_mrom_rd && !r_mrom_ok);
    assign o_mrom_adr = c_mrom_adr;
    assign o_zram_adr = i_adr[10:0];
    assign o_zram_wr  = c_mem_wr_p && c_is_ram;
    assign o_ym_wr    = c_io_wr_p && c_is_ym;
    assign o_ym_a     = c_port[1:0];
    assign o_reply    = r_reply;
    assign o_cmd      = r_cmd;
    assign o_nmi_en   = r_nmi_en;
    assign o_nmi_pend = r_nmi_pend;
    assign o_banks    = {3'd0, r_bank3, 2'd0, r_bank2, 1'b0, r_bank1, r_bank0};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : STROBES
        if (!i_rst_n) begin
            r_io_rd_q   <= 1'b0;
            r_io_wr_q   <= 1'b0;
            r_mem_wr_q  <= 1'b0;
            r_mrom_rd_q <= 1'b0;
        end
        else begin
            r_io_rd_q   <= c_io_rd;
            r_io_wr_q   <= c_io_wr;
            r_mem_wr_q  <= c_mem_wr;
            r_mrom_rd_q <= c_mrom_rd;
        end
    end : STROBES

    always_ff @(posedge i_clk) begin : MROM_PORT
        if (!i_rst_n) begin
            r_mrom_ok  <= 1'b0;
            r_mrom_dat <= OPEN_BUS;
        end
        else begin
            if (!c_mrom_rd)
                r_mrom_ok <= 1'b0;
            else if (i_mrom_ack)
                r_mrom_ok <= 1'b1;

            if (c_mrom_rd && i_mrom_ack)
                r_mrom_dat <= i_mrom_dat;
        end
    end : MROM_PORT

    always_ff @(posedge i_clk) begin : BANKS
        if (!i_rst_n) begin
            r_bank0 <= RST_BANK0;
            r_bank1 <= RST_BANK1;
            r_bank2 <= RST_BANK2;
            r_bank3 <= RST_BANK3;
        end
        else if (c_io_rd_p && c_is_bank) begin
            case (c_port[1:0])
                2'd0:    r_bank0 <= i_adr[15:8];
                2'd1:    r_bank1 <= i_adr[14:8];
                2'd2:    r_bank2 <= i_adr[13:8];
                default: r_bank3 <= i_adr[12:8];
            endcase
        end
    end : BANKS

    always_ff @(posedge i_clk) begin : LATCHES
        if (!i_rst_n) begin
            r_cmd      <= 8'd0;
            r_reply    <= 8'd0;
            r_nmi_en   <= 1'b0;
            r_nmi_pend <= 1'b0;
        end
        else begin
            if (i_cmd_wr)
                r_cmd <= i_cmd;
            else if (c_io_wr_p && (c_port == PORT_CMD))
                r_cmd <= 8'd0;

            if (i_cmd_wr)
                r_nmi_pend <= 1'b1;
            else if (c_io_rd_p && (c_port == PORT_CMD))
                r_nmi_pend <= 1'b0;

            if (c_io_wr_p && (c_port == PORT_NMI_ON))
                r_nmi_en <= 1'b1;
            else if (c_io_wr_p && (c_port == PORT_NMI_OFF))
                r_nmi_en <= 1'b0;

            if (c_io_wr_p && (c_port == PORT_REPLY))
                r_reply <= i_dat;
        end
    end : LATCHES

endmodule : ng_zmc
`default_nettype wire
