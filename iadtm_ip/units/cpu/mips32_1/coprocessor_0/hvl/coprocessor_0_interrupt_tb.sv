`timescale 1ns / 1ps
`default_nettype none

module coprocessor_0_interrupt_tb;
    import coprocessor_0_hdl_pkg::*;

    localparam logic [7:0] CP0_STATUS_ADDR = {5'd12, 3'd0};
    localparam logic [31:0] IRQ0_ENABLE = (32'd1 << CP0_STATUS_IE_BIT)
                                           | (32'd1 << (CP0_STATUS_IM_LSB + 2));

    bit clk = 1'b0;
    bit rst_n = 1'b0;
    bit [1:0] cp0_en = '0;
    bit [1:0] cp0_we = '0;
    bit [7:0] cp0_addr [2] = '{default: '0};
    bit [31:0] cp0_wdata [2] = '{default: '0};
    bit [5:0] hw_irq = '0;
    bit [1:0] exception_req = '0;
    bit [1:0] eret_req = '0;
    bit tlb_refill = 1'b0;
    bit pipe_cp0_en = 1'b0;
    bit pipe_cp0_we = 1'b0;
    bit [7:0] pipe_cp0_addr = '0;
    bit [7:0] pipe_cp0_raddr = '0;
    bit [31:0] pipe_cp0_wdata = '0;
    bit [2:0] pipe_cp0_tlbop = '0;
    bit [31:0] pipe_tlb_read_hi = '0;
    bit [31:0] pipe_tlb_read_lo = '0;
    bit [31:0] pipe_tlb_read_lo1 = '0;
    bit [31:0] pipe_tlb_read_pm = '0;
    bit pipe_tlb_probe_hit = 1'b0;
    bit [4:0] pipe_tlb_probe_index = '0;

    wire [1:0] interrupt_pending;
    wire [31:0] exception_vector [2];
    wire [1:0] exception_taken;
    wire [31:0] pipe_cp0_rdata;
    wire pipe_kseg0_cacheable;
    wire pipe_user_mode;
    wire [2:0] pipe_status_cu;

    int pass_count = 0;
    int fail_count = 0;

    initial forever #5ns clk = ~clk;

    for (genvar core = 0; core < 2; core++) begin : gen_cp0
        coprocessor_0 #(
            .CORE_ID(core)
        ) u_dut (
            .i_clk(clk),
            .i_rst_n(rst_n),
            .cp0_en(cp0_en[core]),
            .cp0_we(cp0_we[core]),
            .cp0_addr(cp0_addr[core]),
            .cp0_raddr(cp0_addr[core]),
            .cp0_wdata(cp0_wdata[core]),
            .cp0_rdata(),
            .cp0_ready(),
            .cp0_usable(),
            .cp0_tlbop(3'b000),
            .perf_event(8'h00),
            .hw_irq(hw_irq),
            .interrupt_pending(interrupt_pending[core]),
            .exception_req(exception_req[core]),
            .exc_code(CP0_EXC_INT),
            .exc_ce(2'd0),
            .exc_epc(32'h8000_1000 + (core * 32'h100)),
            .exc_bd(1'b0),
            .exc_bad_vaddr_we(1'b0),
            .exc_bad_vaddr('0),
            .exc_tlb_refill(tlb_refill),
            .eret_req(eret_req[core]),
            .exception_vector(exception_vector[core]),
            .exception_taken(exception_taken[core]),
            .tlb_read_entry_hi('0),
            .tlb_read_entry_lo0('0),
            .tlb_read_entry_lo1('0),
            .tlb_read_page_mask('0),
            .tlb_probe_hit(1'b0),
            .tlb_probe_index('0),
            .tlb_we(),
            .tlb_index(),
            .tlb_entry_hi(),
            .tlb_entry_lo0(),
            .tlb_entry_lo1(),
            .tlb_page_mask(),
            .tlb_asid(),
            .o_status_erl(),
            .o_kseg0_cacheable(),
            .o_user_mode(),
            .o_status_cu()
        );
    end

    coprocessor_0 #(
        .PIPELINED_READ(1'b1),
        .CORE_ID(2)
    ) u_pipelined_cp0 (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .cp0_en(pipe_cp0_en),
        .cp0_we(pipe_cp0_we),
        .cp0_addr(pipe_cp0_addr),
        .cp0_raddr(pipe_cp0_raddr),
        .cp0_wdata(pipe_cp0_wdata),
        .cp0_rdata(pipe_cp0_rdata),
        .cp0_ready(),
        .cp0_usable(),
        .cp0_tlbop(pipe_cp0_tlbop),
        .perf_event(8'h00),
        .hw_irq(6'b0),
        .interrupt_pending(),
        .exception_req(1'b0),
        .exc_code(5'b0),
        .exc_ce(2'd0),
        .exc_epc(32'b0),
        .exc_bd(1'b0),
        .exc_bad_vaddr_we(1'b0),
        .exc_bad_vaddr(32'b0),
        .exc_tlb_refill(1'b0),
        .eret_req(1'b0),
        .exception_vector(),
        .exception_taken(),
        .tlb_read_entry_hi(pipe_tlb_read_hi),
        .tlb_read_entry_lo0(pipe_tlb_read_lo),
        .tlb_read_entry_lo1(pipe_tlb_read_lo1),
        .tlb_read_page_mask(pipe_tlb_read_pm),
        .tlb_probe_hit(pipe_tlb_probe_hit),
        .tlb_probe_index(pipe_tlb_probe_index),
        .tlb_we(),
        .tlb_index(),
        .tlb_entry_hi(),
        .tlb_entry_lo0(),
        .tlb_entry_lo1(),
        .tlb_page_mask(),
        .tlb_asid(),
        .o_status_erl(),
        .o_kseg0_cacheable(pipe_kseg0_cacheable),
        .o_user_mode(pipe_user_mode),
        .o_status_cu(pipe_status_cu)
    );

    task automatic check(input string label_text, input bit condition);
        if (condition) begin
            $display("[PASS] %s", label_text);
            pass_count++;
        end else begin
            $display("[FAIL] %s", label_text);
            fail_count++;
        end
    endtask

    task automatic write_status(input int core, input logic [31:0] value);
        @(negedge clk);
        cp0_en[core] = 1'b1;
        cp0_we[core] = 1'b1;
        cp0_addr[core] = CP0_STATUS_ADDR;
        cp0_wdata[core] = value;
        @(posedge clk);
        @(negedge clk);
        cp0_en[core] = 1'b0;
        cp0_we[core] = 1'b0;
    endtask

    task automatic write_cp0(input int core, input logic [7:0] addr, input logic [31:0] value);
        @(negedge clk);
        cp0_en[core] = 1'b1;
        cp0_we[core] = 1'b1;
        cp0_addr[core] = addr;
        cp0_wdata[core] = value;
        @(posedge clk);
        @(negedge clk);
        cp0_en[core] = 1'b0;
        cp0_we[core] = 1'b0;
    endtask

    // Pipelined CP0: one MFC0 (read data registered at the edge) or MTC0, then idle
    task automatic pipe_read(input logic [7:0] addr);
        @(negedge clk);
        pipe_cp0_en = 1'b1;
        pipe_cp0_we = 1'b0;
        pipe_cp0_tlbop = '0;
        pipe_cp0_addr = addr;
        pipe_cp0_raddr = addr;
        @(posedge clk);
        #1ns;
    endtask

    task automatic pipe_write(input logic [7:0] addr, input logic [31:0] value);
        @(negedge clk);
        pipe_cp0_en = 1'b1;
        pipe_cp0_we = 1'b1;
        pipe_cp0_tlbop = '0;
        pipe_cp0_addr = addr;
        pipe_cp0_raddr = addr;
        pipe_cp0_wdata = value;
        @(posedge clk);
        @(negedge clk);
        pipe_cp0_we = 1'b0;
        pipe_cp0_en = 1'b0;
    endtask

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

          @(negedge clk);
          pipe_cp0_en = 1'b1;
          pipe_cp0_we = 1'b1;
          pipe_cp0_addr = {5'd10, 3'd0};
          pipe_cp0_raddr = {5'd10, 3'd0};
          pipe_cp0_wdata = 32'h1234_5678;
          @(posedge clk);
          #1ns;
          // EntryHi keeps VPN2[31:13] and ASID[7:0] (FEAT-051 step 3)
          check("pipelined MFC0 forwards a same-edge MTC0 value (EntryHi mask)", pipe_cp0_rdata == 32'h1234_4078);

          @(negedge clk);
          pipe_cp0_en = 1'b0;
          pipe_cp0_we = 1'b0;
          @(posedge clk);
          #1ns;
          check("pipelined MFC0 returns the registered CP0 value", pipe_cp0_rdata == 32'h1234_4078);

          @(negedge clk);
          pipe_cp0_en = 1'b1;
          pipe_cp0_tlbop = 3'b011;
          pipe_cp0_raddr = {5'd2, 3'd0};
          pipe_tlb_read_lo = 32'h89AB_CDEF;
          @(posedge clk);
          #1ns;
          check("pipelined MFC0 forwards TLBR EntryLo0", pipe_cp0_rdata == 32'h89AB_CDEF);

          @(negedge clk);
          pipe_cp0_raddr = {5'd3, 3'd0};
          pipe_tlb_read_lo1 = 32'h0123_4567;
          @(posedge clk);
          #1ns;
          check("pipelined MFC0 forwards TLBR EntryLo1", pipe_cp0_rdata == 32'h0123_4567);

          @(negedge clk);
          pipe_cp0_raddr = {5'd5, 3'd0};
          pipe_tlb_read_pm = 32'h0001_E000;
          @(posedge clk);
          #1ns;
          check("pipelined MFC0 forwards TLBR PageMask", pipe_cp0_rdata == 32'h0001_E000);

          @(negedge clk);
          pipe_cp0_tlbop = 3'b100;
          pipe_cp0_raddr = {5'd0, 3'd0};
          pipe_tlb_probe_hit = 1'b1;
          pipe_tlb_probe_index = 5'd7;
          @(posedge clk);
          #1ns;
          check("pipelined MFC0 forwards TLBP Index (P = 0, Index[3:0] = 7)",
              pipe_cp0_rdata == 32'h0000_0007);

          @(negedge clk);
          pipe_cp0_en = 1'b0;
          pipe_cp0_tlbop = '0;

          // FEAT-044: PRId, Config and Config1 (defaults: no caches, FPU present, N = 16)
          pipe_read({5'd15, 3'd0});
          check("PRId reads CP0_PRID_VALUE", pipe_cp0_rdata == CP0_PRID_VALUE);
          pipe_read({5'd16, 3'd0});
          check("Config resets to M=1, BE=0, AT=0, AR=1, MT=1, K0=3",
              pipe_cp0_rdata == 32'h8000_0483 && pipe_kseg0_cacheable);
          pipe_read({5'd16, 3'd1});
          check("Config1: MMUSize-1=15, no caches, PC=1, FP=1",
              pipe_cp0_rdata == {1'b0, 6'd15, 18'd0, 7'b0010001});
          pipe_write({5'd16, 3'd0}, 32'hFFFF_FFFA);
          #1ns;
          check("MTC0 Config writes only K0 (same-edge read sees K0=2)",
              pipe_cp0_rdata == 32'h8000_0482);
          pipe_read({5'd16, 3'd0});
          check("Config K0=2 reads back and makes kseg0 uncached",
              pipe_cp0_rdata == 32'h8000_0482 && !pipe_kseg0_cacheable);
          pipe_write({5'd15, 3'd0}, 32'h0000_0000);
          pipe_write({5'd16, 3'd1}, 32'hFFFF_FFFF);
          pipe_read({5'd15, 3'd0});
          check("MTC0 PRId is ignored", pipe_cp0_rdata == CP0_PRID_VALUE);
          pipe_read({5'd16, 3'd1});
          check("MTC0 Config1 is ignored", pipe_cp0_rdata == {1'b0, 6'd15, 18'd0, 7'b0010001});
          pipe_write({5'd16, 3'd0}, 32'h0000_0003);
          #1ns;
          check("Config K0=3 makes kseg0 cacheable again", pipe_kseg0_cacheable);

          // BUG-055: user mode is KSU = 10 with EXL and ERL clear; CU2:CU0 from Status.
          check("Reset: not user mode (ERL set), CU = 0", !pipe_user_mode && pipe_status_cu == 3'b000);
          pipe_write({5'd12, 3'd0}, 32'h3040_0010);   // CU1, CU0, BEV, KSU = user
          #1ns;
          check("Status KSU = user, EXL = ERL = 0: user mode, CU = 011", pipe_user_mode && pipe_status_cu == 3'b011);
          pipe_write({5'd12, 3'd0}, 32'h1040_0012);   // CU0, BEV, KSU = user, EXL
          #1ns;
          check("EXL set: kernel mode, CU = 001", !pipe_user_mode && pipe_status_cu == 3'b001);
          pipe_write({5'd12, 3'd0}, 32'h0040_0008);   // BEV, KSU = supervisor
          #1ns;
          check("KSU = 01 (no supervisor mode): kernel", !pipe_user_mode);
          pipe_write({5'd12, 3'd0}, 32'h0040_0004);   // back to BEV | ERL
          @(negedge clk);
          pipe_cp0_en = 1'b0;
          pipe_cp0_we = 1'b0;

        hw_irq[0] = 1'b1;
        #1ns;
        check("masked IRQ remains pending in neither core", interrupt_pending == 2'b00);

        write_status(0, IRQ0_ENABLE | (32'd1 << CP0_STATUS_BEV_BIT));
        #1ns;
        check("IRQ reaches enabled primary only", interrupt_pending == 2'b01);

        write_status(1, IRQ0_ENABLE | (32'd1 << CP0_STATUS_BEV_BIT));
        #1ns;
        check("broadcast IRQ reaches both enabled cores", interrupt_pending == 2'b11);

        @(negedge clk);
        exception_req = 2'b11;
        #1ns;
        check("both cores select boot general interrupt vector",
              exception_taken == 2'b11
              && exception_vector[0] == 32'hBFC0_0380
              && exception_vector[1] == 32'hBFC0_0380);
        @(posedge clk);
        @(negedge clk);
        exception_req = 2'b00;
        #1ns;
        check("EXL suppresses repeated level interrupt", interrupt_pending == 2'b00);

        eret_req = 2'b11;
        @(posedge clk);
        @(negedge clk);
        eret_req = 2'b00;
        #1ns;
        check("ERET unmasks still-asserted level interrupt", interrupt_pending == 2'b11);

        hw_irq[0] = 1'b0;
        #1ns;
        check("deasserted level clears both pending indications", interrupt_pending == 2'b00);

        // Timer interrupt: Count == Compare sets Cause.TI/IP7; MTC0 Compare clears it.
        write_status(0, IRQ0_ENABLE | (32'd1 << CP0_STATUS_BEV_BIT) | (32'd1 << CP0_STATUS_IM_MSB));
        write_cp0(0, {5'd11, 3'd0}, 32'd40);
        write_cp0(0, {5'd9, 3'd0}, 32'd10);
        #1ns;
        check("timer interrupt is quiet before Count reaches Compare",
              !gen_cp0[0].u_dut.r_cp0.r_cause[CP0_CAUSE_TI_BIT] && interrupt_pending == 2'b00);
        repeat (40) @(posedge clk);
        #1ns;
        check("Count == Compare sets Cause.TI and raises IP7 on the enabled core",
              gen_cp0[0].u_dut.r_cp0.r_cause[CP0_CAUSE_TI_BIT] && interrupt_pending == 2'b01);
        write_cp0(0, {5'd11, 3'd0}, 32'h0000_8000);
        #1ns;
        check("MTC0 Compare clears Cause.TI and the pending timer interrupt",
              !gen_cp0[0].u_dut.r_cp0.r_cause[CP0_CAUSE_TI_BIT] && interrupt_pending == 2'b00);
        write_cp0(0, {5'd13, 3'd0}, 32'h4000_0000);
        #1ns;
        check("MTC0 Cause cannot set the hardware-managed TI bit",
              !gen_cp0[0].u_dut.r_cp0.r_cause[CP0_CAUSE_TI_BIT]);

        // TLB refill vector is used only while Status.EXL is clear.
        write_status(0, 32'd1 << CP0_STATUS_BEV_BIT);
        @(negedge clk);
        tlb_refill = 1'b1;
        exception_req = 2'b01;
        #1ns;
        check("TLB miss with EXL=0 uses the refill vector", exception_vector[0] == 32'hBFC0_0200);
        @(posedge clk);
        @(negedge clk);
        #1ns;
        check("TLB miss with EXL=1 uses the general vector", exception_vector[0] == 32'hBFC0_0380);
        exception_req = 2'b00;
        tlb_refill = 1'b0;

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $fatal(1, "[TEST] FAILED");
        $finish;
    end
endmodule

`default_nettype wire
