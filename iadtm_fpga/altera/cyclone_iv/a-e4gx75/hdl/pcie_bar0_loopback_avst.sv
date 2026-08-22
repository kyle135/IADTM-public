`timescale 1ns / 1ps
//============================================================================
// Module: pcie_bar0_loopback_avst  (Altera Cyclone IV EP4CGX75)
// Description: PCIe BAR0 scratchpad loopback — Avalon-ST TLP interface
//              Board integration checklist item 6.8 (Altera)
//
// Functional contract identical to pcie_bar0_loopback (Xilinx AXI-S version).
// Intercepts MRd32 / MWr32 TLPs whose DW2 byte-address falls inside the BAR0
// window and handles them locally with a 256×32-bit on-chip scratchpad (1 KB).
// All other TLPs are buffered then replayed verbatim to ddr_arb Port 2.
//
// Altera PCIe Hard IP Avalon-ST TLP framing (64-bit bus, SOP/EOP markers):
//   Beat 0 (sop=1): data[63:32]=DW0, data[31:0]=DW1
//     DW0[31:24] = {fmt[2:0], type[4:0]}  (8'h00=MRd32, 8'h40=MWr32)
//     DW1[31:16] = Requester ID
//     DW1[15:8]  = Tag
//   Beat 1 (eop=1): data[63:32]=DW2(addr), data[31:0]=DW3(wdata for MWr32)
//
// CplD format (same as ddr_arb P2TX):
//   Beat 0 (sop=1): data[63:32]=32'h4A00_0001, data[31:0]=32'h0000_0004
//   Beat 1 (eop=1): data[63:32]={req_id,tag,1'b0,lower_addr}, data[31:0]=ReadData
//
// TX arbitration: loopback CplD has priority over ddr_arb TX completions.
//   ddr_tx_ready is deasserted while a loopback CplD is in flight.
//
// Clocked in w_core_clk domain (125 MHz from PCIe Hard IP).
//============================================================================

module pcie_bar0_loopback_avst #(
    parameter [31:0] BAR0_BASE = 32'hFE00_0000,   // BAR0 base (BAR0_BITS-aligned)
    parameter        BAR0_BITS = 12                // BAR0 window = 2^BAR0_BITS bytes
) (
    input  wire        clk,            // w_core_clk (125 MHz, PCIe Hard IP)
    input  wire        rst_n,           // w_pcie_rst_n (active-low synchronous)

    // ------- From PCIe IP RX (Avalon-ST) ---------------------------------------
    input  wire [63:0] rx_data,
    input  wire        rx_valid,
    input  wire        rx_sop,         // start-of-packet (beat 0)
    input  wire        rx_eop,         // end-of-packet   (beat 1 for 3DW TLP)
    input  wire        rx_err,
    output wire        rx_ready,       // back-pressure to PCIe Hard IP

    // ------- To PCIe IP TX (Avalon-ST) ----------------------------------------
    output wire [63:0] tx_data,
    output wire        tx_valid,
    output wire        tx_sop,
    output wire        tx_eop,
    output wire        tx_err,
    input  wire        tx_ready,       // PCIe Hard IP TX ready

    // ------- To ddr_arb Port 2 RX (non-BAR0 pass-through) --------------------
    output wire [63:0] fwd_data,
    output wire        fwd_valid,
    output wire        fwd_sop,
    output wire        fwd_eop,
    output wire        fwd_err,
    input  wire        fwd_ready,

    // ------- From ddr_arb Port 2 TX (DDR read completions) -------------------
    input  wire [63:0] ddr_tx_data,
    input  wire        ddr_tx_valid,
    input  wire        ddr_tx_sop,
    input  wire        ddr_tx_eop,
    input  wire        ddr_tx_err,
    output wire        ddr_tx_ready
);

    //==========================================================================
    // State encoding
    //==========================================================================
    localparam [2:0] S_IDLE    = 3'd0; // idle — rx_ready=1; accept beat 0 (SOP)
    localparam [2:0] S_BEAT1   = 3'd1; // beat 0 buffered; accept beat 1 (decode addr)
    localparam [2:0] S_DECODE  = 3'd2; // decode from registered beat-1 fields
    localparam [2:0] S_SCRATCH = 3'd3; // 1-cycle scratchpad read latency for MRd32
    localparam [2:0] S_CPL0    = 3'd4; // driving CplD beat 0 to PCIe IP TX
    localparam [2:0] S_CPL1    = 3'd5; // driving CplD beat 1 to PCIe IP TX
    localparam [2:0] S_FWD0    = 3'd6; // replaying buffered beat 0 to ddr_arb
    localparam [2:0] S_FWD1    = 3'd7; // replaying buffered beat 1 to ddr_arb (eop)

    //==========================================================================
    // Registers
    //==========================================================================
    reg [63:0] r_b0_data;           // beat 0 data (saved)
    reg [63:0] r_b1_data;           // beat 1 data (saved)
    reg [ 7:0] r_fmt_type;          // DW0[31:24] — format/type byte
    reg [15:0] r_req_id;            // DW1[31:16] — requester ID
    reg [ 7:0] r_tag;               // DW1[15:8]  — tag
    reg [31:0] r_addr;              // DW2[31:0]  — byte address
    reg [ 7:0] r_rd_idx;            // scratchpad read index (addr[9:2])
    reg [31:0] r_rd_data;           // scratchpad read result (registered)
    reg [63:0] r_tx_data;
    reg        r_tx_valid;
    reg        r_tx_sop;
    reg        r_tx_eop;
    reg [ 2:0] state;

    // 256 × 32-bit on-chip scratchpad (infers M9K/M10K blocks on Cyclone IV GX)
    reg [31:0] r_scratch [0:255];

    //==========================================================================
    // Combinational decode helpers
    //==========================================================================
    // BAR0 hit: upper address bits of beat-1 DW2 match BAR0_BASE
    wire        w_bar0_hit = (r_addr[31:BAR0_BITS] == BAR0_BASE[31:BAR0_BITS]);

    // Loopback TX is active when generating our own CplD
    wire w_lb_tx_active = (state == S_CPL0) || (state == S_CPL1);

    //==========================================================================
    // Sequential Logic — FSM + scratchpad
    //==========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            r_b0_data    <= 64'd0;
            r_b1_data    <= 64'd0;
            r_fmt_type   <= 8'd0;
            r_req_id     <= 16'd0;
            r_tag        <= 8'd0;
            r_addr       <= 32'd0;
            r_rd_idx     <= 8'd0;
            r_rd_data    <= 32'd0;
            r_tx_data    <= 64'd0;
            r_tx_valid   <= 1'b0;
            r_tx_sop     <= 1'b0;
            r_tx_eop     <= 1'b0;
        end else begin
            case (state)

                //--------------------------------------------------------------
                // S_IDLE — capture beat 0 (SOP) from PCIe IP RX
                //--------------------------------------------------------------
                S_IDLE: begin
                    r_tx_valid <= 1'b0;
                    r_tx_sop   <= 1'b0;
                    r_tx_eop   <= 1'b0;
                    if (rx_valid && rx_sop) begin
                        r_b0_data  <= rx_data;
                        r_fmt_type <= rx_data[63:56];   // DW0[31:24] = fmt+type
                        r_req_id   <= rx_data[31:16];   // DW1[31:16] = req_id
                        r_tag      <= rx_data[15:8];    // DW1[15:8]  = tag
                        state      <= S_BEAT1;
                    end
                end

                //--------------------------------------------------------------
                // S_BEAT1 — capture beat 1 (EOP)
                //--------------------------------------------------------------
                S_BEAT1: begin
                    if (rx_valid) begin
                        r_b1_data <= rx_data;
                        r_addr    <= rx_data[63:32];    // DW2 — byte address
                        state     <= S_DECODE;
                    end
                end

                //--------------------------------------------------------------
                // S_DECODE — route based on registered beat-1 data
                //--------------------------------------------------------------
                S_DECODE: begin
                    if (w_bar0_hit && (r_fmt_type == 8'h40)) begin
                        // BAR0 MWr32 — write scratchpad; no completion (posted)
                        // Word index = addr[9:2]
                        r_scratch[r_addr[9:2]] <= r_b1_data[31:0];
                        state <= S_IDLE;

                    end else if (w_bar0_hit && (r_fmt_type == 8'h00)) begin
                        // BAR0 MRd32 — register index first, then read/complete
                        r_rd_idx <= r_addr[9:2];
                        state    <= S_SCRATCH;

                    end else begin
                        // Non-BAR0 TLP — forward to ddr_arb
                        state <= S_FWD0;
                    end
                end

                //--------------------------------------------------------------
                // S_SCRATCH — read data stable; pre-load CplD beat 0
                //--------------------------------------------------------------
                S_SCRATCH: begin
                    r_rd_data <= r_scratch[r_rd_idx];
                    r_tx_data  <= {32'h4A00_0001, 32'h0000_0004};
                    r_tx_sop   <= 1'b1;
                    r_tx_eop   <= 1'b0;
                    r_tx_valid <= 1'b1;
                    state      <= S_CPL0;
                end

                //--------------------------------------------------------------
                // S_CPL0 — drive CplD beat 0 (DW0+DW1) to PCIe IP TX
                //--------------------------------------------------------------
                S_CPL0: begin
                    if (tx_ready) begin
                        r_tx_data <= {
                            r_req_id,           // [63:48] Requester ID
                            r_tag,              // [47:40] Tag
                            1'b0,               // [39]
                            r_addr[6:0],        // [38:32] Lower address (DW2[6:0])
                            r_rd_data           // [31:0]  Completion data
                        };
                        r_tx_sop <= 1'b0;
                        r_tx_eop <= 1'b1;
                        state    <= S_CPL1;
                    end
                end

                //--------------------------------------------------------------
                // S_CPL1 — drive CplD beat 1 (DW2+DW3) to PCIe IP TX
                //--------------------------------------------------------------
                S_CPL1: begin
                    if (tx_ready) begin
                        r_tx_valid <= 1'b0;
                        r_tx_eop   <= 1'b0;
                        state      <= S_IDLE;
                    end
                end

                //--------------------------------------------------------------
                // S_FWD0 — replay buffered beat 0 to ddr_arb; wait fwd_ready
                //--------------------------------------------------------------
                S_FWD0: begin
                    if (fwd_ready)
                        state <= S_FWD1;
                end

                //--------------------------------------------------------------
                // S_FWD1 — replay buffered beat 1 (eop) to ddr_arb
                //--------------------------------------------------------------
                S_FWD1: begin
                    if (fwd_ready)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    //==========================================================================
    // RX ready — only accept new beats in IDLE (beat 0) and BEAT1 (beat 1)
    //==========================================================================
    assign rx_ready = (state == S_IDLE) || (state == S_BEAT1);

    //==========================================================================
    // TX output mux — loopback CplD preempts ddr_arb TX completions
    //==========================================================================
    assign tx_data      = w_lb_tx_active ? r_tx_data  : ddr_tx_data;
    assign tx_valid     = w_lb_tx_active ? r_tx_valid : ddr_tx_valid;
    assign tx_sop       = w_lb_tx_active ? r_tx_sop   : ddr_tx_sop;
    assign tx_eop       = w_lb_tx_active ? r_tx_eop   : ddr_tx_eop;
    assign tx_err       = w_lb_tx_active ? 1'b0       : ddr_tx_err;
    assign ddr_tx_ready = w_lb_tx_active ? 1'b0       : tx_ready;

    //==========================================================================
    // Forward port — drive buffered beats to ddr_arb in S_FWD0 / S_FWD1
    //==========================================================================
    assign fwd_data  = (state == S_FWD0) ? r_b0_data : r_b1_data;
    assign fwd_valid = (state == S_FWD0) || (state == S_FWD1);
    assign fwd_sop   = (state == S_FWD0);
    assign fwd_eop   = (state == S_FWD1);
    assign fwd_err   = 1'b0;

endmodule
