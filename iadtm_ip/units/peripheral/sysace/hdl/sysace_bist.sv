//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
//      * REGISTER MAP - sourced from real Xilinx vendor material         *
//      *****************************************************************
//      Every ADDR_* / *_BIT localparam below is cross-derived from two
//      independent, locally-installed Xilinx EDK 14.7 sources (not from
//      memory/guesswork, and not from a copy of DS080/UG080 itself, which
//      was unreachable):
//        1. sysace_v2_00_a's low-level driver header
//           ($XILINX_ISE_HOME/../EDK/sw/XilinxProcessorIPLib/drivers/
//           sysace_v2_00_a/src/xsysace_l.h) - this driver explicitly
//           targets the real MPU port ("The driver makes use of the
//           Microprocessor (MPU)... port", xsysace.h), giving the real
//           byte offsets (XSA_*_OFFSET) and bit masks (XSA_*_MASK) for
//           BUSMODEREG/STATUSREG/ERRORREG/CFGLBAREG/MPULBAREG/
//           SECCNTCMDREG/VERSIONREG/CONTROLREG/FATSTATREG/DATABUFREG.
//        2. xps_sysace_v1_01_a/sysace_common_v1_01_a's reference VHDL
//           ($XILINX_ISE_HOME/../EDK/hw/XilinxProcessorIPLib/pcores/),
//           whose address-generation logic
//           (`Mem_A <= Bus2IP_Addr(C_IPIF_DWIDTH-C_MEM_AWIDTH to
//           C_IPIF_AWIDTH-1)`, with C_IPIF_DWIDTH/AWIDTH=32) proves the
//           7-bit SysACE_MPA address bus this unit drives is the raw,
//           direct BYTE address into the map in (1) - not a 16-bit-word
//           address - confirming xsysace_l.h's byte offsets apply as-is
//           to `o_addr` here, and matching its explicit note that "The
//           System ACE registers are expected to be byte-addressable."
//      This is the same physical MPU register protocol the real,
//      standalone SystemACE CF chip on ML505 exposes (the EDK core is
//      just a PLB-attached bridge to that same MPU port), so this is real
//      hardware data, not a soft-core-specific artifact. All 16-bit reads
//      here take the low word of each register, which covers every bit
//      this BIST needs (MPULOCK/CFDETECT/DATABUFRDY/CFGDONE/LOCKREQ are
//      all bits 0-15). Two prior offsets/bit positions written from
//      memory were wrong under this real map and are now fixed; see the
//      inline comments at each constant below.
//      Still not verified: DS080/UG080 itself (unreachable), and real
//      hardware bring-up - treat o_device_detect / o_cf_present /
//      o_read_pass as "the bus sequenced without a bus-level lockup"
//      until tested on the actual board.
//
//      Program:
//        1. Poll CONTROLREG.MPULOCKREQ / STATUSREG.MPULOCK handshake to
//           take ownership of the CF bus from the on-board configuration
//           controller.
//        2. Read VERSIONREG - any completed read is treated as
//           "device detected" (o_device_detect).
//        3. Read STATUSREG and check the CFDETECT bit for o_cf_present.
//        4. If a card is present, write MPULBA=0, issue a "read 1 sector"
//           command via SECCNTCMDREG (XSA_SCCR_READDATA_MASK, per
//           XSysAce_ReadSector's real sequence in xsysace_l.c - omitting
//           this means DATABUFRDY never legitimately asserts on real
//           hardware), poll the data-ready bit, and drain
//           DATABUFFER_WORDS words from DATABUFFER - o_read_pass if that
//           sequence completes without timing out.
//      DATABUFFER_WORDS must stay at its default of 16 (32 bytes): the
//      real controller only guarantees DATABUFRDY covers one 32-byte
//      buffer refill at a time (XSysAce_ReadDataBuffer re-polls
//      DATABUFRDY every 32 bytes) - draining more than that per poll
//      would read stale/incomplete data on real hardware.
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
    output reg          o_cf_present,           // STATUSREG.CFDETECT read as 1
    output reg          o_read_pass,            // Sector-read sequence completed (see disclaimer above)
    output reg          o_fail                  // Any poll timed out
);

    //-----------------------------------------------------------------------------------
    // Local parameters - register map per xsysace_l.h (XSA_*_OFFSET/XSA_*_MASK) +
    // sysace_common_v1_01_a's Mem_A byte-address proof (see file header)
    //-----------------------------------------------------------------------------------
    localparam [6:0] ADDR_CONTROLREG = 7'h18; // XSA_CR_OFFSET   (24)
    localparam [6:0] ADDR_STATUSREG  = 7'h04; // XSA_SR_OFFSET   ( 4)
    localparam [6:0] ADDR_MPULBA     = 7'h10; // XSA_MLR_OFFSET  (16) (LBA low word; high word not modeled)
    localparam [6:0] ADDR_SECCNTCMD  = 7'h14; // XSA_SCCR_OFFSET (20)
    localparam [6:0] ADDR_DATABUFFER = 7'h40; // XSA_DBR_OFFSET  (64)
    localparam [6:0] ADDR_VERSIONREG = 7'h16; // XSA_VR_OFFSET   (22)

    localparam integer BIT_MPULOCKREQ = 1;    // XSA_CR_LOCKREQ_MASK,   CONTROLREG
    localparam integer BIT_MPULOCK    = 1;    // XSA_SR_MPULOCK_MASK,   STATUSREG
    localparam integer BIT_CFDETECT   = 4;    // XSA_SR_CFDETECT_MASK,  STATUSREG
    localparam integer BIT_CFGDONE    = 7;    // XSA_SR_CFGDONE_MASK,   STATUSREG (not used yet)
    localparam integer BIT_DATABUFRDY = 5;    // XSA_SR_DATABUFRDY_MASK,STATUSREG

    // XSA_SCCR_READDATA_MASK (0x0300) | a 1-sector count, per XSysAce_ReadSector's
    // real read sequence (xsysace_l.c) - without issuing this command, DATABUFRDY
    // never legitimately asserts on real hardware.
    localparam [15:0] CMD_READDATA_1SECTOR = 16'h0301;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        S_LOCK_REQ, S_LOCK_POLL, S_LOCK_EVAL,
        S_VER_READ, S_VER_WAIT,
        S_STAT_READ, S_STAT_WAIT,
        S_RD_SETLBA, S_RD_SETLBA_WAIT,
        S_RD_CMD, S_RD_CMD_WAIT,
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
                // CF-card presence: read STATUSREG.CFDETECT.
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
                        r_state <= S_RD_CMD;
                    end
                end
                // Issue the actual "read 1 sector" command (SECCNTCMDREG) - without
                // this, the real controller never fills the data buffer and
                // DATABUFRDY never legitimately asserts (see CMD_READDATA_1SECTOR).
                S_RD_CMD: begin
                    if (!i_busy) begin
                        o_req   <= 1'b1;
                        o_wr_en <= 1'b1;
                        o_addr  <= ADDR_SECCNTCMD;
                        o_wdata <= CMD_READDATA_1SECTOR;
                        r_state <= S_RD_CMD_WAIT;
                    end
                end
                S_RD_CMD_WAIT: begin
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
