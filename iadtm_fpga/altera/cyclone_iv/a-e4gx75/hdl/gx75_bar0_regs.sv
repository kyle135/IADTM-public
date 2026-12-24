//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_bar0_regs.sv
//  Module:      gx75_bar0_regs
//  Description:
//      Avalon-MM target behind PCIe BAR0 (64-bit data, byte address, no bursts,
//      no wait states, read data one cycle after the read). Runs on the PCIe
//      core clock. DDR2 control fields cross to the controller as quasi-static
//      values; the doorbell toggles are written after them. After reset the
//      DDR2 configuration holds the calibration measured on the board
//      (phase 46, slot 6 on every lane), so the CPU can use DDR2 before the
//      host runs a sweep.
//
//      0x0000 - 0x0FFF  4 KiB scratch RAM (byte-enable writes)
//      0x1000           ID       0x0002_0000_4758_3735 ("GX75", stage 2), read-only
//      0x1008           core-clock cycle counter, read-only
//      0x1010           [8:0] i_test_out (LTSSM [4:0], lane activity [8:5]), read-only
//      0x1018           [31:0] BAR0 writes, [63:32] BAR0 reads (before this one)
//      0x1020           general-purpose register, read/write, drives o_gp
//      0x2000           DDR2 operation control (gx75_ddr2_controller i_op_ctl), read/write
//      0x2008           DDR2 operation write data, read/write
//      0x2010           DDR2 configuration (i_cfg: read slots, calibration address), read/write
//      0x2018           DDR2 capture-phase target [5:0], read/write
//                       (0x2010 and 0x2018 apply while the CPU does not own calibration:
//                       see 0x2028 [3])
//      0x2020           write: doorbell, [0] calibration run, [1] operation;
//                       read: runs + operations finished (wraps at 256)
//      0x2028           DDR2 state: [0] initialization done, [1] PLL locked, [2] phase
//                       stepping, [3] the CPU's phase and configuration are in use
//                       (gx75_ddr2_csr), [13:8] capture phase reached, [16] host take;
//                       write [16]: 1 = the host's 0x2010 / 0x2018 apply again
//      0x2030           BAR2 page [1:0]: DDR2 address bits [29:28] seen through BAR2,
//                       read-only; it is set through BAR2's top word (gx75_ddr2_port),
//                       which orders it with BAR2's data (VER-068)
//      0x2038           CPU control [0] run (0 holds the CPU in reset; 1 after reset)
//      0x2040           Transceiver TX analog settings (gx75_gxb_analog), all four lanes:
//                       write [2:0] VOD, [12:8] pre-emphasis (after reset 4 and 0:
//                       gx75_gxb_analog applies them when the core leaves reset); a
//                       later write with [16] set applies them (write_all), [17]
//                       reads the lanes back.
//                       Read: [39:0] gx75_gxb_analog status, [50:48] VOD and
//                       [60:56] pre-emphasis requested
//      0x3000 - 0x31F8  CPU mailbox: slot k holds word k (bits [31:0]; [63:32] read 0)
//      0x2100 - 0x21F8  DDR2 status vector, word k = i_ddr_status[64k +: 64] (read only
//                       after the operation finishes: not synchronized)
//      others           read 0xDEAD_BEEF_DEAD_BEEF, writes ignored
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_bar0_regs
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                   // PCIe core clock
    input  wire        i_rst_n,                 // PCIe core reset (active low)
    //------------------------------------------//---------------------------------------
    // Avalon-MM target                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [15:0] i_address,               // Byte address within BAR0
    input  wire        i_read,                  // Read request
    input  wire        i_write,                 // Write request
    input  wire [63:0] i_writedata,             // Write data
    input  wire [7:0]  i_byteenable,            // Byte enables
    output reg  [63:0] o_readdata,              // Read data
    output reg         o_readdatavalid,         // Read data valid
    output wire        o_waitrequest,           // Never stalls
    //------------------------------------------//---------------------------------------
    // Status and control                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [8:0]  i_test_out,              // Hard-IP test_out (9-bit mode)
    output reg  [63:0] o_gp,                    // General-purpose register
    output reg  [31:0] o_writes,                // BAR0 write count
    output reg  [31:0] o_reads,                 // BAR0 read count
    //------------------------------------------//---------------------------------------
    // DDR2 controller (other clock domains)    // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [63:0] o_ddr_op_ctl,            // Operation fields
    output reg  [63:0] o_ddr_op_wdata,          // Operation write data
    output reg  [63:0] o_ddr_cfg,               // Configuration
    output reg  [5:0]  o_ddr_phase,             // Capture-phase target
    output reg         o_ddr_take,              // Host takes calibration back from the CPU
    input  wire [1:0]  i_ddr_page,              // BAR2 page (gx75_ddr2_port), read-only here
    output reg         o_cpu_run,               // CPU out of reset
    output reg  [2:0]  o_gxb_vod,               // TX VOD request (quasi-static)
    output reg  [4:0]  o_gxb_preemp,            // TX pre-emphasis request (quasi-static)
    output reg         o_gxb_wr_tgl,            // Toggle: apply the TX settings
    output reg         o_gxb_rd_tgl,            // Toggle: read the TX settings back
    input  wire [39:0] i_gxb_status,            // gx75_gxb_analog status (50 MHz domain)
    output wire [5:0]  o_mb_addr,               // Mailbox word address
    output wire        o_mb_we,                 // Mailbox write
    output wire [31:0] o_mb_wdata,              // Mailbox write data
    input  wire [31:0] i_mb_q,                  // Mailbox read data (next cycle)
    output reg         o_ddr_run_tgl,           // Toggle: calibration run
    output reg         o_ddr_op_tgl,            // Toggle: operation
    input  wire [2047:0] i_ddr_status,          // Status vector (static when read)
    input  wire [7:0]  i_ddr_events,            // Events finished, Gray code (clk0)
    input  wire [7:0]  i_ddr_state,             // [0] init done, [1] PLL locked, [2] phase
                                                // stepping, [3] CPU control, [7:4] unused
    input  wire [5:0]  i_ddr_phase_now          // Phase reached (scanclk domain)
);

    //-----------------------------------------------------------------------------------
    // Local parameters and nets
    //-----------------------------------------------------------------------------------
    localparam [63:0] ID = 64'h0002_0000_4758_3735;

    // Packed bytes per word: the Quartus byte-enable RAM template (M9K)
    logic [7:0][7:0] r_ram [0:511];             // Scratch RAM
    // Reads take two clocks: the address is registered (r_rd_*) and decoded in the
    // next clock, which the RAM and mailbox data wait for. Decoding straight from the
    // bridge's address missed 125 MHz once the CPU complex had two cores (2026-12-24).
    reg  [63:0] r_ram_q, r_ram_q2;              // RAM read data, and one clock later
    reg  [31:0] r_mb_q2;                        // Mailbox read data, one clock later
    reg  [63:0] r_reg_q;                        // Register read data
    reg         r_rd_v;                         // A read is in its decode clock
    reg  [15:0] r_rd_addr;                      //   its address
    reg         r_sel_ram;                      // Last read was from the RAM
    reg         r_sel_mb;                       // Last read was from the mailbox
    wire        w_mb = (i_address[15:9] == 7'b0011_000);  // 0x3000 - 0x31FF
    reg  [63:0] r_cycles;                       // Core-clock cycle counter
    reg  [7:0]  r_ev_s1, r_ev_s2;               // Events, synchronized (Gray)
    reg  [7:0]  r_st_s1, r_st_s2;               // DDR2 state, synchronized
    reg  [5:0]  r_ph_s1, r_ph_s2;               // Phase reached, synchronized
    reg  [39:0] r_gxb_s1, r_gxb_s2;             // Transceiver status, synchronized
    reg  [7:0]  w_ev_bin;
    wire        w_ram  = (i_address[15:12] == 4'h0);

    always @(*) begin
        w_ev_bin[7] = r_ev_s2[7];
        for (int i = 6; i >= 0; i--)
            w_ev_bin[i] = w_ev_bin[i+1] ^ r_ev_s2[i];
    end
    wire [8:0]  w_word = i_address[11:3];

    assign o_waitrequest = 1'b0;

    //-----------------------------------------------------------------------------------
    // Scratch RAM (inferred M9K, byte enables)
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (i_write & w_ram) begin
            if (i_byteenable[0]) r_ram[w_word][0] <= i_writedata[ 7: 0];
            if (i_byteenable[1]) r_ram[w_word][1] <= i_writedata[15: 8];
            if (i_byteenable[2]) r_ram[w_word][2] <= i_writedata[23:16];
            if (i_byteenable[3]) r_ram[w_word][3] <= i_writedata[31:24];
            if (i_byteenable[4]) r_ram[w_word][4] <= i_writedata[39:32];
            if (i_byteenable[5]) r_ram[w_word][5] <= i_writedata[47:40];
            if (i_byteenable[6]) r_ram[w_word][6] <= i_writedata[55:48];
            if (i_byteenable[7]) r_ram[w_word][7] <= i_writedata[63:56];
        end
        r_ram_q  <= r_ram[w_word];
        r_ram_q2 <= r_ram_q;
        r_mb_q2  <= i_mb_q;
    end

    //-----------------------------------------------------------------------------------
    // Registers and read path
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_readdatavalid <= 1'b0;
            r_rd_v          <= 1'b0;
            r_rd_addr       <= 16'd0;
            r_reg_q         <= 64'd0;
            r_sel_ram       <= 1'b0;
            r_sel_mb        <= 1'b0;
            r_cycles        <= 64'd0;
            o_gp            <= 64'd0;
            o_writes        <= 32'd0;
            o_reads         <= 32'd0;
            o_ddr_op_ctl    <= 64'd0;
            o_ddr_op_wdata  <= 64'd0;
            o_ddr_cfg       <= 64'h0000_0000_6666_6666;
            o_ddr_phase     <= 6'd46;
            o_ddr_take      <= 1'b0;
            o_cpu_run       <= 1'b1;
            o_gxb_vod       <= 3'd4;
            o_gxb_preemp    <= 5'd0;
            o_gxb_wr_tgl    <= 1'b0;
            o_gxb_rd_tgl    <= 1'b0;
            r_gxb_s1 <= 40'd0; r_gxb_s2 <= 40'd0;
            o_ddr_run_tgl   <= 1'b0;
            o_ddr_op_tgl    <= 1'b0;
            r_ev_s1 <= 8'd0; r_ev_s2 <= 8'd0;
            r_st_s1 <= 8'd0; r_st_s2 <= 8'd0;
            r_ph_s1 <= 6'd0; r_ph_s2 <= 6'd0;
        end
        else begin
            r_cycles        <= r_cycles + 64'd1;
            r_ev_s1 <= i_ddr_events;    r_ev_s2 <= r_ev_s1;
            r_st_s1 <= i_ddr_state;     r_st_s2 <= r_st_s1;
            r_ph_s1 <= i_ddr_phase_now; r_ph_s2 <= r_ph_s1;
            r_gxb_s1 <= i_gxb_status;   r_gxb_s2 <= r_gxb_s1;
            r_rd_v          <= i_read;
            if (i_read)
                r_rd_addr <= i_address;
            o_readdatavalid <= r_rd_v;
            if (r_rd_v) begin
                r_sel_ram <= (r_rd_addr[15:12] == 4'h0);
                r_sel_mb  <= (r_rd_addr[15:9] == 7'b0011_000);
                o_reads   <= o_reads + 32'd1;
                case (r_rd_addr[15:3])
                    13'h0200: r_reg_q <= ID;
                    13'h0201: r_reg_q <= r_cycles;
                    13'h0202: r_reg_q <= {55'd0, i_test_out};
                    13'h0203: r_reg_q <= {o_reads, o_writes};
                    13'h0204: r_reg_q <= o_gp;
                    13'h0400: r_reg_q <= o_ddr_op_ctl;
                    13'h0401: r_reg_q <= o_ddr_op_wdata;
                    13'h0402: r_reg_q <= o_ddr_cfg;
                    13'h0403: r_reg_q <= {58'd0, o_ddr_phase};
                    13'h0404: r_reg_q <= {56'd0, w_ev_bin};
                    13'h0405: r_reg_q <= {47'd0, o_ddr_take, 2'd0, r_ph_s2, 4'd0, r_st_s2[3:0]};
                    13'h0406: r_reg_q <= {62'd0, i_ddr_page};
                    13'h0407: r_reg_q <= {63'd0, o_cpu_run};
                    13'h0408: r_reg_q <= {3'd0, o_gxb_preemp, 5'd0, o_gxb_vod, 8'd0, r_gxb_s2};
                    default:  r_reg_q <= (r_rd_addr[15:8] == 8'h21) ?
                                         i_ddr_status[64*r_rd_addr[7:3] +: 64] :
                                         64'hDEAD_BEEF_DEAD_BEEF;
                endcase
            end
            if (i_write) begin
                o_writes <= o_writes + 32'd1;
                for (int b = 0; b < 8; b++)
                    if (i_byteenable[b])
                        case (i_address[15:3])
                            13'h0204: o_gp[8*b +: 8]           <= i_writedata[8*b +: 8];
                            13'h0400: o_ddr_op_ctl[8*b +: 8]   <= i_writedata[8*b +: 8];
                            13'h0401: o_ddr_op_wdata[8*b +: 8] <= i_writedata[8*b +: 8];
                            13'h0402: o_ddr_cfg[8*b +: 8]      <= i_writedata[8*b +: 8];
                            default: ;
                        endcase
                if ((i_address[15:3] == 13'h0403) && i_byteenable[0])
                    o_ddr_phase <= i_writedata[5:0];
                if ((i_address[15:3] == 13'h0405) && i_byteenable[2])
                    o_ddr_take <= i_writedata[16];
                if ((i_address[15:3] == 13'h0407) && i_byteenable[0])
                    o_cpu_run <= i_writedata[0];
                if (i_address[15:3] == 13'h0408) begin
                    if (i_byteenable[0]) o_gxb_vod    <= i_writedata[2:0];
                    if (i_byteenable[1]) o_gxb_preemp <= i_writedata[12:8];
                    if (i_byteenable[2] && i_writedata[16]) o_gxb_wr_tgl <= ~o_gxb_wr_tgl;
                    if (i_byteenable[2] && i_writedata[17]) o_gxb_rd_tgl <= ~o_gxb_rd_tgl;
                end
                if ((i_address[15:3] == 13'h0404) && i_byteenable[0]) begin
                    if (i_writedata[0]) o_ddr_run_tgl <= ~o_ddr_run_tgl;
                    if (i_writedata[1]) o_ddr_op_tgl  <= ~o_ddr_op_tgl;
                end
            end
        end
    end

    assign o_mb_addr  = i_address[8:3];
    assign o_mb_we    = i_write & w_mb & (&i_byteenable[3:0]);
    assign o_mb_wdata = i_writedata[31:0];

    always @(*) o_readdata = r_sel_ram ? r_ram_q2 : r_sel_mb ? {32'd0, r_mb_q2} : r_reg_q;

endmodule : gx75_bar0_regs
`default_nettype wire
