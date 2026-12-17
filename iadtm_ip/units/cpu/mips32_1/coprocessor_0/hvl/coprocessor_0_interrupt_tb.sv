// Author: Kyle D. Gilsdorf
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
    bit [1:0] exc_nmi = '0;
    bit [1:0] exc_srst = '0;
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

    // IntCtl.VS values the architecture defines: 32, 64, 128, 256 and 512 bytes per vector
    localparam logic [4:0] VS_LEGAL [5] = '{5'h01, 5'h02, 5'h04, 5'h08, 5'h10};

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
            .exc_nmi(exc_nmi[core]),
            .exc_soft_reset(exc_srst[core]),
            .eret_req(eret_req[core]),
        .exc_ejtag(1'b0), .exc_ejtag_cause(6'd0), .deret_req(1'b0), .o_debug_dm(), .o_debug_sst(), .o_debug_lsnm(), .i_probtrap(1'b0),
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
            .o_status_cu(),
            .ll_paddr(32'h0000_0000),
            .watch_hit(3'b000),
            .watch_defer(1'b0)
        );
    end

    bit       pipe_exl_or_erl, pipe_watch_deferred;   // Watch (FEAT-051 step 5)
    bit [2:0] pipe_watch_hit   = '0;
    bit       pipe_watch_defer = 1'b0;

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
        .exc_nmi(1'b0),
        .exc_soft_reset(1'b0),
        .eret_req(1'b0),
        .exc_ejtag(1'b0), .exc_ejtag_cause(6'd0), .deret_req(1'b0), .o_debug_dm(), .o_debug_sst(), .o_debug_lsnm(), .i_probtrap(1'b0),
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
        .o_status_cu(pipe_status_cu),
        .ll_paddr(32'h0000_0000),
        .o_exl_or_erl(pipe_exl_or_erl),
        .o_watch_deferred(pipe_watch_deferred),
        .watch_hit(pipe_watch_hit),
        .watch_defer(pipe_watch_defer)
    );


    // Shadow register sets (FEAT-051 step 4): four sets, read like the core reads CP0
    // (PIPELINED_READ), and two sets for the field widths
    bit        s4_en = 1'b0;
    bit        s4_we = 1'b0;
    bit [7:0]  s4_addr = '0;
    bit [31:0] s4_wdata = '0;
    bit [5:0]  s4_irq = '0;
    bit        s4_exc = 1'b0;
    bit [4:0]  s4_code = CP0_EXC_SYS;
    bit        s4_eret = 1'b0;
    bit        s4_nmi = 1'b0;
    bit        s4_srst = 1'b0;
    wire [31:0] s4_rdata;
    wire [31:0] s4_vector;
    wire [1:0]  s4_css;
    wire [1:0]  s4_pss;
    bit        s2_we = 1'b0;
    bit [7:0]  s2_addr = '0;
    bit [31:0] s2_wdata = '0;
    wire [31:0] s2_rdata;
    // EIC (FEAT-051 step 4): gen_srs[2] is a four-set CP0 with EIC_ENABLE. The s4_* tasks
    // drive it instead of gen_srs[0] while s_eic is set.
    bit        s_eic = 1'b0;
    bit [3:0]  s4_eicss = '0;
    int        eic_acks = 0;

    for (genvar k = 0; k < 3; k++) begin : gen_srs
        localparam int SETS = (k == 1) ? 2 : 4;
        wire           sel  = (k == 0) ? !s_eic : s_eic;
        coprocessor_0 #(
            .PIPELINED_READ(k != 1),
            .CORE_ID(3 + k),
            .SHADOW_SETS(SETS),
            .EIC_ENABLE(k == 2)
        ) u_srs (
            .i_clk(clk),
            .i_rst_n(rst_n),
            .cp0_en((k != 1) ? (s4_en && sel) : s2_we),
            .cp0_we((k != 1) ? s4_we : s2_we),
            .cp0_addr((k != 1) ? s4_addr : s2_addr),
            .cp0_raddr((k != 1) ? s4_addr : s2_addr),
            .cp0_wdata((k != 1) ? s4_wdata : s2_wdata),
            .cp0_rdata(),
            .cp0_ready(),
            .cp0_usable(),
            .cp0_tlbop(3'b000),
            .perf_event(8'h00),
            .hw_irq((k != 1) ? s4_irq : 6'd0),
            .interrupt_pending(),
            .exception_req((k != 1) && sel && s4_exc),
            .exc_code(s4_code),
            .exc_ce(2'd0),
            .exc_epc(32'h8000_2000),
            .exc_bd(1'b0),
            .exc_bad_vaddr_we(1'b0),
            .exc_bad_vaddr('0),
            .exc_tlb_refill(1'b0),
            .exc_nmi((k != 1) && sel && s4_nmi),
            .exc_soft_reset((k != 1) && sel && s4_srst),
            .eret_req((k != 1) && sel && s4_eret),
        .exc_ejtag(1'b0), .exc_ejtag_cause(6'd0), .deret_req(1'b0), .o_debug_dm(), .o_debug_sst(), .o_debug_lsnm(), .i_probtrap(1'b0),
            .exception_vector(),
            .exception_taken(),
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
            .o_status_cu(),
            .o_status_fr(),
            .o_srs_css(),
            .o_srs_pss(),
            .eic_ss((k == 2) ? s4_eicss : 4'd0),
            .o_eic_local(),
            .o_eic_ack(),
            .ll_paddr(32'h0000_0000),
            .watch_hit(3'b000),
            .watch_defer(1'b0)
        );
    end
    assign s4_rdata  = s_eic ? gen_srs[2].u_srs.cp0_rdata        : gen_srs[0].u_srs.cp0_rdata;
    assign s4_vector = s_eic ? gen_srs[2].u_srs.exception_vector : gen_srs[0].u_srs.exception_vector;
    assign s4_css    = s_eic ? gen_srs[2].u_srs.o_srs_css        : gen_srs[0].u_srs.o_srs_css;
    assign s4_pss    = s_eic ? gen_srs[2].u_srs.o_srs_pss        : gen_srs[0].u_srs.o_srs_pss;
    always @(posedge clk) if (gen_srs[2].u_srs.o_eic_ack) eic_acks++;
    assign s2_rdata  = gen_srs[1].u_srs.cp0_rdata;

    // Four-set CP0: MTC0, MFC0 (read data registered at the edge), one exception, one ERET
    task automatic s4_write(input logic [7:0] addr, input logic [31:0] value);
        @(negedge clk);
        s4_en = 1'b1; s4_we = 1'b1; s4_addr = addr; s4_wdata = value;
        @(posedge clk);
        @(negedge clk);
        s4_en = 1'b0; s4_we = 1'b0;
    endtask
    task automatic s4_read(input logic [7:0] addr);
        @(negedge clk);
        s4_en = 1'b1; s4_we = 1'b0; s4_addr = addr;
        @(posedge clk);
        #1ns;
        @(negedge clk);
        s4_en = 1'b0;
        #1ns;
    endtask
    // An exception with code `code` (an interrupt takes its vector from Cause/IntCtl);
    // `vec` returns the vector on its cycle
    task automatic s4_exception(input logic [4:0] code, output logic [31:0] vec);
        @(negedge clk);
        s4_exc = 1'b1; s4_code = code;
        #1ns;
        vec = s4_vector;
        @(posedge clk);
        @(negedge clk);
        s4_exc = 1'b0;
        #1ns;
    endtask
    task automatic s4_do_eret();
        @(negedge clk);
        s4_eret = 1'b1;
        @(posedge clk);
        @(negedge clk);
        s4_eret = 1'b0;
        #1ns;
    endtask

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
          check("Config1: M=1, MMUSize-1=15, no caches, PC=1, WR=1, FP=1",
              pipe_cp0_rdata == {1'b1, 6'd15, 18'd0, 7'b0011001});
          // FEAT-051 step 4: Config2 says only that Config3 follows; Config3.VInt = 1
          pipe_read({5'd16, 3'd2});
          check("Config2: M=1, no L2 or L3", pipe_cp0_rdata == 32'h8000_0000);
          pipe_read({5'd16, 3'd3});
          check("Config3: VInt=1, VEIC=0, M=0", pipe_cp0_rdata == 32'h0000_0020);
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
          check("MTC0 Config1 is ignored", pipe_cp0_rdata == {1'b1, 6'd15, 18'd0, 7'b0011001});
          pipe_write({5'd16, 3'd2}, 32'h0000_0000);
          pipe_write({5'd16, 3'd3}, 32'hFFFF_FFFF);
          pipe_read({5'd16, 3'd2});
          check("MTC0 Config2 is ignored", pipe_cp0_rdata == 32'h8000_0000);
          pipe_read({5'd16, 3'd3});
          check("MTC0 Config3 is ignored", pipe_cp0_rdata == 32'h0000_0020);

          // FEAT-051 step 4: IntCtl. IPTI and IPPCI read 7 (the timer and the performance
          // counter interrupt share IP7); only VS[9:5] is writable.
          pipe_read({5'd12, 3'd1});
          check("IntCtl resets to IPTI=7, IPPCI=7, VS=0", pipe_cp0_rdata == 32'hFC00_0000);
          pipe_write({5'd12, 3'd1}, 32'h0000_0000);
          pipe_write({5'd12, 3'd1}, 32'hFFFF_FFFF);
          #1ns;
          check("MTC0 IntCtl writes only VS (same-edge read)", pipe_cp0_rdata == 32'hFC00_03E0);
          pipe_read({5'd12, 3'd1});
          check("IntCtl VS=0x1F reads back; IPTI and IPPCI stay 7", pipe_cp0_rdata == 32'hFC00_03E0);
          pipe_write({5'd12, 3'd1}, 32'h0000_0000);
          pipe_read({5'd12, 3'd1});
          check("MTC0 IntCtl 0 cannot clear IPTI or IPPCI", pipe_cp0_rdata == 32'hFC00_0000);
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

          // FEAT-051 step 5: WatchLo is all writable; WatchHi keeps G, ASID and Mask, and its
          // status bits are set by watch_hit and cleared by writing 1. watch_defer sets
          // Cause.WP; o_watch_deferred asks for the exception once EXL and ERL are clear.
          pipe_write({5'd18, 3'd0}, 32'hFFFF_FFFF);
          pipe_read({5'd18, 3'd0});
          check("WatchLo: VAddr, I, R, W all read back", pipe_cp0_rdata == 32'hFFFF_FFFF);
          pipe_write({5'd19, 3'd0}, 32'hFFFF_FFF8);
          pipe_read({5'd19, 3'd0});
          check("WatchHi: M = 0; G, ASID, Mask read back; status clear", pipe_cp0_rdata == 32'h40FF_0FF8);
          @(negedge clk); pipe_watch_hit = 3'b101;
          @(negedge clk); pipe_watch_hit = 3'b000;
          pipe_read({5'd19, 3'd0});
          check("WatchHi: watch_hit sets I and W", pipe_cp0_rdata == 32'h40FF_0FFD);
          pipe_write({5'd19, 3'd0}, 32'h4000_0004);
          #1ns;
          check("WatchHi: writing 1 to I clears I only (same-edge read)", pipe_cp0_rdata == 32'h4000_0001);
          pipe_read({5'd19, 3'd0});
          check("WatchHi: W stays until written with 1", pipe_cp0_rdata == 32'h4000_0001);
          pipe_write({5'd19, 3'd0}, 32'h0000_0007);
          pipe_read({5'd19, 3'd0});
          check("WatchHi: writing 1s clears every status bit", pipe_cp0_rdata == 32'h0000_0000);
          @(negedge clk); pipe_watch_defer = 1'b1;
          @(negedge clk); pipe_watch_defer = 1'b0;
          pipe_read({5'd13, 3'd0});
          check("watch_defer sets Cause.WP; ERL holds the exception back",
              pipe_cp0_rdata[CP0_CAUSE_WP_BIT] && pipe_exl_or_erl && !pipe_watch_deferred);
          pipe_write({5'd12, 3'd0}, 32'h0040_0002);   // BEV | EXL
          #1ns;
          check("EXL alone holds the deferred Watch back", pipe_exl_or_erl && !pipe_watch_deferred);
          pipe_write({5'd12, 3'd0}, 32'h0040_0000);   // BEV
          #1ns;
          check("EXL and ERL clear with WP: the deferred Watch is requested", !pipe_exl_or_erl && pipe_watch_deferred);
          pipe_write({5'd13, 3'd0}, 32'h0000_0000);
          pipe_read({5'd13, 3'd0});
          check("MTC0 Cause clears WP and the request", !pipe_cp0_rdata[CP0_CAUSE_WP_BIT] && !pipe_watch_deferred);
          pipe_write({5'd18, 3'd0}, 32'h0000_0000);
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

        // FEAT-051 step 4: vectored interrupts (MIPS32 PRA Vol III 6.1.1.2). With Cause.IV = 1,
        // Status.BEV = 0 and IntCtl.VS != 0 an interrupt goes to EBase + 0x200 + VN * VS * 32,
        // where VN is the highest pending and enabled line: HW5 = 7 ... HW0 = 2, SW1 = 1, SW0 = 0.
        @(negedge clk);
        exception_req = 2'b00;
        eret_req = 2'b01;                                        // leave the refill test's EXL
        @(posedge clk);
        @(negedge clk);
        eret_req = 2'b00;
        write_cp0(0, {5'd15, 3'd1}, 32'h8001_0000);              // EBase 0x8001_0000
        write_status(0, 32'h0000_FF01);                          // IM all, IE, BEV = 0
        write_cp0(0, {5'd13, 3'd0}, 32'd1 << CP0_CAUSE_IV_BIT);  // Cause.IV
        hw_irq = 6'b000001;
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("IV=1, VS=0: compatibility vector EBase + 0x200", exception_vector[0] == 32'h8001_0200);
        exception_req = 2'b00;
        hw_irq = 6'b000000;

        foreach (VS_LEGAL[v]) begin
            bit ok;
            logic [31:0] want;
            ok = 1'b1;
            write_cp0(0, {5'd12, 3'd1}, {22'd0, VS_LEGAL[v], 5'd0});
            for (int vn = 0; vn < 8; vn++) begin
                // SW0/SW1 through Cause.IP[1:0]; HW lines through hw_irq
                write_cp0(0, {5'd13, 3'd0}, (32'd1 << CP0_CAUSE_IV_BIT)
                                            | ((vn < 2) ? (32'd1 << (8 + vn)) : 32'd0));
                hw_irq = (vn >= 2) ? (6'd1 << (vn - 2)) : 6'd0;
                @(negedge clk);
                exception_req = 2'b01;
                #1ns;
                want = 32'h8001_0200 + vn * VS_LEGAL[v] * 32;
                if (exception_vector[0] !== want) begin
                    ok = 1'b0;
                    $display("       VS=%0d VN=%0d: vector %h, want %h", VS_LEGAL[v], vn,
                             exception_vector[0], want);
                end
                exception_req = 2'b00;
            end
            check($sformatf("VS=%0d: VN 0..7 vector to EBase + 0x200 + VN*%0d", VS_LEGAL[v],
                            VS_LEGAL[v] * 32), ok);
        end

        // VS = 8 (256-byte spacing) for the priority and compatibility cases
        write_cp0(0, {5'd12, 3'd1}, 32'd8 << 5);
        write_cp0(0, {5'd13, 3'd0}, (32'd1 << CP0_CAUSE_IV_BIT) | (32'd3 << 8));
        hw_irq = 6'b000101;                                      // HW2 and HW0, with SW1 and SW0
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("highest pending line wins: HW2 (VN 4)", exception_vector[0] == 32'h8001_0600);
        exception_req = 2'b00;
        write_status(0, 32'h0000_EF01);                          // mask HW2 (IM4)
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("masked line is skipped: HW0 (VN 2)", exception_vector[0] == 32'h8001_0400);
        exception_req = 2'b00;
        write_status(0, 32'h0000_E301);                          // mask HW2, HW0 (IM4, IM2)
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("software interrupt SW1 is VN 1", exception_vector[0] == 32'h8001_0300);
        exception_req = 2'b00;
        write_status(0, 32'h0040_FF01);                          // BEV = 1
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("BEV=1: VS ignored, BEV interrupt vector 0xBFC0_0400",
              exception_vector[0] == 32'hBFC0_0400);
        exception_req = 2'b00;
        write_status(0, 32'h0000_FF01);
        write_cp0(0, {5'd13, 3'd0}, 32'd3 << 8);                 // IV = 0
        @(negedge clk);
        exception_req = 2'b01;
        #1ns;
        check("IV=0: VS ignored, general vector EBase + 0x180", exception_vector[0] == 32'h8001_0180);
        exception_req = 2'b00;
        hw_irq = 6'b000000;
        write_cp0(0, {5'd13, 3'd0}, 32'd0);
        write_cp0(0, {5'd12, 3'd1}, 32'd0);

        // FEAT-051 step 4: NMI and soft reset (MIPS32 PRA Vol III 6.2.2, 6.2.3). Both go to
        // 0xBFC0_0000 with ErrorEPC = the restart PC and Status BEV = 1, TS = 0, ERL = 1;
        // NMI sets Status.NMI, a soft reset Status.SR. Neither touches EPC, Cause or EXL.
        write_cp0(0, {5'd14, 3'd0}, 32'h1234_5670);              // EPC
        write_cp0(0, {5'd13, 3'd0}, 32'h8000_0300);              // Cause: BD, IP1, IP0
        write_status(0, 32'h0020_FF01);                          // TS, IM, IE; EXL = BEV = ERL = 0
        begin
            logic [31:0] cause_before;
            cause_before = gen_cp0[0].u_dut.r_cp0.r_cause;
            @(negedge clk);
            exception_req = 2'b01;
            exc_nmi = 2'b01;
            #1ns;
            check("NMI vectors to 0xBFC0_0000", exception_taken[0] && exception_vector[0] == 32'hBFC0_0000);
            @(posedge clk);
            @(negedge clk);
            exception_req = 2'b00;
            exc_nmi = 2'b00;
            #1ns;
            check("NMI: Status NMI=1, SR=0, BEV=1, ERL=1, TS=0; EXL stays 0, IE and IM kept",
                  gen_cp0[0].u_dut.r_cp0.r_status == 32'h0048_FF05);
            check("NMI: ErrorEPC = the restart PC", gen_cp0[0].u_dut.r_cp0.r_errorepc == 32'h8000_1000);
            check("NMI: EPC and Cause (BD, ExcCode) unchanged",
                  gen_cp0[0].u_dut.r_cp0.r_epc == 32'h1234_5670
                  && gen_cp0[0].u_dut.r_cp0.r_cause == cause_before);
        end
        @(negedge clk);
        eret_req = 2'b01;
        #1ns;
        check("ERET after NMI returns to ErrorEPC", exception_vector[0] == 32'h8000_1000);
        @(posedge clk);
        @(negedge clk);
        eret_req = 2'b00;
        #1ns;
        check("ERET after NMI clears ERL only",
              gen_cp0[0].u_dut.r_cp0.r_status == 32'h0048_FF01);
        write_status(0, 32'h0018_0000);                          // try to set SR, keep NMI
        #1ns;
        check("MTC0 Status cannot set SR; NMI written 1 stays 1",
              gen_cp0[0].u_dut.r_cp0.r_status[20:19] == 2'b01);
        write_status(0, 32'h0000_0000);
        #1ns;
        check("MTC0 Status 0 clears NMI", gen_cp0[0].u_dut.r_cp0.r_status[20:19] == 2'b00);
        write_status(0, 32'h0008_0000);
        #1ns;
        check("MTC0 Status cannot set NMI", gen_cp0[0].u_dut.r_cp0.r_status[20:19] == 2'b00);

        write_cp0(0, {5'd16, 3'd0}, 32'd2);                      // Config.K0 = 2 (uncached)
        write_cp0(0, {5'd25, 3'd0}, 32'h0000_001F);              // PerfCtl0: IE, U, S, K, EXL
        write_cp0(0, {5'd25, 3'd2}, 32'h0000_0050);              // PerfCtl1: event 2, IE
        write_status(0, 32'h0000_0001);
        @(negedge clk);
        exception_req = 2'b01;
        exc_srst = 2'b01;
        #1ns;
        check("soft reset vectors to 0xBFC0_0000", exception_taken[0] && exception_vector[0] == 32'hBFC0_0000);
        @(posedge clk);
        @(negedge clk);
        exception_req = 2'b00;
        exc_srst = 2'b00;
        #1ns;
        check("soft reset: Status SR=1, NMI=0, BEV=1, ERL=1",
              gen_cp0[0].u_dut.r_cp0.r_status == 32'h0050_0005);
        check("soft reset: ErrorEPC = the restart PC", gen_cp0[0].u_dut.r_cp0.r_errorepc == 32'h8000_1000);
        check("soft reset: Config.K0 back to 3", gen_cp0[0].u_dut.r_cp0.r_config_k0 == 3'd3);
        check("soft reset: PerfCtl0/1 IE cleared, other fields kept",
              gen_cp0[0].u_dut.r_cp0.r_perfctl0 == 11'h00F && gen_cp0[0].u_dut.r_cp0.r_perfctl1 == 11'h040);
        write_cp0(0, {5'd25, 3'd0}, 32'd0);
        write_cp0(0, {5'd25, 3'd2}, 32'd0);
        write_status(0, 32'h0000_0000);
        #1ns;
        check("MTC0 Status 0 clears SR", gen_cp0[0].u_dut.r_cp0.r_status[20:19] == 2'b00);


        //-------------------------------------------------------------------------------
        // Shadow register sets (FEAT-051 step 4)
        //-------------------------------------------------------------------------------
        begin : SRS
            logic [31:0] v;
            // One set (the default): SRSCtl and SRSMap read 0 and absorb writes
            pipe_read({5'd12, 3'd2});
            check("SRS one set: SRSCtl reads 0 (HSS = 0)", pipe_cp0_rdata == 32'h0);
            pipe_write({5'd12, 3'd2}, 32'hFFFF_FFFF);
            pipe_write({5'd12, 3'd3}, 32'hFFFF_FFFF);
            pipe_read({5'd12, 3'd2});
            check("SRS one set: MTC0 SRSCtl all ones still reads 0", pipe_cp0_rdata == 32'h0);
            pipe_read({5'd12, 3'd3});
            check("SRS one set: MTC0 SRSMap all ones still reads 0", pipe_cp0_rdata == 32'h0);

            // Two sets: every set field is one bit wide
            @(negedge clk);
            s2_we = 1'b1; s2_addr = {5'd12, 3'd2}; s2_wdata = 32'hFFFF_FFFF;
            @(posedge clk);
            @(negedge clk);
            s2_addr = {5'd12, 3'd3};
            @(posedge clk);
            @(negedge clk);
            s2_we = 1'b0; s2_addr = {5'd12, 3'd2};
            #1ns;
            check("SRS two sets: SRSCtl = HSS 1, ESS 1, PSS 1, CSS 0", s2_rdata == 32'h0400_1040);
            s2_addr = {5'd12, 3'd3};
            #1ns;
            check("SRS two sets: SRSMap all ones reads SSVn = 1", s2_rdata == 32'h1111_1111);

            // Four sets
            s4_read({5'd12, 3'd2});
            check("SRS four sets: SRSCtl resets to HSS = 3, all sets 0", s4_rdata == 32'h0C00_0000);
            s4_read({5'd12, 3'd3});
            check("SRS four sets: SRSMap resets to 0", s4_rdata == 32'h0);
            // Same-edge read of the value written (the core's MTC0 then MFC0)
            @(negedge clk);
            s4_en = 1'b1; s4_we = 1'b1; s4_addr = {5'd12, 3'd2}; s4_wdata = 32'hFFFF_FFFF;
            @(posedge clk);
            #1ns;
            check("SRS MTC0 SRSCtl all ones: same-edge read 0x0C00_30C0 (CSS, HSS read-only)",
                  s4_rdata == 32'h0C00_30C0);
            @(negedge clk);
            s4_addr = {5'd12, 3'd3}; s4_wdata = 32'hFEDC_BA98;
            @(posedge clk);
            #1ns;
            check("SRS MTC0 SRSMap: same-edge read keeps two bits of each SSV", s4_rdata == 32'h3210_3210);
            @(negedge clk);
            s4_en = 1'b0; s4_we = 1'b0;
            s4_read({5'd12, 3'd3});
            check("SRS SRSMap reads back 0x3210_3210", s4_rdata == 32'h3210_3210);
            check("SRS reset: CSS = 0 and PSS = 3 on the outputs", s4_css == 2'd0 && s4_pss == 2'd3);

            // Reset state has BEV and ERL set: an exception switches nothing
            s4_write({5'd12, 3'd2}, 32'h0000_2000);               // ESS = 2, PSS = 0
            s4_exception(CP0_EXC_SYS, v);
            check("SRS exception with BEV and ERL set keeps CSS 0", s4_css == 2'd0 && s4_pss == 2'd0);
            s4_write({5'd12, 3'd0}, 32'h0000_0000);               // BEV = ERL = EXL = 0
            s4_exception(CP0_EXC_SYS, v);
            check("SRS exception: CSS = ESS (2), PSS = old CSS (0)", s4_css == 2'd2 && s4_pss == 2'd0);
            s4_read({5'd12, 3'd2});
            check("SRS SRSCtl reads ESS 2, PSS 0, CSS 2", s4_rdata == 32'h0C00_2002);
            s4_write({5'd12, 3'd2}, 32'h0000_1000);               // ESS = 1
            s4_exception(CP0_EXC_SYS, v);
            check("SRS nested exception (EXL set) switches nothing", s4_css == 2'd2 && s4_pss == 2'd0);
            s4_do_eret();
            check("SRS ERET: CSS = PSS (0), EXL cleared",
                  s4_css == 2'd0 && !gen_srs[0].u_srs.r_cp0.r_status[CP0_STATUS_EXL_BIT]);

            // Vectored interrupt: IV, VS = 1, HW3 (IP5) pending and enabled, SSV5 = 3
            s4_write({5'd13, 3'd0}, 32'h0080_0000);               // Cause.IV
            s4_write({5'd12, 3'd1}, 32'h0000_0020);               // IntCtl.VS = 1
            s4_write({5'd12, 3'd2}, 32'h0000_1040);               // ESS = 1, PSS = 1
            s4_write({5'd12, 3'd0}, 32'h0000_2001);               // IM5, IE
            @(negedge clk);
            s4_irq = 6'b00_1000;
            s4_exception(CP0_EXC_INT, v);
            check("SRS vectored interrupt 5: vector EBase + 0x200 + 5 * 32",
                  v == 32'h8000_02A0);
            // SRSMap 0x3210_3210: SSV5 = 1 (bits 21:20); CSS = 1, PSS = 0
            check("SRS vectored interrupt 5: CSS = SRSMap.SSV5 (1), PSS = 0", s4_css == 2'd1 && s4_pss == 2'd0);
            s4_irq = 6'b00_0000;
            s4_do_eret();
            check("SRS ERET from the interrupt: CSS back to 0", s4_css == 2'd0);
            // IV with VS = 0: one vector, and the handler's set is ESS
            s4_write({5'd12, 3'd1}, 32'h0000_0000);
            s4_write({5'd12, 3'd2}, 32'h0000_3000);               // ESS = 3
            s4_write({5'd12, 3'd0}, 32'h0000_2001);
            @(negedge clk);
            s4_irq = 6'b00_1000;
            s4_exception(CP0_EXC_INT, v);
            check("SRS interrupt with VS = 0: vector 0x8000_0200, CSS = ESS (3)",
                  v == 32'h8000_0200 && s4_css == 2'd3 && s4_pss == 2'd0);
            s4_irq = 6'b00_0000;
            // ERET with BEV set leaves CSS (PRA: the restore needs BEV = 0)
            s4_write({5'd12, 3'd0}, 32'h0040_0002);               // BEV, EXL
            s4_do_eret();
            check("SRS ERET with BEV set leaves CSS 3", s4_css == 2'd3);
            s4_write({5'd12, 3'd0}, 32'h0000_0000);
            // ERL set: neither the exception nor the ERET (which clears ERL) switches
            s4_write({5'd12, 3'd2}, 32'h0000_2000 | (32'd3 << 6)); // ESS = 2, PSS = 3
            s4_write({5'd12, 3'd0}, 32'h0000_0004);               // ERL
            s4_exception(CP0_EXC_SYS, v);
            check("SRS exception with ERL set switches nothing", s4_css == 2'd3 && s4_pss == 2'd3);
            s4_write({5'd12, 3'd2}, 32'h0000_2000);               // PSS = 0
            s4_write({5'd12, 3'd0}, 32'h0000_0004);               // ERL only
            s4_do_eret();
            check("SRS ERET that clears ERL leaves CSS 3", s4_css == 2'd3);
            // NMI keeps the sets; a soft reset clears them
            @(negedge clk);
            s4_exc = 1'b1; s4_nmi = 1'b1;
            @(posedge clk);
            @(negedge clk);
            s4_exc = 1'b0; s4_nmi = 1'b0;
            #1ns;
            check("SRS NMI keeps CSS 3, ESS 2", s4_css == 2'd3 && gen_srs[0].u_srs.r_cp0.r_srs_ess == 2'd2);
            @(negedge clk);
            s4_exc = 1'b1; s4_srst = 1'b1;
            @(posedge clk);
            @(negedge clk);
            s4_exc = 1'b0; s4_srst = 1'b0;
            #1ns;
            s4_read({5'd12, 3'd2});
            check("SRS soft reset: SRSCtl back to HSS = 3, all sets 0", s4_rdata == 32'h0C00_0000 && s4_css == 2'd0);
            s4_read({5'd12, 3'd3});
            check("SRS soft reset: SRSMap 0", s4_rdata == 32'h0);
        end : SRS

        // EIC option (FEAT-051 step 4). gen_srs[0] has no EIC; gen_srs[2] has EIC and four sets.
        begin : EIC
            logic [31:0] vec;
            s4_read({5'd16, 3'd3});
            check("EIC off: Config3 = 0x20 (VInt, no VEIC)", s4_rdata == 32'h0000_0020);
            s_eic = 1'b1;
            s4_read({5'd16, 3'd3});
            check("EIC: Config3 = 0x60 (VInt, VEIC)", s4_rdata == 32'h0000_0060);
            // Compatibility mode (IV = 0): hw_irq lines and IM work as before
            s4_write({5'd12, 3'd0}, 32'h0000_0401);          // IE, IM2
            s4_irq = 6'b000001;
            #1ns;
            check("EIC compatibility: HW0 with IM2 is pending", gen_srs[2].u_srs.interrupt_pending);
            s4_irq = 6'b000010;
            #1ns;
            check("EIC compatibility: HW1 masked", !gen_srs[2].u_srs.interrupt_pending);
            // EIC mode: VS = 1 (32 bytes), IV, BEV = 0; IPL = 5
            s4_write({5'd12, 3'd1}, 32'h0000_0020);
            s4_write({5'd13, 3'd0}, 32'h0080_0000);
            s4_write({5'd12, 3'd0}, (32'd5 << 10) | 32'h1);
            s4_irq = 6'd5;
            #1ns;
            check("EIC: RIPL 5 = IPL 5 is not pending", !gen_srs[2].u_srs.interrupt_pending);
            s4_irq = 6'd6;
            #1ns;
            check("EIC: RIPL 6 > IPL 5 is pending", gen_srs[2].u_srs.interrupt_pending);
            s4_read({5'd13, 3'd0});
            check("EIC: Cause.RIPL reads 0 until an EIC interrupt is taken", s4_rdata[15:10] == 6'd0);
            // Software interrupt IP0 goes out to the controller, not into the core
            s4_irq = 6'd0;
            s4_write({5'd12, 3'd0}, (32'd5 << 10) | 32'h0000_0101); // IM0 too
            s4_write({5'd13, 3'd0}, 32'h0080_0100);                  // IV, IP0
            #1ns;
            check("EIC: IP0 goes out on o_eic_local", gen_srs[2].u_srs.o_eic_local[1:0] == 2'b01);
            // Count passed Compare (0) long ago, so Cause.TI is set: it goes out, not into IP7
            s4_read({5'd13, 3'd0});
            check("EIC: the timer (TI) goes out on o_eic_local, Cause[15:10] stays RIPL 0",
                  s4_rdata[30] && gen_srs[2].u_srs.o_eic_local[2] && s4_rdata[15:10] == 6'd0);
            check("EIC: IP0 alone is not pending in the core", !gen_srs[2].u_srs.interrupt_pending);
            s4_write({5'd13, 3'd0}, 32'h0080_0000);
            // RIPL 37, controller set 2, ESS 1: vector 0x200 + 37*32 = 0x6A0, CSS = 2
            s4_write({5'd12, 3'd2}, 32'h0000_1000);                  // ESS = 1
            s4_irq = 6'd37; s4_eicss = 4'd2;
            #1ns;
            s4_read({5'd12, 3'd2});
            check("EIC: SRSCtl.EICSS reads 0 until an EIC interrupt is taken", s4_rdata[21:18] == 4'd0);
            s4_exception(CP0_EXC_INT, vec);
            check("EIC: RIPL 37, VS 32 bytes vectors to 0x8000_06A0", vec == 32'h8000_06A0);
            s4_irq = 6'd0; s4_eicss = 4'd0;                         // the acknowledge moved the controller on
            s4_read({5'd13, 3'd0});
            check("EIC: Cause.RIPL holds the level taken, 37", s4_rdata[15:10] == 6'd37);
            s4_read({5'd12, 3'd2});
            check("EIC: SRSCtl.EICSS holds the set taken, 2", s4_rdata[21:18] == 4'd2);
            check("EIC: the take is acknowledged once", eic_acks == 1);
            check("EIC: handler runs in set EICSS 2, PSS 0", s4_css == 2'd2 && s4_pss == 2'd0);
            s4_do_eret();
            check("EIC: ERET restores set 0", s4_css == 2'd0);
            // RIPL 63 with VS = 512 bytes: 0x200 + 63*512 = 0x8000, the widest offset; set 3
            s4_write({5'd12, 3'd1}, 32'h0000_0200);
            s4_write({5'd12, 3'd0}, 32'h0000_0001);                  // IE, IPL 0
            s4_irq = 6'd63; s4_eicss = 4'd3;
            s4_read({5'd13, 3'd0});
            check("EIC: a new request does not change Cause.RIPL before it is taken", s4_rdata[15:10] == 6'd37);
            s4_exception(CP0_EXC_INT, vec);
            check("EIC: RIPL 63, VS 512 bytes vectors to 0x8000_8000", vec == 32'h8000_8000);
            s4_read({5'd13, 3'd0});
            check("EIC: Cause.RIPL now 63", s4_rdata[15:10] == 6'd63);
            check("EIC: handler runs in set 3, ack 2", s4_css == 2'd3 && eic_acks == 2);
            s4_do_eret();
            // Not an interrupt: general vector, set ESS 1, no acknowledge
            s4_exception(CP0_EXC_SYS, vec);
            check("EIC: SYSCALL uses 0x180 and ESS 1, no ack",
                  vec == 32'h8000_0180 && s4_css == 2'd1 && eic_acks == 2);
            s4_do_eret();
            // BEV = 1 leaves EIC mode: the single interrupt vector, no set change, no ack
            s4_write({5'd12, 3'd0}, 32'h0040_0001);                  // BEV, IE, IPL 0
            s4_irq = 6'd1;                                          // HW0, IM2 clear
            #1ns;
            check("EIC: BEV = 1 is compatibility mode (HW0 masked by IM2)", !gen_srs[2].u_srs.interrupt_pending);
            s4_exception(CP0_EXC_INT, vec);
            check("EIC: BEV = 1 interrupt uses 0xBFC0_0400, no ack, set 0",
                  vec == 32'hBFC0_0400 && eic_acks == 2 && s4_css == 2'd0);
            s4_irq = 6'd0; s4_eicss = 4'd0;
            s_eic = 1'b0;
        end : EIC

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $fatal(1, "[TEST] FAILED");
        $finish;
    end
endmodule

`default_nettype wire
