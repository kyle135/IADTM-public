//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        apb_register_bank_tb.sv
// Module:      apb_register_bank_tb
// Description: Self-checking testbench for apb_register_bank.
//
// Each environment runs one configuration against a cycle-accurate reference model
// written from the map in the module header. An APB master issues random reads and
// writes (random strobes, random address low bits, random idle gaps) to the header
// registers, the reserved words, every REG[i], the first words past the REG block and
// fully random addresses. Every clock i_hw and i_irq_event take random values (events
// are rare, so IRQ_STATUS is seen both set and cleared).
// Checked on every clock, mid-cycle: o_reg, o_wr and o_irq against the model; in every
// access phase PREADY = 1, PSLVERR, and for a read PRDATA.
//   E0: A = 12, NREG = 4, NIRQ = 8, mixed write masks and reset values.
//   E1: A = 8,  NREG = 1, NIRQ = 1, every bit software-owned.
//   E2: A = 12, NREG = 16, NIRQ = 32, every other register read-only.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module apb_register_bank_tb_env
#(  parameter int ENV  = 0,
    parameter int A    = 12,
    parameter int NREG = 4,
    parameter int NIRQ = 8,
    parameter logic [31:0]        ID    = 32'h0,
    parameter logic [31:0]        CAP   = 32'h0,
    parameter logic [NREG*32-1:0] RESET = '0,
    parameter logic [NREG*32-1:0] WMASK = '1,
    parameter int ACCESSES = 20000
)  (output logic done,
    output int   pass_count,
    output int   fail_count
);
    logic               clk = 0, rst_n = 0;
    logic               psel, penable, pwrite;
    logic [A-1:0]       paddr;
    logic [31:0]        pwdata;
    logic [3:0]         pstrb;
    wire                pready, pslverr, irq;
    wire  [31:0]        prdata;
    wire  [NREG*32-1:0] reg_q;
    wire  [NREG-1:0]    wr;
    logic [NREG*32-1:0] hw;
    logic [NIRQ-1:0]    ev;

    always #5 clk = ~clk;

    apb_register_bank #(.A(A), .NREG(NREG), .NIRQ(NIRQ), .ID(ID), .CAP(CAP),
                        .RESET(RESET), .WMASK(WMASK)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_psel(psel), .i_penable(penable),
        .i_pwrite(pwrite), .i_paddr(paddr), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_reg(reg_q), .o_wr(wr), .i_hw(hw), .i_irq_event(ev), .o_irq(irq));

    task automatic check(input bit cond, input string msg);
        if (cond) pass_count++;
        else begin
            fail_count++;
            if (fail_count <= 10) $display("[FAIL] E%0d: %s", ENV, msg);
        end
    endtask

    //   Reference model state
    logic [31:0]     m_reg [NREG];
    logic [NREG-1:0] m_wr;
    logic [NIRQ-1:0] m_status, m_enable;
    logic            m_irq;

    function automatic logic [31:0] bytes(input logic [3:0] strb);
        return {{8{strb[3]}}, {8{strb[2]}}, {8{strb[1]}}, {8{strb[0]}}};
    endfunction

    //   Which register a word address names: -1..-5 header (ID, CAP, STATUS, ENABLE,
    //   RAW), -6 reserved, 0..NREG-1 REG[i], -100 unmapped
    function automatic int which(input logic [A-1:0] adr);
        int w = int'(adr) >> 2;
        if (w <= 4)                    return -1 - w;
        if (w < 8)                     return -6;
        if (w - 8 < NREG)              return w - 8;
        return -100;
    endfunction

    function automatic logic [A-1:0] pick_adr();
        int r = $urandom_range(0, 9);
        int w;
        if (r < 3)      w = $urandom_range(0, 7);
        else if (r < 7) w = 8 + $urandom_range(0, NREG - 1);
        else if (r < 8) w = 8 + NREG + $urandom_range(0, 1);
        else            return A'($urandom);
        return A'(w * 4 + $urandom_range(0, 3));
    endfunction

    initial begin : MASTER
        int           issued, gap, phase, k, clocks;
        bit           acc, wrt;
        logic [A-1:0] adr;
        logic [31:0]  wd, bm, want;
        logic [3:0]   sb;
        logic [NIRQ-1:0] st_next, en_next, s_ev;
        logic [NREG*32-1:0] s_hw;

        done = 0; pass_count = 0; fail_count = 0;
        psel = 0; penable = 0; pwrite = 0; paddr = '0; pwdata = '0; pstrb = '0;
        hw = '0; ev = '0;
        for (int i = 0; i < NREG; i++) m_reg[i] = RESET[i*32 +: 32] & WMASK[i*32 +: 32];
        m_wr = '0; m_status = '0; m_enable = '0; m_irq = 0;
        issued = 0; gap = 0; phase = 0; acc = 0; clocks = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        while (issued < ACCESSES || phase != 0) begin
            @(negedge clk);
            clocks++;
            // Model: apply the clock edge that just passed, with last cycle's inputs
            if (clocks > 1) begin
                m_wr    = '0;
                st_next = m_status;
                en_next = m_enable;
                if (acc && wrt) begin
                    k  = which(adr);
                    bm = bytes(sb);
                    if (k >= 0) begin
                        m_reg[k] = ((m_reg[k] & ~bm) | (wd & bm)) & WMASK[k*32 +: 32];
                        m_wr[k]  = 1'b1;
                    end
                    if (k == -3) st_next = m_status & ~NIRQ'(wd & bm);
                    if (k == -4) en_next = (m_enable & ~NIRQ'(bm)) | NIRQ'(wd & bm);
                end
                st_next  = st_next | s_ev;
                m_status = st_next;
                m_enable = en_next;
                m_irq    = |(st_next & en_next);
            end
            // Drive this cycle
            hw = {NREG{$urandom}};
            ev = ($urandom_range(0, 7) == 0) ? NIRQ'($urandom) & NIRQ'($urandom) : '0;
            case (phase)
                0: begin
                    psel = 0; penable = 0;
                    if (gap > 0) gap--;
                    else if (issued < ACCESSES) begin
                        psel = 1; penable = 0;
                        pwrite = $urandom_range(0, 1);
                        paddr  = pick_adr();
                        pwdata = $urandom;
                        pstrb  = $urandom;
                        issued++;
                        phase  = 1;
                    end
                end
                1: begin
                    penable = 1;
                    phase   = 2;
                end
                default: begin
                    psel = 0; penable = 0;
                    gap   = ($urandom_range(0, 2) == 0) ? $urandom_range(1, 3) : 0;
                    phase = 0;
                    if (gap == 0 && issued < ACCESSES) begin
                        psel = 1; penable = 0;
                        pwrite = $urandom_range(0, 1);
                        paddr  = pick_adr();
                        pwdata = $urandom;
                        pstrb  = $urandom;
                        issued++;
                        phase  = 1;
                    end
                end
            endcase
            #1;
            // Outputs against the model
            for (int i = 0; i < NREG; i++)
                check(reg_q[i*32 +: 32] == m_reg[i],
                      $sformatf("o_reg[%0d] %h, want %h", i, reg_q[i*32 +: 32], m_reg[i]));
            check(wr == m_wr,   $sformatf("o_wr %b, want %b", wr, m_wr));
            check(irq == m_irq, $sformatf("o_irq %0d, want %0d (status %h enable %h)",
                                          irq, m_irq, m_status, m_enable));
            acc = psel && penable;
            wrt = pwrite;
            adr = paddr; wd = pwdata; sb = pstrb;
            s_ev = ev; s_hw = hw;
            if (acc) begin
                k = which(paddr);
                check(pready, "PREADY low");
                check(pslverr == (k == -100),
                      $sformatf("PSLVERR %0d at %h (word %0d)", pslverr, paddr, k));
                if (!pwrite) begin
                    case (k)
                        -1:      want = ID;
                        -2:      want = CAP;
                        -3:      want = 32'(m_status);
                        -4:      want = 32'(m_enable);
                        -5:      want = 32'(ev);
                        -6:      want = '0;
                        -100:    want = '0;
                        default: want = (m_reg[k] & WMASK[k*32 +: 32])
                                      | (hw[k*32 +: 32] & ~WMASK[k*32 +: 32]);
                    endcase
                    check(prdata == want, $sformatf("read %h (word %0d): %h, want %h",
                                                    paddr, k, prdata, want));
                end
            end
        end
        $display("E%0d (A=%0d NREG=%0d NIRQ=%0d): %0d accesses, %0d clocks, %0d PASS, %0d FAIL",
                 ENV, A, NREG, NIRQ, issued, clocks, pass_count, fail_count);
        done = 1;
    end
endmodule

module apb_register_bank_tb;
    localparam int NE = 3;
    logic [NE-1:0] done;
    int            pass [NE];
    int            fail [NE];
    int            total_pass, total_fail;

    apb_register_bank_tb_env #(.ENV(0), .A(12), .NREG(4), .NIRQ(8),
        .ID(32'h1ADC_0001), .CAP(32'h0000_00A5),
        .RESET({32'hDEAD_BEEF, 32'h0000_0001, 32'h8000_0000, 32'h1234_5678}),
        .WMASK({32'hFFFF_FFFF, 32'h0000_0001, 32'hFFFF_0000, 32'h00FF_00FF}))
        u_e0 (done[0], pass[0], fail[0]);
    apb_register_bank_tb_env #(.ENV(1), .A(8), .NREG(1), .NIRQ(1),
        .ID(32'hFFFF_FFFF), .CAP(32'h0), .RESET(32'hA5A5_5A5A), .WMASK(32'hFFFF_FFFF))
        u_e1 (done[1], pass[1], fail[1]);
    apb_register_bank_tb_env #(.ENV(2), .A(12), .NREG(16), .NIRQ(32),
        .ID(32'h0BAD_F00D), .CAP(32'h7),
        .RESET({16{32'h0F0F_0F0F}}),
        .WMASK({8{32'h0000_0000, 32'hFFFF_FFFF}}))
        u_e2 (done[2], pass[2], fail[2]);

    initial begin
        wait (&done);
        total_pass = 0;
        total_fail = 0;
        for (int i = 0; i < NE; i++) begin
            total_pass += pass[i];
            total_fail += fail[i];
        end
        $display("SUMMARY: %0d PASS, %0d FAIL", total_pass, total_fail);
        if (total_fail == 0 && total_pass > 0) $display("[TEST] PASSED");
        else                                   $display("[TEST] FAILED");
        $finish;
    end

    initial begin
        #50ms;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end
endmodule
`default_nettype wire
