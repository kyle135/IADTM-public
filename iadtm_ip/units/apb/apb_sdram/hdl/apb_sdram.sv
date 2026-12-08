//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_sdram.sv
//  Module:      apb_sdram
//  Description:
//      APB wrapper for an SDR SDRAM controller. The engine is chosen by parameter
//      (mutually exclusive):
//        default    -> HY57V641620   (64 Mbit,  A[11:0], 24-bit addr)
//        SD_256M16  -> 256 Mbit 16x16 (32 MB,   A[12:0], 24-bit addr)
//        SD_512M16  -> 512 Mbit 16x16 dual-die (64 MB,   A[12:0], 25-bit addr;
//                      Sipeed TANG SDRAM V1.1 -- A9 = die-select)
//      All share the same command/response interface. SD_ASYNC=1 runs the controller on a
//      separate clock (i_sdclk) via a toggle-handshake CDC while the APB register file stays
//      on i_pclk; SD_ASYNC=0 = single clock (i_pclk).
//
//      BURST_LEN (1, 2, 4 or 8; SD_256M16 / SD_512M16 only, the HY57V641620 engine is
//      single-word) is the SDRAM burst length. A command moves 2^CTRL.LEN_LOG2 words
//      (LEN_LOG2 <= log2(BURST_LEN)) in one burst:
//        - WDATA keeps the last BURST_LEN words written; a write burst of L words writes
//          the last L of them, oldest first, to ADDR, ADDR+1, ... (WSTRB applies to each).
//        - A read burst of L words fills RDATA: each RDATA read returns the next word,
//          and the last word repeats once all L are read.
//        - The SDRAM burst covers the BURST_LEN-aligned block of words holding ADDR,
//          starting at ADDR and wrapping within the block, so keep ADDR a multiple of L
//          for L consecutive words.
//      With L = 1 both behave as single registers (the last WDATA write is the one
//      written; RDATA repeats), so single-word software works unchanged. With BURST_LEN = 1
//      the register file is exactly the single-word one (no LEN_LOG2 or burst STATUS bits).
//      The CDC carries the word buffers as multicycle payload, like ADDR and WSTRB: do not
//      write ADDR, WDATA, WSTRB or CTRL while cmd_pending.
//
//      MEM_PORT = 1 adds a second way to the same engine: a halfword command port in the
//      i_pclk domain for a CPU memory path, with the controller's command/response shape
//      (i_mem_valid taken while o_mem_ready, one o_mem_done pulse with o_mem_rdata for a read).
//      A memory command is one halfword (burst length 1) with byte strobes. The engine runs
//      one command at a time: a CTRL.start accepted while a memory command is in the engine
//      is held until it ends (cmd_pending covers the wait), and a memory command waits for an
//      APB command already accepted, so neither can starve the other for long. The APB
//      registers (RDATA, STATUS.rsp_valid, the burst buffers) never see a memory command.
//      MEM_PORT = 0 is the register-only behaviour exactly; tie the memory inputs low.
//
//      Register map (offset from APB slot base):
//        0x00 ID      [RO] 0x5344_524D ("SDRM")
//        0x04 STATUS  [RO] bit0=init_done, bit1=busy, bit2=rsp_valid, bit3=cmd_pending;
//                          BURST_LEN > 1: bit4=WBUF_FULL (BURST_LEN words written since
//                          the last start), bit5=RBUF_EMPTY (every word of the last read
//                          burst read), bits[11:8]=WCOUNT (words written since the last
//                          start), bits[15:12]=RLEFT (words of the last read not yet read)
//        0x08 CTRL    [RW] bit0=start pulse, bit1=write(1)/read(0);
//                          BURST_LEN > 1: bits[3:2]=LEN_LOG2 (burst of 2^LEN_LOG2 words,
//                          stored clamped to log2(BURST_LEN))
//        0x0C ADDR    [RW] bits[24:0] SDRAM halfword address (24-bit used by 32 MB parts)
//        0x10 WDATA   [RW] bits[15:0] write data (pushes a word; reads the newest)
//        0x14 WSTRB   [RW] bits[1:0] byte enables
//        0x18 RDATA   [RO] read data (next word of the last read burst)
//
//  Date:        2026-06-03 (bursts 2026-10-27)
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_sdram
#(  //----------------------------------------------//-----------------------------------
    // Parameters                                   // Descriptions
    //----------------------------------------------//-----------------------------------
    parameter integer CLK_HZ       = 25_000_000,    // SDRAM controller clock frequency (for timing calculations)
    parameter integer D            = 32,            // APB data width (must be 32)
    parameter integer A            = 8,             // APB address width (must be 8)
    parameter integer O            = 8,             // APB select width (must be 8)
    parameter integer I            = 5,             // APB select index for this slave (0..O-1)
    parameter bit     SD_256M16    = 1'b0,          // 1 = 256 Mbit 16x16 (32 MB, A[12:0], 24-bit addr)
    parameter bit     SD_512M16    = 1'b0,          // 1 = 512 Mbit 16x16 dual-die (64 MB, 25-bit addr; TANG SDRAM V1.1)
    parameter bit     SD_ASYNC     = 1'b0,          // 1 = run the SDRAM controller on i_sdclk (own clock domain) via a CDC
    parameter integer BURST_LEN    = 1,             // words per SDRAM burst: 1, 2, 4 or 8 (SD_256M16 / SD_512M16 only)
    parameter bit     MEM_PORT     = 1'b0,          // 1 = halfword memory command port (i_mem_* / o_mem_*) shares the engine
    parameter integer SD_ADR_B = (SD_256M16 || SD_512M16)
                                        ? 13 :      // HY57V641620 
                                          12        // sd_a width (default = 12)
) (//-----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire                i_pclk,              // APB clock (register-file domain)
    input  wire                i_presetn,           // APB active-low reset
    //----------------------------------------------//-----------------------------------
    // APB Interface                                //  Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire [       A-1:0] i_paddr,             // APB address
    input  wire [         2:0] i_pprot,             // APB protection (unused)
    input  wire [       O-1:0] i_pselx,             // APB select for this slave (one-hot)
    input  wire                i_penable,           // APB enable
    input  wire                i_pwrite,            // APB write (1) / read (0)
    input  wire [       D-1:0] i_pwdata,            // APB write data
    input  wire [   (D/8)-1:0] i_pstrb,             // APB write strobes (byte enables)
    output logic               o_pready,            // APB ready (always 1)
    output logic [      D-1:0] o_prdata,            // APB read data
    output logic               o_pslverr,           // APB slave error (1 = invalid address)
    //----------------------------------------------//-----------------------------------
    // Memory Port (MEM_PORT = 1; tie inputs low)   //  Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire                i_mem_valid,         // Memory command strobe (taken while o_mem_ready)
    output wire                o_mem_ready,         // Memory port idle: takes a command
    input  wire                i_mem_write,         // 1 = write, 0 = read
    input  wire [        24:0] i_mem_addr,          // SDRAM halfword address (24 bits used by 32 MB parts)
    input  wire [        15:0] i_mem_wdata,         // Write data
    input  wire [         1:0] i_mem_wstrb,         // Byte enables for a write
    output wire                o_mem_done,          // 1-cycle pulse: the command is complete
    output wire [        15:0] o_mem_rdata,         // Read data, valid at o_mem_done
    //----------------------------------------------//-----------------------------------
    // SDRAM Controller Interface                   // Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire                i_sdclk,             // SDRAM controller clock; used only when SD_ASYNC=1 (tie to i_pclk otherwise)
    output wire                o_sd_clk,            // SDRAM clock output (to SDRAM chip)
    output wire                o_sd_cke,            // SDRAM clock enable
    output wire                o_sd_cs_n,           // SDRAM chip select (active low)
    output wire                o_sd_ras_n,          // SDRAM row address strobe (active low)
    output wire                o_sd_cas_n,          // SDRAM column address strobe (active low)
    output wire                o_sd_we_n,           // SDRAM write enable (active low)
    output wire                o_sd_ldqm,           // SDRAM lower byte data mask (active high)
    output wire                o_sd_udqm,           // SDRAM upper byte data mask (active high)
    output wire [         1:0] o_sd_bs,             // SDRAM bank select
    output wire [SD_ADR_B-1:0] o_sd_a,              // SDRAM address bus
    inout  wire [        15:0] io_sd_dq             // SDRAM data bus (bidirectional, 16-bit)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_ID     = 'h00;    // 0x5344_524D ("SDRM")
    localparam logic [A-1:0] ADDR_STATUS = 'h04;    // bit0=init_done, bit1=busy, bit2=rsp_valid, bit3=cmd_pending
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;    // bit0=start pulse, bit1=write(1)/read(0)
    localparam logic [A-1:0] ADDR_ADDR   = 'h0C;    // bits[24:0] SDRAM halfword address (24-bit used by 32 MB parts)
    localparam logic [A-1:0] ADDR_WDATA  = 'h10;    // bits[15:0] write data
    localparam logic [A-1:0] ADDR_WSTRB  = 'h14;    // bits[1:0] byte enables
    localparam logic [A-1:0] ADDR_RDATA  = 'h18;    // last read data

    localparam logic [31:0] REG_ID       = 32'h5344_524D;

    // Burst geometry. The HY57V641620 engine is single-word, so it always gets BL = 1.
    localparam integer BL   = (SD_256M16 || SD_512M16) ? BURST_LEN : 1;
    localparam integer LMAX = $clog2(BL);                   // largest CTRL.LEN_LOG2
    localparam integer LLW  = (BL > 1) ? $clog2(BL) : 1;    // beat index width
    localparam integer CNTW = $clog2(BL + 1);               // word count width (0..BL)
    localparam logic [1:0] LMAX_V = 2'(LMAX);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Command/response registers (APB domain)      //-----------------------------------
    logic        r_cmd_write;                       // 1=write, 0=read
    logic [24:0] r_cmd_addr;                        // halfword address; 25-bit for 64 MB, low 24 used for 32 MB
    logic [15:0] r_wbuf [BL];                       // last BL words written to WDATA, newest in [BL-1]
    logic [CNTW-1:0] r_wcount;                      // words written to WDATA since the last start (saturates at BL)
    logic [1:0]  r_len_log2;                        // CTRL.LEN_LOG2: a command moves 2^r_len_log2 words
    logic [1:0]  r_cmd_wstrb;                       // write strobes (byte enables)
    logic        r_cmd_pending;                     // 1=command pending (start accepted, not yet completed); cleared on completion
    // Response registers (APB domain)              //-----------------------------------
    logic [15:0] r_rbuf [BL];                       // words of the last read; RDATA reads [0]
    logic [CNTW-1:0] r_rleft;                       // words of the last read burst not yet read from RDATA
    logic        r_rsp_valid;                       // 1=read response valid (cleared on next read of STATUS or RDATA)
    // APB access decoding (APB domain)             //-----------------------------------
    logic        w_selected;                        // 1=APB slave selected (i_pselx[I])
    logic        w_access;                          // 1=APB access (selected + i_penable)
    logic        w_write_en;                        // 1=APB write access (selected + i_penable + i_pwrite)
    logic        w_read_en;                         // 1=APB read access (selected + i_penable + ~i_pwrite)
    logic        w_addr_valid;                      // 1=APB address is valid (one of the defined register offsets)
    // SDRAM controller interface                   //-----------------------------------
    logic        w_sdram_cmd_ready;                 // 1=controller ready to accept a command (start pulse)
    logic        w_sdram_rsp_valid;                 // 1=controller has a valid response (read data)
    logic [15:0] w_sdram_rsp_rdata;                 // read data from controller (valid at w_sdram_rsp_valid)
    logic        w_sdram_init_done;                 // 1=controller has completed initialization (in i_pclk domain)
    logic        w_sdram_busy;                      // 1=controller is busy (in i_pclk domain)
    wire [LLW-1:0] w_sdram_wr_beat;                 // write beat the controller takes from w_cmd_wdata
    wire         w_sdram_rd_valid;                  // read beat valid (controller domain)
    wire [LLW-1:0] w_sdram_rd_beat;                 // index of that beat
    wire [15:0]  w_sdram_rd_data;                   // data of that beat
    wire [LLW-1:0] w_cmd_len;                       // words - 1 of the command
    wire [LLW-1:0] w_wbase;                         // r_wbuf index of write beat 0 (BL - words)
    wire [15:0]  w_cmd_wdata;                       // write data of the beat the controller takes
    logic [15:0] r_rbuf_sd [BL];                    // read beats, controller domain
    // Unused APB signals (APB domain)              //-----------------------------------
    logic        w_unused_pprot;                    // 1=unused i_pprot is non-zero (error)
    logic        w_unused_pwdata;                   // Upper APB write-data bits are unused by this register map
    logic        w_unused_sdclk;                    // i_sdclk is intentionally unused when SD_ASYNC=0
    // Controller clock/reset + cmd-valid (domain depends on SD_ASYNC) and completion/status
    // brought back into the i_pclk (APB) domain -- all driven by the CDC generate below.
    wire         w_ctrl_clk;                        // controller clock (i_pclk or i_sdclk)
    wire         w_ctrl_rst_n;                       // controller reset (i_presetn or i_sdclk-synced)
    wire         w_ctrl_cmd_valid;                  // 1=controller command valid (start pulse accepted, in controller domain)
    wire         w_cmd_done;                        // 1-cycle in the i_pclk domain: transaction complete
    wire [15:0]  w_done_rdata;                      // read data, valid at w_cmd_done (i_pclk domain)
    wire         w_init_done_p;                     // controller o_init_done, in the i_pclk domain
    wire         w_busy_p;                          // controller o_busy,      in the i_pclk domain
    wire         w_start_ok;                        // accepted CTRL.start pulse (i_pclk)
    // Engine sharing between the APB registers and the memory port (g_mem / g_nomem below)
    wire         w_sel_mem;                         // 1 = the command in the engine is the memory port's
    wire         w_launch;                          // 1-cycle (i_pclk): hand the selected command to the engine
    wire         w_eng_busy;                        // a command is in the engine (i_pclk)
    wire         w_apb_done;                        // w_cmd_done for a command from the APB registers
    wire         w_c_write;                         // engine command: write (1) / read (0)
    wire  [24:0] w_c_addr;                          // engine command: halfword address
    wire  [1:0]  w_c_wstrb;                         // engine command: byte enables
    wire  [15:0] w_c_mem_wdata;                     // memory port write data (0 without MEM_PORT)
    wire         w_unused_mem;                      // memory inputs are unused without MEM_PORT
    wire         w_unused_share;                    // w_launch, w_eng_busy and w_c_addr[24] are not used in every configuration

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_selected  = i_pselx[I];                // 1=APB slave selected (one-hot)
    assign w_access    = w_selected & i_penable;    // 1=APB access (selected + i_penable)
    assign w_write_en  = w_access & i_pwrite;       // 1=APB write access (selected + i_penable + i_pwrite)
    assign w_read_en   = w_access & ~i_pwrite;      // 1=APB read access (selected + i_penable + ~i_pwrite)
    assign w_start_ok  = w_write_en &&              // accepted CTRL.start pulse
                        (i_paddr == ADDR_CTRL) &&   // CTRL.start
                         i_pstrb[0] &&              // byte 0 strobe
                         i_pwdata[0] &&             // start pulse
                         ~r_cmd_pending;            // not already pending (start pulse is ignored if a command is already pending)
    assign w_addr_valid = (i_paddr == ADDR_ID)    ||
                          (i_paddr == ADDR_STATUS)||
                          (i_paddr == ADDR_CTRL)  ||
                          (i_paddr == ADDR_ADDR)  ||
                          (i_paddr == ADDR_WDATA) ||
                          (i_paddr == ADDR_WSTRB) ||
                          (i_paddr == ADDR_RDATA);

    // CTRL.LEN_LOG2 as stored: the written value, at most log2(BL)
    function automatic logic [1:0] clamp_len(input logic [1:0] v);
        for (int i = 0; i <= LMAX; i++)
            if (v == 2'(i)) return v;
        return LMAX_V;
    endfunction
    wire [1:0] w_len_clamped = clamp_len(i_pwdata[3:2]);

    assign w_unused_pprot  = ^i_pprot;
    assign w_unused_pwdata = ^i_pwdata[D-1:25];
    assign w_unused_share  = ^{w_launch, w_eng_busy, w_c_addr[24]}; // each is used by one CDC mode or engine only

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_access) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            if (w_read_en) begin
                unique case (i_paddr)
                    ADDR_ID: begin
                        o_prdata = REG_ID;
                    end

                    ADDR_STATUS: begin
                        o_prdata[0] = w_init_done_p;
                        o_prdata[1] = w_busy_p;
                        o_prdata[2] = r_rsp_valid;
                        o_prdata[3] = r_cmd_pending;
                        if (BL > 1) begin
                            o_prdata[4]     = (r_wcount == CNTW'(BL));   // WBUF_FULL
                            o_prdata[5]     = (r_rleft == '0);           // RBUF_EMPTY
                            o_prdata[11:8]  = 4'(r_wcount);              // WCOUNT
                            o_prdata[15:12] = 4'(r_rleft);               // RLEFT
                        end
                    end

                    ADDR_CTRL: begin
                        o_prdata[1]   = r_cmd_write;
                        o_prdata[3:2] = r_len_log2;
                    end

                    ADDR_ADDR: begin
                        o_prdata[24:0] = r_cmd_addr;
                    end

                    ADDR_WDATA: begin
                        o_prdata[15:0] = r_wbuf[BL-1];
                    end

                    ADDR_WSTRB: begin
                        o_prdata[1:0] = r_cmd_wstrb;
                    end

                    ADDR_RDATA: begin
                        o_prdata[15:0] = r_rbuf[0];
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : APB_READ_MUX

    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_cmd_write   <= 1'b0;
            r_cmd_addr    <= 25'd0;
            r_cmd_wstrb   <= 2'b11;
            r_cmd_pending <= 1'b0;
            r_rsp_valid   <= 1'b0;
            r_len_log2    <= 2'd0;
            r_wcount      <= '0;
            r_rleft       <= '0;
            for (int k = 0; k < BL; k++) begin
                r_wbuf[k] <= 16'd0;
                r_rbuf[k] <= 16'd0;
            end
        end
        else begin
            // Command lifetime: set pending on an accepted start, clear on completion
            // (w_apb_done); w_start_ok already gates on ~r_cmd_pending so they can't
            // collide. Works identically for the sync and async (CDC) paths.
            if (w_start_ok) begin
                r_cmd_pending <= 1'b1;
                r_wcount      <= '0;
            end

            // A STATUS or RDATA read clears rsp_valid. It comes before the completion
            // below, so a completion in the same cycle (which that read did not see) wins.
            if (w_read_en && (i_paddr == ADDR_STATUS || i_paddr == ADDR_RDATA))
                r_rsp_valid <= 1'b0;

            // RDATA read: step to the next word of the last read burst; the last stays
            if (w_read_en && (i_paddr == ADDR_RDATA)) begin
                if (r_rleft != '0 && r_rleft != CNTW'(1))       // more than one word left
                    for (int k = 0; k < BL - 1; k++) r_rbuf[k] <= r_rbuf[k + 1];
                if (r_rleft != '0) r_rleft <= r_rleft - 1'b1;
            end

            if (w_apb_done) begin
                r_cmd_pending <= 1'b0;
                r_rsp_valid   <= 1'b1;
                if (BL == 1) begin
                    r_rbuf[0] <= w_done_rdata;              // every completion, as without bursts
                end
                else if (!r_cmd_write) begin
                    for (int k = 0; k < BL; k++) r_rbuf[k] <= r_rbuf_sd[k];
                    r_rleft <= CNTW'(1) << r_len_log2;
                end
            end

            if (w_write_en) begin
                unique case (i_paddr)
                    // CTRL.start is handled via w_start_ok above; here just latch write dir.
                    ADDR_CTRL:  if (i_pstrb[0]) begin
                                    r_cmd_write <= i_pwdata[1];
                                    r_len_log2  <= w_len_clamped;
                                end
                    ADDR_ADDR:  if (|i_pstrb)   r_cmd_addr  <= i_pwdata[24:0];
                    // WDATA pushes a word: the buffer keeps the last BL written
                    ADDR_WDATA: if (i_pstrb[0] || i_pstrb[1]) begin
                                    for (int k = 0; k < BL - 1; k++) r_wbuf[k] <= r_wbuf[k + 1];
                                    r_wbuf[BL-1] <= i_pwdata[15:0];
                                    if (r_wcount != CNTW'(BL)) r_wcount <= r_wcount + 1'b1;
                                end
                    ADDR_WSTRB: if (i_pstrb[0]) r_cmd_wstrb <= i_pwdata[1:0];
                    default: ;
                endcase
            end
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Clock-domain handling. SYNC (SD_ASYNC=0): controller shares i_pclk -- passthrough.
    // ASYNC (SD_ASYNC=1): controller runs on i_sdclk; a toggle-handshake CDC crosses the
    // command (payload regs are stable across the crossing = MCP) and the response. The
    // APB register file always stays in the i_pclk domain.
    //-----------------------------------------------------------------------------------
    generate
    if (!SD_ASYNC) begin : g_cdc_sync
        assign w_ctrl_clk       = i_pclk;
        assign w_ctrl_rst_n      = i_presetn;
        // Issue while a command is in the engine, but not in the completion cycle: the
        // engine is released at its end, and an engine that is ready again in that cycle
        // (the HY57V641620 one is) would take the same command a second time.
        assign w_ctrl_cmd_valid = w_eng_busy & w_sdram_cmd_ready & ~w_sdram_rsp_valid;
        assign w_cmd_done       = w_sdram_rsp_valid;
        assign w_done_rdata     = w_sdram_rsp_rdata;
        assign w_init_done_p    = w_sdram_init_done;
        assign w_busy_p         = w_sdram_busy;
        assign w_unused_sdclk   = i_sdclk;
    end
    else begin : g_cdc_async
        // Reset synchronizer into the i_sdclk domain.
        logic [1:0] r_srst;
        always_ff @(posedge i_sdclk or negedge i_presetn)
            if (!i_presetn) r_srst <= 2'b00; else r_srst <= {r_srst[0], 1'b1};
        wire w_sdrst_n = r_srst[1];

        // APB -> SD: toggle a request bit on each command handed to the engine.
        logic r_req_tgl;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn)      r_req_tgl <= 1'b0;
            else if (w_launch)   r_req_tgl <= ~r_req_tgl;
        logic [2:0] r_req_sync;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n) r_req_sync <= 3'b000; else r_req_sync <= {r_req_sync[1:0], r_req_tgl};
        wire w_sd_req_edge = r_req_sync[2] ^ r_req_sync[1];

        // SD-domain: hold "go" until the controller accepts the command.
        logic r_sd_go;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n)                        r_sd_go <= 1'b0;
            else if (w_sd_req_edge)               r_sd_go <= 1'b1;
            else if (r_sd_go & w_sdram_cmd_ready) r_sd_go <= 1'b0;

        // SD -> APB: latch read data and toggle an ack on each completion.
        logic [15:0] r_sd_rdata;
        logic        r_ack_tgl;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n) begin r_sd_rdata <= 16'd0; r_ack_tgl <= 1'b0; end
            else if (w_sdram_rsp_valid) begin r_sd_rdata <= w_sdram_rsp_rdata; r_ack_tgl <= ~r_ack_tgl; end
        logic [2:0] r_ack_sync;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn) r_ack_sync <= 3'b000; else r_ack_sync <= {r_ack_sync[1:0], r_ack_tgl};

        // Status levels synced into the APB domain.
        logic [1:0] r_init_sync, r_busy_sync;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn) begin r_init_sync <= 2'b00; r_busy_sync <= 2'b00; end
            else begin r_init_sync <= {r_init_sync[0], w_sdram_init_done};
                       r_busy_sync <= {r_busy_sync[0], w_sdram_busy}; end

        assign w_ctrl_clk       = i_sdclk;
        assign w_ctrl_rst_n      = w_sdrst_n;
        assign w_ctrl_cmd_valid = r_sd_go & w_sdram_cmd_ready;
        assign w_cmd_done       = r_ack_sync[2] ^ r_ack_sync[1];  // i_pclk pulse per completion
        assign w_done_rdata     = r_sd_rdata;                     // stable at ack (MCP, qualified)
        assign w_init_done_p    = r_init_sync[1];
        assign w_busy_p         = r_busy_sync[1];
        assign w_unused_sdclk   = 1'b0;
    end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Burst payload. Write beat k of an L-word burst is the k-th oldest of the last L words
    // written, r_wbuf[BL - L + k] (indices modulo BL); read beats land in r_rbuf_sd in the
    // controller domain and are copied into r_rbuf on completion. Both cross as multicycle
    // payload: stable from the start to the completion.
    //-----------------------------------------------------------------------------------
    assign w_cmd_len   = w_sel_mem ? '0 : LLW'((32'd1 << r_len_log2) - 32'd1);
    assign w_wbase     = LLW'(BL) - LLW'(32'd1 << r_len_log2);
    assign w_cmd_wdata = w_sel_mem ? w_c_mem_wdata : r_wbuf[LLW'(w_wbase + w_sdram_wr_beat)];

    //-----------------------------------------------------------------------------------
    // Engine sharing. MEM_PORT = 0: the APB registers are the only user (w_launch is the
    // accepted start, the engine is busy while the command is pending). MEM_PORT = 1: the
    // memory port holds one halfword command; an arbiter hands the engine to an accepted
    // APB command first, else to the memory command. The payload select r_sel changes a
    // cycle before w_launch (r_arm), so the engine's payload (a multicycle path across the
    // CDC) is stable from the launch to the completion.
    //-----------------------------------------------------------------------------------
    generate
    if (MEM_PORT) begin : g_mem
        logic        r_busy;                        // the port holds a command, strobe to done pulse
        logic        r_req;                         // memory command waiting for the engine
        logic        r_wr;                          // memory command: write (1) / read (0)
        logic [24:0] r_adr;                         // memory command: halfword address
        logic [15:0] r_wdat;                        // memory command: write data
        logic [1:0]  r_wstb;                        // memory command: byte enables
        logic        r_sel;                         // engine payload select: 1 = memory command
        logic        r_apb_wait;                    // APB command accepted, not yet in the engine
        logic        r_arm;                         // payload selected: launch next cycle
        logic        r_eng;                         // a command is in the engine
        logic        r_done;                        // o_mem_done
        logic [15:0] r_rdat;                        // o_mem_rdata

        always_ff @(posedge i_pclk or negedge i_presetn) begin : MEM_ARB
            if (!i_presetn) begin
                r_busy     <= 1'b0;
                r_req      <= 1'b0;
                r_wr       <= 1'b0;
                r_adr      <= 25'd0;
                r_wdat     <= 16'd0;
                r_wstb     <= 2'b11;
                r_sel      <= 1'b0;
                r_apb_wait <= 1'b0;
                r_arm      <= 1'b0;
                r_eng      <= 1'b0;
                r_done     <= 1'b0;
                r_rdat     <= 16'd0;
            end
            else begin
                r_done <= 1'b0;
                if (w_start_ok) r_apb_wait <= 1'b1;
                if (i_mem_valid && !r_busy) begin
                    r_busy <= 1'b1;
                    r_req  <= 1'b1;
                    r_wr   <= i_mem_write;
                    r_adr  <= i_mem_addr;
                    r_wdat <= i_mem_wdata;
                    r_wstb <= i_mem_wstrb;
                end
                if (!r_eng && !r_arm) begin
                    if (r_apb_wait) begin
                        r_sel      <= 1'b0;
                        r_arm      <= 1'b1;
                        r_apb_wait <= 1'b0;
                    end
                    else if (r_req) begin
                        r_sel <= 1'b1;
                        r_arm <= 1'b1;
                        r_req <= 1'b0;
                    end
                end
                if (r_arm) begin
                    r_arm <= 1'b0;
                    r_eng <= 1'b1;
                end
                if (w_cmd_done) begin
                    r_eng <= 1'b0;
                    if (r_sel) begin
                        r_busy <= 1'b0;
                        r_done <= 1'b1;
                        r_rdat <= w_done_rdata;
                    end
                end
            end
        end : MEM_ARB

        assign w_sel_mem     = r_sel;
        assign w_launch      = r_arm;
        assign w_eng_busy    = r_eng;
        assign w_c_write     = r_sel ? r_wr   : r_cmd_write;
        assign w_c_addr      = r_sel ? r_adr  : r_cmd_addr;
        assign w_c_wstrb     = r_sel ? r_wstb : r_cmd_wstrb;
        assign w_c_mem_wdata = r_wdat;
        assign o_mem_ready   = ~r_busy;
        assign o_mem_done    = r_done;
        assign o_mem_rdata   = r_rdat;
        assign w_unused_mem  = 1'b0;
    end
    else begin : g_nomem
        assign w_sel_mem     = 1'b0;
        assign w_launch      = w_start_ok;
        assign w_eng_busy    = r_cmd_pending;
        assign w_c_write     = r_cmd_write;
        assign w_c_addr      = r_cmd_addr;
        assign w_c_wstrb     = r_cmd_wstrb;
        assign w_c_mem_wdata = 16'd0;
        assign o_mem_ready   = 1'b0;
        assign o_mem_done    = 1'b0;
        assign o_mem_rdata   = 16'd0;
        assign w_unused_mem  = ^{i_mem_valid, i_mem_write, i_mem_addr, i_mem_wdata, i_mem_wstrb};
    end
    endgenerate
    assign w_apb_done = w_cmd_done & ~w_sel_mem;

    always_ff @(posedge w_ctrl_clk or negedge w_ctrl_rst_n) begin : READ_BEATS
        if (!w_ctrl_rst_n) begin
            for (int k = 0; k < BL; k++) r_rbuf_sd[k] <= 16'd0;
        end
        else if (w_sdram_rd_valid) begin
            r_rbuf_sd[w_sdram_rd_beat] <= w_sdram_rd_data;
        end
    end : READ_BEATS

    // Controller engine: all three variants share the same cmd/rsp interface; they differ
    // only in o_sd_a width, command-address width (24 vs 25), and DQ port name. Clock,
    // reset, and cmd-valid come from the CDC generate above (i_pclk or i_sdclk domain).
    generate
    if (SD_512M16) begin : g_ctrl
        sdram_512m16_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            ), // Frequency of i_sdclk (for timing calculations)
            .BURST_LEN  ( BL                )) // SDRAM burst length (words per access)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( w_c_write         ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( w_c_addr[24:0]    ), // [25] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( w_cmd_wdata       ), // [16] Command write data (beat o_wr_beat)
            .i_cmd_wstrb( w_c_wstrb         ), // [ 2] Command write strobes (byte enables)
            .i_cmd_len  ( w_cmd_len         ), // [LLW] Words - 1
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_wr_beat  ( w_sdram_wr_beat   ), // [LLW] Write beat taken from i_cmd_wdata
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            .o_rd_valid ( w_sdram_rd_valid  ), // [ 1] Read beat valid
            .o_rd_beat  ( w_sdram_rd_beat   ), // [LLW] Read beat index
            .o_rd_data  ( w_sdram_rd_data   ), // [16] Read beat data
            //---------------------------------//----------------------------------------
            // Status Interface                // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            //---------------------------------//----------------------------------------            
            // SDRAM Chip Interface            // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_sd_clk   ( o_sd_clk          ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke   ( o_sd_cke          ), // [ 1] SDRAM clock enable
            .o_sd_cs_n  ( o_sd_cs_n         ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n ( o_sd_ras_n        ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n ( o_sd_cas_n        ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n  ( o_sd_we_n         ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm  ( o_sd_ldqm         ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm  ( o_sd_udqm         ), // [ 1] SDRAM upper byte data mask (active high) 
            .o_sd_bs    ( o_sd_bs           ), // [ 2] SDRAM bank select
            .o_sd_a     ( o_sd_a            ), // [13] SDRAM address bus
            .t_sd_dq    ( io_sd_dq          ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    else if (SD_256M16) begin : g_ctrl
        sdram_256m16_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            ), // Frequency of i_sdclk (for timing calculations)
            .BURST_LEN  ( BL                )) // SDRAM burst length (words per access)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( w_c_write         ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( w_c_addr[23:0]    ), // [24] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( w_cmd_wdata       ), // [16] Command write data (beat o_wr_beat)
            .i_cmd_wstrb( w_c_wstrb         ), // [ 2] Command write strobes (byte enables)
            .i_cmd_len  ( w_cmd_len         ), // [LLW] Words - 1
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_wr_beat  ( w_sdram_wr_beat   ), // [LLW] Write beat taken from i_cmd_wdata
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            .o_rd_valid ( w_sdram_rd_valid  ), // [ 1] Read beat valid
            .o_rd_beat  ( w_sdram_rd_beat   ), // [LLW] Read beat index
            .o_rd_data  ( w_sdram_rd_data   ), // [16] Read beat data
            //---------------------------------//----------------------------------------
            // Status Interface                // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            //---------------------------------//----------------------------------------
            // SDRAM Chip Interface            // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_sd_clk  ( o_sd_clk           ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke  ( o_sd_cke           ), // [ 1] SDRAM clock enable
            .o_sd_cs_n ( o_sd_cs_n          ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n( o_sd_ras_n         ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n( o_sd_cas_n         ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n ( o_sd_we_n          ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm ( o_sd_ldqm          ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm ( o_sd_udqm          ), // [ 1] SDRAM upper byte data mask (active high)
            .o_sd_bs   ( o_sd_bs            ), // [ 2] SDRAM bank select
            .o_sd_a    ( o_sd_a             ), // [13] SDRAM address bus
            .t_sd_dq   ( io_sd_dq           ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    else begin : g_ctrl
        // Single-word engine (BL = 1): no beat streams, and no length input
        wire w_unused_cmd_len = ^w_cmd_len;
        assign w_sdram_wr_beat  = '0;
        assign w_sdram_rd_valid = 1'b0;
        assign w_sdram_rd_beat  = '0;
        assign w_sdram_rd_data  = 16'd0;
        sdram_hy57v641620_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            )) // Frequency of i_sdclk (for timing calculations)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( w_c_write         ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( w_c_addr[23:0]    ), // [24] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( w_cmd_wdata       ), // [16] Command write data
            .i_cmd_wstrb( w_c_wstrb         ), // [ 2] Command write strobes (byte enables)
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            //---------------------------------//----------------------------------------
            // Status                          // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            .o_sd_clk   ( o_sd_clk          ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke   ( o_sd_cke          ), // [ 1] SDRAM clock enable
            .o_sd_cs_n  ( o_sd_cs_n         ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n ( o_sd_ras_n        ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n ( o_sd_cas_n        ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n  ( o_sd_we_n         ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm  ( o_sd_ldqm         ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm  ( o_sd_udqm         ), // [ 1] SDRAM upper byte data mask (active high)
            .o_sd_bs    ( o_sd_bs           ), // [ 2] SDRAM bank select
            .o_sd_a     ( o_sd_a            ), // [12] SDRAM address bus
            .io_sd_dq   ( io_sd_dq          ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    endgenerate

endmodule : apb_sdram
`default_nettype wire
