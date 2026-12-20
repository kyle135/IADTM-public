//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_cpu_map.sv
//  Module:      ng_cpu_map
//  Description:
//      Neo Geo 68000 address decode, /DTACK wait states and read-data mux (the NEO-C1
//      role). It decodes each mot_68000 bus cycle into one region, gives each device
//      its offset with the mirroring applied, answers /DTACK after the region's wait
//      states, and answers an interrupt acknowledge (FC = 111) with /VPA (autovector).
//
//        Region  Range              Device                        Wait states
//        PROM    $000000-$0FFFFF    P ROM bytes $000000-$0FFFFF   i_romwait (0 or 1)
//        VEC     $000000-$00007F    system ROM, BIOS vectors on   0
//        WRAM    $100000-$1FFFFF    64 KiB work RAM, A15-A1       0
//        PWIN    $200000-$2FFFFF    P ROM bytes $100000-$1FFFFF   i_pwait (0 to 3)
//        IO      $300000-$39FFFF    I/O, offset A19-A1            0
//        SYS     $3A0000-$3A001F    system latches, A4-A1         0
//        LSPC    $3C0000-$3C000F    LSPC registers, A3-A1         0
//        PAL     $400000-$7FFFFF    palette RAM, A12-A1           0
//        MCARD   $800000-$BFFFFF    memory card, A21-A1           2
//        SROM    $C00000-$CFFFFF    128 KiB system ROM, A16-A1    0
//        NONE    everything else    reads $FFFF, writes ignored   0
//
//      REG_SWPBIOS (a write to $3A0003) and REG_SWPROM (a write to $3A0013) set and
//      clear the vector latch, which reset sets: while it is set, $000000-$00007F reads
//      the system ROM, so the 68000 takes its reset vectors from the BIOS. The latch
//      lives here because it changes the decode; the other system latches belong to
//      ng_io (Gate 2). The P ROM bank latch written through PWIN belongs to ng_cart
//      (Gate 7), which maps PROM and PWIN to the cartridge: o_prom_adr here is {A21,
//      A19-A1}, the fixed MiB or the window, and ng_cart adds the bank.
//
//      Timing (one i_clk is one 68000 bus state): /DTACK asserts while the cycle has
//      had /AS low for 2 + 2 x waits bus states, so the CPU samples it at the end of S4
//      with no wait and one whole CPU clock later for each wait. Device strobes
//      o_dev_rd, o_dev_wr, o_wram_wr and o_pbank_wr pulse for one i_clk, in the first
//      state of the cycle with a data strobe asserted (S2 for a read, S4 for a write,
//      when the write data has been on the bus for a state); devices take the write
//      data from the bus. Read data must be valid by
//      the end of S6; a registered memory read from i_adr meets this. A P ROM read
//      (o_prom_rd) also holds /DTACK until i_prom_ready (Gate 7): ng_cart's acknowledge
//      may come later than the wait states, and the 68000 waits.
//
//      o_region codes: 0 idle, 1 PROM, 2 VEC, 3 WRAM, 4 PWIN, 5 IO, 6 SYS, 7 LSPC,
//      8 PAL, 9 MCARD, 10 SROM, 11 NONE (unmapped), 12 IACK.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_cpu_map
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock (one 68000 bus state)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 bus                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_as_n,               // /AS
    input  wire           i_rd_wr_n,            // R/W: read (1) / write (0)
    input  wire           i_uds_n,              // /UDS (D15-D8, even byte)
    input  wire           i_lds_n,              // /LDS (D7-D0, odd byte)
    input  wire  [23:1]   i_adr,                // A23-A1
    input  wire  [ 2:0]   i_fc,                 // FC2-FC0
    output logic          o_dtack_n,            // /DTACK
    output logic          o_vpa_n,              // /VPA, interrupt acknowledge only
    output logic [15:0]   o_dat,                // Read data
    output logic          o_dat_oe,             // Drive o_dat onto the data bus
    //------------------------------------------//---------------------------------------
    // Cartridge wait configuration             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_romwait,            // 1: one wait state on $000000-$0FFFFF
    input  wire  [ 1:0]   i_pwait,              // Wait states on $200000-$2FFFFF
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 3:0]   o_region,             // Region of the current cycle (above)
    output logic          o_bios_vec,           // Vector latch: 1 = BIOS vectors
    //------------------------------------------//---------------------------------------
    // P ROM                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_prom_rd,            // A read cycle in PROM or PWIN
    output logic [23:1]   o_prom_adr,           // P ROM word address
    input  wire  [15:0]   i_prom_dat,           // P ROM read data
    input  wire           i_prom_ready,         // The P ROM read's word has arrived
    output logic          o_pbank_wr,           // Write pulse to PWIN (bank select)
    //------------------------------------------//---------------------------------------
    // System ROM                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_srom_rd,            // A read cycle in SROM or VEC
    output logic [16:1]   o_srom_adr,           // System ROM word address
    input  wire  [15:0]   i_srom_dat,           // System ROM read data
    //------------------------------------------//---------------------------------------
    // Work RAM                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:1]   o_wram_adr,           // Work RAM word address
    output logic          o_wram_wr,            // Write pulse (lanes on o_be)
    input  wire  [15:0]   i_wram_dat,           // Work RAM read data
    //------------------------------------------//---------------------------------------
    // Devices (stubs at Gate 1)                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 4:0]   o_dev_sel,            // One-hot {MCARD, PAL, LSPC, SYS, IO}
    output logic          o_dev_rd,             // Read pulse to the selected device
    output logic          o_dev_wr,             // Write pulse to the selected device
    output logic [21:1]   o_dev_adr,            // Word offset within the device
    output logic [ 1:0]   o_be,                 // Byte enables {even, odd} = {~UDS, ~LDS}
    input  wire  [15:0]   i_io_dat,             // I/O read data
    input  wire  [15:0]   i_sys_dat,            // System latch read data
    input  wire  [15:0]   i_lspc_dat,           // LSPC read data
    input  wire  [15:0]   i_pal_dat,            // Palette read data
    input  wire  [15:0]   i_mcard_dat           // Memory card read data
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] R_IDLE  = 4'd0;      // No cycle
    localparam logic [3:0] R_PROM  = 4'd1;      // P ROM fixed bank
    localparam logic [3:0] R_VEC   = 4'd2;      // BIOS vectors over $000000-$00007F
    localparam logic [3:0] R_WRAM  = 4'd3;      // Work RAM and mirror
    localparam logic [3:0] R_PWIN  = 4'd4;      // P ROM window
    localparam logic [3:0] R_IO    = 4'd5;      // I/O
    localparam logic [3:0] R_SYS   = 4'd6;      // System latches
    localparam logic [3:0] R_LSPC  = 4'd7;      // LSPC registers
    localparam logic [3:0] R_PAL   = 4'd8;      // Palette RAM and mirror
    localparam logic [3:0] R_MCARD = 4'd9;      // Memory card
    localparam logic [3:0] R_SROM  = 4'd10;     // System ROM and mirror
    localparam logic [3:0] R_NONE  = 4'd11;     // Unmapped
    localparam logic [3:0] R_IACK  = 4'd12;     // Interrupt acknowledge

    localparam logic [3:0] SYS_SWPBIOS = 4'h1;  // $3A0003, A4-A1
    localparam logic [3:0] SYS_SWPROM  = 4'h9;  // $3A0013, A4-A1
    localparam logic [1:0] MCARD_WAITS = 2'd2;  // Memory card wait states
    localparam logic [3:0] AS_CNT_MAX  = 4'hF;  // Saturation of the /AS state count
    localparam logic [15:0] OPEN_BUS   = 16'hFFFF;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 3:0]  r_as_cnt;                     // Bus states with /AS low this cycle
    logic         r_strb_q;                     // A data strobe was asserted last state
    logic         r_bios_vec;                   // Vector latch

    // Combinational signals
    logic         c_iack;                       // Interrupt acknowledge cycle
    logic         c_cyc;                        // A memory cycle (not IACK)
    logic         c_strb;                       // A data strobe is asserted
    logic         c_strb_first;                 // First state with a data strobe
    logic [ 3:0]  c_map;                        // Region from the address alone
    logic [ 3:0]  c_region;                     // Region of a memory cycle
    logic [ 1:0]  c_waits;                      // Wait states of c_region
    logic [ 3:0]  c_dtack_at;                   // /AS states before /DTACK
    logic [15:0]  c_rdat;                       // Read data mux

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_iack       = !i_as_n && (i_fc == 3'b111);
    assign c_cyc        = !i_as_n && (i_fc != 3'b111);
    assign c_strb       = !i_uds_n || !i_lds_n;
    assign c_strb_first = c_cyc && c_strb && !r_strb_q;

    // The region of the address: the memory map contract.
    always_comb begin : ADDRESS_DECODE
        case (i_adr[23:20])
            4'h0:    c_map = (r_bios_vec && (i_adr[19:7] == 13'd0)) ? R_VEC : R_PROM;
            4'h1:    c_map = R_WRAM;
            4'h2:    c_map = R_PWIN;
            4'h3: begin
                if (i_adr[19:16] <= 4'h9)
                    c_map = R_IO;
                else if ((i_adr[19:16] == 4'hA) && (i_adr[15:5] == 11'd0))
                    c_map = R_SYS;
                else if ((i_adr[19:16] == 4'hC) && (i_adr[15:4] == 12'd0))
                    c_map = R_LSPC;
                else
                    c_map = R_NONE;
            end
            4'h4, 4'h5, 4'h6, 4'h7:
                     c_map = R_PAL;
            4'h8, 4'h9, 4'hA, 4'hB:
                     c_map = R_MCARD;
            4'hC:    c_map = R_SROM;
            default: c_map = R_NONE;
        endcase
    end : ADDRESS_DECODE

    assign c_region = c_cyc ? c_map : R_IDLE;

    always_comb begin : WAIT_STATES
        case (c_map)
            R_PROM:  c_waits = {1'b0, i_romwait};
            R_PWIN:  c_waits = i_pwait;
            R_MCARD: c_waits = MCARD_WAITS;
            default: c_waits = 2'd0;
        endcase
    end : WAIT_STATES

    assign c_dtack_at = 4'd2 + {1'b0, c_waits, 1'b0};

    always_comb begin : READ_MUX
        case (c_map)
            R_PROM, R_PWIN: c_rdat = i_prom_dat;
            R_VEC, R_SROM:  c_rdat = i_srom_dat;
            R_WRAM:         c_rdat = i_wram_dat;
            R_IO:           c_rdat = i_io_dat;
            R_SYS:          c_rdat = i_sys_dat;
            R_LSPC:         c_rdat = i_lspc_dat;
            R_PAL:          c_rdat = i_pal_dat;
            R_MCARD:        c_rdat = i_mcard_dat;
            default:        c_rdat = OPEN_BUS;
        endcase
    end : READ_MUX

    // Device offsets, with each region's mirroring applied.
    always_comb begin : DEVICE_OFFSET
        case (c_map)
            R_IO:    o_dev_adr = {2'd0, i_adr[19:1]};
            R_SYS:   o_dev_adr = {17'd0, i_adr[4:1]};
            R_LSPC:  o_dev_adr = {18'd0, i_adr[3:1]};
            R_PAL:   o_dev_adr = {9'd0, i_adr[12:1]};
            R_MCARD: o_dev_adr = i_adr[21:1];
            default: o_dev_adr = 21'd0;
        endcase
    end : DEVICE_OFFSET

    // A P ROM read also waits for ng_cart's acknowledge (Gate 7).
    assign o_dtack_n  = !(c_cyc && (r_as_cnt >= c_dtack_at) && (!o_prom_rd || i_prom_ready));
    assign o_vpa_n    = !c_iack;
    assign o_dat      = c_rdat;
    // A read ends with its data strobes: TAS holds /AS on between its read and write.
    assign o_dat_oe   = c_cyc && c_strb && i_rd_wr_n;
    assign o_region   = c_iack ? R_IACK : c_region;
    assign o_bios_vec = r_bios_vec;

    assign o_prom_rd  = o_dat_oe && ((c_map == R_PROM) || (c_map == R_PWIN));
    assign o_prom_adr = {3'd0, i_adr[21], i_adr[19:1]};
    assign o_pbank_wr = c_strb_first && !i_rd_wr_n && (c_map == R_PWIN);
    assign o_srom_rd  = o_dat_oe && ((c_map == R_SROM) || (c_map == R_VEC));
    assign o_srom_adr = i_adr[16:1];
    assign o_wram_adr = i_adr[15:1];
    assign o_wram_wr  = c_strb_first && !i_rd_wr_n && (c_map == R_WRAM);

    assign o_dev_sel  = c_cyc ? {(c_map == R_MCARD), (c_map == R_PAL), (c_map == R_LSPC),
                                 (c_map == R_SYS), (c_map == R_IO)} : 5'd0;
    assign o_dev_rd   = c_strb_first &&  i_rd_wr_n && (o_dev_sel != 5'd0);
    assign o_dev_wr   = c_strb_first && !i_rd_wr_n && (o_dev_sel != 5'd0);
    assign o_be       = {!i_uds_n, !i_lds_n};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BUS_STATE
        if (!i_rst_n) begin
            r_as_cnt <= 4'd0;
            r_strb_q <= 1'b0;
        end
        else begin
            r_strb_q <= c_cyc && c_strb;
            if (i_as_n || (i_rd_wr_n && !c_strb))       // ...or between TAS's read and write
                r_as_cnt <= 4'd0;
            else if (r_as_cnt != AS_CNT_MAX)
                r_as_cnt <= r_as_cnt + 4'd1;
        end
    end : BUS_STATE

    always_ff @(posedge i_clk) begin : VECTOR_LATCH
        if (!i_rst_n) begin
            r_bios_vec <= 1'b1;
        end
        else if (o_dev_wr && (c_map == R_SYS)) begin
            if (i_adr[4:1] == SYS_SWPBIOS)
                r_bios_vec <= 1'b1;
            else if (i_adr[4:1] == SYS_SWPROM)
                r_bios_vec <= 1'b0;
        end
    end : VECTOR_LATCH

endmodule : ng_cpu_map
`default_nettype wire
