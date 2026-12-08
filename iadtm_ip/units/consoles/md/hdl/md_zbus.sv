//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_zbus.sv
//  Module:      md_zbus
//  Description:
//      Mega Drive Z80 subsystem glue: the Z80's memory map, its 8 KiB RAM, the bank
//      register, the Z80's window into 68000 space (as a 68000 bus master), and the
//      68000's side: Z80 space at $A00000 and the BUSREQ and RESET registers.
//
//      Z80 memory map (Z80 I/O writes are ignored; I/O reads and an interrupt
//      acknowledge read whatever the address selects, which IN on the console and
//      IM 1 do not depend on):
//
//        $0000-$1FFF  RAM, 8 KiB, mirrored at $2000-$3FFF
//        $4000-$5FFF  YM2612, A1-A0
//        $6000-$60FF  bank register: a write shifts D0 in at the top of a 9-bit
//                     register, so nine writes give A15 first and A23 last; reads $FF
//        $6100-$7EFF  nothing: reads $FF, writes ignored
//        $7F00-$7FFF  VDP and PSG: a 68000-bus cycle at $C00000 + A7-A0
//        $8000-$FFFF  bank window: a 68000-bus cycle at {bank, A14-A0}
//
//      Window cycles: the first master clock of a Z80 read or write (/MREQ with /RD or
//      /WR, not refresh) in the window or at $7F00 holds the Z80 on /WAIT and raises
//      /BR. Once the 68000 grants (/BG low, its bus floated and /AS high), md_zbus
//      asserts /BGACK and runs a byte cycle on the 68000 bus, timed on the 68000's
//      bus-state enable: a state with the address, then /AS (with the data strobe for
//      a read; for a write the strobe follows a state later) until md_cpu_map's
//      /DTACK, a state to take the byte, and a state to release /BGACK. The data strobe
//      is /UDS for an even address and /LDS for an odd one; a write drives the byte on
//      both halves. FC is 101. /WAIT rises as the byte is taken. The Z80 can reach the
//      whole 68000 map this way, its own space and work RAM included, which real
//      consoles do not all allow.
//
//      68000 side (decoded by md_cpu_map; one-clock read and write pulses, offsets
//      A15-A1, byte lanes):
//
//        Z80 space $A00000-$A0FFFF:
//          $0000-$3FFF  the RAM (byte at A12-A0: even address on /UDS, odd on /LDS)
//          $4000-$5FFF  YM2612 (A1 and the lane give A1-A0)
//          $6000-$60FF  bank register (D0 of the written byte)
//          others       read $FF, writes ignored (the console locks up instead)
//        A read returns the byte on both lanes; a word write writes the even byte.
//        The RAM is dual-ported, so the 68000 can reach it while the Z80 runs; on the
//        console software holds BUSREQ first.
//
//        CTRL $A11000-$A112FF (offset A9-A8):
//          0  memory mode   writes ignored, reads 0
//          1  BUSREQ        write D8: 1 requests the Z80 bus; read D8: 0 when granted
//                           (BUSREQ set and the Z80 has given /BUSAK or is in reset)
//          2  RESET         write D8: 0 holds the Z80 and the YM2612 in reset; reads 0
//        Only writes with /UDS (the even byte, D15-D8) reach them. Out of reset BUSREQ
//        is 0 and RESET is 0 (the Z80 held in reset), as on the console.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_zbus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset (board)
    input  wire           i_ce_68k,             // 68000 bus-state enable
    //------------------------------------------//---------------------------------------
    // Z80 bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_z_adr,              // A15-A0
    input  wire  [ 7:0]   i_z_dat,              // Z80 write data
    input  wire           i_z_mreq_n,           // /MREQ
    input  wire           i_z_rd_n,             // /RD
    input  wire           i_z_wr_n,             // /WR
    input  wire           i_z_rfsh_n,           // /RFSH
    input  wire           i_z_busak_n,          // /BUSAK
    output logic [ 7:0]   o_z_dat,              // Read data to the Z80
    output logic          o_z_wait_n,           // /WAIT
    output logic          o_z_busrq_n,          // /BUSRQ
    output logic          o_z_rst_n,            // Z80 and YM2612 reset
    //------------------------------------------//---------------------------------------
    // YM2612                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ym_wr,              // Write pulse
    output logic [ 1:0]   o_ym_a,               // A1-A0
    output logic [ 7:0]   o_ym_dat,             // Write data
    input  wire  [ 7:0]   i_ym_dat,             // Status
    //------------------------------------------//---------------------------------------
    // 68000 side (from md_cpu_map)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sel_z80,            // Z80-space cycle
    input  wire           i_sel_ctrl,           // CTRL cycle
    input  wire           i_wr,                 // Write pulse
    input  wire  [15:1]   i_adr,                // Offset in the region
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_z80_dat,            // Z80-space read data
    output logic [15:0]   o_ctrl_dat,           // CTRL read data
    //------------------------------------------//---------------------------------------
    // 68000 bus master (the Z80's window)      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_br_n,               // /BR to the 68000
    input  wire           i_bg_n,               // /BG from the 68000
    input  wire           i_cpu_off,            // The 68000 has floated its bus
    input  wire           i_cpu_as_n,           // The 68000's /AS
    output logic          o_bgack_n,            // /BGACK to the 68000
    output logic          o_m_own,              // md_zbus drives the bus (to the muxes)
    output logic          o_m_as_n,             // /AS
    output logic          o_m_rd_wr_n,          // R/W
    output logic          o_m_uds_n,            // /UDS
    output logic          o_m_lds_n,            // /LDS
    output logic [23:1]   o_m_adr,              // A23-A1
    output logic [15:0]   o_m_dat,              // Write data (the byte on both halves)
    output logic          o_m_dat_oe,           // Drive o_m_dat onto the data bus
    input  wire           i_m_dtack_n,          // /DTACK from md_cpu_map
    input  wire  [15:0]   i_m_dat,              // Data bus
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 8:0]   o_bank,               // Bank register (A23-A15)
    output logic          o_busreq,             // BUSREQ register
    output logic          o_granted             // BUSREQ status: the bus is the 68000's
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {M_IDLE, M_BR, M_S0, M_AS, M_DS, M_WT, M_LAT, M_REL} m_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_zmem_q;                     // A Z80 memory strobe last clock
    logic         r_wait;                       // Holding the Z80 on /WAIT
    logic         r_m_req;                      // A window cycle is waiting
    logic [23:0]  r_m_adr;                      // Its 68000 byte address
    logic         r_m_wr;                       // It is a write
    logic [ 7:0]  r_m_wdat;                     // Its write byte
    logic [ 7:0]  r_win_dat;                    // The byte it read
    m_state_t     r_m_state;                    // Bus master state
    logic [ 8:0]  r_bank;                       // Bank register
    logic         r_busreq;                     // BUSREQ register
    logic         r_zreset_n;                   // RESET register

    // Combinational signals
    logic         c_zmem;                       // A Z80 memory read or write strobe
    logic         c_zfirst;                     // Its first clock
    logic         c_z_ram, c_z_ym, c_z_bank, c_z_vdp, c_z_win;
    logic [ 7:0]  c_zram_dat;                   // RAM port A read data
    logic         c_a0;                         // 68000 byte address bit 0 (lanes)
    logic [ 7:0]  c_wbyte;                      // 68000 write byte
    logic         c_6_ram, c_6_ym, c_6_bank;    // 68000-side Z80-space regions
    logic [ 7:0]  c_6ram_dat;                   // RAM port B read data
    logic [ 7:0]  c_6byte;                      // 68000-side Z80-space read byte
    logic         c_z_ymwr, c_6_ymwr;           // YM2612 writes from each side

    //-----------------------------------------------------------------------------------
    // Z80 side
    //-----------------------------------------------------------------------------------
    assign c_zmem   = !i_z_mreq_n && i_z_rfsh_n && (!i_z_rd_n || !i_z_wr_n);
    assign c_zfirst = c_zmem && !r_zmem_q;
    assign c_z_ram  = (i_z_adr[15:14] == 2'b00);
    assign c_z_ym   = (i_z_adr[15:13] == 3'b010);
    assign c_z_bank = (i_z_adr[15:8] == 8'h60);
    assign c_z_vdp  = (i_z_adr[15:8] == 8'h7F);
    assign c_z_win  = i_z_adr[15];
    assign c_z_ymwr = c_zfirst && !i_z_wr_n && c_z_ym;

    // Read data follows the address alone, not the strobes: zil_z80 samples a read at
    // the clock enable that ends T2, after its strobes have dropped (as ng_zmc).
    always_comb begin : Z80_READ
        if (c_z_ram)
            o_z_dat = c_zram_dat;
        else if (c_z_ym)
            o_z_dat = i_ym_dat;
        else if (c_z_vdp || c_z_win)
            o_z_dat = r_win_dat;
        else
            o_z_dat = 8'hFF;
    end : Z80_READ

    assign o_z_wait_n  = !r_wait;
    assign o_z_busrq_n = !r_busreq;
    assign o_z_rst_n   = r_zreset_n;

    //-----------------------------------------------------------------------------------
    // 68000 side
    //-----------------------------------------------------------------------------------
    assign c_a0     = !i_be[1];                 // /LDS alone: the odd byte
    assign c_wbyte  = c_a0 ? i_dat[7:0] : i_dat[15:8];
    assign c_6_ram  = (i_adr[15:14] == 2'b00);
    assign c_6_ym   = (i_adr[15:13] == 3'b010);
    assign c_6_bank = (i_adr[15:8] == 8'h60);
    assign c_6_ymwr = i_wr && i_sel_z80 && c_6_ym;
    assign c_6byte  = c_6_ram ? c_6ram_dat : (c_6_ym ? i_ym_dat : 8'hFF);

    assign o_z80_dat  = {c_6byte, c_6byte};
    assign o_granted  = r_busreq && (!i_z_busak_n || !r_zreset_n);
    assign o_ctrl_dat = (i_adr[2:1] == 2'd1) ? {7'd0, !o_granted, 8'h00} : 16'h0000;
    assign o_busreq   = r_busreq;
    assign o_bank     = r_bank;

    // The YM2612 takes either side's write (the 68000 writes only while it holds the
    // Z80 bus, so the two never meet; the Z80's wins if they do).
    assign o_ym_wr  = c_z_ymwr || c_6_ymwr;
    assign o_ym_a   = c_z_ymwr ? i_z_adr[1:0] : {i_adr[1], c_a0};
    assign o_ym_dat = c_z_ymwr ? i_z_dat : c_wbyte;

    //-----------------------------------------------------------------------------------
    // 68000 bus master outputs
    //-----------------------------------------------------------------------------------
    assign o_m_own     = (r_m_state != M_IDLE) && (r_m_state != M_BR);
    assign o_m_adr     = r_m_adr[23:1];
    assign o_m_rd_wr_n = !r_m_wr;
    assign o_m_as_n    = !((r_m_state == M_AS) || (r_m_state == M_DS) || (r_m_state == M_WT) ||
                           (r_m_state == M_LAT));
    assign o_m_uds_n   = !(!r_m_adr[0] && ((!r_m_wr && (r_m_state == M_AS)) || (r_m_state == M_DS) ||
                                            (r_m_state == M_WT) || (r_m_state == M_LAT)));
    assign o_m_lds_n   = !( r_m_adr[0] && ((!r_m_wr && (r_m_state == M_AS)) || (r_m_state == M_DS) ||
                                            (r_m_state == M_WT) || (r_m_state == M_LAT)));
    assign o_m_dat     = {r_m_wdat, r_m_wdat};
    assign o_m_dat_oe  = o_m_own && r_m_wr;

    //-----------------------------------------------------------------------------------
    // Memories
    //-----------------------------------------------------------------------------------
    // Z80 RAM: port A the Z80, port B the 68000.
    /* verilator lint_off PINCONNECTEMPTY */
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 8                 ), // Bytes
        .N                  ( 8192              ), // 8 KiB
        .A                  ( 13                ), // A12-A0
        .REGISTERED         ( 1'b1              ), // Block-RAM read
        .IMPLEMENTATION     ( "RTL"             )) // Inferred
    u_zram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A: Z80                             // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( 1'b1              ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( i_z_adr[12:0]     ), // [I][13] Address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_zfirst && !i_z_wr_n && c_z_ram ), // [I][1] Write
        .i_awstrb           ( 1'b1              ), // [I][1]  One byte
        .i_awdat            ( i_z_dat           ), // [I][8]  Write data
        .o_ardat            ( c_zram_dat        ), // [O][8]  Read data
        //-----------------------------------------//------------------------------------
        // Port B: 68000                           //
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( 1'b1              ), // [I][1]  Unused
        .i_badr             ( {i_adr[12:1], c_a0} ), // [I][13] Address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( i_wr && i_sel_z80 && c_6_ram ), // [I][1] Write
        .i_bwstrb           ( 1'b1              ), // [I][1]  One byte
        .i_bwdat            ( c_wbyte           ), // [I][8]  Write data
        .o_brdat            ( c_6ram_dat        )); // [O][8]  Read data
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_zmem_q   <= 1'b0;
            r_bank     <= 9'd0;
            r_busreq   <= 1'b0;
            r_zreset_n <= 1'b0;
        end
        else begin
            r_zmem_q <= c_zmem;
            if (c_zfirst && !i_z_wr_n && c_z_bank)
                r_bank <= {i_z_dat[0], r_bank[8:1]};
            else if (i_wr && i_sel_z80 && c_6_bank)
                r_bank <= {c_wbyte[0], r_bank[8:1]};
            if (i_wr && i_sel_ctrl && i_be[1] && (i_adr[2:1] == 2'd1))
                r_busreq <= i_dat[8];
            if (i_wr && i_sel_ctrl && i_be[1] && (i_adr[2:1] == 2'd2))
                r_zreset_n <= i_dat[8];
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : WINDOW
        if (!i_rst_n) begin
            r_wait    <= 1'b0;
            r_m_req   <= 1'b0;
            r_m_adr   <= 24'd0;
            r_m_wr    <= 1'b0;
            r_m_wdat  <= 8'd0;
            r_win_dat <= 8'hFF;
            r_m_state <= M_IDLE;
            o_br_n    <= 1'b1;
            o_bgack_n <= 1'b1;
        end
        else begin
            if (c_zfirst && (c_z_win || c_z_vdp)) begin
                r_wait   <= 1'b1;
                r_m_req  <= 1'b1;
                r_m_adr  <= c_z_win ? {r_bank, i_z_adr[14:0]} : {16'hC000, i_z_adr[7:0]};
                r_m_wr   <= !i_z_wr_n;
                r_m_wdat <= i_z_dat;
            end
            case (r_m_state)
                M_IDLE:
                    if (r_m_req) begin
                        o_br_n    <= 1'b0;
                        r_m_state <= M_BR;
                    end
                M_BR:
                    if (i_ce_68k && !i_bg_n && i_cpu_off && i_cpu_as_n) begin
                        o_bgack_n <= 1'b0;
                        o_br_n    <= 1'b1;
                        r_m_req   <= 1'b0;
                        r_m_state <= M_S0;
                    end
                M_S0:  if (i_ce_68k) r_m_state <= M_AS;
                M_AS:  if (i_ce_68k) r_m_state <= r_m_wr ? M_DS : M_WT;
                M_DS:  if (i_ce_68k) r_m_state <= M_WT;
                M_WT:  if (i_ce_68k && !i_m_dtack_n) r_m_state <= M_LAT;
                M_LAT:
                    if (i_ce_68k) begin
                        r_win_dat <= r_m_adr[0] ? i_m_dat[7:0] : i_m_dat[15:8];
                        r_wait    <= 1'b0;
                        r_m_state <= M_REL;
                    end
                M_REL:
                    if (i_ce_68k) begin
                        o_bgack_n <= 1'b1;
                        r_m_state <= M_IDLE;
                    end
                default: r_m_state <= M_IDLE;
            endcase
        end
    end : WINDOW

endmodule : md_zbus
`default_nettype wire
