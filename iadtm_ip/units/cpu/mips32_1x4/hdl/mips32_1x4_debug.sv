//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_debug.sv
//  Module:      mips32_1x4_debug
//  Description:
//      JTAG debug access for the quad-core complex (HW-017): system-bus reads and writes,
//      a per-core debug hold, and per-core fetch-address samples, all through one W-bit
//      JTAG data register. The JTAG side takes the signals of a virtual JTAG node
//      (Altera sld_virtual_jtag: tck, tdi, tdo and the Capture-, Shift- and Update-DR
//      states), so the module itself is vendor-neutral; the board instantiates the node.
//
//      Scan protocol (the ML505/GX75 debug registers' convention): Capture-DR loads the
//      status below; bits leave on TDO bit 0 first, so a W-bit scan returns the status as
//      one number. The W bits shifted in are a command, which runs in the i_clk domain
//      once Update-DR ends the scan. W = 80 + 32 * NUM_CORES (208 for four cores).
//
//      Command (shifted in):
//        [3:0]    CMD     0 NOP, 1 READ, 2 WRITE, 3 HOLD; other values act as NOP
//        [7:4]    KEY     must be 0xD, or the scan is a NOP (an all-zero scan is a NOP)
//        [9:8]    SIZE    READ/WRITE: 0 byte, 1 halfword, 2 or 3 word
//        [15:10]  -       0
//        [47:16]  ADDR    READ/WRITE: physical byte address (aligned down to SIZE);
//                         HOLD: [NUM_CORES-1:0] = 1 holds that core in reset
//        [79:48]  WDATA   WRITE: data in the low SIZE bytes (copied to every lane)
//
//      Status (captured):
//        [7:0]    ID      0x4D
//        [11:8]   VERSION 1
//        [15:12]  NUM_CORES
//        [16]     BUSY    a READ or WRITE is still on the bus
//        [17]     DROPPED a command arrived while BUSY and was ignored (cleared by the
//                         next READ, WRITE or HOLD that runs)
//        [19:18]  -       0
//        [23:20]  SEQ     READ, WRITE and HOLD commands completed, modulo 16
//        [31:24]  HOLD    the hold mask (bit n: core n held by the debugger)
//        [39:32]  RUNNING bit n: core n is out of reset (system reset, CORE_RUN, HOLD)
//        [47:40]  -       0
//        [79:48]  RDATA   the whole bus word returned by the last READ (little-endian:
//                         the byte at address a is in bits [8*(a%4)+7 : 8*(a%4)])
//        [80+32n+31 : 80+32n]  FETCH[n]  core n's last instruction-fetch address
//                         (physical: exact for uncached fetches, the I-cache line address
//                         for cached ones), sampled when the previous scan's command
//                         arrived
//
//      Bus master: one single transfer at a time on the data bus (master NUM_CORES of the
//      data arbiter, so it reaches SDRAM, peripherals, the boot ROM and the interrupt and
//      run-control window like a core does), HPROT = data, privileged, uncached. Its
//      stores are snooped by every I- and D-cache and clear LL reservations, as another
//      core's would. Reads see memory (the D-caches are write-through).
//
//      Hold: o_hold[n] holds core n in reset, core 0 included (CORE_RUN cannot stop core
//      0). Releasing it restarts the core at the boot ROM, where the GX150 crt0 jumps to
//      a nonzero START_PC[n]. Like clearing CORE_RUN, holding a core that is in the middle
//      of a bus transfer abandons it.
//
//      Clock crossing: the command reaches i_clk through a toggle synchronizer and is read
//      from a TCK-domain register that changes only at the next Update-DR (at least W TCK
//      cycles later, far more than the 4 i_clk cycles needed). The status crosses to TCK
//      unsynchronized: its fields change only when a command arrives or a bus transfer
//      ends, and RDATA is written a cycle before BUSY clears, so a scan that sees BUSY = 0
//      sees settled data. Constrain the crossing as a false path.
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module mips32_1x4_debug
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer NUM_CORES = 4,            // Cores (1 to 8)
    parameter integer ADDR_BITS = 32,           // Address bus width (32)
    parameter integer DATA_BITS = 32,           // Data bus width (32)
    parameter integer W         = 80 + 32 * NUM_CORES // Scan length in bits
)  (//------------------------------------------//---------------------------------------
    // JTAG node (TCK domain)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                                 i_tck,        // TCK
    input  wire                                 i_tdi,        // TDI
    output wire                                 o_tdo,        // TDO
    input  wire                                 i_cdr,        // Capture-DR state
    input  wire                                 i_sdr,        // Shift-DR state
    input  wire                                 i_udr,        // Update-DR state
    //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                                 i_clk,        // System clock
    input  wire                                 i_rst_n,      // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // AHB-Lite master (data bus)               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ADDR_BITS-1:0]                o_HADDR,      // Address
    output logic                                o_HWRITE,     // Write enable
    output logic [2:0]                          o_HSIZE,      // Transfer size
    output logic [1:0]                          o_HTRANS,     // Transfer type
    output logic [3:0]                          o_HPROT,      // Protection
    output logic [DATA_BITS-1:0]                o_HWDATA,     // Write data (data phase)
    input  wire  [DATA_BITS-1:0]                i_HRDATA,     // Read data (data phase)
    input  wire                                 i_HREADY,     // Transfer ready
    //------------------------------------------//---------------------------------------
    // Cores                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [NUM_CORES-1:0]                o_hold,       // 1 holds that core in reset
    input  wire  [NUM_CORES-1:0]                i_running,    // That core is out of reset
    input  wire  [NUM_CORES-1:0][ADDR_BITS-1:0] i_fetch_addr  // Last fetch address of each core
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0] ID      = 8'h4D;     // Status [7:0]
    localparam logic [3:0] VERSION = 4'd1;      // Status [11:8]
    localparam logic [3:0] KEY     = 4'hD;      // Command [7:4]
    localparam logic [3:0] CMD_NOP   = 4'd0;
    localparam logic [3:0] CMD_READ  = 4'd1;
    localparam logic [3:0] CMD_WRITE = 4'd2;
    localparam logic [3:0] CMD_HOLD  = 4'd3;
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [3:0] HPROT_DATA    = 4'b0011;    // Data, privileged, uncached

    typedef enum logic [1:0] {
        S_IDLE,                                 // No transfer
        S_ADDR,                                 // Address phase on the bus
        S_DATA,                                 // Data phase on the bus
        S_DONE                                  // RDATA written; BUSY clears next
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // TCK domain
    logic [W-1:0]   r_shift;                    // Scan shift register
    logic [79:0]    r_cmd;                      // Command from the last Update-DR
    logic           r_update_tgl = 1'b0;        // Toggles at each Update-DR

    // i_clk domain
    logic [2:0]     r_update_sync = 3'd0;       // r_update_tgl synchronizer (not reset)
    logic           c_arrive;                   // A command arrived this cycle
    logic           c_key_ok;                   // It carries the key
    logic [3:0]     c_cmd;                      // Its CMD field
    state_t         r_state;                    // Bus transfer state
    logic           r_busy;                     // Status BUSY
    logic           r_dropped;                  // Status DROPPED
    logic [3:0]     r_seq;                      // Status SEQ
    logic [NUM_CORES-1:0] r_hold;               // Status HOLD
    logic [31:0]    r_rdata;                    // Status RDATA
    logic [NUM_CORES-1:0][31:0] r_fetch;        // Status FETCH[]
    logic [W-1:0]   c_status;                   // Status word

    //-----------------------------------------------------------------------------------
    // TCK domain: the scan register
    //-----------------------------------------------------------------------------------
    assign o_tdo = r_shift[0];

    always_ff @(posedge i_tck) begin
        if (i_cdr)
            r_shift <= c_status;
        else if (i_sdr)
            r_shift <= {i_tdi, r_shift[W-1:1]};
        if (i_udr) begin
            r_cmd        <= r_shift[79:0];
            r_update_tgl <= ~r_update_tgl;
        end
    end

    //-----------------------------------------------------------------------------------
    // Status
    //-----------------------------------------------------------------------------------
    always_comb begin
        c_status         = '0;
        c_status[7:0]    = ID;
        c_status[11:8]   = VERSION;
        c_status[15:12]  = 4'(NUM_CORES);
        c_status[16]     = r_busy;
        c_status[17]     = r_dropped;
        c_status[23:20]  = r_seq;
        c_status[24 +: NUM_CORES] = r_hold;
        c_status[32 +: NUM_CORES] = i_running;
        c_status[79:48]  = r_rdata;
        for (int n = 0; n < NUM_CORES; n++)
            c_status[80 + 32 * n +: 32] = r_fetch[n];
    end

    //-----------------------------------------------------------------------------------
    // i_clk domain: command arrival
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk)
        r_update_sync <= {r_update_sync[1:0], r_update_tgl};

    assign c_arrive = r_update_sync[2] ^ r_update_sync[1];
    assign c_key_ok = (r_cmd[7:4] == KEY);
    assign c_cmd    = c_key_ok ? r_cmd[3:0] : CMD_NOP;

    //-----------------------------------------------------------------------------------
    // i_clk domain: commands and the bus master
    //-----------------------------------------------------------------------------------
    assign o_HTRANS = (r_state == S_ADDR) ? HTRANS_NONSEQ : HTRANS_IDLE;
    assign o_HPROT  = HPROT_DATA;
    assign o_hold   = r_hold;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state   <= S_IDLE;
            r_busy    <= 1'b0;
            r_dropped <= 1'b0;
            r_seq     <= '0;
            r_hold    <= '0;
            r_rdata   <= '0;
            r_fetch   <= '0;
            o_HADDR   <= '0;
            o_HWRITE  <= 1'b0;
            o_HSIZE   <= 3'd0;
            o_HWDATA  <= '0;
        end
        else begin
            if (c_arrive) begin
                r_fetch <= i_fetch_addr;
                if (c_cmd == CMD_READ || c_cmd == CMD_WRITE || c_cmd == CMD_HOLD) begin
                    if (r_busy) begin
                        r_dropped <= 1'b1;
                    end
                    else begin
                        r_dropped <= 1'b0;
                        if (c_cmd == CMD_HOLD) begin
                            r_hold <= r_cmd[16 +: NUM_CORES];
                            r_seq  <= r_seq + 4'd1;
                        end
                        else begin
                            r_busy   <= 1'b1;
                            r_state  <= S_ADDR;
                            o_HWRITE <= (c_cmd == CMD_WRITE);
                            case (r_cmd[9:8])
                                2'd0: begin
                                    o_HSIZE  <= 3'd0;
                                    o_HADDR  <= r_cmd[47:16];
                                    o_HWDATA <= {4{r_cmd[55:48]}};
                                end
                                2'd1: begin
                                    o_HSIZE  <= 3'd1;
                                    o_HADDR  <= {r_cmd[47:17], 1'b0};
                                    o_HWDATA <= {2{r_cmd[63:48]}};
                                end
                                default: begin
                                    o_HSIZE  <= 3'd2;
                                    o_HADDR  <= {r_cmd[47:18], 2'b00};
                                    o_HWDATA <= r_cmd[79:48];
                                end
                            endcase
                        end
                    end
                end
            end

            case (r_state)
                S_ADDR:
                    if (i_HREADY)
                        r_state <= S_DATA;
                S_DATA:
                    if (i_HREADY) begin
                        if (!o_HWRITE)
                            r_rdata <= i_HRDATA;
                        r_state <= S_DONE;
                    end
                S_DONE: begin
                    r_busy  <= 1'b0;
                    r_seq   <= r_seq + 4'd1;
                    r_state <= S_IDLE;
                end
                default: ;
            endcase
        end
    end

endmodule : mips32_1x4_debug
`default_nettype wire
