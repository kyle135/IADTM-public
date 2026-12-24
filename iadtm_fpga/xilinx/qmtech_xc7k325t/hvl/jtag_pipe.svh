//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        jtag_pipe.svh
//  Description:
//      Inside a bench: its JTAG cable is the program that started it (hvl/jtag_pipe.tcl),
//      over standard input and output. The bench defines `JTAG_BSCAN, the BSCANE2 model's
//      path, and a task other(what, answer) for commands of its own, then calls
//      jtag_pipe(), which returns at Q or when the other end goes. A line in:
//        I <hex>         Update-IR
//        D <bits> <hex>  a DR scan; the answer is the bits out
//        W <ns>          time passes
//        T <ns>          TCK's period
//        Q               the end
//      and one out for each, "= <hex>".
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
    int    pipe_fd;
    function automatic logic [3:0] nibble(input byte c);
        if (c >= "0" && c <= "9") return 4'(c - "0");
        if (c >= "a" && c <= "f") return 4'(c - "a" + 10);
        return 4'(c - "A" + 10);
    endfunction

    task automatic jtag_pipe();
        automatic int    n, bits;
        automatic string what, hex;
        automatic logic [31:0] ir;
        automatic logic [3:0]  v;
        automatic logic [63:0] answer;
        pipe_fd = $fopen("/dev/stdin", "r");
        forever begin
            if ($fscanf(pipe_fd, "%s", what) != 1) break;
            if (what == "Q") break;
            answer = '0;
            case (what)
                "I": begin
                    n = $fscanf(pipe_fd, "%h", ir);
                    if (ir[5:0] == 6'h23) `JTAG_BSCAN.select();
                    else                  `JTAG_BSCAN.deselect();
                end
                "D": begin
                    n = $fscanf(pipe_fd, "%d %s", bits, hex);
                    for (int i = 0; i < bits; i++) begin
                        v = (i / 4 < hex.len()) ? nibble(hex[hex.len() - 1 - i / 4]) : 4'd0;
                        `JTAG_BSCAN.tdi_q.push_back(v[i % 4]);
                    end
                    `JTAG_BSCAN.transfer();
                    $write("= ");
                    for (int i = (bits + 3) / 4 - 1; i >= 0; i--) begin
                        for (int k = 0; k < 4; k++)
                            v[k] = (4 * i + k < bits) ? `JTAG_BSCAN.tdo_q[4 * i + k] : 1'b0;
                        $write("%h", v);
                    end
                    $display("");
                end
                "W": begin n = $fscanf(pipe_fd, "%d", bits); #(bits); end
                "T": begin n = $fscanf(pipe_fd, "%d", bits); `JTAG_BSCAN.tck_ns = real'(bits); end
                default: other(what, answer);
            endcase
            if (what != "D") $display("= %h", answer);
            $fflush();
        end
    endtask
