//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        apb_bist_sequencer_tb.sv
// Module:      apb_bist_sequencer_tb
// Description: Self-checking bench for apb_bist_sequencer (VER-042). A behavioral APB
//              responder models the two apb_uart slots (a write to TXDATA arrives in
//              RXDATA after a few clocks, as with a loopback jumper; STATUS bit 0 is
//              rx_valid) and the apb_i2c slot (DEV_ADDR, WDATA FIFO, LEN, CTRL start and
//              FIFO reset, STATUS busy/addr_nack/bus_err, RDATA) in front of a one-page
//              EEPROM, with random wait states. Four programs run, each from reset:
//                R1 everything works: uart0, uart1 and i2c pass, nothing fails, done;
//                   the transfers are exactly the documented program (addresses,
//                   directions and write data, polls aside);
//                R2 UART0 never receives: uart0 fails by timeout, the rest pass;
//                R3 UART1 loops back the wrong byte: uart1 fails, the rest pass;
//                R4 the EEPROM NACKs its address: i2c fails, the UARTs pass.
//              Every run checks APB: a setup cycle (PSEL, no PENABLE) before each access,
//              and PADDR, PWRITE and PWDATA held from setup to the end of the access.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module apb_bist_sequencer_tb;

    localparam int A = 9;
    localparam int D = 32;
    localparam logic [7:0] TB = 8'hA5;
    localparam logic [6:0] DEV = 7'h50;
    localparam logic [7:0] MEM_ADDR = 8'h00;

    logic         clk = 1'b0;
    logic         rst_n;
    wire          psel, penable, pwrite;
    wire  [A-1:0] paddr;
    wire  [D-1:0] pwdata;
    logic [D-1:0] prdata;
    logic         pready;
    wire          done, u0_pass, u0_fail, u1_pass, u1_fail, i2c_pass, i2c_fail;

    int errors = 0;
    int checks = 0;

    always #5 clk = ~clk;

    apb_bist_sequencer #(.A(A), .D(D), .TEST_BYTE(TB), .EEPROM_DEV_ADDR(DEV),
                         .EEPROM_MEM_ADDR(MEM_ADDR), .POLL_TIMEOUT(40), .EEPROM_WRITE_WAIT(25)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .o_psel(psel), .o_penable(penable), .o_pwrite(pwrite), .o_paddr(paddr), .o_pwdata(pwdata),
        .i_prdata(prdata), .i_pready(pready), .i_pslverr(1'b0),
        .o_done(done), .o_uart0_pass(u0_pass), .o_uart0_fail(u0_fail),
        .o_uart1_pass(u1_pass), .o_uart1_fail(u1_fail), .o_i2c_pass(i2c_pass), .o_i2c_fail(i2c_fail));

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    //-----------------------------------------------------------------------------------
    // Faults for the current run
    //-----------------------------------------------------------------------------------
    bit fault_u0_silent;     // UART0 never receives
    bit fault_u1_corrupt;    // UART1 loops back TB ^ 8'h01
    bit fault_nack;          // EEPROM answers to a different address

    //-----------------------------------------------------------------------------------
    // Responder state
    //-----------------------------------------------------------------------------------
    logic [7:0] u_rx      [2];
    bit         u_valid   [2];
    int         u_pending [2];     // clocks until a sent byte arrives (0 = none)
    logic [7:0] u_sent    [2];
    logic [6:0] i2c_dev;
    logic [7:0] i2c_fifo [$];
    logic [7:0] i2c_tx_len, i2c_rx_len;
    logic [7:0] i2c_rdata;
    int         i2c_busy;
    bit         i2c_nack;
    logic [7:0] eeprom [256];
    int         wait_left;

    // Transfer log: {write, slot, reg, data}
    typedef struct { bit wr; logic [2:0] slot; logic [5:0] rg; logic [7:0] data; } xfer_t;
    xfer_t log_q [$];

    // Setup-phase capture for the protocol checks
    logic         in_xfer;
    logic [A-1:0] s_addr;
    logic         s_write;
    logic [D-1:0] s_wdata;
    int           proto_bad;

    function automatic logic [D-1:0] read_reg(input logic [2:0] slot, input logic [5:0] rg);
        if (slot <= 3'd1) begin
            case (rg)
                6'h0C:   return {31'd0, u_valid[slot]};
                6'h10:   return {24'd0, u_rx[slot]};
                default: return '0;
            endcase
        end else if (slot == 3'd2) begin
            case (rg)
                6'h00:   return {25'd0, i2c_dev};
                6'h08:   return {24'd0, i2c_rdata};
                6'h10:   return {28'd0, 1'b0, 1'b0, i2c_nack, (i2c_busy != 0)};
                default: return '0;
            endcase
        end
        return '0;
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int k = 0; k < 2; k++) begin u_valid[k] <= 0; u_pending[k] <= 0; u_rx[k] <= 0; end
            i2c_dev <= 0; i2c_fifo.delete(); i2c_tx_len <= 0; i2c_rx_len <= 0; i2c_rdata <= 0;
            i2c_busy <= 0; i2c_nack <= 0; wait_left <= 0; in_xfer <= 0;
        end else begin
            // UART delivery
            for (int k = 0; k < 2; k++) if (u_pending[k] != 0) begin
                u_pending[k] <= u_pending[k] - 1;
                if (u_pending[k] == 1) begin u_rx[k] <= u_sent[k]; u_valid[k] <= 1'b1; end
            end
            // I2C transaction
            if (i2c_busy != 0) begin
                i2c_busy <= i2c_busy - 1;
                if (i2c_busy == 1) begin
                    i2c_nack <= fault_nack ? 1'b1 : (i2c_dev != DEV);
                    if (!(fault_nack || i2c_dev != DEV)) begin
                        if (i2c_tx_len == 8'd2 && i2c_rx_len == 8'd0 && i2c_fifo.size() >= 2)
                            eeprom[i2c_fifo[0]] <= i2c_fifo[1];
                        else if (i2c_tx_len == 8'd1 && i2c_rx_len == 8'd1 && i2c_fifo.size() >= 1)
                            i2c_rdata <= eeprom[i2c_fifo[0]];
                    end
                end
            end
            // APB
            if (psel && !penable) begin
                if (in_xfer) proto_bad++;            // new setup while a transfer is open
                in_xfer <= 1'b1;
                s_addr <= paddr; s_write <= pwrite; s_wdata <= pwdata;
                wait_left <= $urandom_range(0, 2);
            end
            if (psel && penable) begin
                if (!in_xfer || paddr !== s_addr || pwrite !== s_write || (pwrite && pwdata !== s_wdata))
                    proto_bad++;
                if (pready) begin
                    automatic logic [2:0] slot = paddr[8:6];
                    automatic logic [5:0] rg   = paddr[5:0];
                    in_xfer <= 1'b0;
                    log_q.push_back(xfer_t'{wr: pwrite, slot: slot, rg: rg, data: pwdata[7:0]});
                    if (pwrite) begin
                        if (slot <= 3'd1 && rg == 6'h00) begin
                            if (!(slot == 3'd0 && fault_u0_silent)) begin
                                u_sent[slot]    <= (slot == 3'd1 && fault_u1_corrupt) ? (pwdata[7:0] ^ 8'h01) : pwdata[7:0];
                                u_pending[slot] <= 5;
                            end
                        end else if (slot == 3'd2) begin
                            case (rg)
                                6'h00: i2c_dev <= pwdata[6:0];
                                6'h04: i2c_fifo.push_back(pwdata[7:0]);
                                6'h0C: begin
                                    if (pwdata[1]) begin i2c_fifo.delete(); i2c_nack <= 1'b0; end
                                    if (pwdata[0]) i2c_busy <= 12;
                                end
                                6'h18: begin i2c_tx_len <= pwdata[7:0]; i2c_rx_len <= pwdata[15:8]; end
                                default: ;
                            endcase
                        end
                    end else if (slot <= 3'd1 && rg == 6'h10) begin
                        u_valid[slot] <= 1'b0;
                    end
                end else begin
                    wait_left <= wait_left - 1;
                end
            end
        end
    end

    always_comb begin
        pready = !(psel && penable) || (wait_left == 0);
        prdata = (psel && penable) ? read_reg(paddr[8:6], paddr[5:0]) : 32'hDEAD_BEEF;
    end

    //-----------------------------------------------------------------------------------
    // Runs
    //-----------------------------------------------------------------------------------
    task automatic run(input bit u0s, input bit u1c, input bit nk);
        fault_u0_silent = u0s; fault_u1_corrupt = u1c; fault_nack = nk;
        foreach (eeprom[i]) eeprom[i] = 8'h00;
        log_q.delete(); proto_bad = 0;
        rst_n = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        fork
            begin wait (done === 1'b1); end
            begin repeat (20000) @(negedge clk); end
        join_any
        disable fork;
        repeat (3) @(negedge clk);
    endtask

    // The program with polls removed: compare the non-poll transfers in order.
    task automatic check_program(input string tag);
        xfer_t exp [$];
        xfer_t got [$];
        bit ok;
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd0, rg: 6'h00, data: TB});
        exp.push_back(xfer_t'{wr: 1'b0, slot: 3'd0, rg: 6'h10, data: 8'h00});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd1, rg: 6'h00, data: TB});
        exp.push_back(xfer_t'{wr: 1'b0, slot: 3'd1, rg: 6'h10, data: 8'h00});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h00, data: 8'(DEV)});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h0C, data: 8'h02});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h18, data: 8'h02});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h04, data: MEM_ADDR});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h04, data: TB});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h0C, data: 8'h01});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h00, data: 8'(DEV)});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h0C, data: 8'h02});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h18, data: 8'h01});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h04, data: MEM_ADDR});
        exp.push_back(xfer_t'{wr: 1'b1, slot: 3'd2, rg: 6'h0C, data: 8'h01});
        exp.push_back(xfer_t'{wr: 1'b0, slot: 3'd2, rg: 6'h08, data: 8'h00});
        foreach (log_q[i]) if (!(!log_q[i].wr && (log_q[i].rg == 6'h0C || log_q[i].rg == 6'h10) && log_q[i].slot == 2)
                             && !(!log_q[i].wr && log_q[i].rg == 6'h0C)) got.push_back(log_q[i]);
        ok = (got.size() == exp.size());
        if (ok) foreach (exp[i])
            if (got[i].wr !== exp[i].wr || got[i].slot !== exp[i].slot || got[i].rg !== exp[i].rg ||
                (exp[i].wr && got[i].data !== exp[i].data)) ok = 0;
        if (!ok) begin
            $display("  expected %0d transfers, got %0d:", exp.size(), got.size());
            foreach (got[i]) $display("    %s slot %0d reg %h data %h", got[i].wr ? "W" : "R", got[i].slot, got[i].rg, got[i].data);
        end
        check({tag, ": transfers follow the documented program"}, ok);
    endtask

    initial begin
        rst_n = 1'b0;

        run(0, 0, 0);
        check("R1 done", done === 1'b1);
        check("R1 uart0 pass", u0_pass === 1'b1 && u0_fail === 1'b0);
        check("R1 uart1 pass", u1_pass === 1'b1 && u1_fail === 1'b0);
        check("R1 i2c pass",   i2c_pass === 1'b1 && i2c_fail === 1'b0);
        check("R1 EEPROM holds the test byte", eeprom[MEM_ADDR] === TB);
        check($sformatf("R1 APB protocol (%0d violations)", proto_bad), proto_bad == 0);
        check_program("R1");

        run(1, 0, 0);
        check("R2 done", done === 1'b1);
        check("R2 uart0 fails (timeout)", u0_fail === 1'b1 && u0_pass === 1'b0);
        check("R2 uart1 pass", u1_pass === 1'b1 && u1_fail === 1'b0);
        check("R2 i2c pass",   i2c_pass === 1'b1 && i2c_fail === 1'b0);
        check($sformatf("R2 APB protocol (%0d violations)", proto_bad), proto_bad == 0);

        run(0, 1, 0);
        check("R3 done", done === 1'b1);
        check("R3 uart0 pass", u0_pass === 1'b1 && u0_fail === 1'b0);
        check("R3 uart1 fails (wrong byte)", u1_fail === 1'b1 && u1_pass === 1'b0);
        check("R3 i2c pass",   i2c_pass === 1'b1 && i2c_fail === 1'b0);
        check($sformatf("R3 APB protocol (%0d violations)", proto_bad), proto_bad == 0);

        run(0, 0, 1);
        check("R4 done", done === 1'b1);
        check("R4 uarts pass", u0_pass === 1'b1 && u1_pass === 1'b1 && u0_fail === 1'b0 && u1_fail === 1'b0);
        check("R4 i2c fails (NACK)", i2c_fail === 1'b1 && i2c_pass === 1'b0);
        check($sformatf("R4 APB protocol (%0d violations)", proto_bad), proto_bad == 0);

        $display("apb_bist_sequencer_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[apb_bist_sequencer_tb] SIMULATION PASS");
        else begin
            $display("[apb_bist_sequencer_tb] SIMULATION FAIL");
            $fatal(1, "apb_bist_sequencer_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : apb_bist_sequencer_tb
`default_nettype wire
