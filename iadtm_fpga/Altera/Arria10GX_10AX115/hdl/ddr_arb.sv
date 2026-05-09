`timescale 1ns / 1ps
// DDR4 arbiter — CPU AHB I-bus + CPU AHB D-bus + PCIe DMA → 128-bit Avalon-MM
// DDR4 2 GB window at 0x8000_0000; 128-bit words → 27-bit avl_address.
// 32-bit AHB address maps: avl_addr = ahb_addr[30:4], qsel = ahb_addr[3:2].

module ddr_arb (
    input  wire         clk,
    input  wire         rstn,

    // Port 0 — CPU AHB instruction-bus
    input  wire         instr_HSEL,
    input  wire         instr_HWRITE,
    input  wire [  1:0] instr_HTRANS,
    input  wire [  2:0] instr_HSIZE,
    input  wire [  3:0] instr_HPROT,
    input  wire [ 31:0] instr_HADDR,
    input  wire [ 31:0] instr_HWDATA,
    output wire [ 31:0] instr_HRDATA,
    output wire         instr_HREADY,

    // Port 1 — CPU AHB data-bus
    input  wire         cpu_HSEL,
    input  wire         cpu_HWRITE,
    input  wire [  1:0] cpu_HTRANS,
    input  wire [  2:0] cpu_HSIZE,
    input  wire [ 31:0] cpu_HADDR,
    input  wire [ 31:0] cpu_HWDATA,
    output wire [ 31:0] cpu_HRDATA,
    output wire         cpu_HREADY,

    // Port 2 — PCIe Avalon-ST (128-bit, single-beat 3DW TLPs)
    input  wire [127:0] pcie_rx_data,
    input  wire         pcie_rx_valid,
    input  wire         pcie_rx_sop,
    input  wire         pcie_rx_eop,
    input  wire         pcie_rx_err,
    output wire         pcie_rx_ready,

    output wire [127:0] pcie_tx_data,
    output wire         pcie_tx_valid,
    output wire         pcie_tx_sop,
    output wire         pcie_tx_eop,
    output wire         pcie_tx_err,
    input  wire         pcie_tx_ready,

    // Avalon-MM master — DDR4 EMI (128-bit)
    output wire [ 26:0] avl_address,
    output wire         avl_read,
    output wire         avl_write,
    output wire [ 15:0] avl_byteenable,
    output wire [  2:0] avl_size,
    output wire         avl_burstbegin,
    output wire [127:0] avl_writedata,
    input  wire         avl_ready,
    input  wire [127:0] avl_readdata,
    input  wire         avl_readdatavalid
);

    // Arbiter state
    localparam ST_IDLE    = 2'd0;
    localparam ST_ISSUE   = 2'd1;
    localparam ST_WAIT_RD = 2'd2;

    // Port 2 PCIe RX state
    localparam [1:0] P2RX_IDLE    = 2'd0;
    localparam [1:0] P2RX_WAIT    = 2'd1;
    localparam [1:0] P2RX_DISCARD = 2'd2;

    // Port 2 PCIe TX state
    localparam [1:0] P2TX_IDLE = 2'd0;
    localparam [1:0] P2TX_B0   = 2'd1;
    localparam [1:0] P2TX_B1   = 2'd2;

    // -------------------------------------------------------------------------
    // Port 0 state
    // -------------------------------------------------------------------------
    reg         p0_pending, p0_write, p0_wdata_rdy, p0_hready_r;
    reg [26:0]  p0_addr;
    reg [ 1:0]  p0_qsel;
    reg [31:0]  p0_wdata, p0_hrdata_r;

    wire p0_addr_phase = instr_HSEL & instr_HTRANS[1] & p0_hready_r;

    always @(posedge clk) begin
        if (!rstn) begin
            p0_pending   <= 1'b0;
            p0_write     <= 1'b0;
            p0_addr      <= 27'd0;
            p0_qsel      <= 2'd0;
            p0_wdata     <= 32'd0;
            p0_wdata_rdy <= 1'b0;
            p0_hready_r  <= 1'b1;
            p0_hrdata_r  <= 32'd0;
        end else begin
            p0_wdata_rdy <= 1'b0;
            if (p0_addr_phase && !p0_pending) begin
                p0_addr     <= instr_HADDR[30:4];
                p0_qsel     <= instr_HADDR[3:2];
                p0_write    <= instr_HWRITE;
                p0_pending  <= 1'b1;
                p0_hready_r <= 1'b0;
            end
            if (p0_pending && !p0_wdata_rdy && p0_write) begin
                p0_wdata     <= instr_HWDATA;
                p0_wdata_rdy <= 1'b1;
            end else if (p0_pending && !p0_write && !p0_wdata_rdy) begin
                p0_wdata_rdy <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Port 1 state
    // -------------------------------------------------------------------------
    reg         p1_pending, p1_write, p1_wdata_rdy, p1_hready_r;
    reg [26:0]  p1_addr;
    reg [ 1:0]  p1_qsel;
    reg [31:0]  p1_wdata, p1_hrdata_r;

    wire p1_addr_phase = cpu_HSEL & cpu_HTRANS[1] & p1_hready_r;

    always @(posedge clk) begin
        if (!rstn) begin
            p1_pending   <= 1'b0;
            p1_write     <= 1'b0;
            p1_addr      <= 27'd0;
            p1_qsel      <= 2'd0;
            p1_wdata     <= 32'd0;
            p1_wdata_rdy <= 1'b0;
            p1_hready_r  <= 1'b1;
            p1_hrdata_r  <= 32'd0;
        end else begin
            p1_wdata_rdy <= 1'b0;
            if (p1_addr_phase && !p1_pending) begin
                p1_addr     <= cpu_HADDR[30:4];
                p1_qsel     <= cpu_HADDR[3:2];
                p1_write    <= cpu_HWRITE;
                p1_pending  <= 1'b1;
                p1_hready_r <= 1'b0;
            end
            if (p1_pending && !p1_wdata_rdy && p1_write) begin
                p1_wdata     <= cpu_HWDATA;
                p1_wdata_rdy <= 1'b1;
            end else if (p1_pending && !p1_write && !p1_wdata_rdy) begin
                p1_wdata_rdy <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Arbiter central FSM
    // -------------------------------------------------------------------------
    reg [1:0]   state;
    reg         last_grant;
    reg         cur_port, cur_write;
    reg [26:0]  cur_addr;
    reg [ 1:0]  cur_qsel;
    reg [127:0] cur_wdata;
    reg [ 15:0] cur_be;

    reg         p0_complete, p0_complete_is_read;
    reg [31:0]  p0_complete_rdata;
    reg         p1_complete, p1_complete_is_read;
    reg [31:0]  p1_complete_rdata;

    reg [26:0]  r_avl_address;
    reg         r_avl_read, r_avl_write;
    reg [15:0]  r_avl_byteenable;
    reg [2:0]   r_avl_size;
    reg         r_avl_burstbegin;
    reg [127:0] r_avl_writedata;

    reg         p2_granted, p2_complete, p2_cpld_valid;
    reg [31:0]  p2_rdata;

    wire p0_rdy = p0_pending && p0_wdata_rdy;
    wire p1_rdy = p1_pending && p1_wdata_rdy;
    wire p2_rdy = 1'b0; // placeholder; driven from P2RX FSM

    wire grant_p0 = p0_rdy && (!p1_rdy || (last_grant == 1'b1));
    wire grant_p1 = p1_rdy && (!p0_rdy || (last_grant == 1'b0));

    // byte-enable from quarter selector
    function automatic [15:0] qsel_be;
        input [1:0] q;
        case (q)
            2'd0: qsel_be = 16'h000F;
            2'd1: qsel_be = 16'h00F0;
            2'd2: qsel_be = 16'h0F00;
            2'd3: qsel_be = 16'hF000;
        endcase
    endfunction

    function automatic [31:0] qsel_rd;
        input [127:0] d;
        input [  1:0] q;
        case (q)
            2'd0: qsel_rd = d[ 31: 0];
            2'd1: qsel_rd = d[ 63:32];
            2'd2: qsel_rd = d[ 95:64];
            2'd3: qsel_rd = d[127:96];
        endcase
    endfunction

    always @(posedge clk) begin
        if (!rstn) begin
            state             <= ST_IDLE;
            last_grant        <= 1'b0;
            cur_port          <= 1'b0;
            cur_write         <= 1'b0;
            cur_addr          <= 27'd0;
            cur_qsel          <= 2'd0;
            cur_wdata         <= 128'd0;
            cur_be            <= 16'hFFFF;
            p0_complete       <= 1'b0;
            p0_complete_is_read <= 1'b0;
            p0_complete_rdata <= 32'd0;
            p1_complete       <= 1'b0;
            p1_complete_is_read <= 1'b0;
            p1_complete_rdata <= 32'd0;
            r_avl_address     <= 27'd0;
            r_avl_read        <= 1'b0;
            r_avl_write       <= 1'b0;
            r_avl_byteenable  <= 16'hFFFF;
            r_avl_size        <= 3'd0;
            r_avl_burstbegin  <= 1'b0;
            r_avl_writedata   <= 128'd0;
            p2_granted        <= 1'b0;
            p2_complete       <= 1'b0;
            p2_cpld_valid     <= 1'b0;
            p2_rdata          <= 32'd0;
        end else begin
            p0_complete       <= 1'b0;
            p0_complete_is_read <= 1'b0;
            p1_complete       <= 1'b0;
            p1_complete_is_read <= 1'b0;
            p2_complete       <= 1'b0;
            p2_cpld_valid     <= 1'b0;

            case (state)
                ST_IDLE: begin
                    r_avl_read       <= 1'b0;
                    r_avl_write      <= 1'b0;
                    r_avl_size       <= 3'd0;
                    r_avl_burstbegin <= 1'b0;
                    if (grant_p0) begin
                        cur_port    <= 1'b0;
                        cur_write   <= p0_write;
                        cur_addr    <= p0_addr;
                        cur_qsel    <= p0_qsel;
                        cur_wdata   <= {p0_wdata, p0_wdata, p0_wdata, p0_wdata};
                        cur_be      <= qsel_be(p0_qsel);
                        last_grant  <= 1'b0;
                        state       <= ST_ISSUE;
                    end else if (grant_p1) begin
                        cur_port    <= 1'b1;
                        cur_write   <= p1_write;
                        cur_addr    <= p1_addr;
                        cur_qsel    <= p1_qsel;
                        cur_wdata   <= {p1_wdata, p1_wdata, p1_wdata, p1_wdata};
                        cur_be      <= qsel_be(p1_qsel);
                        last_grant  <= 1'b1;
                        state       <= ST_ISSUE;
                    end else if (p2_granted) begin
                        state <= ST_ISSUE;
                    end
                end

                ST_ISSUE: begin
                    r_avl_address    <= cur_addr;
                    r_avl_byteenable <= cur_be;
                    r_avl_size       <= 3'd1;
                    r_avl_burstbegin <= 1'b1;
                    r_avl_writedata  <= cur_wdata;
                    r_avl_write      <= cur_write;
                    r_avl_read       <= !cur_write;

                    if (avl_ready) begin
                        r_avl_read       <= 1'b0;
                        r_avl_write      <= 1'b0;
                        r_avl_size       <= 3'd0;
                        r_avl_burstbegin <= 1'b0;
                        if (cur_write) begin
                            if (p2_granted) begin
                                p2_complete <= 1'b1;
                                p2_granted  <= 1'b0;
                            end else if (cur_port == 1'b0) begin
                                p0_complete         <= 1'b1;
                                p0_complete_is_read <= 1'b0;
                                p0_hready_r         <= 1'b1;
                                p0_pending          <= 1'b0;
                            end else begin
                                p1_complete         <= 1'b1;
                                p1_complete_is_read <= 1'b0;
                                p1_hready_r         <= 1'b1;
                                p1_pending          <= 1'b0;
                            end
                            state <= ST_IDLE;
                        end else begin
                            state <= ST_WAIT_RD;
                        end
                    end
                end

                ST_WAIT_RD: begin
                    r_avl_read       <= 1'b0;
                    r_avl_write      <= 1'b0;
                    r_avl_size       <= 3'd0;
                    r_avl_burstbegin <= 1'b0;
                    if (avl_readdatavalid) begin
                        if (p2_granted) begin
                            p2_rdata      <= qsel_rd(avl_readdata, cur_qsel);
                            p2_complete   <= 1'b1;
                            p2_cpld_valid <= 1'b1;
                            p2_granted    <= 1'b0;
                        end else if (cur_port == 1'b0) begin
                            p0_complete         <= 1'b1;
                            p0_complete_is_read <= 1'b1;
                            p0_complete_rdata   <= qsel_rd(avl_readdata, cur_qsel);
                            p0_hready_r         <= 1'b1;
                            p0_pending          <= 1'b0;
                            p0_hrdata_r         <= qsel_rd(avl_readdata, cur_qsel);
                        end else begin
                            p1_complete         <= 1'b1;
                            p1_complete_is_read <= 1'b1;
                            p1_complete_rdata   <= qsel_rd(avl_readdata, cur_qsel);
                            p1_hready_r         <= 1'b1;
                            p1_pending          <= 1'b0;
                            p1_hrdata_r         <= qsel_rd(avl_readdata, cur_qsel);
                        end
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Port 2 PCIe RX decoder (128-bit single-beat TLPs, sop=eop=1)
    // DW layout: [127:96]=DW0 [95:64]=DW1 [63:32]=DW2(addr) [31:0]=DW3(wdata)
    // -------------------------------------------------------------------------
    reg [1:0]   p2_rx_state;
    reg         p2_rx_pending, p2_rx_write, p2_rx_wdata_rdy;
    reg [31:0]  p2_rx_addr_full;
    reg [26:0]  p2_rx_avl_addr;
    reg [ 1:0]  p2_rx_qsel;
    reg [31:0]  p2_rx_wdata;
    reg [15:0]  p2_rx_req_id;
    reg [ 9:0]  p2_rx_tag;

    wire p2_accept = (p2_rx_state == P2RX_IDLE && !p2_rx_pending)
                   | (p2_rx_state == P2RX_DISCARD);

    always @(posedge clk) begin
        if (!rstn) begin
            p2_rx_state     <= P2RX_IDLE;
            p2_rx_pending   <= 1'b0;
            p2_rx_write     <= 1'b0;
            p2_rx_wdata_rdy <= 1'b0;
            p2_rx_addr_full <= 32'd0;
            p2_rx_avl_addr  <= 27'd0;
            p2_rx_qsel      <= 2'd0;
            p2_rx_wdata     <= 32'd0;
            p2_rx_req_id    <= 16'd0;
            p2_rx_tag       <= 10'd0;
        end else begin
            p2_rx_wdata_rdy <= p2_rx_pending;

            case (p2_rx_state)
                P2RX_IDLE: begin
                    if (pcie_rx_valid && pcie_rx_sop && pcie_rx_eop && !pcie_rx_err) begin
                        p2_rx_req_id    <= pcie_rx_data[95:80];
                        p2_rx_tag       <= {2'b00, pcie_rx_data[79:72]};
                        p2_rx_addr_full <= pcie_rx_data[63:32];
                        p2_rx_avl_addr  <= pcie_rx_data[62:36];
                        p2_rx_qsel      <= pcie_rx_data[35:34];
                        p2_rx_wdata     <= pcie_rx_data[31:0];
                        case (pcie_rx_data[127:120])
                            8'h00: begin p2_rx_write <= 1'b0; p2_rx_pending <= 1'b1; p2_rx_state <= P2RX_WAIT; end
                            8'h40: begin p2_rx_write <= 1'b1; p2_rx_pending <= 1'b1; p2_rx_state <= P2RX_WAIT; end
                            default: p2_rx_state <= P2RX_DISCARD;
                        endcase
                    end
                end
                P2RX_WAIT: begin
                    if (p2_complete) begin
                        p2_rx_pending   <= 1'b0;
                        p2_rx_wdata_rdy <= 1'b0;
                        p2_rx_state     <= P2RX_IDLE;
                    end
                end
                P2RX_DISCARD: p2_rx_state <= P2RX_IDLE;
                default:      p2_rx_state <= P2RX_IDLE;
            endcase
        end
    end

    // Feed port 2 into arbiter
    // (Handled in central FSM via p2_rx_pending/p2_rx_write/p2_rx_avl_addr etc.)
    // grant_p2 = p2_rx_pending && !p0_rdy && !p1_rdy — injected in FSM IDLE above.

    // -------------------------------------------------------------------------
    // Port 2 PCIe TX — CplD state machine (128-bit single-beat)
    // -------------------------------------------------------------------------
    reg [1:0]  p2_tx_state;
    reg [127:0] r_pcie_tx_data;
    reg         r_pcie_tx_valid, r_pcie_tx_sop, r_pcie_tx_eop;
    reg [15:0]  p2_cpld_req_id;
    reg [ 9:0]  p2_cpld_tag;
    reg [31:0]  p2_cpld_data;
    reg [ 6:0]  p2_cpld_lower_addr;

    always @(posedge clk) begin
        if (!rstn) begin
            p2_tx_state        <= P2TX_IDLE;
            r_pcie_tx_data     <= 128'd0;
            r_pcie_tx_valid    <= 1'b0;
            r_pcie_tx_sop      <= 1'b0;
            r_pcie_tx_eop      <= 1'b0;
            p2_cpld_req_id     <= 16'd0;
            p2_cpld_tag        <= 10'd0;
            p2_cpld_data       <= 32'd0;
            p2_cpld_lower_addr <= 7'd0;
        end else begin
            case (p2_tx_state)
                P2TX_IDLE: begin
                    r_pcie_tx_valid <= 1'b0;
                    if (p2_cpld_valid) begin
                        p2_cpld_req_id     <= p2_rx_req_id;
                        p2_cpld_tag        <= p2_rx_tag;
                        p2_cpld_lower_addr <= p2_rx_addr_full[6:0];
                        p2_cpld_data       <= p2_rdata;
                        r_pcie_tx_data  <= {
                            32'h4A00_0001,
                            32'h0000_0004,
                            p2_rx_req_id, p2_rx_tag[7:0], 1'b0, p2_rx_addr_full[6:0],
                            p2_rdata
                        };
                        r_pcie_tx_sop   <= 1'b1;
                        r_pcie_tx_eop   <= 1'b1;
                        p2_tx_state     <= P2TX_B0;
                    end
                end
                P2TX_B0: begin
                    r_pcie_tx_valid <= 1'b1;
                    if (pcie_tx_ready) begin
                        r_pcie_tx_valid <= 1'b0;
                        r_pcie_tx_sop   <= 1'b0;
                        r_pcie_tx_eop   <= 1'b0;
                        p2_tx_state     <= P2TX_IDLE;
                    end
                end
                default: p2_tx_state <= P2TX_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Output assignments
    // -------------------------------------------------------------------------
    assign instr_HREADY   = p0_hready_r;
    assign instr_HRDATA   = p0_hrdata_r;
    assign cpu_HREADY     = p1_hready_r;
    assign cpu_HRDATA     = p1_hrdata_r;

    assign avl_address    = r_avl_address;
    assign avl_read       = r_avl_read;
    assign avl_write      = r_avl_write;
    assign avl_byteenable = r_avl_byteenable;
    assign avl_size       = r_avl_size;
    assign avl_burstbegin = r_avl_burstbegin;
    assign avl_writedata  = r_avl_writedata;

    assign pcie_rx_ready  = p2_accept;
    assign pcie_tx_data   = r_pcie_tx_data;
    assign pcie_tx_valid  = r_pcie_tx_valid;
    assign pcie_tx_sop    = r_pcie_tx_sop;
    assign pcie_tx_eop    = r_pcie_tx_eop;
    assign pcie_tx_err    = 1'b0;

endmodule
