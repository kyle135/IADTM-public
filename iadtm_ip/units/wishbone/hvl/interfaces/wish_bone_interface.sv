//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wish_bone_interface.sv
//  Module:      WishBone_if
//  Description:
//      One Wishbone B4 bus between a master and a slave, with the signals named from the
//      master's side, and a protocol checker on it. PIPELINED selects B4 pipelined mode
//      (STALL_I) or standard mode. Drive every signal; tie the optional ones a bus does
//      not use (ERR_I, RTY_I, STALL_I, LOCK_O and the tags) to 0.
//
//      A bench can connect a master and a slave through the master and slave modports,
//      or attach an instance beside an existing bus as a passive monitor: assign each of
//      its signals from the bus.
//
//      The checker's concurrent assertions are sampled at every rising CLK_I edge, and
//      all but the reset rule are disabled in a clock where RST_I is sampled high. RST_I
//      is synchronous, so the disable uses its sampled value: a plain disable iff reads
//      the current value, which a bench that changes RST_I at the edge has already
//      changed (Questa then checked a clock still in reset). A failure prints a [FAIL]
//      line (unless REPORT is 0) and is counted in n_fail[R_*] and n_viol. n_req
//      and n_rsp count the requests the slave took and the responses it gave, so a bench
//      can check that the checker saw its traffic.
//
//        R_RESET   RULE 3.20    CYC_O and STB_O are low from the clock after RST_I is
//                               sampled high until the clock after it is sampled low.
//        R_STB     RULE 3.25    STB_O is high only while CYC_O is.
//        R_TERM    RULE 3.45    At most one of ACK_I, ERR_I and RTY_I is high.
//        R_HOLD    3.1.3        A request stays on the bus, unchanged (ADR_O, WE_O, SEL_O,
//                               TGA_O, and DAT_O and TGD_O for a write), until the slave
//                               takes it: pipelined, in a clock with STALL_I low;
//                               standard, in a clock with a termination. In pipelined
//                               mode ERR_I or RTY_I ends the cycle, and the request may
//                               then be withdrawn.
//        R_RSP     RULE 3.35,   A termination comes only inside a cycle. Standard: only
//                  3.50,        while STB_O is high. Pipelined: only for a request in
//                  3.1.3.2      flight, or one the slave takes in the same clock.
//        R_CYC_END 3.1.3.2      Pipelined: CYC_O falls only once every request in flight
//                               has been answered, or after ERR_I or RTY_I ended the
//                               cycle and dropped the rest.
//        R_TGC     2.2.3        TGC_O, the cycle tag, is constant while CYC_O stays high.
//        R_KNOWN   RULE 3.60,   No X or Z on CYC_O; on STB_O and the terminations inside
//                  3.65         a cycle; on STALL_I with a strobe; on the request signals
//                               with STB_O; and on DAT_I and TGD_I with the ACK_I of a
//                               read. Verilator is two-state, so only a four-state
//                               simulator can fail it.
//
//      In standard mode a slave that holds ACK_I high, as PERMISSION 3.35 allows a
//      point-to-point slave without wait states, fails R_RSP whenever STB_O is low.
//      LOCK_O has no assertion: B4 constrains it only through the INTERCON's grant.
//---------------------------------------------------------------------------------------
`default_nettype none
interface WishBone_if
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D         = 32,           // Data bus width
    parameter integer A         = 32,           // Address bus width
    parameter integer B         = D/8,          // Byte-select width
    parameter integer TGA_W     = 3,            // Address tag width
    parameter integer TGC_W     = 3,            // Cycle tag width
    parameter integer TGD_W     = 1,            // Data tag width, each direction
    parameter integer PIPELINED = 1,            // 1: B4 pipelined (STALL_I); 0: standard
    parameter integer REPORT    = 1             // 0: count failures without printing them
)  (//------------------------------------------//---------------------------------------
    // Global signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire logic           clk_i,          // Clock (explicit net type: `default_nettype none)
    input  wire logic           rst_i           // Synchronous reset, active-high
);

    //-----------------------------------------------------------------------------------
    // Bus
    //-----------------------------------------------------------------------------------
    logic [A-1:0]       addr_o;                 // Address
    logic [D-1:0]       dat_o;                  // Write data
    logic [D-1:0]       dat_i;                  // Read data
    logic               we_o;                   // Write enable
    logic [B-1:0]       sel_o;                  // Byte select
    logic               stb_o;                  // Strobe
    logic               cyc_o;                  // Cycle
    /* verilator lint_off UNUSEDSIGNAL */       // no assertion reads LOCK_O
    logic               lock_o;                 // Lock
    /* verilator lint_on UNUSEDSIGNAL */
    logic [TGA_W-1:0]   tga_o;                  // Address tag, qualified by STB_O
    logic [TGC_W-1:0]   tgc_o;                  // Cycle tag, qualified by CYC_O
    logic [TGD_W-1:0]   tgd_o;                  // Write data tag
    logic [TGD_W-1:0]   tgd_i;                  // Read data tag
    logic               ack_i;                  // Acknowledge
    logic               err_i;                  // Error
    logic               rty_i;                  // Retry
    logic               stall_i;                // Stall (pipelined mode)

    modport master  (input  clk_i, rst_i, dat_i, tgd_i, ack_i, err_i, rty_i, stall_i,
                     output addr_o, dat_o, we_o, sel_o, stb_o, cyc_o, lock_o,
                            tga_o, tgc_o, tgd_o);
    modport slave   (input  clk_i, rst_i, addr_o, dat_o, we_o, sel_o, stb_o, cyc_o, lock_o,
                            tga_o, tgc_o, tgd_o,
                     output dat_i, tgd_i, ack_i, err_i, rty_i, stall_i);
    modport monitor (input  clk_i, rst_i, addr_o, dat_o, dat_i, we_o, sel_o, stb_o, cyc_o,
                            lock_o, tga_o, tgc_o, tgd_o, tgd_i, ack_i, err_i, rty_i,
                            stall_i);

    //-----------------------------------------------------------------------------------
    // Protocol checker: failure counts and reporting
    //-----------------------------------------------------------------------------------
    localparam integer R_RESET   = 0;
    localparam integer R_STB     = 1;
    localparam integer R_TERM    = 2;
    localparam integer R_HOLD    = 3;
    localparam integer R_RSP     = 4;
    localparam integer R_CYC_END = 5;
    localparam integer R_TGC     = 6;
    localparam integer R_KNOWN   = 7;
    localparam integer R_COUNT   = 8;

    int unsigned n_fail [R_COUNT];              // failures of each rule
    int unsigned n_viol;                        // failures of all rules
    int unsigned n_req;                         // requests the slave took
    int unsigned n_rsp;                         // terminations inside a cycle
    int unsigned n_out;                         // requests in flight (see TRACK)
    bit          rd_head;                       // the oldest of them is a read
    string       path;

    initial begin
        path    = $sformatf("%m");
        n_viol  = 0;
        n_req   = 0;
        n_rsp   = 0;
        n_out   = 0;
        rd_head = 1'b0;
        for (int i = 0; i < R_COUNT; i++) n_fail[i] = 0;
    end

    function automatic void fail(input int unsigned rule, input string msg);
        if (rule < R_COUNT) n_fail[rule] = n_fail[rule] + 1;
        n_viol = n_viol + 1;
        if (REPORT != 0) $display("[FAIL] %s %s @%t", path, msg, $realtime);
    endfunction

    final begin
        if (n_viol != 0 && REPORT != 0)
            $display("[FAIL] %s %0d Wishbone B4 protocol violations", path, n_viol);
    end

    //-----------------------------------------------------------------------------------
    // Requests in flight (pipelined mode), oldest first, 1 for a read. ERR_I and RTY_I
    // end the cycle and drop every request still in flight, as CYC_O falling does. The
    // tracker reads the bus as sampled before each edge and updates n_out and rd_head
    // after it, so an assertion at an edge sees the requests in flight before that edge.
    //-----------------------------------------------------------------------------------
    /* verilator lint_off UNDRIVEN */           // clocking-block inputs read as undriven
    clocking mon_cb @(posedge clk_i);
        default input #1step;
        input rst_i, cyc_o, stb_o, we_o, ack_i, err_i, rty_i, stall_i;
    endclocking
    /* verilator lint_on UNDRIVEN */

    bit          rd_q [$];

    always @(mon_cb) begin : TRACK
        bit term, stop, take;
        term = mon_cb.ack_i | mon_cb.err_i | mon_cb.rty_i;
        stop = mon_cb.err_i | mon_cb.rty_i;
        take = mon_cb.cyc_o & mon_cb.stb_o & ((PIPELINED != 0) ? !mon_cb.stall_i : term);
        if (!mon_cb.rst_i && mon_cb.cyc_o) begin
            if (term) n_rsp = n_rsp + 1;
            if (PIPELINED == 0) begin
                if (take) n_req = n_req + 1;
            end else begin
                // A request taken with ERR_I or RTY_I is only taken if nothing older is
                // in flight, so that the termination answers it.
                if (take && (!stop || rd_q.size() == 0)) begin
                    n_req = n_req + 1;
                    rd_q.push_back(!mon_cb.we_o);
                end
                if (term && rd_q.size() != 0) void'(rd_q.pop_front());
            end
        end
        if (PIPELINED == 0 || mon_cb.rst_i || !mon_cb.cyc_o || stop) rd_q.delete();
        n_out   <= rd_q.size();
        rd_head <= (rd_q.size() != 0) ? rd_q[0] : 1'b0;
    end : TRACK

    //-----------------------------------------------------------------------------------
    // Assertions
    //-----------------------------------------------------------------------------------
    wire term_i = ack_i | err_i | rty_i;
    wire take_i = cyc_o & stb_o & ((PIPELINED != 0) ? !stall_i : term_i);
    wire held_i = cyc_o & stb_o & ((PIPELINED != 0) ? stall_i & !(err_i | rty_i) : !term_i);
    wire rd_ack = ack_i & (((PIPELINED != 0) && n_out != 0) ? rd_head : !we_o);

    a_reset: assert property (@(posedge clk_i)
        rst_i |=> !cyc_o && !stb_o)
        else fail(R_RESET, "RULE 3.20: CYC_O or STB_O high in the clock after RST_I");

    a_stb: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        stb_o |-> cyc_o)
        else fail(R_STB, "RULE 3.25: STB_O high while CYC_O is low");

    a_term: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        $onehot0({ack_i, err_i, rty_i}))
        else fail(R_TERM, "RULE 3.45: more than one of ACK_I, ERR_I and RTY_I");

    a_hold: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        held_i |=> stb_o && $stable({addr_o, we_o, sel_o, tga_o}) &&
                   (!we_o || $stable({dat_o, tgd_o})))
        else fail(R_HOLD, (PIPELINED != 0) ?
                  "3.1.3: request withdrawn or changed while STALL_I was high" :
                  "3.1.3: request withdrawn or changed before its termination");

    a_rsp: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        term_i |-> cyc_o && ((PIPELINED != 0) ? (n_out != 0 || take_i) : stb_o))
        else fail(R_RSP, (PIPELINED != 0) ?
                  "3.1.3.2: termination with no request in flight" :
                  "RULE 3.35: termination without CYC_O and STB_O");

    a_cyc_end: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        (PIPELINED != 0) && $fell(cyc_o) |-> n_out == 0)
        else fail(R_CYC_END, $sformatf("3.1.3.2: CYC_O fell with %0d requests unanswered",
                                       n_out));

    a_tgc: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        cyc_o |=> !cyc_o || $stable(tgc_o))
        else fail(R_TGC, "2.2.3: TGC_O changed inside a cycle");

    a_known_ctl: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        !$isunknown(cyc_o) &&
        (!cyc_o || !$isunknown({stb_o, ack_i, err_i, rty_i, tgc_o})) &&
        (PIPELINED == 0 || !(cyc_o && stb_o) || !$isunknown(stall_i)))
        else fail(R_KNOWN, "X or Z on CYC_O, STB_O, a termination, STALL_I or TGC_O");

    a_known_req: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        cyc_o && stb_o |-> !$isunknown({addr_o, we_o, sel_o, tga_o}) &&
                           (!we_o || !$isunknown({dat_o, tgd_o})))
        else fail(R_KNOWN, "RULE 3.60: X or Z on a request signal with STB_O");

    a_known_dat: assert property (@(posedge clk_i) disable iff ($sampled(rst_i))
        rd_ack |-> !$isunknown({dat_i, tgd_i}))
        else fail(R_KNOWN, "RULE 3.65: X or Z on DAT_I or TGD_I with the ACK_I of a read");

endinterface : WishBone_if
`default_nettype wire
