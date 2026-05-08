`timescale 1ns / 1ps
//============================================================================
// Module: pcie_bar0_loopback  (Xilinx XCK70T)
// Description: PCIe BAR0 scratchpad loopback — board integration item 6.8
//
// Sits between the pcie_7x_0 AXI-Stream RX/TX interface and ddr_arb Port 2.
// Intercepts MRd32 / MWr32 TLPs whose DW2 byte-address falls inside the BAR0
// window and handles them locally with a 256×32-bit on-chip scratchpad (1 KB).
// All other TLPs are buffered then replayed verbatim to ddr_arb.
//
// TLP format assumed: 3DW, single-DWORD payload, 64-bit AXI-Stream (2 beats):
//   Beat 0  tdata[63:56] = fmt/type  (8'h00 = MRd32, 8'h40 = MWr32)
//           tdata[31:16] = requester ID
//           tdata[15:8]  = tag
//   Beat 1  tdata[63:32] = DW2 = byte address (lower 2 bits always 0)
//           tdata[31:0]  = DW3 = write data (MWr32 only)
//
// BAR0 detection: addr[31:BAR0_BITS] == BAR0_BASE[31:BAR0_BITS]
//   Default: BAR0_BASE = 32'hFE00_0000, BAR0_BITS = 12 (4 KB window)
//   Scratchpad index  : addr[9:2] — 256 DWORDs, 1 KB
//   Upper BAR0 region : addr[11:10] != 0 aliases into the same 256 entries
//
// CplD format (identical to ddr_arb Port 2):
//   Beat 0  tdata[63:32] = 32'h4A00_0001  (fmt=100, type=01010, length=1)
//           tdata[31:0]  = 32'h0000_0004  (CplrID=0, status=SC, ByteCnt=4)
//   Beat 1  tdata[63:32] = {req_id[15:0], tag[7:0], 1'b0, lower_addr[6:0]}
//           tdata[31:0]  = read data
//
// TX arbitration: loopback CplD has priority over ddr_arb TX.
//   ddr_tx_tready is deasserted while a loopback CplD is in flight.
//
// All logic runs in pcie_user_clk domain.
//============================================================================

module pcie_bar0_loopback #(
    parameter [31:0] BAR0_BASE = 32'hFE00_0000,   // BAR0 base (BAR0_BITS-aligned)
    parameter        BAR0_BITS = 12                // BAR0 window = 2^BAR0_BITS bytes
) (
    input  wire        clk,            // pcie_user_clk
    input  wire        rstn,           // pcie_rstn (active-low synchronous reset)

    // ------- From PCIe IP RX (s_axis_rx_*) ------------------------------------
    input  wire [63:0] rx_tdata,
    input  wire [ 7:0] rx_tkeep,
    input  wire        rx_tvalid,
    output wire        rx_tready,
    input  wire        rx_tlast,

    // ------- To PCIe IP TX (m_axis_tx_*) --------------------------------------
    output wire [63:0] tx_tdata,
    output wire [ 7:0] tx_tkeep,
    output wire        tx_tvalid,
    input  wire        tx_tready,
    output wire        tx_tlast,

    // ------- To ddr_arb Port 2 RX (non-BAR0 TLP pass-through) ----------------
    output wire [63:0] fwd_tdata,
    output wire [ 7:0] fwd_tkeep,
    output wire        fwd_tvalid,
    input  wire        fwd_tready,
    output wire        fwd_tlast,

    // ------- From ddr_arb Port 2 TX (DDR read completions) -------------------
    input  wire [63:0] ddr_tx_tdata,
    input  wire [ 7:0] ddr_tx_tkeep,
    input  wire        ddr_tx_tvalid,
    output wire        ddr_tx_tready,
    input  wire        ddr_tx_tlast
);

    //==========================================================================
    // State encoding
    //==========================================================================
    localparam [2:0] S_IDLE    = 3'd0; // idle — rx_tready asserted; accept beat 0
    localparam [2:0] S_BEAT1   = 3'd1; // beat 0 buffered; accept beat 1 (decode addr)
    localparam [2:0] S_SCRATCH = 3'd2; // 1-cycle scratchpad read latency for MRd32
    localparam [2:0] S_CPL0    = 3'd3; // driving CplD beat 0 to PCIe IP TX
    localparam [2:0] S_CPL1    = 3'd4; // driving CplD beat 1 to PCIe IP TX
    localparam [2:0] S_FWD0    = 3'd5; // replaying buffered beat 0 to ddr_arb
    localparam [2:0] S_FWD1    = 3'd6; // replaying buffered beat 1 to ddr_arb (tlast)

    //==========================================================================
    // Registers
    //==========================================================================

    // TLP beat buffers
    reg [63:0] r_b0_data;           // beat 0 data
    reg [ 7:0] r_b0_keep;           // beat 0 keep
    reg [63:0] r_b1_data;           // beat 1 data
    reg [ 7:0] r_b1_keep;           // beat 1 keep

    // Decoded TLP header fields (latched from beat 0)
    reg [ 7:0] r_fmt_type;          // DW0[31:24] — format/type byte
    reg [15:0] r_req_id;            // DW1[31:16] — requester ID
    reg [ 7:0] r_tag;               // DW1[15:8]  — tag

    // Decoded address (latched from beat 1)
    reg [31:0] r_addr;              // DW2[31:0]  — byte address

    // Scratchpad read result (registered, 1-cycle latency)
    reg [31:0] r_rd_data;

    // CplD TX output registers
    reg [63:0] r_tx_tdata;
    reg [ 7:0] r_tx_tkeep;
    reg        r_tx_tvalid;
    reg        r_tx_tlast;

    // FSM state
    reg [ 2:0] state;

    // 256 × 32-bit on-chip scratchpad (infers RAMB18 on Kintex-7)
    (* ram_style = "block" *)
    reg [31:0] r_scratch [0:255];

    //==========================================================================
    // Combinational decode
    //==========================================================================

    // BAR0 hit: upper address bits of beat-1 match BAR0_BASE
    wire [31:0] w_b1_addr  = rx_tdata[63:32];
    wire        w_bar0_hit = (w_b1_addr[31:BAR0_BITS] == BAR0_BASE[31:BAR0_BITS]);

    // Loopback TX is active when driving our own CplD beats
    wire w_lb_tx_active = (state == S_CPL0) || (state == S_CPL1);

    //==========================================================================
    // Sequential Logic — FSM + scratchpad
    //==========================================================================

    always @(posedge clk) begin
        if (!rstn) begin
            state        <= S_IDLE;
            r_b0_data    <= 64'd0;
            r_b0_keep    <= 8'd0;
            r_b1_data    <= 64'd0;
            r_b1_keep    <= 8'd0;
            r_fmt_type   <= 8'd0;
            r_req_id     <= 16'd0;
            r_tag        <= 8'd0;
            r_addr       <= 32'd0;
            r_rd_data    <= 32'd0;
            r_tx_tdata   <= 64'd0;
            r_tx_tkeep   <= 8'd0;
            r_tx_tvalid  <= 1'b0;
            r_tx_tlast   <= 1'b0;
        end else begin
            case (state)

                //--------------------------------------------------------------
                // S_IDLE — capture beat 0 from the PCIe IP RX stream
                //--------------------------------------------------------------
                S_IDLE: begin
                    r_tx_tvalid <= 1'b0;
                    r_tx_tlast  <= 1'b0;
                    if (rx_tvalid) begin
                        r_b0_data  <= rx_tdata;
                        r_b0_keep  <= rx_tkeep;
                        r_fmt_type <= rx_tdata[63:56];   // DW0[31:24]
                        r_req_id   <= rx_tdata[31:16];   // DW1[31:16]
                        r_tag      <= rx_tdata[15:8];    // DW1[15:8]
                        state      <= S_BEAT1;
                    end
                end

                //--------------------------------------------------------------
                // S_BEAT1 — capture beat 1; decode address and route
                //--------------------------------------------------------------
                S_BEAT1: begin
                    if (rx_tvalid) begin
                        r_b1_data <= rx_tdata;
                        r_b1_keep <= rx_tkeep;
                        r_addr    <= rx_tdata[63:32];    // DW2 — byte address

                        if (w_bar0_hit && (r_fmt_type == 8'h40)) begin
                            // BAR0 MWr32 — write scratchpad; no completion (posted)
                            // Index: addr[9:2] = tdata[63:32][9:2] = tdata[41:34]
                            r_scratch[rx_tdata[41:34]] <= rx_tdata[31:0];
                            state <= S_IDLE;

                        end else if (w_bar0_hit && (r_fmt_type == 8'h00)) begin
                            // BAR0 MRd32 — initiate 1-cycle scratchpad read
                            r_rd_data <= r_scratch[rx_tdata[41:34]];
                            state     <= S_SCRATCH;

                        end else begin
                            // Non-BAR0 TLP (or unsupported type) — forward to ddr_arb
                            state <= S_FWD0;
                        end
                    end
                end

                //--------------------------------------------------------------
                // S_SCRATCH — read data stable; pre-load CplD beat 0
                //--------------------------------------------------------------
                S_SCRATCH: begin
                    // r_rd_data is valid this cycle (latched from S_BEAT1)
                    r_tx_tdata  <= {32'h4A00_0001, 32'h0000_0004};
                    r_tx_tkeep  <= 8'hFF;
                    r_tx_tlast  <= 1'b0;
                    r_tx_tvalid <= 1'b1;
                    state       <= S_CPL0;
                end

                //--------------------------------------------------------------
                // S_CPL0 — drive CplD beat 0 (DW0+DW1) to PCIe IP TX
                //--------------------------------------------------------------
                S_CPL0: begin
                    if (tx_tready) begin
                        // Beat 0 accepted; load beat 1 (DW2+DW3)
                        r_tx_tdata <= {
                            r_req_id,           // [63:48] Requester ID
                            r_tag,              // [47:40] Tag
                            1'b0,               // [39]
                            r_addr[6:0],        // [38:32] Lower address
                            r_rd_data           // [31:0]  Completion data
                        };
                        r_tx_tkeep <= 8'hFF;
                        r_tx_tlast <= 1'b1;
                        state      <= S_CPL1;
                    end
                end

                //--------------------------------------------------------------
                // S_CPL1 — drive CplD beat 1 (DW2+DW3) to PCIe IP TX
                //--------------------------------------------------------------
                S_CPL1: begin
                    if (tx_tready) begin
                        r_tx_tvalid <= 1'b0;
                        r_tx_tlast  <= 1'b0;
                        state       <= S_IDLE;
                    end
                end

                //--------------------------------------------------------------
                // S_FWD0 — replay buffered beat 0 to ddr_arb; wait fwd_tready
                //--------------------------------------------------------------
                S_FWD0: begin
                    if (fwd_tready)
                        state <= S_FWD1;
                end

                //--------------------------------------------------------------
                // S_FWD1 — replay buffered beat 1 (tlast) to ddr_arb
                //--------------------------------------------------------------
                S_FWD1: begin
                    if (fwd_tready)
                        state <= S_IDLE;
                end

                //--------------------------------------------------------------
                default: state <= S_IDLE;
            endcase
        end
    end

    //==========================================================================
    // RX ready — only accept new beats in IDLE (beat 0) and BEAT1 (beat 1)
    //==========================================================================
    assign rx_tready = (state == S_IDLE) || (state == S_BEAT1);

    //==========================================================================
    // TX output mux — loopback CplD preempts ddr_arb TX
    //==========================================================================
    assign tx_tdata      = w_lb_tx_active ? r_tx_tdata  : ddr_tx_tdata;
    assign tx_tkeep      = w_lb_tx_active ? r_tx_tkeep  : ddr_tx_tkeep;
    assign tx_tvalid     = w_lb_tx_active ? r_tx_tvalid : ddr_tx_tvalid;
    assign tx_tlast      = w_lb_tx_active ? r_tx_tlast  : ddr_tx_tlast;
    assign ddr_tx_tready = w_lb_tx_active ? 1'b0        : tx_tready;

    //==========================================================================
    // Forward port — drive buffered beats to ddr_arb in S_FWD0 / S_FWD1
    //==========================================================================
    assign fwd_tdata  = (state == S_FWD0) ? r_b0_data : r_b1_data;
    assign fwd_tkeep  = (state == S_FWD0) ? r_b0_keep : r_b1_keep;
    assign fwd_tvalid = (state == S_FWD0) || (state == S_FWD1);
    assign fwd_tlast  = (state == S_FWD1);   // tlast only on beat 1

endmodule
