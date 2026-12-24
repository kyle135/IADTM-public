//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_bus_cycle_unit.sv
//  Module:      mot_68000_bus_cycle_unit
//  Description:
//      Single-transfer 68000 bus-cycle engine, modelled at half-clock (bus state)
//      resolution: i_clk runs at twice the CPU clock and each i_clk period is one bus
//      state. The derived CPU clock (o_clk) is high during the even states S0/S2/S4/S6
//      and low during the odd states, so every cycle starts on a CLK rising edge.
//
//        state  read                          write
//        S0     FC valid, R/W high            FC valid, R/W high
//        S1     address valid                 address valid
//        S2     /AS, /UDS, /LDS asserted      /AS asserted, R/W low
//        S3     --                            data driven
//        S4     /DTACK, /BERR, /VPA sampled at the end of S4 (the CLK falling edge);
//               with none of them, wait states (whole clocks: SW then S4 again) follow
//                                             (write: /UDS, /LDS asserted in S4)
//        S5     --                            --
//        S6     data latched at the end of S6 --
//        S7     /AS, /UDS, /LDS negated       /AS, /UDS, /LDS negated; R/W and data
//                                             released at the end of S7
//
//      /UDS and /LDS select the byte lanes: both for a word, /UDS alone for an even
//      byte address and /LDS alone for an odd one. A byte write drives the byte on both
//      lanes.
//
//      Termination: /BERR ends the cycle as a bus error. /BERR together with /HALT is a
//      rerun: the cycle ends normally, the bus is floated (o_float) until /HALT is
//      negated, then the same cycle runs again. /VPA without /DTACK makes this an M6800
//      peripheral cycle, synchronised to E (CLK/10: low for 6 clocks, high for 4, both
//      edges on CLK falling edges). As in the manual's figures B-4 and B-5, /VMA asserts
//      exactly 2 clocks before E rises and at least one clock after /VPA is recognised at
//      the end of S4; read data is latched and /AS, /UDS, /LDS and /VMA are negated as E
//      falls. The cycle takes 10 to 19 clocks, by E's phase. An interrupt-acknowledge
//      cycle (FC=111) answered by /VPA runs the same M6800 cycle and reports an
//      autovector request (o_vpa); its data is ignored. /BERR is still sampled on every
//      CLK falling edge of the wait for E and ends the cycle as it ends an ordinary wait
//      (S5-S7 follow); at E's own falling edge it is too late.
//
//      TAS's read-modify-write (i_rmw with the read request): one indivisible cycle of 20
//      states. The read is S0-S7 with /AS kept asserted through S7; S8-S11 (RMW_GAP) are
//      idle, and the write's S0-S7 are the manual's S12-S19, at the same address. /AS
//      negates entering S19. Neither /HALT, i_hold nor another client (o_lock) gets in
//      between. /BERR in the read ends it there, with no write; /BERR with /HALT is a bus
//      error in either half, as the 68000 never reruns this cycle.
//
//      The address lines are driven from S1 to the end of S7 (S19) only; o_adr_oe is low
//      in S0 and between cycles, where the chip floats them. o_adr itself holds the last
//      address there.
//
//      A request is accepted whenever the unit is idle and held until it can start: a
//      new cycle only begins on a CLK rising edge, and not while the bus is granted to
//      another master (i_hold) or /HALT is asserted. While halted between cycles the
//      unit floats the bus (o_float). /DTACK, /BERR, /VPA and /HALT are sampled
//      directly, i.e. the external bus logic is assumed synchronous to the CPU clock.
//
//      Back-to-back cycles (Gate 13): a request is also accepted in S7 of a cycle that is
//      ending (o_ready), and the next cycle then starts in the very next state, so
//      consecutive transfers cost exactly four clocks each. o_done_now/o_err_now/
//      o_vpa_now are the completion strobes during S7 itself, one state ahead of the
//      registered o_done/o_err/o_vpa pulses; the read data (o_rdat) is already valid
//      in S7. o_ending says two states earlier that the cycle will complete without an
//      error (not given for an M6800 cycle): /BERR has been sampled by then.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_cycle_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 24,                   // Address space width in bits
    parameter integer D = 16                    // External data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and reset                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // 2x CPU clock: one period per bus state
    input  wire          i_rst_n,               // Active-low reset
    input  wire          i_ce,                  // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_req,                 // One-cycle request pulse (accepted while idle)
    input  wire          i_wr,                  // 1=write, 0=read
    input  wire          i_byte,                // 1=byte transfer (lane from i_adr[0]), 0=word
    input  wire          i_rmw,                 // This read is TAS's: its write follows in the same cycle
    input  wire [A-1:0]  i_adr,                 // Byte address
    input  wire [D-1:0]  i_wdat,                // Write data (a byte in [7:0])
    input  wire [  2:0]  i_fc,                  // Function code qualifying this cycle
    input  wire          i_hold,                // Bus granted away: don't start a new cycle
    //------------------------------------------//---------------------------------------
    // Bus response                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_dtack_n,             // Active-low data transfer acknowledge
    input  wire          i_berr_n,              // Active-low bus error
    input  wire          i_vpa_n,               // Active-low valid peripheral address
    input  wire          i_halt_n,              // Active-low halt (with /BERR: rerun)
    input  wire [D-1:0]  t_dat,                 // Read data bus
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_busy,               // A request is held or in progress
    output logic         o_ready,              // A request is accepted now (idle, or S7 of a cycle that ends)
    output logic         o_done,               // One-cycle completion pulse
    output logic         o_err,                // Completion was caused by /BERR
    output logic         o_vpa,                // IACK completion was caused by /VPA (autovector)
    output logic         o_done_now,           // Completion strobe during S7 (a state before o_done)
    output logic         o_err_now,            // ...ended in /BERR
    output logic         o_vpa_now,            // ...was an IACK answered by /VPA
    output logic [D-1:0] o_rdat,               // Captured read data (both lanes)
    //------------------------------------------//---------------------------------------
    // Bus drive                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_as_n,               // Address strobe
    output logic         o_rd_wr_n,            // 1=read, 0=write
    output logic         o_uds_n,              // Upper data strobe (D15-D8)
    output logic         o_lds_n,              // Lower data strobe (D7-D0)
    output logic [A-1:1] o_adr,                // Word address
    output logic [  2:0] o_fc,                 // Function code (held after the cycle ends)
    output logic [D-1:0] o_wdat,               // Write data
    output logic         o_dat_oe,             // Drive o_wdat onto the data bus
    output logic         o_adr_oe,             // Drive the address lines (S1-S7)
    output logic         o_vma_n,              // M6800 valid memory address
    output logic         o_e,                  // M6800 enable (CLK/10)
    output logic         o_clk,                // Derived CPU clock (high in even states)
    output wire          o_ending,             // S5 of a cycle that will complete without an error
    output logic         o_cycle_act,          // A bus cycle is in progress (S0-S7)
    output logic         o_lock,               // Between TAS's read and write: only its write may follow
    output wire          o_wait,               // A wait clock: /DTACK not yet received, or an M6800 wait for E
    output logic         o_float               // Bus released: rerun wait or halted
);

    localparam logic [2:0] FC_CPU_SPACE = 3'b111; // Interrupt acknowledge
    localparam logic [4:0] E_PERIOD     = 5'd20;  // E period in bus states (10 clocks)
    localparam logic [4:0] E_RISE       = 5'd12;  // E is high for counts 12-19
    localparam logic [4:0] VMA_LATEST   = 5'd8;   // Last count VMA may assert at (E low)

    localparam logic [1:0] GAP_STATES   = 2'd3;   // S8-S11, less one

    typedef enum logic [3:0] {IDLE, S0, S1, S2, S3, S4, SW, S5, S6, S7, M_SYNC, M_VMA,
                              RERUN, RMW_GAP} state_t;
    state_t       r_state;
    logic         r_pend;                       // Request held until its cycle completes
    logic         r_wr;
    logic         r_byte;
    logic [A-1:0] r_adr;
    logic [D-1:0] r_wdat;
    logic [  2:0] r_fc;
    logic [A-1:0] r_adr_drv;                    // Address on the bus (valid from S1)
    logic [  2:0] r_fc_drv;                     // Function code on the bus (valid from S0)
    logic         r_err;                        // This cycle is ending in a bus error
    logic         r_rerun;                      // This cycle is ending in a rerun
    logic         r_iack_vpa;                   // This IACK was answered by /VPA
    logic         r_done, r_done_err, r_done_vpa;
    logic         r_rmw;                        // This cycle is TAS's read
    logic         r_lock;                       // TAS's read is done, its write isn't: /AS stays asserted
    logic [  1:0] r_gap;                        // States of S8-S11 left
    logic         r_vma;                        // /VMA stays asserted to the end of a cycle /BERR ended
    logic         r_sw;                         // This cycle has taken a wait clock (SW then S4 again)
    logic         r_clk;                        // 1 = current state is a CLK-high half
    logic [  4:0] r_e_cnt;                      // Current state's position in the E period
    logic [  4:0] w_e_nxt;
    logic         w_can_start;
    logic         w_vma_ok;
    logic         w_err_final;                  // /BERR now is a bus error, not a rerun
    logic         w_as, w_ds;
    logic         w_s7_end;                     // S7 of a cycle that completes (not a rerun)
    logic         w_take;                       // A request is accepted this state
    logic         w_next_now;                   // ...in S7, and the next cycle starts at once
    logic         w_rmw_keep;                   // S7 of TAS's read: the cycle goes on
    logic         w_berr;                       // /BERR seen

    assign w_s7_end    = (r_state == S7) && !r_rerun;
    assign o_ready     = !r_pend || w_s7_end;
    assign w_take      = i_req && o_ready;
    assign w_next_now  = w_take && w_s7_end && !i_hold && i_halt_n;
    assign w_rmw_keep  = (r_state == S7) && r_rmw && !r_err;
    assign o_lock      = w_rmw_keep || (r_lock && (r_state != S7));
    assign o_done_now  = w_s7_end;
    assign o_err_now   = w_s7_end && r_err;
    assign o_ending    = (r_state == S5) && !r_err && !r_rerun;
    assign o_vpa_now   = w_s7_end && r_iack_vpa;

    assign w_e_nxt     = (r_e_cnt == E_PERIOD - 5'd1) ? 5'd0 : r_e_cnt + 5'd1;
    // /BERR with /HALT reruns the cycle, except TAS's, in either half.
    assign w_err_final = i_halt_n || r_rmw || r_lock;
    // A cycle starts on the next CLK rising edge, i.e. from a CLK-low state.
    assign w_can_start = !r_clk && !i_hold && i_halt_n;
    // /VMA asserts entering the CLK-low state 2 clocks before E rises.
    assign w_vma_ok    = (w_e_nxt == VMA_LATEST);

    assign w_berr = !i_berr_n;
    assign w_as = (r_state == S2) || (r_state == S3) || (r_state == S4) || (r_state == SW) ||
                  (r_state == S5) || (r_state == S6) || (r_state == M_SYNC) || (r_state == M_VMA);
    assign w_ds = r_wr ? (w_as && (r_state != S2) && (r_state != S3)) : w_as;

    assign o_busy      = r_pend;
    assign o_done      = r_done;
    assign o_err       = r_done_err;
    assign o_vpa       = r_done_vpa;
    assign o_as_n      = !(w_as || o_lock);
    assign o_uds_n     = !(w_ds && (!r_byte || !r_adr[0]));
    assign o_lds_n     = !(w_ds && (!r_byte ||  r_adr[0]));
    assign o_rd_wr_n   = !(r_wr && (w_as || (r_state == S7)));
    assign o_dat_oe    = r_wr && (w_as || (r_state == S7)) && (r_state != S2);
    assign o_adr       = r_adr_drv[A-1:1];
    assign o_fc        = r_fc_drv;
    assign o_wdat      = r_byte ? {r_wdat[7:0], r_wdat[7:0]} : r_wdat;
    assign o_vma_n     = !((r_state == M_VMA) || (r_vma && (r_state != S7)));
    assign o_adr_oe    = r_lock || !((r_state == IDLE) || (r_state == RERUN) || (r_state == S0));
    assign o_e         = (r_e_cnt >= E_RISE);
    assign o_clk       = r_clk;
    assign o_cycle_act = (r_state != IDLE) && (r_state != RERUN);
    // The last two M_VMA states stand for an ordinary cycle's S5 and S6: not waits.
    assign o_wait      = (r_state == SW) || ((r_state == S4) && r_sw) || (r_state == M_SYNC) ||
                         ((r_state == M_VMA) && (r_e_cnt < E_PERIOD - 5'd2));
    assign o_float     = (r_state == RERUN) || ((r_state == IDLE) && !i_halt_n);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : BUS_CYCLE
        if (!i_rst_n) begin
            r_state    <= IDLE;
            r_pend     <= 1'b0;
            r_wr       <= 1'b0;
            r_byte     <= 1'b0;
            r_adr      <= '0;
            r_wdat     <= '0;
            r_fc       <= 3'b000;
            r_adr_drv  <= '0;
            r_fc_drv   <= 3'b000;
            r_err      <= 1'b0;
            r_rerun    <= 1'b0;
            r_iack_vpa <= 1'b0;
            r_rmw      <= 1'b0;
            r_lock     <= 1'b0;
            r_gap      <= 2'd0;
            r_vma      <= 1'b0;
            r_sw       <= 1'b0;
            r_done     <= 1'b0;
            r_done_err <= 1'b0;
            r_done_vpa <= 1'b0;
            r_clk      <= 1'b1;
            r_e_cnt    <= 5'd1;                         // E low (odd count: CLK-high state)
            o_rdat     <= '0;
        end else if (i_ce) begin
            r_clk      <= !r_clk;
            r_e_cnt    <= w_e_nxt;
            r_done     <= 1'b0;
            r_done_err <= 1'b0;
            r_done_vpa <= 1'b0;
            if (w_take) begin
                r_pend <= 1'b1;
                r_wr   <= i_wr;
                r_byte <= i_byte;
                r_rmw  <= i_rmw && !i_wr;
                r_adr  <= i_adr;
                r_wdat <= i_wdat;
                r_fc   <= i_fc;
            end
            case (r_state)
                IDLE: if (r_pend && w_can_start) begin
                    r_state  <= S0;
                    r_fc_drv <= r_fc;
                end else if (w_take && w_can_start) begin   // accepted in a CLK-low state: starts at once
                    r_state  <= S0;
                    r_fc_drv <= i_fc;
                end
                S0: begin
                    r_state   <= S1;
                    r_adr_drv <= r_adr;
                    r_sw      <= 1'b0;
                end
                S1: r_state <= S2;
                S2: r_state <= S3;
                S3: r_state <= S4;
                S4: begin
                    if (w_berr) begin
                        r_err   <= w_err_final;
                        r_rerun <= !w_err_final;
                        r_state <= S5;
                    end else if (!i_dtack_n) begin
                        r_state <= S5;
                    end else if (!i_vpa_n) begin
                        r_iack_vpa <= (r_fc == FC_CPU_SPACE);
                        r_state    <= M_SYNC;
                    end else begin
                        r_state <= SW;
                        r_sw    <= 1'b1;
                    end
                end
                SW: r_state <= S4;
                S5: r_state <= S6;
                S6: begin
                    if (!r_wr && !r_err && !r_rerun) o_rdat <= t_dat;
                    r_state <= S7;
                end
                // r_clk high: this state ends at a CLK falling edge, where /BERR is sampled
                M_SYNC: if (w_berr && r_clk) begin
                    r_err      <= w_err_final;
                    r_rerun    <= !w_err_final;
                    r_iack_vpa <= 1'b0;
                    r_state    <= S5;
                end else if (w_vma_ok) r_state <= M_VMA;
                M_VMA: if (w_e_nxt == 5'd0) begin           // E falling
                    if (!r_wr) o_rdat <= t_dat;
                    r_state <= S7;
                end else if (w_berr && r_clk) begin
                    r_err      <= w_err_final;
                    r_rerun    <= !w_err_final;
                    r_iack_vpa <= 1'b0;
                    r_vma      <= 1'b1;
                    r_state    <= S5;
                end
                S7: begin
                    r_vma  <= 1'b0;
                    r_lock <= w_rmw_keep;
                    r_gap  <= GAP_STATES;
                    if (r_rerun) begin
                        r_state <= RERUN;
                    end else begin
                        // A request accepted this state starts the next cycle at once.
                        r_state    <= w_rmw_keep ? RMW_GAP : w_next_now ? S0 : IDLE;
                        if (w_next_now) r_fc_drv <= i_fc;
                        if (!w_take) r_pend <= 1'b0;
                        r_done     <= 1'b1;
                        r_done_err <= r_err;
                        r_done_vpa <= r_iack_vpa;
                    end
                    r_err      <= 1'b0;
                    r_iack_vpa <= 1'b0;
                end
                // S8-S11, then the write (held since the read's S7) from a CLK rising edge
                RMW_GAP: if (r_gap != 2'd0)          r_gap   <= r_gap - 2'd1;
                         else if (r_pend && !r_clk) r_state <= S0;
                RERUN: if (w_can_start) begin
                    r_rerun  <= 1'b0;
                    r_state  <= S0;
                    r_fc_drv <= r_fc;
                end
                default: r_state <= IDLE;
            endcase
        end
    end : BUS_CYCLE

    // Unread: bit 0 of the address (the byte lane is /UDS or /LDS).
    logic w_unused;
    assign w_unused = &{1'b0, r_adr_drv[0]};

endmodule : mot_68000_bus_cycle_unit
`default_nettype wire
