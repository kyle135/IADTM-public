//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_bus_grant.sv
//  Module:      mot_68000_bus_grant
//  Description:
//      68000 three-wire bus arbitration (/BR, /BG, /BGACK), at half-clock (bus state)
//      resolution like mot_68000_bus_cycle_unit.
//
//        1. A device asserts /BR. After synchronisation (1.5 clocks) the processor
//           asserts /BG and starts no new bus cycle (o_hold); a cycle already in
//           progress runs to completion, after which the bus is floated (o_release).
//        2. The device waits for /AS to be negated and asserts /BGACK; it may then
//           negate /BR. The device owns the bus once /BGACK is seen with no cycle of
//           our own in progress, and /BG is negated 1.5 clocks later (the manual's
//           specification 37: 1.5 to 3.5).
//        3. 1.5 clocks after /BGACK is negated (specification 57) the processor
//           re-arbitrates: /BR still asserted grants the bus again, with no cycle of
//           our own in between, otherwise the processor takes it back.
//      A /BR withdrawn before /BGACK arrives is ignored: /BG is negated and the
//      processor carries on. /BR and /BGACK are sampled directly, i.e. assumed
//      synchronous to the CPU clock.
//
//  Date:        2026-09-26
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_grant
(   //------------------------------------------//---------------------------------------
    // Clock and reset                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_clk,                         // 2x CPU clock: one period per bus state
    input  wire  i_rst_n,                       // Active-low reset
    input  wire  i_ce,                          // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Arbitration pins                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_br_n,                        // Bus request
    input  wire  i_bgack_n,                     // Bus grant acknowledge
    output logic o_bg_n,                        // Bus grant
    //------------------------------------------//---------------------------------------
    // Processor side                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_cycle_act,                   // Our own bus cycle is in progress
    output logic o_hold,                        // Don't start a new bus cycle
    output logic o_release                      // Float the bus outputs
);

    localparam logic [1:0] SYNC_STATES = 2'd1;  // An input seen -> its effect, in 3 bus states

    typedef enum logic [2:0] {OWN, SYNC, GRANT, ACK, EXT, REL} state_t;
    state_t     r_state;
    logic [1:0] r_cnt;

    assign o_bg_n    = !((r_state == GRANT) || (r_state == ACK));
    assign o_hold    = (r_state != OWN) && (r_state != SYNC);
    assign o_release = o_hold && !i_cycle_act;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : ARBITRATION
        if (!i_rst_n) begin
            r_state <= OWN;
            r_cnt   <= 2'd0;
        end else if (i_ce) begin
            case (r_state)
                OWN: if (!i_br_n) begin
                    r_state <= SYNC;
                    r_cnt   <= SYNC_STATES;
                end
                SYNC: if (i_br_n)            r_state <= OWN;
                      else if (r_cnt == 2'd0) r_state <= GRANT;
                      else                    r_cnt   <= r_cnt - 2'd1;
                GRANT: if (!i_bgack_n && !i_cycle_act) begin
                    r_state <= ACK;
                    r_cnt   <= SYNC_STATES;
                end else if (i_br_n && i_bgack_n) r_state <= OWN;
                ACK: if (r_cnt == 2'd0) r_state <= EXT;
                     else               r_cnt   <= r_cnt - 2'd1;
                EXT: if (i_bgack_n) begin
                    r_state <= REL;
                    r_cnt   <= SYNC_STATES;
                end
                REL: if (r_cnt == 2'd0) r_state <= i_br_n ? OWN : GRANT;
                     else               r_cnt   <= r_cnt - 2'd1;
                default: r_state <= OWN;
            endcase
        end
    end : ARBITRATION

endmodule : mot_68000_bus_grant
`default_nettype wire
