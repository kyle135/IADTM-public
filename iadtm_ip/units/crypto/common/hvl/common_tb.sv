// Author: Kyle D. Gilsdorf

`timescale 1ns/1ps
`default_nettype none

module common_tb;

    localparam int N32  = 32;
    localparam int Ns32 = $clog2(N32);
    localparam int N16  = 16;
    localparam int Ns16 = $clog2(N16);

    bit  [N32-1:0] ror32_x, shl_x, shr_x;
    bit  [Ns32-1:0] ror32_y, shl_y, shr_y;
    bit  [N16-1:0] ror16_x;
    bit  [Ns16-1:0] ror16_y;
    bit  [N32-1:0] maj_x, maj_y, maj_z;
    bit  [N32-1:0] ch_x, ch_y, ch_z;
    wire [N32-1:0] ror32_act, shl_act, shr_act, maj_act, ch_act;
    wire [N16-1:0] ror16_act;

    integer checks;
    integer fails;

    ror #(N32) u_ror32 (.x(ror32_x), .y(ror32_y), .o_ror(ror32_act));
    ror #(N16) u_ror16 (.x(ror16_x), .y(ror16_y), .o_ror(ror16_act));
    shl #(N32) u_shl   (.x(shl_x),   .y(shl_y),   .o_shl(shl_act));
    shr #(N32) u_shr   (.x(shr_x),   .y(shr_y),   .o_shr(shr_act));
    maj #(N32) u_maj   (.x(maj_x),   .y(maj_y),   .z(maj_z), .o_maj(maj_act));
    ch  #(N32) u_ch    (.x(ch_x),    .y(ch_y),    .z(ch_z),  .o_ch(ch_act));

    task automatic check_equal32;
        input [8*20-1:0] name;
        input [31:0] actual;
        input [31:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                $error("[ERROR][%0s] actual=0x%08x expected=0x%08x", name, actual, expected);
                fails = fails + 1;
            end
        end
    endtask

    task automatic check_equal16;
        input [8*20-1:0] name;
        input [15:0] actual;
        input [15:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                $error("[ERROR][%0s] actual=0x%04x expected=0x%04x", name, actual, expected);
                fails = fails + 1;
            end
        end
    endtask

    task automatic run_sha_known_vectors;
        begin
            // Known SHA-style directed vectors for ch/maj.
            ch_x = 32'h6a09e667; ch_y = 32'hbb67ae85; ch_z = 32'h3c6ef372; #1;
            check_equal32("ch_vec0", ch_act, 32'h3e67b715);
            maj_x = 32'h6a09e667; maj_y = 32'hbb67ae85; maj_z = 32'h3c6ef372; #1;
            check_equal32("maj_vec0", maj_act, 32'h3a6fe667);

            ch_x = 32'h510e527f; ch_y = 32'h9b05688c; ch_z = 32'h1f83d9ab; #1;
            check_equal32("ch_vec1", ch_act, 32'h1f85c98c);
            maj_x = 32'h510e527f; maj_y = 32'h9b05688c; maj_z = 32'h1f83d9ab; #1;
            check_equal32("maj_vec1", maj_act, 32'h1b0758af);
        end
    endtask

    task automatic run_shift_rotate_sweep;
        int i;
        reg [31:0] expected32;
        reg [15:0] expected16;
        begin
            ror32_x = 32'h1234_5678;
            shl_x   = 32'h1234_5678;
            shr_x   = 32'h1234_5678;

            for (i = 0; i < N32; i = i + 1) begin
                ror32_y = i[Ns32-1:0];
                shl_y   = i[Ns32-1:0];
                shr_y   = i[Ns32-1:0];
                #1;
                expected32 = (ror32_x >> i) | (ror32_x << (N32 - i));
                check_equal32("ror32_sweep", ror32_act, expected32);
                check_equal32("shl32_sweep", shl_act, (shl_x << i));
                check_equal32("shr32_sweep", shr_act, (shr_x >> i));
            end

            ror16_x = 16'hA55A;
            for (i = 0; i < N16; i = i + 1) begin
                ror16_y = i[Ns16-1:0];
                #1;
                expected16 = (ror16_x >> i) | (ror16_x << (N16 - i));
                check_equal16("ror16_param", ror16_act, expected16);
            end

            // Spot checks for known rotates.
            ror32_x = 32'h1234_5678;
            ror32_y = 4; #1; check_equal32("ror32_k4", ror32_act, 32'h8123_4567);
            ror32_y = 8; #1; check_equal32("ror32_k8", ror32_act, 32'h7812_3456);
            ror32_y = 31; #1; check_equal32("ror32_k31", ror32_act, 32'h2468_acf0);
        end
    endtask

    task automatic run_random_ch_maj_checks;
        int i;
        reg [31:0] gld_ch;
        reg [31:0] gld_maj;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                ch_x  = $urandom;
                ch_y  = $urandom;
                ch_z  = $urandom;
                maj_x = $urandom;
                maj_y = $urandom;
                maj_z = $urandom;
                #1;

                gld_ch  = ch_z ^ (ch_x & (ch_y ^ ch_z));
                gld_maj = ((maj_x | maj_y) & maj_z) | (maj_x & maj_y);
                check_equal32("ch_rand", ch_act, gld_ch);
                check_equal32("maj_rand", maj_act, gld_maj);
            end
        end
    endtask

    initial begin : STIMULUS_BLOCK
        checks = 0;
        fails  = 0;

        run_shift_rotate_sweep();
        run_sha_known_vectors();
        run_random_ch_maj_checks();

        if (fails == 0)
            $display("SIMULATION PASS (%0d checks)", checks);
        else
            $fatal(1, "SIMULATION FAIL (%0d/%0d checks failed)", fails, checks);

        $finish;
    end : STIMULUS_BLOCK

endmodule : common_tb

`default_nettype wire
