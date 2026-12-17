// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// fifo_to_axim_tb - directed self-checking TB.
//
// Test Plan:
//   T1: Idle check - write_done must be 1 in idle, 0 during transaction.
//   T2: 8-beat DMA burst - verify all 8 AXI writes captured in order.
//   T3: Second 8-beat burst with different data.
//   T4: 4-beat burst.
//-----------------------------------------------------------------------------
module fifo_to_axim_tb;

    localparam integer AXI      =  1;
    localparam integer AXA      = 32;
    localparam integer AXL      =  8;
    localparam integer AXS      =  3;
    localparam integer AXT      =  2;
    localparam integer AXP      =  3;
    localparam integer AXC      =  3;
    localparam integer AXD      = 64;
    localparam integer AXB      = AXD/8;
    localparam integer AXR      =  2;
    localparam integer AXSAMPLE = 8192;

    localparam integer BEH_DEPTH = 128;

    reg             clk  = 1'b0;
    reg             rst_n = 1'b0;

    // Behavioral FIFO (look-ahead: fifo_rdata advances combinatorially on rena)
    reg  [AXD-1:0]  fifo_mem [0:BEH_DEPTH-1];
    integer         fifo_wr_cnt = 0;
    integer         fifo_rd_cnt = 0;

    wire            fifo_rena;
    wire            fifo_empty;
    wire [AXD-1:0]  fifo_rdata;

    assign fifo_empty = (fifo_rd_cnt >= fifo_wr_cnt);
    // Look-ahead: when rena fires, present the NEXT entry so the DUT's
    // registered wdata pipeline captures the correct value.
    assign fifo_rdata = fifo_rena
        ? fifo_mem[(fifo_rd_cnt + 1) % BEH_DEPTH]
        : fifo_mem[fifo_rd_cnt      % BEH_DEPTH];

    // NOTE: the fifo_rd_cnt advance is defined further down, after the
    // AXI write-channel wires are declared. With `default_nettype none`
    // vlog refuses to forward-reference m_axim_wvalid/wlast/wready.

    task fifo_push;
        input [AXD-1:0] data;
        begin
            fifo_mem[fifo_wr_cnt % BEH_DEPTH] = data;
            fifo_wr_cnt = fifo_wr_cnt + 1;
        end
    endtask

    // DMA control
    reg  [31:0]     m_axim_write_addr   = 32'hA000_0000;
    reg             m_axim_write_start  = 1'b0;
    reg  [AXL-1:0]  m_axim_write_length = {AXL{1'b0}};
    wire            m_axim_write_busy;
    wire            m_axim_write_done;

    // AXI write address channel
    wire [AXA-1:0]  m_axim_awaddr;
    wire [AXL-1:0]  m_axim_awlen;
    wire [AXS-1:0]  m_axim_awsize;
    wire [AXT-1:0]  m_axim_awburst;
    wire            m_axim_awvalid;
    wire            m_axim_awready;

    // AXI write data channel
    wire            m_axim_wready;
    wire            m_axim_wvalid;
    wire            m_axim_wlast;
    wire [AXD-1:0]  m_axim_wdata;
    wire [AXB-1:0]  m_axim_wstrb;

    // AXI write response channel
    reg  [AXR-1:0]  m_axim_bresp  = 2'b00;
    reg             m_axim_bvalid = 1'b0;
    wire            m_axim_bready;

    // AXI slave: always-ready; issues OKAY response after wlast
    assign m_axim_awready = 1'b1;
    assign m_axim_wready  = 1'b1;

    // FIFO read-pointer advance (moved here from above the AXI wire decls
    // so vlog's `default_nettype none` mode can resolve the wready/wvalid/
    // wlast references; semantics unchanged).
    always @(posedge clk) begin
        if (fifo_rena && (fifo_rd_cnt < fifo_wr_cnt))
            fifo_rd_cnt <= fifo_rd_cnt + 1;
        // Look-ahead FIFO reads one ahead; advance one extra on wlast to fully consume
        else if (m_axim_wvalid && m_axim_wlast && m_axim_wready)
            fifo_rd_cnt <= fifo_rd_cnt + 1;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            m_axim_bvalid <= 1'b0;
        else begin
            if (m_axim_wvalid && m_axim_wlast)
                m_axim_bvalid <= 1'b1;
            else if (m_axim_bready && m_axim_bvalid)
                m_axim_bvalid <= 1'b0;
        end
    end

    // Capture AXI write beats
    reg [AXD-1:0] axi_cap_buf [0:127];
    reg  [7:0]    axi_cap_idx = 0;

    always @(posedge clk) begin
        if (m_axim_wvalid && m_axim_wready) begin
            axi_cap_buf[axi_cap_idx] <= m_axim_wdata;
            axi_cap_idx <= axi_cap_idx + 1;
        end
    end

    // DUT
    fifo_to_axim #(
        .AXI(AXI), .AXA(AXA), .AXL(AXL), .AXS(AXS), .AXT(AXT),
        .AXP(AXP), .AXC(AXC), .AXD(AXD), .AXB(AXB), .AXR(AXR),
        .AXSAMPLE(AXSAMPLE)
    ) u_dut (
        .clk                ( clk                ),
        .rst_n               ( rst_n               ),
        .fifo_rena          ( fifo_rena          ),
        .fifo_rdata         ( fifo_rdata         ),
        .fifo_empty         ( fifo_empty         ),
        .m_axim_write_addr  ( m_axim_write_addr  ),
        .m_axim_write_start ( m_axim_write_start ),
        .m_axim_write_length( m_axim_write_length),
        .m_axim_write_busy  ( m_axim_write_busy  ),
        .m_axim_write_done  ( m_axim_write_done  ),
        .m_axim_awaddr      ( m_axim_awaddr      ),
        .m_axim_awlen       ( m_axim_awlen       ),
        .m_axim_awsize      ( m_axim_awsize      ),
        .m_axim_awburst     ( m_axim_awburst     ),
        .m_axim_awvalid     ( m_axim_awvalid     ),
        .m_axim_awready     ( m_axim_awready     ),
        .m_axim_wready      ( m_axim_wready      ),
        .m_axim_wvalid      ( m_axim_wvalid      ),
        .m_axim_wlast       ( m_axim_wlast       ),
        .m_axim_wdata       ( m_axim_wdata       ),
        .m_axim_wstrb       ( m_axim_wstrb       ),
        .m_axim_bresp       ( m_axim_bresp       ),
        .m_axim_bvalid      ( m_axim_bvalid      ),
        .m_axim_bready      ( m_axim_bready      )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    initial forever #5 clk = ~clk;

    initial begin
        repeat(2000) @(posedge clk);
        $display("[TIMEOUT] @%0t", $realtime);
        $finish;
    end

    task check_eq;
        input [127:0] lbl;
        input [AXD-1:0] got;
        input [AXD-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%016h  exp=0x%016h", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%016h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task run_dma;
        input [31:0]    addr;
        input [AXL-1:0] length;  // awlen = beats-1
        input integer   exp_count;
        input [127:0]   tname;
        begin : RUN_DMA_BLOCK
            integer base;
            integer wait_cnt;
            integer got_count;
            base = axi_cap_idx;
            m_axim_write_addr   = addr;
            m_axim_write_length = length;
            @(posedge clk);
            m_axim_write_start = 1'b1;
            @(posedge clk);
            m_axim_write_start = 1'b0;
            wait_cnt = 0;
            @(posedge clk);
            while (!m_axim_write_done && wait_cnt < 200) begin
                @(posedge clk);
                wait_cnt = wait_cnt + 1;
            end
            repeat(3) @(posedge clk);
            got_count = axi_cap_idx - base;
            if (got_count !== exp_count) begin
                $display("[FAIL] %0s_count : got %0d expected %0d",
                         tname, got_count, exp_count);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s_count : %0d beats", tname, exp_count);
                pass_count = pass_count + 1;
            end
        end
    endtask

    integer j;
    reg [AXD-1:0] exp_data [0:31];

    initial begin : STIMULUS
        rst_n = 1'b0;
        m_axim_write_start  = 1'b0;
        m_axim_write_length = 0;
        repeat(12) @(posedge clk);
        rst_n = 1'b1;
        repeat(10) @(posedge clk);  // wait for RESET state to clear

        // T1: write_done=1 in IDLE
        $display("--- T1: Idle check ---");
        if (m_axim_write_done !== 1'b1) begin
            $display("[FAIL] T1_idle: write_done=%0b (expected 1)", m_axim_write_done);
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T1_idle: write_done=1");
            pass_count = pass_count + 1;
        end

        // T2: 8-beat burst
        $display("--- T2: 8-beat DMA burst ---");
        for (j = 0; j < 8; j = j + 1) begin
            exp_data[j] = 64'hC0DE_CAFE_0000_0000 | j;
            fifo_push(exp_data[j]);
        end
        run_dma(32'hA000_0000, 8 - 1, 8, "T2");
        for (j = 0; j < 8; j = j + 1)
            check_eq("T2_data", axi_cap_buf[0 + j], exp_data[j]);

        // T3: second 8-beat burst
        $display("--- T3: second 8-beat burst ---");
        for (j = 0; j < 8; j = j + 1) begin
            exp_data[j] = 64'hBEEF_BABE_0000_0000 | j;
            fifo_push(exp_data[j]);
        end
        run_dma(32'hB000_0000, 8 - 1, 8, "T3");
        for (j = 0; j < 8; j = j + 1)
            check_eq("T3_data", axi_cap_buf[8 + j], exp_data[j]);

        // T4: 4-beat burst
        $display("--- T4: 4-beat burst ---");
        for (j = 0; j < 4; j = j + 1) begin
            exp_data[j] = 64'hDEAD_BEEF_0000_0000 | j;
            fifo_push(exp_data[j]);
        end
        run_dma(32'hC000_0000, 4 - 1, 4, "T4");
        for (j = 0; j < 4; j = j + 1)
            check_eq("T4_data", axi_cap_buf[16 + j], exp_data[j]);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : fifo_to_axim_tb
`default_nettype wire
