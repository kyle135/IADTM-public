//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      Wishbone
// Unit Name:    wishbone_generic_master
// Description:  Wishbone B4 pipelined master bridged from an AXI4-Lite slave
//               request interface. AW/W and AR requests are queued in a
//               REQ_DEPTH-entry request FIFO; up to MAX_OUTSTANDING Wishbone
//               requests are kept in flight (pipelined mode) and their
//               responses are returned in order on B and R. `rty_i` re-issues
//               the request, at most MAX_RETRIES times when that parameter is
//               non-zero; `err_i` (or an exhausted retry budget) maps to AXI
//               `SLVERR`.
//
//               Defaults (REQ_DEPTH=1, MAX_OUTSTANDING=1, MAX_RETRIES=0) keep
//               the original single-outstanding, unlimited-retry behavior.
//
//               Wishbone cycle rules: `err_i` and `rty_i` terminate the cycle,
//               so CYC_O drops for one clock and every request behind the
//               failed one is re-issued afterwards. The slave must not respond
//               to those younger requests.
//-----------------------------------------------------------------------------
`default_nettype none
module wishbone_generic_master
#(  //----------------------------------------//------------------------------
    // Parameter(s)                           // Description(s)
    //----------------------------------------//------------------------------
    parameter integer D = 32,                 // Data bus width (8/16/32/64)
    parameter integer A = 32,                 // Address bus width
    parameter integer B = D/8,                // Byte-select width
    parameter integer REQ_DEPTH       = 1,    // Request FIFO entries (and B/R response entries)
    parameter integer MAX_OUTSTANDING = 1,    // Requests in flight on Wishbone (clamped to REQ_DEPTH)
    parameter integer MAX_RETRIES     = 0     // Re-issues after rty_i before SLVERR (0 = unlimited)
)  (//---------------------------------------//------------------------------
    // Global Signals                         //
    //----------------------------------------//------------------------------
    input  wire           clk_i,
    input  wire           rst_i,              // Synchronous, active-high

    //----------------------------------------------
    // AXI4-Lite slave (request interface)
    //----------------------------------------------
    // Write address channel
    input  wire           s_axi_awvalid,
    output wire           s_axi_awready,
    input  wire [A-1:0]   s_axi_awaddr,
    input  wire [2:0]     s_axi_awprot,
    // Write data channel
    input  wire           s_axi_wvalid,
    output wire           s_axi_wready,
    input  wire [D-1:0]   s_axi_wdata,
    input  wire [B-1:0]   s_axi_wstrb,
    // Write response channel
    output wire           s_axi_bvalid,
    input  wire           s_axi_bready,
    output wire [1:0]     s_axi_bresp,
    // Read address channel
    input  wire           s_axi_arvalid,
    output wire           s_axi_arready,
    input  wire [A-1:0]   s_axi_araddr,
    input  wire [2:0]     s_axi_arprot,
    // Read data channel
    output wire           s_axi_rvalid,
    input  wire           s_axi_rready,
    output wire [D-1:0]   s_axi_rdata,
    output wire [1:0]     s_axi_rresp,

    //----------------------------------------------
    // Wishbone B4 pipelined master
    //----------------------------------------------
    output wire [A-1:0]   addr_o,
    output wire [D-1:0]   dat_o,
    input  wire [D-1:0]   dat_i,
    output wire           we_o,
    output wire [B-1:0]   sel_o,
    output wire           stb_o,
    output wire           cyc_o,
    output wire           lock_o,
    output wire [2:0]     tga_o,              // address tag (tied 0)
    output wire [2:0]     tgc_o,              // cycle tag   (tied 0)
    input  wire           ack_i,
    input  wire           err_i,
    input  wire           rty_i,
    input  wire           stall_i
);

    //-------------------------------------------------------------------------
    // AXI-Lite response codes
    //-------------------------------------------------------------------------
    localparam logic [1:0] AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0] AXI_RESP_SLVERR = 2'b10;

    //-------------------------------------------------------------------------
    // Derived sizes
    //-------------------------------------------------------------------------
    localparam integer OUT_LIM = (MAX_OUTSTANDING < 1)         ? 1 :
                                 (MAX_OUTSTANDING > REQ_DEPTH) ? REQ_DEPTH : MAX_OUTSTANDING;
    localparam integer IW      = (REQ_DEPTH > 1)  ? $clog2(REQ_DEPTH)    : 1;  // FIFO index width
    localparam integer CW      = $clog2(REQ_DEPTH + 1);                        // 0..REQ_DEPTH counts
    localparam integer RW      = (MAX_RETRIES > 0) ? $clog2(MAX_RETRIES + 1) : 1; // retry counter width

    initial begin
        if (REQ_DEPTH < 1)   $error("%m: REQ_DEPTH must be at least 1");
        if (MAX_RETRIES < 0) $error("%m: MAX_RETRIES must not be negative");
    end

    function automatic logic [IW-1:0] f_inc(input logic [IW-1:0] p);
        f_inc = (p == IW'(REQ_DEPTH - 1)) ? '0 : (p + 1'b1);
    endfunction

    //-------------------------------------------------------------------------
    // State
    //-------------------------------------------------------------------------
    // AXI capture (one holding register per request channel)
    logic             aw_v_r, w_v_r, ar_v_r;
    logic [A-1:0]     aw_addr_r, ar_addr_r;
    logic [D-1:0]     w_data_r;
    logic [B-1:0]     w_strb_r;

    // Request FIFO: an entry lives from AXI acceptance until its Wishbone response
    logic             q_we    [0:REQ_DEPTH-1];
    logic [A-1:0]     q_addr  [0:REQ_DEPTH-1];
    logic [D-1:0]     q_wdata [0:REQ_DEPTH-1];
    logic [B-1:0]     q_wstrb [0:REQ_DEPTH-1];
    logic [IW-1:0]    wr_ptr;       // next free entry
    logic [IW-1:0]    hd_ptr;       // oldest unanswered entry
    logic [IW-1:0]    is_ptr;       // next entry to present on Wishbone
    logic [CW-1:0]    q_cnt;        // entries held
    logic [CW-1:0]    if_cnt;       // entries issued and unanswered
    logic             flush_r;      // CYC_O low for one clock after err_i / rty_i
    logic [RW-1:0]    retry_cnt_r;  // retries already spent on the oldest entry
    logic [CW-1:0]    n_wr_out;     // write entries queued or waiting for B
    logic [CW-1:0]    n_rd_out;     // read entries queued or waiting for R

    // Response FIFOs
    logic [1:0]       b_q      [0:REQ_DEPTH-1];
    logic [1:0]       r_resp_q [0:REQ_DEPTH-1];
    logic [D-1:0]     r_data_q [0:REQ_DEPTH-1];
    logic [IW-1:0]    b_wr, b_rd, r_wr, r_rd;
    logic [CW-1:0]    b_cnt, r_cnt;

    //-------------------------------------------------------------------------
    // AXI request intake
    //-------------------------------------------------------------------------
    // Credits keep every queued request guaranteed a response slot.
    wire q_room = (q_cnt != CW'(REQ_DEPTH));
    wire wr_ok  = aw_v_r & w_v_r & q_room & (n_wr_out != CW'(REQ_DEPTH));
    wire rd_ok  = ar_v_r & q_room & (n_rd_out != CW'(REQ_DEPTH)) & ~wr_ok; // writes win a tie
    wire push   = wr_ok | rd_ok;

    assign s_axi_awready = ~aw_v_r | wr_ok;
    assign s_axi_wready  = ~w_v_r  | wr_ok;
    assign s_axi_arready = ~ar_v_r | rd_ok;

    wire aw_take = s_axi_awvalid & s_axi_awready;
    wire w_take  = s_axi_wvalid  & s_axi_wready;
    wire ar_take = s_axi_arvalid & s_axi_arready;

    always_ff @(posedge clk_i) begin : AXI_CAPTURE
        if (rst_i) begin
            aw_v_r <= 1'b0;
            w_v_r  <= 1'b0;
            ar_v_r <= 1'b0;
        end else begin
            if (aw_take) begin
                aw_v_r    <= 1'b1;
                aw_addr_r <= s_axi_awaddr;
            end else if (wr_ok) begin
                aw_v_r    <= 1'b0;
            end
            if (w_take) begin
                w_v_r     <= 1'b1;
                w_data_r  <= s_axi_wdata;
                w_strb_r  <= s_axi_wstrb;
            end else if (wr_ok) begin
                w_v_r     <= 1'b0;
            end
            if (ar_take) begin
                ar_v_r    <= 1'b1;
                ar_addr_r <= s_axi_araddr;
            end else if (rd_ok) begin
                ar_v_r    <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk_i) begin : REQ_STORE
        if (push) begin
            q_we[wr_ptr]    <= wr_ok;
            q_addr[wr_ptr]  <= wr_ok ? aw_addr_r : ar_addr_r;
            q_wdata[wr_ptr] <= wr_ok ? w_data_r  : '0;
            q_wstrb[wr_ptr] <= wr_ok ? w_strb_r  : '0;
        end
    end

    //-------------------------------------------------------------------------
    // Wishbone issue
    //-------------------------------------------------------------------------
    wire iss_avail = (q_cnt != if_cnt);                         // queued but not yet issued
    assign stb_o   = ~flush_r & iss_avail & (if_cnt != CW'(OUT_LIM));
    assign cyc_o   = ~flush_r & ((if_cnt != CW'(0)) | stb_o);

    assign addr_o  = iss_avail ? q_addr[is_ptr]  : '0;
    assign dat_o   = iss_avail ? q_wdata[is_ptr] : '0;
    assign we_o    = iss_avail & q_we[is_ptr];
    // For reads, byte-strobe defaults to all-ones (full-width read).
    assign sel_o   = ~iss_avail ? '0 : (q_we[is_ptr] ? q_wstrb[is_ptr] : {B{1'b1}});
    assign lock_o  = 1'b0;
    assign tga_o   = 3'b000;
    assign tgc_o   = 3'b000;

    //-------------------------------------------------------------------------
    // Wishbone response handling. Responses arrive in order for the oldest
    // unanswered entry; a response in the clock a request is accepted answers
    // that request (combinational slave).
    //-------------------------------------------------------------------------
    wire accept   = stb_o & ~stall_i;
    wire wb_resp  = ack_i | err_i | rty_i;
    wire resp_hit = wb_resp & ((if_cnt != CW'(0)) | accept);
    wire r_err    = resp_hit & err_i;
    wire r_rty    = resp_hit & rty_i & ~err_i;
    wire r_ack    = resp_hit & ack_i & ~err_i & ~rty_i;
    wire giveup   = (MAX_RETRIES != 0) & r_rty & (retry_cnt_r == RW'(MAX_RETRIES));
    wire retry    = r_rty & ~giveup;
    wire resolve  = r_ack | r_err | giveup;                      // oldest entry answered
    wire flush_ev = r_err | r_rty;                               // cycle terminated by the slave
    wire [1:0] resolve_resp = (r_err | giveup) ? AXI_RESP_SLVERR : AXI_RESP_OKAY;

    wire head_we = q_we[hd_ptr];
    wire b_push  = resolve & head_we;
    wire r_push  = resolve & ~head_we;
    wire b_pop   = s_axi_bvalid & s_axi_bready;
    wire r_pop   = s_axi_rvalid & s_axi_rready;

    always_ff @(posedge clk_i) begin : REQ_CTRL
        if (rst_i) begin
            wr_ptr      <= '0;
            hd_ptr      <= '0;
            is_ptr      <= '0;
            q_cnt       <= '0;
            if_cnt      <= '0;
            flush_r     <= 1'b0;
            retry_cnt_r <= '0;
            n_wr_out    <= '0;
            n_rd_out    <= '0;
        end else begin
            if (push)    wr_ptr <= f_inc(wr_ptr);
            if (resolve) hd_ptr <= f_inc(hd_ptr);
            q_cnt    <= q_cnt + CW'(push) - CW'(resolve);
            flush_r  <= flush_ev;
            if (flush_ev) begin
                // Younger requests in flight are abandoned and re-issued after the idle clock.
                if_cnt <= '0;
                is_ptr <= resolve ? f_inc(hd_ptr) : hd_ptr;
            end else begin
                if_cnt <= if_cnt + CW'(accept) - CW'(resolve);
                if (accept) is_ptr <= f_inc(is_ptr);
            end
            if (resolve)
                retry_cnt_r <= '0;
            else if (retry && (MAX_RETRIES != 0))
                retry_cnt_r <= retry_cnt_r + 1'b1;
            n_wr_out <= n_wr_out + CW'(wr_ok) - CW'(b_pop);
            n_rd_out <= n_rd_out + CW'(rd_ok) - CW'(r_pop);
        end
    end

    //-------------------------------------------------------------------------
    // AXI B / R response FIFOs
    //-------------------------------------------------------------------------
    always_ff @(posedge clk_i) begin : RSP_FIFO
        if (rst_i) begin
            b_wr  <= '0;
            b_rd  <= '0;
            b_cnt <= '0;
            r_wr  <= '0;
            r_rd  <= '0;
            r_cnt <= '0;
        end else begin
            if (b_push) begin
                b_q[b_wr] <= resolve_resp;
                b_wr      <= f_inc(b_wr);
            end
            if (b_pop) b_rd <= f_inc(b_rd);
            b_cnt <= b_cnt + CW'(b_push) - CW'(b_pop);
            if (r_push) begin
                r_resp_q[r_wr] <= resolve_resp;
                r_data_q[r_wr] <= dat_i;
                r_wr           <= f_inc(r_wr);
            end
            if (r_pop) r_rd <= f_inc(r_rd);
            r_cnt <= r_cnt + CW'(r_push) - CW'(r_pop);
        end
    end

    assign s_axi_bvalid = (b_cnt != CW'(0));
    assign s_axi_bresp  = s_axi_bvalid ? b_q[b_rd] : AXI_RESP_OKAY;
    assign s_axi_rvalid = (r_cnt != CW'(0));
    assign s_axi_rdata  = s_axi_rvalid ? r_data_q[r_rd] : '0;
    assign s_axi_rresp  = s_axi_rvalid ? r_resp_q[r_rd] : AXI_RESP_OKAY;

endmodule : wishbone_generic_master
`default_nettype wire

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2018-XX-XX  (pre-vc) KDG  Initial 44-line port-list-only stub.
//   v2.0  2026-05-14  25bc523  KDG  Full Wishbone B4 pipelined master
//                                   implementation. Adds AXI4-Lite slave
//                                   request interface (AW/W/B/AR/R), 4-state
//                                   FSM (IDLE/REQ/WAIT/RSP), auto-retry on
//                                   `rty_i`, `err_i` -> AXI `SLVERR`. Fixes
//                                   pre-existing `tagc_o` direction bug
//                                   (renamed to `tgc_o`, output), splits
//                                   address-width from data-width via new
//                                   parameter `A`.
//   v3.0  2026-10-09  (pending) KDG Request FIFO and multi-outstanding
//                                   pipelined mode (REQ_DEPTH,
//                                   MAX_OUTSTANDING); bounded retry policy
//                                   (MAX_RETRIES). Defaults keep v2.0
//                                   behavior.
//-----------------------------------------------------------------------------
