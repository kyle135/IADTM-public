//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      Wishbone
// Unit Name:    wishbone_generic_master
// Description:  Wishbone B4 pipelined master bridged from an AXI4-Lite slave
//               request interface. Accepts AW/W/B for writes and AR/R for
//               reads on the AXI side; drives single-outstanding pipelined
//               cycles on the Wishbone side. Auto-retries on `rty_i`; maps
//               `err_i` to AXI `SLVERR`.
//-----------------------------------------------------------------------------
`default_nettype none
module wishbone_generic_master
#(  //----------------------------------------//------------------------------
    // Parameter(s)                           // Description(s)
    //----------------------------------------//------------------------------
    parameter integer D = 32,                 // Data bus width (8/16/32/64)
    parameter integer A = 32,                 // Address bus width
    parameter integer B = D/8                 // Byte-select width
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
    // FSM
    //-------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_IDLE,   // Waiting for AW+W (write) or AR (read)
        S_REQ,    // Driving cyc_o=1, stb_o=1; waits for !stall_i
        S_WAIT,   // cyc_o=1, stb_o=0; waits for ack_i/err_i/rty_i
        S_RSP     // Driving AXI B or R response back to requester
    } state_t;

    state_t                   state_r,    state_n;
    logic                     is_write_r, is_write_n;
    logic [A-1:0]             addr_r,     addr_n;
    logic [D-1:0]             wdata_r,    wdata_n;
    logic [B-1:0]             wstrb_r,    wstrb_n;
    logic [D-1:0]             rdata_r,    rdata_n;
    logic [1:0]               resp_r,     resp_n;
    // Capture flags for AXI write channel (AW and W may arrive out of order)
    logic                     aw_seen_r,  aw_seen_n;
    logic                     w_seen_r,   w_seen_n;

    //-------------------------------------------------------------------------
    // Sequential state
    //-------------------------------------------------------------------------
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            state_r    <= S_IDLE;
            is_write_r <= 1'b0;
            addr_r     <= '0;
            wdata_r    <= '0;
            wstrb_r    <= '0;
            rdata_r    <= '0;
            resp_r     <= AXI_RESP_OKAY;
            aw_seen_r  <= 1'b0;
            w_seen_r   <= 1'b0;
        end else begin
            state_r    <= state_n;
            is_write_r <= is_write_n;
            addr_r     <= addr_n;
            wdata_r    <= wdata_n;
            wstrb_r    <= wstrb_n;
            rdata_r    <= rdata_n;
            resp_r     <= resp_n;
            aw_seen_r  <= aw_seen_n;
            w_seen_r   <= w_seen_n;
        end
    end

    //-------------------------------------------------------------------------
    // Combinational next-state and output logic
    //-------------------------------------------------------------------------
    // AXI handshake helpers (combinational view of the latched flags)
    wire aw_taken   = s_axi_awvalid & s_axi_awready;
    wire w_taken    = s_axi_wvalid  & s_axi_wready;
    wire aw_present = aw_seen_r | aw_taken;
    wire w_present  = w_seen_r  | w_taken;
    wire ar_taken   = s_axi_arvalid & s_axi_arready;
    wire wb_accept  = stb_o & ~stall_i;        // Slave consumed our STB
    wire wb_resp    = ack_i | err_i | rty_i;

    always_comb begin
        // Defaults: hold state
        state_n    = state_r;
        is_write_n = is_write_r;
        addr_n     = addr_r;
        wdata_n    = wdata_r;
        wstrb_n    = wstrb_r;
        rdata_n    = rdata_r;
        resp_n     = resp_r;
        aw_seen_n  = aw_seen_r;
        w_seen_n   = w_seen_r;

        case (state_r)
            //-----------------------------------------------------------------
            S_IDLE: begin
                // Capture AW / W as they arrive (independent ready pulses)
                if (aw_taken) begin
                    addr_n    = s_axi_awaddr;
                    aw_seen_n = 1'b1;
                end
                if (w_taken) begin
                    wdata_n   = s_axi_wdata;
                    wstrb_n   = s_axi_wstrb;
                    w_seen_n  = 1'b1;
                end

                // Writes get priority when both AW+W are present
                if (aw_present & w_present) begin
                    is_write_n = 1'b1;
                    addr_n     = aw_taken ? s_axi_awaddr : addr_r;
                    wdata_n    = w_taken  ? s_axi_wdata  : wdata_r;
                    wstrb_n    = w_taken  ? s_axi_wstrb  : wstrb_r;
                    aw_seen_n  = 1'b0;
                    w_seen_n   = 1'b0;
                    state_n    = S_REQ;
                end else if (ar_taken) begin
                    is_write_n = 1'b0;
                    addr_n     = s_axi_araddr;
                    state_n    = S_REQ;
                end
            end

            //-----------------------------------------------------------------
            S_REQ: begin
                // stb_o=1 and cyc_o=1 driven below. Wait for !stall_i.
                if (wb_accept) begin
                    // Transaction accepted by slave.
                    if (wb_resp) begin
                        // Zero-latency response — handle here.
                        if (rty_i) begin
                            state_n = S_REQ;            // Retry the cycle
                        end else begin
                            if (~is_write_r) rdata_n = dat_i;
                            resp_n  = err_i ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
                            state_n = S_RSP;
                        end
                    end else begin
                        state_n = S_WAIT;
                    end
                end
            end

            //-----------------------------------------------------------------
            S_WAIT: begin
                if (wb_resp) begin
                    if (rty_i) begin
                        state_n = S_REQ;                // Auto-retry
                    end else begin
                        if (~is_write_r) rdata_n = dat_i;
                        resp_n  = err_i ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
                        state_n = S_RSP;
                    end
                end
            end

            //-----------------------------------------------------------------
            S_RSP: begin
                // Hold B or R valid until the requester accepts it.
                if (( is_write_r & s_axi_bvalid & s_axi_bready) |
                    (~is_write_r & s_axi_rvalid & s_axi_rready)) begin
                    state_n = S_IDLE;
                end
            end

            default: state_n = S_IDLE;
        endcase
    end

    //-------------------------------------------------------------------------
    // AXI-Lite slave outputs
    //-------------------------------------------------------------------------
    // Accept AW/W independently while idle and not yet captured.
    assign s_axi_awready = (state_r == S_IDLE) & ~aw_seen_r;
    assign s_axi_wready  = (state_r == S_IDLE) & ~w_seen_r;
    assign s_axi_arready = (state_r == S_IDLE) & ~(aw_present & w_present);

    assign s_axi_bvalid  = (state_r == S_RSP) &  is_write_r;
    assign s_axi_bresp   = resp_r;
    assign s_axi_rvalid  = (state_r == S_RSP) & ~is_write_r;
    assign s_axi_rdata   = rdata_r;
    assign s_axi_rresp   = resp_r;

    //-------------------------------------------------------------------------
    // Wishbone B4 master outputs
    //-------------------------------------------------------------------------
    assign cyc_o  = (state_r == S_REQ) | (state_r == S_WAIT);
    assign stb_o  = (state_r == S_REQ);
    assign we_o   = is_write_r;
    assign addr_o = addr_r;
    assign dat_o  = wdata_r;
    // For reads, byte-strobe defaults to all-ones (full-width read).
    assign sel_o  = is_write_r ? wstrb_r : {B{1'b1}};
    assign lock_o = 1'b0;
    assign tga_o  = 3'b000;
    assign tgc_o  = 3'b000;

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
//-----------------------------------------------------------------------------
