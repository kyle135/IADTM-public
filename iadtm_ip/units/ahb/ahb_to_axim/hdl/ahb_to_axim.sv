//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        ahb_to_axim.sv
//  Module:      ahb_to_axim
//  Description:
//      AHB-Lite slave -> AXI4-Lite master protocol bridge. One AHB master upstream
//      (typically a CPU's peripheral port), one AXI4-Lite master downstream (typically
//      feeding an address decoder / crossbar to the axim_* peripheral family).
//
//      AHB slave side:
//          - Standard 2-phase pipeline (address phase, data phase).
//          - An address phase is taken when HSEL & HTRANS[1] & HREADY, HREADY being
//            the bus's HREADY input (the selected slave's HREADYOUT), so a request
//            presented while another slave's data phase is stalled waits for it.
//          - A new address phase is taken in the cycle the previous transfer
//            completes (AHB pipelining), not only from idle.
//          - HREADYOUT is held LOW while the corresponding AXI handshake is in
//            flight, HIGH otherwise.
//          - HSIZE 0/1/2 (byte / halfword / word) is decoded into WSTRB.
//          - AXI SLVERR or DECERR (BRESP/RRESP[1] set) becomes the two-cycle AHB
//            ERROR response: HRESP high with HREADYOUT low, then HRESP high with
//            HREADYOUT high. OKAY and EXOKAY complete as OKAY. HPROT is not used.
//
//      AXI4-Lite master side:
//          - AW and W are raised together; each VALID drops after its own
//            handshake, so a slave may accept AW and W in different cycles.
//          - WDATA is HWDATA, which the AHB master holds for the whole data
//            phase (HREADY is low until the write completes), so WDATA is valid
//            from the first cycle WVALID is high.
//          - B is captured one cycle later, completing the write.
//          - AR -> R for reads, with RDATA latched and forwarded to HRDATA.
//          - AWPROT/ARPROT not driven (AXI4-Lite optional, axim_* slaves ignore).
//          - WSTRB derived from HSIZE + HADDR[1:0]:
//                HSIZE=0 (byte)     -> one strobe bit set based on HADDR[1:0]
//                HSIZE=1 (halfword) -> two strobe bits set based on HADDR[1]
//                HSIZE=2 (word)     -> all D/8 strobe bits set
//
//      Bridging policy:
//          - Reads and writes are mutually exclusive (the AHB master never has
//            simultaneous read+write in flight), so a single FSM serializes the
//            AXI side.
//          - One AHB beat = one AXI transaction; the next AHB address phase is
//            accepted as the current one completes, but the AXI side runs one
//            transaction at a time.
//---------------------------------------------------------------------------------------
`default_nettype none
module ahb_to_axim
#(  //--------------------------------------------//-----------------------------------
    // Parameters                                 // Descriptions
    //--------------------------------------------//-----------------------------------
    parameter int A = 32,                         // Address width (AHB and AXI)
    parameter int D = 32                          // Data width (AHB and AXI; AXI4-Lite
                                                  //   requires 32 or 64; this bridge is
                                                  //   tested at 32).
)  (//--------------------------------------------//-----------------------------------
    // Clocks and resets                          // Descriptions
    //--------------------------------------------//-----------------------------------
    input  wire           clk,                    // System clock
    input  wire           rst_n,                   // Active-low asynchronous reset

    //--------------------------------------------//-----------------------------------
    // AHB-Lite Slave Port (upstream)             // Descriptions
    //--------------------------------------------//-----------------------------------
    input  wire           HSEL,                   // AHB slave select (active-high)
    input  wire           HWRITE,                 // 1 = write, 0 = read
    input  wire [   1:0]  HTRANS,                 // 00=IDLE 01=BUSY 10=NONSEQ 11=SEQ
    input  wire [   2:0]  HSIZE,                  // 0=byte 1=halfword 2=word
    input  wire [ A-1:0]  HADDR,                  // Byte address
    input  wire [ D-1:0]  HWDATA,                 // Write data (sampled in data phase)
    input  wire           HREADY,                 // Bus HREADY (previous transfer done)
    output reg  [ D-1:0]  HRDATA,                 // Read data  (driven in data phase)
    output reg            HREADYOUT,              // 1 = this slave's transfer completes
    output reg            HRESP,                  // 1 = ERROR (two-cycle response)

    //--------------------------------------------//-----------------------------------
    // AXI4-Lite Master Port (downstream)         // Descriptions
    //--------------------------------------------//-----------------------------------
    // Write Address channel
    output reg            m_axi_awvalid,
    input  wire           m_axi_awready,
    output reg  [ A-1:0]  m_axi_awaddr,
    // Write Data channel
    output reg            m_axi_wvalid,
    input  wire           m_axi_wready,
    output reg  [ D-1:0]  m_axi_wdata,
    output reg  [D/8-1:0] m_axi_wstrb,
    // Write Response channel
    input  wire           m_axi_bvalid,
    output reg            m_axi_bready,
    input  wire [   1:0]  m_axi_bresp,
    // Read Address channel
    output reg            m_axi_arvalid,
    input  wire           m_axi_arready,
    output reg  [ A-1:0]  m_axi_araddr,
    // Read Data channel
    input  wire           m_axi_rvalid,
    output reg            m_axi_rready,
    input  wire [ D-1:0]  m_axi_rdata,
    input  wire [   1:0]  m_axi_rresp
);

    //-----------------------------------------------------------------------------------
    // Local types
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_IDLE   = 3'd0,    // Waiting for an AHB transaction
        S_WR_AW  = 3'd1,    // AWVALID and/or WVALID until both handshakes are done
        S_WR_B   = 3'd2,    // Waiting for BVALID
        S_RD_AR  = 3'd3,    // Asserting ARVALID
        S_RD_R   = 3'd4,    // Waiting for RVALID
        S_ERR    = 3'd5     // Second cycle of an AHB ERROR response
    } state_e;

    state_e state_q, state_d;

    //-----------------------------------------------------------------------------------
    // Response decode and AHB address-phase accept
    //   A transfer completes OKAY when its B or R arrives without an error, or in
    //   S_ERR; an error response's first cycle (HRESP high, HREADYOUT low) is the
    //   cycle its B or R arrives. HADDR/HWRITE/HSIZE are taken when the master
    //   presents a request (HSEL & HTRANS[1]) while the bus HREADY is high and this
    //   slave is ready: idle, or completing its own transfer (pipelined).
    //-----------------------------------------------------------------------------------
    wire        b_done    = (state_q == S_WR_B) && m_axi_bvalid;
    wire        r_done    = (state_q == S_RD_R) && m_axi_rvalid;
    wire        resp_err  = (b_done && m_axi_bresp[1]) || (r_done && m_axi_rresp[1]);
    wire        ready_out = (state_q == S_IDLE) || (state_q == S_ERR)
                         || ((b_done || r_done) && !resp_err);
    wire        ahb_start = HSEL & HTRANS[1] & HREADY & ready_out;
    state_e     next_tx;
    assign next_tx = !ahb_start ? S_IDLE : (HWRITE ? S_WR_AW : S_RD_AR);

    reg [A-1:0] addr_q;
    reg         write_q;
    reg [2:0]   size_q;
    reg         aw_done_q;          // AW handshake done for this write
    reg         w_done_q;           // W handshake done for this write

    //-----------------------------------------------------------------------------------
    // Byte strobe generation from HSIZE / HADDR[1:0]
    //-----------------------------------------------------------------------------------
    function automatic [D/8-1:0] strb_from_size;
        input [2:0] sz;
        input [1:0] off;
        reg [D/8-1:0] s;
        begin
            s = '0;
            case (sz)
                3'd0: begin
                    case (off)
                        2'd0: s[0] = 1'b1;
                        2'd1: s[1] = 1'b1;
                        2'd2: s[2] = 1'b1;
                        default: s[3] = 1'b1;
                    endcase
                end
                3'd1: begin
                    case (off[1])
                        1'b0: begin
                            s[0] = 1'b1;
                            s[1] = 1'b1;
                        end
                        default: begin
                            s[2] = 1'b1;
                            s[3] = 1'b1;
                        end
                    endcase
                end
                3'd2: s = {(D/8){1'b1}};
                default: s = {(D/8){1'b1}};
            endcase
            strb_from_size = s;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // FSM — next state
    //-----------------------------------------------------------------------------------
    always_comb begin
        state_d = state_q;
        case (state_q)
            S_IDLE: begin
                state_d = next_tx;
            end
            S_WR_AW: begin
                if ((aw_done_q || m_axi_awready) && (w_done_q || m_axi_wready)) state_d = S_WR_B;
            end
            S_WR_B: begin
                if (m_axi_bvalid) state_d = m_axi_bresp[1] ? S_ERR : next_tx;
            end
            S_RD_AR: begin
                if (m_axi_arready) state_d = S_RD_R;
            end
            S_RD_R: begin
                if (m_axi_rvalid) state_d = m_axi_rresp[1] ? S_ERR : next_tx;
            end
            S_ERR: begin
                state_d = next_tx;
            end
            default: state_d = S_IDLE;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // FSM — state register + address/data-phase latch
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q      <= S_IDLE;
            addr_q       <= '0;
            write_q      <= 1'b0;
            size_q       <= 3'd0;
            aw_done_q    <= 1'b0;
            w_done_q     <= 1'b0;
        end else begin
            state_q <= state_d;
            if (ahb_start) begin
                addr_q       <= HADDR;
                write_q      <= HWRITE;
                size_q       <= HSIZE;
            end
            // Each write channel finishes on its own handshake.
            if (state_q == S_WR_AW) begin
                if (m_axi_awvalid && m_axi_awready) aw_done_q <= 1'b1;
                if (m_axi_wvalid  && m_axi_wready)  w_done_q  <= 1'b1;
            end
            else begin
                aw_done_q <= 1'b0;
                w_done_q  <= 1'b0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // AXI output drivers
    //   AWVALID and WVALID rise together in S_WR_AW; each drops after its own
    //   handshake. WDATA is the AHB data-phase HWDATA, held by the master.
    //-----------------------------------------------------------------------------------
    always_comb begin
        // Defaults
        m_axi_awvalid = 1'b0;
        m_axi_awaddr  = addr_q;
        m_axi_wvalid  = 1'b0;
        m_axi_wdata   = HWDATA;
        m_axi_wstrb   = strb_from_size(size_q, addr_q[1:0]);
        m_axi_bready  = 1'b0;
        m_axi_arvalid = 1'b0;
        m_axi_araddr  = addr_q;
        m_axi_rready  = 1'b0;

        case (state_q)
            S_WR_AW: begin
                m_axi_awvalid = !aw_done_q;
                m_axi_wvalid  = !w_done_q;
            end
            S_WR_B: begin
                m_axi_bready = 1'b1;
            end
            S_RD_AR: begin
                m_axi_arvalid = 1'b1;
            end
            S_RD_R: begin
                m_axi_rready = 1'b1;
            end
            default: ;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // AHB outputs
    //   HREADYOUT = 1 in IDLE, in the last cycle of an OKAY transfer and in the
    //   second cycle of an ERROR. For reads, HRDATA is latched from the AXI R channel.
    //-----------------------------------------------------------------------------------
    reg [D-1:0] rdata_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rdata_q <= '0;
        end else if (state_q == S_RD_R && m_axi_rvalid) begin
            rdata_q <= m_axi_rdata;
        end
    end

    always_comb begin
        HREADYOUT = ready_out;
        HRESP     = resp_err || (state_q == S_ERR);

        // HRDATA: forward live RDATA on completion, else latched value (for the
        // data phase that follows a read transaction). Default to zero otherwise.
        HRDATA = (state_q == S_RD_R && m_axi_rvalid) ? m_axi_rdata : rdata_q;
    end

endmodule
`default_nettype wire
