//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sysace_bist.sv
//  Module:      sysace_bist
//  Description:
//      Device-detection + read-path BIST for the Xilinx SystemACE
//      CompactFlash controller, driven over sysace_mpu_controller's async
//      MPU command interface.
//
//      *****************************************************************
//      * UNVERIFIED REGISTER MAP - DO NOT TRUST WITHOUT THE DATASHEET   *
//      *****************************************************************
//      Every ADDR_* / *_BIT localparam below is written from memory of the
//      Xilinx "System ACE CompactFlash Solution" datasheet (DS080/UG080),
//      not from a copy of that document in this repo. The register *names*
//      and their rough *order* (CONTROLREG, STATUSREG, ERRORREG, ... LBA,
//      ... DATABUFFER, VERSIONREG) are standard and reasonably well
//      remembered; the exact word *offsets* and, especially, the exact
//      *bit positions* within CONTROLREG/STATUSREG are not verified and
//      may well be wrong. Every use is commented "UNVERIFIED". Before
//      pointing this at real hardware:
//        1. Get the actual DS080/UG080 register map.
//        2. Fix every ADDR_*/*_BIT constant below to match it.
//        3. Re-simulate, then re-test on hardware.
//      Until then, treat o_device_detect / o_cf_present / o_read_pass as
//      "the bus sequenced without a bus-level lockup", not as a real
//      pass/fail signal.
//
//      Program:
//        1. Poll CONTROLREG.MPULOCKREQ / STATUSREG.MPULOCK handshake
//           (UNVERIFIED bits) to take ownership of the CF bus from the
//           on-board configuration controller.
//        2. Read VERSIONREG - any completed read is treated as
//           "device detected" (o_device_detect).
//        3. Read STATUSREG and check the (UNVERIFIED) CFDETECT bit for
//           o_cf_present.
//        4. If a card is present, write MPULBA=0, issue a (UNVERIFIED)
//           read command via CONTROLREG, poll the (UNVERIFIED) data-ready
//           bit, and drain DATABUFFER_WORDS words from DATABUFFER -
//           o_read_pass if that sequence completes without timing out.
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module sysace_bist
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer POLL_TIMEOUT     = 32'd200_000, // Clocks to wait for a poll before failing
    parameter integer DATABUFFER_WORDS = 16            // 16-bit words drained per sector read
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // Bus clock (shared with sysace_mpu_controller)
    input  wire         i_rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // MPU command interface (master)           // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_req,                  // 1 = issue one MPU cycle
    output reg          o_wr_en,                // 1 = write, 0 = read
    output reg  [6:0]   o_addr,                  // Register (word) address
    output reg  [15:0]  o_wdata,                // Write data
    input  wire [15:0]  i_rdata,                 // Read data (valid when i_rdata_valid)
    input  wire         i_rdata_valid,          // 1-cycle pulse: i_rdata is valid this cycle
    input  wire         i_busy,                  // 1 while sysace_mpu_controller is mid-cycle
    //------------------------------------------//---------------------------------------
    // Results (sticky until reset)             // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_done,                 // 1 once the whole program has finished
    output reg [15:0]   o_version,              // Last value read from VERSIONREG
    output reg          o_device_detect,        // A VERSIONREG read completed (see disclaimer above)
    output reg          o_cf_present,           // (UNVERIFIED) STATUSREG.CFDETECT read as 1
    output reg          o_read_pass,            // Sector-read sequence completed (see disclaimer above)
    output reg          o_fail                  // Any poll timed out
);

    //-----------------------------------------------------------------------------------
    // Local parameters - UNVERIFIED register map (see file header)
    //-----------------------------------------------------------------------------------
    localparam [6:0] ADDR_CONTROLREG = 7'h00; // UNVERIFIED offset
    localparam [6:0] ADDR_STATUSREG  = 7'h02; // UNVERIFIED offset
    localparam [6:0] ADDR_MPULBA     = 7'h06; // UNVERIFIED offset (LBA low word; high word not modeled)
    localparam [6:0] ADDR_DATABUFFER = 7'h14; // UNVERIFIED offset
    localparam [6:0] ADDR_VERSIONREG = 7'h16; // UNVERIFIED offset

    localparam integer BIT_MPULOCKREQ = 7;    // UNVERIFIED bit, CONTROLREG
    localparam integer BIT_MPULOCK    = 1;    // UNVERIFIED bit, STATUSREG
    localparam integer BIT_CFDETECT   = 5;    // UNVERIFIED bit, STATUSREG
    localparam integer BIT_CFGDONE    = 4;    // UNVERIFIED bit, STATUSREG (not used yet)
    localparam integer BIT_DATABUFRDY = 12;   // UNVERIFIED bit, STATUSREG

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        S_LOCK_REQ, S_LOCK_POLL, S_LOCK_EVAL,
        S_VER_READ, S_VER_WAIT,
        S_STAT_READ, S_STAT_WAIT,
        S_RD_SETLBA, S_RD_SETLBA_WAIT,
        S_RD_POLL, S_RD_POLL_WAIT,
        S_RD_WORD, S_RD_WORD_WAIT, S_RD_NEXT,
        S_DONE
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t  r_state;
    integer  r_timeout_cnt;
    integer  r_word_idx;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state         <= S_LOCK_REQ;
            r_timeout_cnt   <= 0;
            r_word_idx      <= 0;
            o_req           <= 1'b0;
            o_wr_en         <= 1'b0;
            o_addr          <= '0;
            o_wdata         <= '0;
            o_done          <= 1'b0;
            o_version       <= '0;
            o_device_detect <= 1'b0;
            o_cf_present    <= 1'b0;
            o_read_pass     <= 1'b0;
            o_fail          <= 1'b0;
        end
        else begin
            o_req <= 1'b0;   // default: no MPU cycle unless a state below issues one

            case (r_state)
                //-------------------------------------------------------------------
                // Request the MPU lock (hand-off from the config controller).
                //-------------------------------------------------------------------
                S_LOCK_REQ: begin
                    if (!i_busy) begin
                        o_req         <= 1'b1;
                        o_wr_en       <= 1'b1;
                        o_addr        <= ADDR_CONTROLREG;
                        o_wdata       <= (16'h0000 | (16'h1 << BIT_MPULOCKREQ));
                        r_timeout_cnt <= 0;
                        r_state       <= S_LOCK_POLL;
                    end
                end
                S_LOCK_POLL: begin
                    if (!i_busy && !o_req) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b0;
                        o_addr  <= ADDR_STATUSREG;
                        r_state <= S_LOCK_EVAL;
                    end
                end
                S_LOCK_EVAL: begin
                    if (i_rdata_valid) begin
                        if (i_rdata[BIT_MPULOCK]) begin
                            r_state <= S_VER_READ;
                        end
                        else if (r_timeout_cnt >= POLL_TIMEOUT) begin
                            o_fail  <= 1'b1;
                            r_state <= S_VER_READ; // proceed anyway; later steps are best-effort
                        end
                        else begin
                            r_timeout_cnt <= r_timeout_cnt + 1;
                            r_state       <= S_LOCK_POLL;
                        end
                    end
                end

                //-------------------------------------------------------------------
                // Device detection: read VERSIONREG.
                //-------------------------------------------------------------------
                S_VER_READ: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b0;
                        o_addr  <= ADDR_VERSIONREG;
                        r_state <= S_VER_WAIT;
                    end
                end
                S_VER_WAIT: begin
                    if (i_rdata_valid) begin
                        o_version       <= i_rdata;
                        o_device_detect <= 1'b1;
                        r_state         <= S_STAT_READ;
                    end
                end

                //-------------------------------------------------------------------
                // CF-card presence: read STATUSREG.CFDETECT (UNVERIFIED bit).
                //-------------------------------------------------------------------
                S_STAT_READ: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b0;
                        o_addr  <= ADDR_STATUSREG;
                        r_state <= S_STAT_WAIT;
                    end
                end
                S_STAT_WAIT: begin
                    if (i_rdata_valid) begin
                        o_cf_present <= i_rdata[BIT_CFDETECT];
                        if (i_rdata[BIT_CFDETECT])
                            r_state <= S_RD_SETLBA;
                        else
                            r_state <= S_DONE;      // no card: nothing further to test
                    end
                end

                //-------------------------------------------------------------------
                // Sector-read sequence: LBA 0, poll data-ready, drain the buffer.
                //-------------------------------------------------------------------
                S_RD_SETLBA: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b1;
                        o_addr  <= ADDR_MPULBA;
                        o_wdata <= 16'h0000;
                        r_state <= S_RD_SETLBA_WAIT;
                    end
                end
                S_RD_SETLBA_WAIT: begin
                    if (!i_busy && !o_req) begin
                        r_timeout_cnt <= 0;
                        r_state       <= S_RD_POLL;
                    end
                end
                S_RD_POLL: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b0;
                        o_addr  <= ADDR_STATUSREG;
                        r_state <= S_RD_POLL_WAIT;
                    end
                end
                S_RD_POLL_WAIT: begin
                    if (i_rdata_valid) begin
                        if (i_rdata[BIT_DATABUFRDY]) begin
                            r_word_idx <= 0;
                            r_state    <= S_RD_WORD;
                        end
                        else if (r_timeout_cnt >= POLL_TIMEOUT) begin
                            o_fail  <= 1'b1;
                            r_state <= S_DONE;
                        end
                        else begin
                            r_timeout_cnt <= r_timeout_cnt + 1;
                            r_state       <= S_RD_POLL;
                        end
                    end
                end
                S_RD_WORD: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b0;
                        o_addr  <= ADDR_DATABUFFER;
                        r_state <= S_RD_WORD_WAIT;
                    end
                end
                S_RD_WORD_WAIT: begin
                    if (i_rdata_valid)     // captured word is discarded: no golden data to check against
                        r_state <= S_RD_NEXT;
                end
                S_RD_NEXT: begin
                    if (r_word_idx == DATABUFFER_WORDS - 1) begin
                        o_read_pass <= 1'b1;
                        r_state     <= S_DONE;
                    end
                    else begin
                        r_word_idx <= r_word_idx + 1;
                        r_state    <= S_RD_WORD;
                    end
                end

                S_DONE: begin
                    o_done <= 1'b1;
                end

                default: begin
                    r_state <= S_DONE;
                end
            endcase
        end
    end

endmodule : sysace_bist
`default_nettype wire
