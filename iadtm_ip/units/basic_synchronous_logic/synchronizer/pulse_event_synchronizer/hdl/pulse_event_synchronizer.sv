//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        pulse_event_synchronizer.sv
//  Module:      pulse_event_synchronizer
//  Description:
//      Moves single-cycle events from a source clock domain to an asynchronous
//      destination domain without silent loss (roadmap REL-01, CPU-04). Each
//      i_src_event cycle is one event; each o_dst_event cycle is one delivered event.
//      MODE selects the method: MODE_TOGGLE (2-phase toggle with feedback, one event
//      in flight), MODE_HANDSHAKE (4-phase request/acknowledge, one event in flight)
//      or MODE_COUNTER (Gray-coded event count with credit return, up to 2**CW - 1
//      events in flight, so back-to-back events pass). In every mode o_src_busy is
//      high when an event in the same cycle would not be accepted, and o_src_drop
//      marks each such refused event, so the source can retry, stall or count it.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module pulse_event_synchronizer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MODE = 0,            // 0 toggle, 1 handshake, 2 counter
    parameter int          CW   = 4             // Counter width (MODE_COUNTER), >= 2
)  (//------------------------------------------//---------------------------------------
    // Source domain                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_src_clk,           // Source clock
    // The resets also feed two_stage_synchronizer, which still uses the legacy async
    // reset (CODING_STANDARDS.md section 15); each is synchronous to its own domain.
    /* verilator lint_off SYNCASYNCNET */
    input  wire            i_src_rst_n,         // Source reset, active low, synchronous
    input  wire            i_src_event,         // One event per cycle high
    output logic           o_src_busy,          // An event now would be refused
    output logic           o_src_drop,          // i_src_event refused this cycle
    //------------------------------------------//---------------------------------------
    // Destination domain                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_dst_clk,           // Destination clock
    input  wire            i_dst_rst_n,         // Destination reset, active low, sync
    /* verilator lint_on SYNCASYNCNET */
    output logic           o_dst_event          // One delivered event per cycle high
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          MODE_TOGGLE    = 0;              // 2-phase toggle
    localparam int          MODE_HANDSHAKE = 1;              // 4-phase handshake
    localparam int          MODE_COUNTER   = 2;              // Gray-coded counter
    localparam logic [CW-1:0] CNT_MAX      = {CW{1'b1}};     // Events in flight, max

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic                   c_accept;           // Event accepted this source cycle
    logic                   r_dst_event;        // Delivered-event register

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_accept    = i_src_event & ~o_src_busy;
    assign o_src_drop  = i_src_event &  o_src_busy;
    assign o_dst_event = r_dst_event;

    //-----------------------------------------------------------------------------------
    // Module instances (per method)
    //-----------------------------------------------------------------------------------
    generate
        if (MODE == MODE_TOGGLE || MODE == MODE_HANDSHAKE) begin : gen_single
            //---------------------------------------------------------------------------
            // One event in flight. Toggle: r_src flips per event and the destination
            // echoes the level back; busy while they differ. Handshake: r_src is a
            // request held until the acknowledge rises, and busy lasts until the
            // acknowledge has fallen again.
            //---------------------------------------------------------------------------
            logic          r_src;               // Toggle level / request
            logic          r_dst;               // Destination copy (echoed back)
            wire           w_src_s;             // r_src on the destination clock
            wire           w_dst_s;             // r_dst on the source clock

            if (MODE == MODE_TOGGLE) begin : gen_toggle
                assign o_src_busy = r_src ^ w_dst_s;

                always_ff @(posedge i_src_clk) begin : SRC_TOGGLE
                    if (!i_src_rst_n) r_src <= 1'b0;
                    else              r_src <= r_src ^ c_accept;
                end : SRC_TOGGLE

                always_ff @(posedge i_dst_clk) begin : DST_TOGGLE
                    if (!i_dst_rst_n) begin
                        r_dst       <= 1'b0;
                        r_dst_event <= 1'b0;
                    end
                    else begin
                        r_dst       <= w_src_s;
                        r_dst_event <= w_src_s ^ r_dst;
                    end
                end : DST_TOGGLE
            end : gen_toggle
            else begin : gen_handshake
                assign o_src_busy = r_src | w_dst_s;

                always_ff @(posedge i_src_clk) begin : SRC_REQ
                    if (!i_src_rst_n)  r_src <= 1'b0;
                    else if (c_accept) r_src <= 1'b1;
                    else if (w_dst_s)  r_src <= 1'b0;
                end : SRC_REQ

                always_ff @(posedge i_dst_clk) begin : DST_ACK
                    if (!i_dst_rst_n) begin
                        r_dst       <= 1'b0;
                        r_dst_event <= 1'b0;
                    end
                    else begin
                        r_dst       <= w_src_s;
                        r_dst_event <= w_src_s & ~r_dst;
                    end
                end : DST_ACK
            end : gen_handshake

            two_stage_synchronizer
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .N          ( 1                 )) // One bit
            u_src_to_dst                           //------------------------------------
            (   //---------------------------------//------------------------------------
                // Synchroniser                    // Direction, width, description
                //---------------------------------//------------------------------------
                .i_sdat     ( r_src             ), // [I][1] Source level
                .i_dclk     ( i_dst_clk         ), // [I][1] Destination clock
                .i_drst_n   ( i_dst_rst_n       ), // [I][1] Destination reset
                .o_ddat     ( w_src_s           )); // [O][1] Synchronised level

            two_stage_synchronizer
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .N          ( 1                 )) // One bit
            u_dst_to_src                           //------------------------------------
            (   //---------------------------------//------------------------------------
                // Synchroniser                    // Direction, width, description
                //---------------------------------//------------------------------------
                .i_sdat     ( r_dst             ), // [I][1] Destination echo
                .i_dclk     ( i_src_clk         ), // [I][1] Source clock
                .i_drst_n   ( i_src_rst_n       ), // [I][1] Source reset
                .o_ddat     ( w_dst_s           )); // [O][1] Synchronised echo
        end : gen_single

        else if (MODE == MODE_COUNTER) begin : gen_counter
            //---------------------------------------------------------------------------
            // The source counts accepted events and sends the count in Gray code; the
            // destination delivers one event per cycle while its delivered count is
            // behind, and returns that count in Gray code as credit. Busy when 2**CW-1
            // events are outstanding, so the counts never wrap past each other.
            //---------------------------------------------------------------------------
            logic [CW-1:0] r_src_cnt;           // Accepted events (binary)
            logic [CW-1:0] r_src_cnt_g;         // Accepted events (Gray), crosses
            logic [CW-1:0] r_dst_cnt;           // Delivered events (binary)
            logic [CW-1:0] r_dst_cnt_g;         // Delivered events (Gray), crosses
            logic [CW-1:0] c_src_cnt_nxt;       // Next accepted count
            logic [CW-1:0] c_dst_cnt_nxt;       // Next delivered count
            logic          c_dst_pending;       // Destination has events to deliver
            wire  [CW-1:0] w_src_cnt_nxt_g;     // Gray of c_src_cnt_nxt
            wire  [CW-1:0] w_dst_cnt_nxt_g;     // Gray of c_dst_cnt_nxt
            wire  [CW-1:0] w_src_cnt_g_s;       // Accepted count (Gray), dst clock
            wire  [CW-1:0] w_dst_cnt_g_s;       // Delivered count (Gray), src clock
            wire  [CW-1:0] w_src_cnt_s;         // Accepted count (binary), dst clock
            wire  [CW-1:0] w_dst_cnt_s;         // Delivered count (binary), src clock

            assign c_src_cnt_nxt = r_src_cnt + CW'(c_accept);
            assign o_src_busy    = ((r_src_cnt - w_dst_cnt_s) == CNT_MAX);
            assign c_dst_pending = (w_src_cnt_s != r_dst_cnt);
            assign c_dst_cnt_nxt = r_dst_cnt + CW'(c_dst_pending);

            always_ff @(posedge i_src_clk) begin : SRC_COUNT
                if (!i_src_rst_n) begin
                    r_src_cnt   <= '0;
                    r_src_cnt_g <= '0;
                end
                else begin
                    r_src_cnt   <= c_src_cnt_nxt;
                    r_src_cnt_g <= w_src_cnt_nxt_g;
                end
            end : SRC_COUNT

            always_ff @(posedge i_dst_clk) begin : DST_COUNT
                if (!i_dst_rst_n) begin
                    r_dst_cnt   <= '0;
                    r_dst_cnt_g <= '0;
                    r_dst_event <= 1'b0;
                end
                else begin
                    r_dst_cnt   <= c_dst_cnt_nxt;
                    r_dst_cnt_g <= w_dst_cnt_nxt_g;
                    r_dst_event <= c_dst_pending;
                end
            end : DST_COUNT

            gray_code_encode #(.P(CW)) u_src_enc (                 // Next accepted, Gray
                .i_dptr     ( c_src_cnt_nxt     ),                 // [I][CW]
                .o_gptr     ( w_src_cnt_nxt_g   ));                // [O][CW]

            gray_code_encode #(.P(CW)) u_dst_enc (                 // Next delivered, Gray
                .i_dptr     ( c_dst_cnt_nxt     ),                 // [I][CW]
                .o_gptr     ( w_dst_cnt_nxt_g   ));                // [O][CW]

            gray_code_decode #(.P(CW)) u_src_dec (                 // Accepted, at dst
                .i_gptr     ( w_src_cnt_g_s     ),                 // [I][CW]
                .o_dptr     ( w_src_cnt_s       ));                // [O][CW]

            gray_code_decode #(.P(CW)) u_dst_dec (                 // Delivered, at src
                .i_gptr     ( w_dst_cnt_g_s     ),                 // [I][CW]
                .o_dptr     ( w_dst_cnt_s       ));                // [O][CW]

            two_stage_synchronizer
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .N          ( CW                )) // Gray count: one bit changes a step
            u_src_to_dst                           //------------------------------------
            (   //---------------------------------//------------------------------------
                // Synchroniser                    // Direction, width, description
                //---------------------------------//------------------------------------
                .i_sdat     ( r_src_cnt_g       ), // [I][CW] Accepted count
                .i_dclk     ( i_dst_clk         ), // [I][1]  Destination clock
                .i_drst_n   ( i_dst_rst_n       ), // [I][1]  Destination reset
                .o_ddat     ( w_src_cnt_g_s     )); // [O][CW] Synchronised

            two_stage_synchronizer
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .N          ( CW                )) // Gray count: one bit changes a step
            u_dst_to_src                           //------------------------------------
            (   //---------------------------------//------------------------------------
                // Synchroniser                    // Direction, width, description
                //---------------------------------//------------------------------------
                .i_sdat     ( r_dst_cnt_g       ), // [I][CW] Delivered count
                .i_dclk     ( i_src_clk         ), // [I][1]  Source clock
                .i_drst_n   ( i_src_rst_n       ), // [I][1]  Source reset
                .o_ddat     ( w_dst_cnt_g_s     )); // [O][CW] Synchronised
        end : gen_counter

        else begin : gen_bad_mode
            $error("pulse_event_synchronizer: MODE must be 0, 1 or 2");
        end : gen_bad_mode
    endgenerate

    //-----------------------------------------------------------------------------------
    // Elaboration checks
    //-----------------------------------------------------------------------------------
    if (MODE == MODE_COUNTER && CW < 2) begin : gen_bad_cw
        $error("pulse_event_synchronizer: CW must be at least 2");
    end

endmodule : pulse_event_synchronizer
`default_nettype wire
