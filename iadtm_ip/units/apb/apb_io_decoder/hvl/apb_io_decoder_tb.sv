//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        apb_io_decoder_tb.sv
// Module:      apb_io_decoder_tb
// Description: Self-checking bench for apb_io_decoder (VER-042), default map: seven
//              segment $20xx (s0), PS/2 $21xx (s1), VGA $22xx (s2). The decoder is
//              combinational, so every case is applied and checked after a settle
//              delay against a reference model:
//                T1 each window's first, middle and last address selects only its
//                   slave, forwards the window offset, and muxes that slave's PRDATA,
//                   PREADY and PSLVERR;
//                T2 addresses outside the three windows select nothing, forward the
//                   address unchanged, read 0 with PREADY 1, and flag PSLVERR only
//                   while PSEL is high;
//                T3 PSEL low selects nothing;
//                T4 PENABLE, PWRITE, PPROT, PWDATA and PSTRB pass straight through;
//                T5 4000 random addresses, controls and slave responses.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module apb_io_decoder_tb;

    localparam int A = 16;
    localparam int D = 32;

    logic             psel, penable, pwrite;
    logic [A-1:0]     paddr;
    logic [2:0]       pprot;
    logic [D-1:0]     pwdata;
    logic [D/8-1:0]   pstrb;
    wire              pready, pslverr;
    wire  [D-1:0]     prdata;
    wire  [A-1:0]     o_paddr;
    wire  [2:0]       o_pprot;
    wire              o_penable, o_pwrite;
    wire  [D-1:0]     o_pwdata;
    wire  [D/8-1:0]   o_pstrb;
    wire  [2:0]       s_psel;
    logic [D-1:0]     s_prdata  [3];
    logic [2:0]       s_pready, s_pslverr;

    int errors = 0;
    int checks = 0;

    apb_io_decoder #(.A(A), .D(D)) dut (
        .i_psel(psel), .i_penable(penable), .i_pwrite(pwrite), .i_paddr(paddr),
        .i_pprot(pprot), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_paddr(o_paddr), .o_pprot(o_pprot), .o_penable(o_penable), .o_pwrite(o_pwrite),
        .o_pwdata(o_pwdata), .o_pstrb(o_pstrb),
        .s0_psel(s_psel[0]), .s0_prdata(s_prdata[0]), .s0_pready(s_pready[0]), .s0_pslverr(s_pslverr[0]),
        .s1_psel(s_psel[1]), .s1_prdata(s_prdata[1]), .s1_pready(s_pready[1]), .s1_pslverr(s_pslverr[1]),
        .s2_psel(s_psel[2]), .s2_prdata(s_prdata[2]), .s2_pready(s_pready[2]), .s2_pslverr(s_pslverr[2]));

    localparam logic [A-1:0] BASE [3] = '{16'h2000, 16'h2100, 16'h2200};

    // Reference: which slave (or -1) an access selects.
    function automatic int slave_of(input logic sel, input logic [A-1:0] a);
        if (!sel) return -1;
        for (int k = 0; k < 3; k++) if ((a & 16'hFF00) == BASE[k]) return k;
        return -1;
    endfunction

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin
            errors++;
            if (errors <= 20) $display("[FAIL] %s (psel=%b paddr=%h)", name, psel, paddr);
        end
    endtask

    task automatic apply_and_check(input string tag);
        int k;
        #1;
        k = slave_of(psel, paddr);
        check({tag, ": slave selects"}, s_psel === ((k < 0) ? 3'b000 : 3'(1 << k)));
        check({tag, ": forwarded address"}, o_paddr === ((k < 0) ? paddr : paddr - BASE[k]));
        if (k >= 0) begin
            check({tag, ": PRDATA from slave"},  prdata  === s_prdata[k]);
            check({tag, ": PREADY from slave"},  pready  === s_pready[k]);
            check({tag, ": PSLVERR from slave"}, pslverr === s_pslverr[k]);
        end else begin
            check({tag, ": unmapped PRDATA 0"},  prdata  === '0);
            check({tag, ": unmapped PREADY 1"},  pready  === 1'b1);
            check({tag, ": unmapped PSLVERR = PSEL"}, pslverr === psel);
        end
        check({tag, ": pass-through"}, o_penable === penable && o_pwrite === pwrite &&
              o_pprot === pprot && o_pwdata === pwdata && o_pstrb === pstrb);
    endtask

    // Questa 2021.1 with +acc gives X/Z bits for a size cast applied straight to
    // $urandom or $urandom_range (3'($urandom()) here stopped the run at time 0 with
    // "zero action code"). Cast a wrapper, or use $urandom_range uncast.
    function automatic int unsigned urand();
        return $urandom();
    endfunction

    task automatic randomize_slaves();
        for (int k = 0; k < 3; k++) s_prdata[k] = $urandom();
        s_pready  = $urandom_range(0, 7);
        s_pslverr = $urandom_range(0, 7);
    endtask

    initial begin
        psel = 0; penable = 0; pwrite = 0; paddr = '0; pprot = '0; pwdata = '0; pstrb = '0;
        randomize_slaves();

        // T1 window edges and middle
        psel = 1'b1;
        for (int k = 0; k < 3; k++) begin
            for (int off = 0; off < 256; off += 85) begin   // 0, 85, 170, 255
                randomize_slaves();
                paddr = BASE[k] + A'(off);
                apply_and_check($sformatf("T1 slave %0d offset %0d", k, off));
            end
            paddr = BASE[k] + 16'h00FF; randomize_slaves();
            apply_and_check($sformatf("T1 slave %0d last byte", k));
        end

        // T2 unmapped: just below, just above, and far away
        begin
            logic [A-1:0] un [6] = '{16'h1FFF, 16'h2300, 16'h0000, 16'hFFFF, 16'h3000, 16'h12FF};
            for (int i = 0; i < 6; i++) begin
                paddr = un[i]; randomize_slaves();
                psel = 1'b1; apply_and_check("T2 unmapped, PSEL high");
                psel = 1'b0; apply_and_check("T2 unmapped, PSEL low");
            end
        end

        // T3 PSEL low inside a window
        psel = 1'b0;
        for (int k = 0; k < 3; k++) begin
            paddr = BASE[k] + 16'h0010; randomize_slaves();
            apply_and_check($sformatf("T3 PSEL low, window %0d", k));
        end

        // T4 pass-through with every control pattern
        psel = 1'b1; paddr = 16'h2104;
        for (int n = 0; n < 16; n++) begin
            penable = n[0]; pwrite = n[1]; pprot = 3'(n); pwdata = $urandom(); pstrb = 4'(n);
            apply_and_check("T4 pass-through");
        end

        // T5 random
        for (int n = 0; n < 4000; n++) begin
            psel    = ($urandom_range(0, 9) != 0);
            penable = $urandom_range(0, 1);
            pwrite  = $urandom_range(0, 1);
            pprot   = $urandom();
            pwdata  = $urandom();
            pstrb   = $urandom();
            // Half the addresses near the windows, half anywhere.
            paddr   = (n % 2) ? A'(urand()) : (16'h1F00 + A'(urand() % 32'h0500));
            randomize_slaves();
            apply_and_check("T5 random");
        end

        $display("apb_io_decoder_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[apb_io_decoder_tb] SIMULATION PASS");
        else begin
            $display("[apb_io_decoder_tb] SIMULATION FAIL");
            $fatal(1, "apb_io_decoder_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : apb_io_decoder_tb
`default_nettype wire
