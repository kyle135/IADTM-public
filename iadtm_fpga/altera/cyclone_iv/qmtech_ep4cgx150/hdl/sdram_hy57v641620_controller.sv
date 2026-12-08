//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_hy57v641620_controller.sv
//  Module:      qmtech_sdram_hy57v641620_controller (board copy; renamed so it
//               cannot collide with iadtm_ip/units/peripheral/sdram's module)
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8, TQFP-144)
//  Source:      http://rzrd.net/product/?79_502.html
//
//  Description:
//      Single-clock SDR SDRAM controller for the on-board HY57V641620 (64 Mbit).
//
//      Device organisation (HY57V641620, 4M x 16):
//        Banks .......... 4   (BS[1:0])         Rows ... 4096 (A[11:0])
//        Columns ........ 256 (A[7:0])          DQ ..... 16 bit
//        Refresh ........ 4096 cycles / 64 ms -> tREFI ~= 15.6 us
//
//      Operation:
//        - JEDEC power-up init: stable-clock wait -> PRECHARGE ALL ->
//          8x AUTO REFRESH -> LOAD MODE REGISTER.
//        - Single-halfword READ / WRITE using READ/WRITE with AUTO-PRECHARGE
//          (A10=1), so every access opens and closes its own row -- no open-row
//          tracking. Burst length 1. Byte masking via L/U DQM from i_cmd_wstrb.
//        - Periodic AUTO REFRESH inserted whenever the refresh timer expires
//          and the controller is idle (refresh has priority over a fresh cmd).
//
//      Command interface (decoupled valid/ready in, pulsed response out):
//        - A command is accepted on any cycle where o_cmd_ready & i_cmd_valid.
//          It is latched into a 1-deep holding register (o_cmd_ready drops until
//          the access completes), so acceptance is independent of FSM state and
//          a pending command cannot be lost to a concurrent refresh.
//        - o_rsp_valid pulses for one cycle when the access completes, for BOTH
//          reads and writes; o_rsp_rdata is valid on that pulse for reads.
//        - i_cmd_addr is a 16-bit-word (halfword) address: {bank, row, col} =
//          addr[21:20], addr[19:8], addr[7:0]. Bits [23:22] are ignored.
//
//      Clocking:
//        - Everything is synchronous to i_clk; all SDRAM outputs are registered
//          (command strobes are combinational off the registered command word,
//          so they land on the same edge as the registered address).
//        - o_sd_clk is the inverted controller clock (180 deg), giving the SDRAM
//          half a period of command/data setup relative to the FPGA launch edge.
//          Fine for the board's 20 MHz controller clock; for a faster clock,
//          forward a PLL phase-shifted clock or a DDIO primitive instead and
//          constrain it in the .sdc.
//
//      Current state:
//        - Init, periodic refresh, single-halfword R/W with auto-precharge and
//          byte masking: complete. Drops into fpga_top's SDRAM arbiter directly.
//        - RD_CAP_CYC (extra read-capture delay over CAS latency) is set for the
//          20 MHz / inverted-clock case; re-tune on the bench / in sim if the
//          controller clock or the clock-forwarding scheme changes.
//
//      Still TODO:
//        - Bench / sim tune of RD_CAP_CYC against the real board flight time.
//        - Optional burst (BL>1) page-mode path if bandwidth ever matters.
//
//  Date:        2026-06-04
//---------------------------------------------------------------------------------------
`default_nettype none
module qmtech_sdram_hy57v641620_controller #(
    //---------------------------------//------------------------------------------------
    // Parameter                       // Description
    //---------------------------------//------------------------------------------------
    parameter int unsigned CLK_HZ     = 20_000_000, // controller clock [Hz], integer MHz
    parameter int unsigned BANK_BITS  = 2,          // BS width        (4 banks)
    parameter int unsigned ROW_BITS   = 12,         // row address     (A0-A11)
    parameter int unsigned COL_BITS   = 8,          // column address  (A0-A7)
    parameter int unsigned SA_BITS    = 12,         // SDRAM address-bus width (sd_a)
    parameter int unsigned DATA_BITS  = 16,         // DQ width
    parameter int unsigned T_PU_US    = 200,        // power-up stable-clock wait [us] (>=100)
    parameter int unsigned T_RCD_NS   = 20,         // ACTIVE -> READ/WRITE
    parameter int unsigned T_RP_NS    = 20,         // PRECHARGE period
    parameter int unsigned T_RFC_NS   = 66,         // AUTO-REFRESH cycle (>= tRC)
    parameter int unsigned T_WR_NS    = 14,         // write recovery (tDPL)
    parameter int unsigned T_REFI_NS  = 15_625,     // avg refresh interval (64ms / 4096)
    parameter int unsigned T_MRD_CYC  = 2,          // LOAD-MODE -> next command [clocks]
    parameter int unsigned CAS_LAT    = 2,          // CAS latency (mode register), 2 or 3
    parameter int unsigned RD_CAP_CYC = 1           // extra read-capture delay over CAS_LAT
) (
    //---------------------------------//------------------------------------------------
    // Clock and reset                 // Description
    //---------------------------------//------------------------------------------------
    input  wire                       i_clk,        // controller clock
    input  wire                       i_rst_n,       // synchronous reset, active-low

    //---------------------------------//------------------------------------------------
    // Command interface (in)          // Description
    //---------------------------------//------------------------------------------------
    input  wire                       i_cmd_valid,  // command request strobe
    input  wire                       i_cmd_write,  // 1 = write, 0 = read
    input  wire [23:0]                i_cmd_addr,   // halfword address {bank,row,col}
    input  wire [15:0]                i_cmd_wdata,  // write data
    input  wire [ 1:0]                i_cmd_wstrb,  // byte write-enables (1 = write that byte)
    output wire                       o_cmd_ready,  // can accept a command this cycle

    //---------------------------------//------------------------------------------------
    // Response interface (out)        // Description
    //---------------------------------//------------------------------------------------
    output reg                        o_rsp_valid,  // response valid (1-cycle pulse)
    output reg  [15:0]                o_rsp_rdata,  // read data, valid on o_rsp_valid
    output reg                        o_init_done,  // init sequence complete
    output wire                       o_busy,       // a command is in flight

    //---------------------------------//------------------------------------------------
    // SDRAM pin side                  // Description
    //---------------------------------//------------------------------------------------
    output wire                       o_sd_clk,     // SDRAM clock (inverted i_clk)
    output reg                        o_sd_cke,     // clock enable
    output wire                       o_sd_cs_n,    // chip select          (active-low)
    output wire                       o_sd_ras_n,   // row address strobe   (active-low)
    output wire                       o_sd_cas_n,   // column address strobe(active-low)
    output wire                       o_sd_we_n,    // write enable         (active-low)
    output reg                        o_sd_ldqm,    // DQ0..7  mask (1 = masked)
    output reg                        o_sd_udqm,    // DQ8..15 mask (1 = masked)
    output reg  [BANK_BITS-1:0]       o_sd_bs,      // bank select
    output reg  [SA_BITS-1:0]         o_sd_a,       // address / mode-register bus
    inout  wire [DATA_BITS-1:0]       io_sd_dq      // bidirectional data bus
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int unsigned CLK_MHZ = CLK_HZ / 1_000_000;        // assumes integer-MHz clock

    // ns -> clock cycles, rounded up:  ceil(ns / (1000/MHz)) = ceil(ns*MHz/1000)
    `define NS2CYC(ns) (((ns) * CLK_MHZ + 999) / 1000)

    localparam int unsigned C_RCD  = `NS2CYC(T_RCD_NS);          // ACTIVE -> R/W   wait
    localparam int unsigned C_RP   = `NS2CYC(T_RP_NS);           // precharge       wait
    localparam int unsigned C_RFC  = `NS2CYC(T_RFC_NS);          // refresh         wait
    localparam int unsigned C_WR   = `NS2CYC(T_WR_NS);           // write-recovery  wait
    localparam int unsigned C_MRD  = T_MRD_CYC;                  // mode-register   wait
    localparam int unsigned C_PU   = T_PU_US * CLK_MHZ;          // power-up        wait (us*MHz)
    localparam int unsigned C_REFI = (T_REFI_NS * CLK_MHZ) / 1000; // refresh interval (floor)

    localparam int unsigned NUM_INIT_REF = 8;                    // auto-refreshes during init
    localparam int unsigned A10          = 10;                   // auto-precharge / precharge-all bit
    localparam int unsigned WAIT_W       = $clog2(C_PU + 1);     // widest down-counter
    localparam int unsigned REFI_W       = $clog2(C_REFI + 1);   // refresh-timer width

    // Mode register: { reserved, WB, opmode[1:0], CAS[2:0], BT, BL[2:0] }
    //   BL=000 (1), BT=0 (sequential), opmode=00 (normal), WB=0 (burst R+W).
    localparam logic [SA_BITS-1:0] MODE_REG = SA_BITS'(CAS_LAT << 4);

    // SDRAM command encoding {cs_n, ras_n, cas_n, we_n}.
    localparam logic [3:0] CMD_NOP     = 4'b0111;
    localparam logic [3:0] CMD_ACTIVE  = 4'b0011;
    localparam logic [3:0] CMD_READ    = 4'b0101;
    localparam logic [3:0] CMD_WRITE   = 4'b0100;
    localparam logic [3:0] CMD_PRE     = 4'b0010; // precharge (A10=1 -> all banks)
    localparam logic [3:0] CMD_REFRESH = 4'b0001; // auto refresh
    localparam logic [3:0] CMD_LMR     = 4'b0000; // load mode register

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        ST_PU,          // power-up stable-clock wait
        ST_PRE_ALL,     // initial PRECHARGE ALL
        ST_INIT_REF,    // 8x AUTO REFRESH during init
        ST_MRS,         // LOAD MODE REGISTER
        ST_IDLE,        // ready; arbitrate refresh vs. pending command
        ST_REF,         // periodic AUTO REFRESH
        ST_ACT,         // ACTIVE (open row)
        ST_READ_WAIT,   // wait CAS latency (+capture margin), then latch DQ
        ST_RECOVER      // tWR / tRP recovery, then pulse response
    } state_t;

    state_t                 r_state;
    logic [3:0]             r_cmd;          // {cs,ras,cas,we} this cycle
    logic [WAIT_W-1:0]      r_wait;         // generic timing down-counter
    logic [3:0]             r_init_ref;     // init refresh counter

    logic [REFI_W-1:0]      r_refi_cnt;     // refresh-interval timer
    logic                   r_ref_req;      // a periodic refresh is due

    // 1-deep command holding register (filled on accept, drained on completion)
    logic                   r_cmd_pending;
    logic                   r_hold_write;
    logic [BANK_BITS-1:0]   r_hold_bank;
    logic [ROW_BITS-1:0]    r_hold_row;
    logic [COL_BITS-1:0]    r_hold_col;
    logic [DATA_BITS-1:0]   r_hold_wdata;
    logic [1:0]             r_hold_wstrb;

    // data-bus tri-state / capture
    logic                   r_dq_oe;        // 1 = FPGA drives DQ (write)
    logic [DATA_BITS-1:0]   r_dq_out;       // registered write data to the pads
    logic [DATA_BITS-1:0]   r_dq_in;        // registered captured read data

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Accept a command only when idle-capacity exists (1-deep). Decoupled from
    // the FSM state so a fresh command is never lost to a concurrent refresh.
    assign o_cmd_ready = o_init_done & ~r_cmd_pending;
    assign o_busy      = r_cmd_pending;

    wire w_accept = o_cmd_ready & i_cmd_valid;

    // Address decode of the incoming halfword address: {bank, row, col}.
    wire [BANK_BITS-1:0] w_req_bank = i_cmd_addr[COL_BITS+ROW_BITS +: BANK_BITS];
    wire [ROW_BITS-1:0]  w_req_row  = i_cmd_addr[COL_BITS          +: ROW_BITS];
    wire [COL_BITS-1:0]  w_req_col  = i_cmd_addr[0                 +: COL_BITS];

    // Command strobes are combinational off the registered command word, so they
    // change on the same edge as o_sd_bs / o_sd_a (one flop stage, no skew).
    assign o_sd_cs_n  = r_cmd[3];
    assign o_sd_ras_n = r_cmd[2];
    assign o_sd_cas_n = r_cmd[1];
    assign o_sd_we_n  = r_cmd[0];

    // 180-degree clock to the SDRAM (see header note on faster clocks).
    assign o_sd_clk = ~i_clk;

    // Drive DQ only during a write, else release to high-Z for reads.
    assign io_sd_dq = r_dq_oe ? r_dq_out : {DATA_BITS{1'bz}};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Refresh-interval timer: free-running once init completes. Sets r_ref_req;
    // the FSM clears it when it issues the AUTO REFRESH. One pending request is
    // sufficient (serviced within one transaction time, << tREFI).
    always_ff @(posedge i_clk) begin : REFRESH_TIMER
        if (!i_rst_n || !o_init_done) begin
            r_refi_cnt <= '0;
            r_ref_req  <= 1'b0;
        end
        else begin
            if (r_refi_cnt == REFI_W'(C_REFI - 1)) begin   // period = C_REFI clocks, never above T_REFI_NS
                r_refi_cnt <= '0;
                r_ref_req  <= 1'b1;
            end
            else begin
                r_refi_cnt <= r_refi_cnt + 1'b1;
            end
            if (r_state == ST_REF) r_ref_req <= 1'b0; // serviced
        end
    end : REFRESH_TIMER

    // Command-acceptance / holding register: independent of FSM state.
    always_ff @(posedge i_clk) begin : CMD_ACCEPT
        if (!i_rst_n) begin
            r_cmd_pending <= 1'b0;
            r_hold_write  <= 1'b0;
            r_hold_bank   <= '0;
            r_hold_row    <= '0;
            r_hold_col    <= '0;
            r_hold_wdata  <= '0;
            r_hold_wstrb  <= 2'b00;
        end
        else begin
            if (w_accept) begin
                r_cmd_pending <= 1'b1;
                r_hold_write  <= i_cmd_write;
                r_hold_bank   <= w_req_bank;
                r_hold_row    <= w_req_row;
                r_hold_col    <= w_req_col;
                r_hold_wdata  <= i_cmd_wdata;
                r_hold_wstrb  <= i_cmd_wstrb;
            end
            // Drained when the access completes (response pulse in ST_RECOVER).
            if (o_rsp_valid) r_cmd_pending <= 1'b0;
        end
    end : CMD_ACCEPT

    // Main control FSM.
    always_ff @(posedge i_clk) begin : SDRAM_FSM
        if (!i_rst_n) begin
            r_state     <= ST_PU;
            r_wait      <= WAIT_W'(C_PU - 1);
            r_init_ref  <= '0;
            r_cmd       <= CMD_NOP;
            o_sd_cke    <= 1'b0;                    // CKE low through reset
            o_sd_a      <= '0;
            o_sd_bs     <= '0;
            o_sd_ldqm   <= 1'b1;                    // masked while idle/reset
            o_sd_udqm   <= 1'b1;
            o_init_done <= 1'b0;
            o_rsp_valid <= 1'b0;
            o_rsp_rdata <= '0;
            r_dq_oe     <= 1'b0;
            r_dq_out    <= '0;
            r_dq_in     <= '0;
        end
        else begin
            // ---- defaults asserted every cycle; states below override ----
            r_cmd       <= CMD_NOP;                 // NOP unless a command is issued
            o_sd_cke    <= 1'b1;                     // clock enabled out of reset
            o_sd_ldqm   <= 1'b0;                     // DQ unmasked by default
            o_sd_udqm   <= 1'b0;
            o_rsp_valid <= 1'b0;                     // single-cycle pulse
            r_dq_oe     <= 1'b0;                     // release DQ unless writing
            r_dq_in     <= io_sd_dq;                 // continuously capture inputs

            if (r_wait != '0) begin
                // ---- generic timed wait: hold NOP until the counter expires ----
                r_wait <= r_wait - 1'b1;
            end
            else begin
                unique case (r_state)
                    //========================= INITIALISATION =========================
                    ST_PU: begin                     // power-up wait elapsed
                        r_cmd       <= CMD_PRE;      // PRECHARGE ALL
                        o_sd_a      <= '0;
                        o_sd_a[A10] <= 1'b1;
                        r_wait      <= WAIT_W'(C_RP - 1);
                        r_state     <= ST_PRE_ALL;
                    end
                    ST_PRE_ALL: begin
                        r_cmd      <= CMD_REFRESH;
                        r_init_ref <= 4'd1;
                        r_wait     <= WAIT_W'(C_RFC - 1);
                        r_state    <= ST_INIT_REF;
                    end
                    ST_INIT_REF: begin
                        if (r_init_ref < NUM_INIT_REF[3:0]) begin
                            r_cmd      <= CMD_REFRESH;
                            r_init_ref <= r_init_ref + 1'b1;
                            r_wait     <= WAIT_W'(C_RFC - 1);
                        end
                        else begin
                            r_cmd   <= CMD_LMR;      // LOAD MODE REGISTER
                            o_sd_bs <= '0;
                            o_sd_a  <= MODE_REG;
                            r_wait  <= WAIT_W'(C_MRD - 1);
                            r_state <= ST_MRS;
                        end
                    end
                    ST_MRS: begin
                        o_init_done <= 1'b1;
                        r_state     <= ST_IDLE;
                    end

                    //=========================== STEADY STATE ==========================
                    ST_IDLE: begin
                        if (r_ref_req) begin
                            r_cmd   <= CMD_REFRESH;  // periodic refresh wins
                            r_wait  <= WAIT_W'(C_RFC - 1);
                            r_state <= ST_REF;
                        end
                        else if (r_cmd_pending && !o_rsp_valid) begin
                            // !o_rsp_valid: the pending flag clears one cycle
                            // after the response pulse (it lives in CMD_ACCEPT),
                            // so this guard stops the just-finished command from
                            // being re-issued during that overlap cycle.
                            r_cmd   <= CMD_ACTIVE;   // open the row
                            o_sd_bs <= r_hold_bank;
                            o_sd_a  <= SA_BITS'(r_hold_row);
                            r_wait  <= WAIT_W'(C_RCD - 1);
                            r_state <= ST_ACT;
                        end
                    end
                    ST_REF: begin
                        r_state <= ST_IDLE;          // refresh wait already elapsed
                    end

                    //============================== ACCESS =============================
                    ST_ACT: begin
                        // tRCD elapsed -> issue the column command (auto-precharge).
                        o_sd_bs              <= r_hold_bank;
                        o_sd_a               <= '0;
                        o_sd_a[COL_BITS-1:0] <= r_hold_col; // column on A0..A(COL-1)
                        o_sd_a[A10]          <= 1'b1;        // AUTO-PRECHARGE
                        if (r_hold_write) begin
                            r_cmd     <= CMD_WRITE;
                            r_dq_oe   <= 1'b1;               // drive data with the command
                            r_dq_out  <= r_hold_wdata;
                            o_sd_ldqm <= ~r_hold_wstrb[0];   // 1 = mask the byte
                            o_sd_udqm <= ~r_hold_wstrb[1];
                            r_wait    <= WAIT_W'(C_WR + C_RP - 1); // tWR + tRP recovery
                            r_state   <= ST_RECOVER;
                        end
                        else begin
                            r_cmd   <= CMD_READ;
                            r_wait  <= WAIT_W'(CAS_LAT + RD_CAP_CYC - 1);
                            r_state <= ST_READ_WAIT;
                        end
                    end
                    ST_READ_WAIT: begin
                        // CAS latency (+capture margin) elapsed: data is in r_dq_in.
                        o_rsp_rdata <= r_dq_in;
                        r_wait      <= WAIT_W'(C_RP - 1); // let auto-precharge complete
                        r_state     <= ST_RECOVER;
                    end
                    ST_RECOVER: begin
                        o_rsp_valid <= 1'b1;             // signals completion (read or write)
                        r_state     <= ST_IDLE;
                    end

                    default: r_state <= ST_PU;
                endcase
            end
        end
    end : SDRAM_FSM

    `undef NS2CYC

endmodule : qmtech_sdram_hy57v641620_controller
`default_nettype wire
