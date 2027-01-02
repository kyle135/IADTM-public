//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_sh2_board_sys.sv
//  Module:      ss_sh2_board_sys
//  Description:
//      The SH-2 smoke test's system (ss_sh2_zedboard; Saturn decision D7 on the board):
//      one hit_sh2, its memory, and a sequencer that runs eight self-checking directed
//      programs (sw/tools/mk_sh2_board_rom.py builds ROM_HEX) and keeps their results.
//
//      Everything here moves only on i_ce, so the board constrains it as one block of
//      two-clock paths, as D7 does for the SH-2 itself.
//
//      Memory (bus A19-A0, as the trace bench's 1 MB): six 16 KB RAM windows at
//      H'00000, H'10000, H'20000, H'30000, H'E0000 and H'F0000, each repeating through
//      its 64 KB (A15-A14 ignored); the rest reads 0 and ignores writes. The programs'
//      code, DATA, the DMA and cache buffers, CNT and the stacks, and STATUS all fall in
//      those. An access answers on the third i_ce: one to start the block RAM, one to
//      take its data into a register, one for the CPU to take it, so what the CPU
//      reads has been steady for a whole SH-2 clock.
//
//      Sequencer, per program: clear the RAM, copy the program's 16 KB from the ROM to
//      H'00000, release the CPU's reset, and wait for its last store to STATUS
//      (H'FFFFC: 0 = pass, else the failing check) followed by SETTLE quiet SH-2
//      clocks, or TIMEOUT clocks with none (code H'7F). i_single runs program i_sel
//      again and again; otherwise all eight run in turn. Both run forever.
//
//      LEDs: in turn mode bit k is lit while program k has passed every run so far.
//      In single mode LD7 is lit while every run has passed, LD6 once any has failed,
//      and LD5-LD0 hold the first failed run's status (a rare failure stays shown).
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_sh2_board_sys
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter string      ROM_HEX = "ss_sh2_board_rom.hex", // 8 x 4096 longwords
    parameter int         SETTLE  = 65536,      // quiet SH-2 clocks after STATUS
    parameter int         TIMEOUT = 33554432    // SH-2 clocks without STATUS
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Restart (held for several i_ce)
    //------------------------------------------//---------------------------------------
    // Controls and results                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_single,             // Run program i_sel once
    input  wire  [2:0]    i_sel,                // Program for i_single
    output logic [7:0]    o_led,                // Results (above)
    output logic [7:0]    o_passed,             // Passed every run so far (turn mode)
    output logic [31:0]   o_sweeps              // Completed rounds of all eight
);
    localparam int WORDS = 4096;                // one 16 KB window or program

    //-----------------------------------------------------------------------------------
    // Memories: the program ROM and six RAM windows (block RAM, read on i_ce)
    //-----------------------------------------------------------------------------------
    logic [31:0]  rom [8 * WORDS];
    initial $readmemh(ROM_HEX, rom);
    logic [14:0]  rom_a;
    logic [31:0]  rom_q;
    always_ff @(posedge i_clk) if (i_ce) rom_q <= rom[rom_a];

    logic [31:0]  ram [6 * WORDS];
    logic [14:0]  ram_a;
    logic         ram_en;
    logic [3:0]   ram_we;
    logic [31:0]  ram_d, ram_q;
    always_ff @(posedge i_clk) begin
        if (i_ce && ram_en) begin
            for (int l = 0; l < 4; l++)
                if (ram_we[l]) ram[ram_a][8 * l +: 8] <= ram_d[8 * l +: 8];
            ram_q <= ram[ram_a];
        end
    end

    //-----------------------------------------------------------------------------------
    // The SH-2
    //-----------------------------------------------------------------------------------
    logic         cpu_rst_n;
    logic         bus_req, bus_we, bus_burst, bus_ready;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [26:0]  bus_adr;                      // A19-A2 decoded, as the trace bench's 1 MB
    /* verilator lint_on UNUSEDSIGNAL */
    logic [3:0]   bus_be, iack_lvl;
    logic [31:0]  bus_wdat, bus_rdat, pc;
    logic         iack, retire;

    hit_sh2 u_cpu (
        .i_clk        ( i_clk          ),
        .i_ce         ( i_ce           ),
        .i_rst_n      ( cpu_rst_n      ),
        .o_bus_req    ( bus_req        ),
        .o_bus_adr    ( bus_adr        ),
        .o_bus_we     ( bus_we         ),
        .o_bus_be     ( bus_be         ),
        .o_bus_wdat   ( bus_wdat       ),
        .o_bus_burst  ( bus_burst      ),
        .i_bus_ready  ( bus_ready      ),
        .i_bus_rdat   ( bus_rdat       ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( 4'd0           ),
        .o_iack       ( iack           ),
        .o_iack_lvl   ( iack_lvl       ),
        .i_ivec_ready ( 1'b0           ),
        .i_ivec       ( 8'd0           ),
        .i_nmi        ( 1'b1           ),
        .i_fti        ( 1'b1           ),
        .i_dreq       ( 2'b11          ),
        .i_rxd        ( 1'b1          ), .i_sck ( 1'b1 ),         // no SCI pins wired
        .o_txd        (               ), .o_sck ( ), .o_sck_oe ( ),
        .o_pc         ( pc             ),
        .o_retire     ( retire         ));

    // A19-A16 -> RAM window 0-5, or none
    function automatic logic [3:0] window(input logic [3:0] a);
        unique case (a)
            4'h0:    return 4'd0;
            4'h1:    return 4'd1;
            4'h2:    return 4'd2;
            4'h3:    return 4'd3;
            4'hE:    return 4'd4;
            4'hF:    return 4'd5;
            default: return 4'd8;
        endcase
    endfunction
    wire  [3:0]   w_win    = window(bus_adr[19:16]);
    wire          w_mapped = !w_win[3];
    wire          w_status = bus_adr[19:2] == 18'h3FFFF;            // H'FFFFC

    //-----------------------------------------------------------------------------------
    // Sequencer and the CPU's memory
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { S_CLEAR, S_COPY, S_RUN, S_DONE } st_t;
    typedef enum logic [1:0] { M_IDLE, M_WAIT, M_RESP } mst_t;
    st_t          r_st;
    mst_t         r_mst;
    logic [14:0]  r_k;                          // clear / copy index
    logic         r_cv;                         // the copy's ROM data is valid
    logic [2:0]   r_prog;
    logic         r_mapped, r_ready;
    logic [31:0]  r_rdat;
    logic         r_seen;                       // STATUS written
    logic [31:0]  r_status;
    logic [25:0]  r_cnt;                        // timeout, then quiet clocks
    logic [7:0]   r_pass, r_fail;
    logic [31:0]  r_sweeps;
    logic [7:0]   r_led;
    logic         r_any_fail;                   // single mode: a run has failed
    logic [5:0]   r_first;                      // ... the first one's status

    assign bus_ready = r_ready;
    assign bus_rdat  = r_rdat;

    always_comb begin
        rom_a  = {r_prog, r_k[11:0]};
        ram_a  = '0; ram_en = 1'b0; ram_we = 4'h0; ram_d = '0;
        unique case (r_st)
            S_CLEAR: begin ram_a = r_k; ram_en = 1'b1; ram_we = 4'hF; end
            S_COPY:  begin ram_a = {3'd0, r_k[11:0] - 12'd1}; ram_en = r_cv;
                           ram_we = {4{r_cv}}; ram_d = rom_q; end
            S_RUN:   begin ram_a  = {w_win[2:0], bus_adr[13:2]};
                           ram_en = bus_req && r_mst == M_IDLE && w_mapped;
                           ram_we = bus_we ? bus_be : 4'h0; ram_d = bus_wdat; end
            default: ;
        endcase
    end

    // the next program: i_sel in single mode, else the one after
    wire  [2:0]   w_next = i_single ? i_sel : r_prog + 3'd1;
    wire          w_pass = r_seen && r_status == 32'd0;
    wire  [7:0]   w_bit  = 8'd1 << r_prog;

    always_ff @(posedge i_clk) begin
        if (i_ce) begin
            if (!i_rst_n) begin
                r_st <= S_CLEAR; r_mst <= M_IDLE; r_k <= '0; r_cv <= 1'b0;
                r_prog <= i_single ? i_sel : 3'd0; cpu_rst_n <= 1'b0;
                r_ready <= 1'b0; r_rdat <= '0; r_mapped <= 1'b0;
                r_seen <= 1'b0; r_status <= '0; r_cnt <= '0;
                r_pass <= '0; r_fail <= '0; r_sweeps <= '0; r_led <= '0;
                r_any_fail <= 1'b0; r_first <= '0;
            end else begin
                unique case (r_st)
                    S_CLEAR: begin
                        r_k <= r_k + 15'd1;
                        if (r_k == 15'(6 * WORDS - 1)) begin r_st <= S_COPY; r_k <= '0; end
                    end
                    S_COPY: begin                       // ROM read k, RAM write k - 1
                        r_k  <= r_k + 15'd1;
                        r_cv <= 1'b1;
                        if (r_k == 15'(WORDS)) begin
                            r_st <= S_RUN; r_cv <= 1'b0; cpu_rst_n <= 1'b1;
                            r_seen <= 1'b0; r_status <= '0; r_cnt <= '0; r_mst <= M_IDLE;
                        end
                    end
                    S_RUN: begin
                        r_ready <= 1'b0;
                        unique case (r_mst)
                            M_IDLE: if (bus_req) begin
                                r_mapped <= w_mapped;
                                r_mst    <= M_WAIT;
                                if (bus_we && w_status) begin
                                    r_seen <= 1'b1; r_status <= bus_wdat; r_cnt <= '0;
                                end
                            end
                            M_WAIT: begin
                                r_rdat  <= r_mapped ? ram_q : 32'd0;
                                r_ready <= 1'b1;
                                r_mst   <= M_RESP;
                            end
                            default: r_mst <= M_IDLE;       // the CPU takes it now
                        endcase
                        if (!(r_mst == M_IDLE && bus_req && bus_we && w_status))
                            r_cnt <= r_cnt + 26'd1;
                        if ((r_seen && r_cnt == 26'(SETTLE)) ||
                            (!r_seen && r_cnt == 26'(TIMEOUT))) begin
                            cpu_rst_n <= 1'b0;
                            r_st      <= S_DONE;
                            if (!r_seen) r_status <= 32'h7F;
                        end
                    end
                    default: begin                              // S_DONE
                        r_pass[r_prog] <= r_pass[r_prog] || w_pass;
                        r_fail[r_prog] <= r_fail[r_prog] || !w_pass;
                        if (!w_pass && !r_any_fail) begin
                            r_any_fail <= 1'b1;
                            r_first    <= r_status[5:0];
                        end
                        r_led <= i_single ? {w_pass && !r_any_fail, !w_pass || r_any_fail,
                                             r_any_fail ? r_first : (w_pass ? 6'd0 : r_status[5:0])}
                                          : (r_pass | (w_pass ? w_bit : 8'd0)) &
                                            ~(r_fail | (w_pass ? 8'd0 : w_bit));
                        if (r_prog == 3'd7 || i_single) r_sweeps <= r_sweeps + 32'd1;
                        r_prog <= w_next;
                        r_st   <= S_CLEAR;
                        r_k    <= '0;
                    end
                endcase
            end
        end
    end

    assign o_led    = r_led;
    assign o_passed = r_pass & ~r_fail;
    assign o_sweeps = r_sweeps;

    wire unused = &{1'b0, bus_burst, iack, iack_lvl, pc, retire};
endmodule
`default_nettype wire
