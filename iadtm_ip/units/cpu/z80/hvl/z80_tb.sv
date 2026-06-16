//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  z80_tb
// Description:
//   Smoke testbench for the z80 top-level scaffold.
//   Verifies:
//     1) Reset drives opcode fetch from address 0.
//     2) Prefix bytes are consumed as a chain before decode.
//     3) HALT drives o_halt_n low and holds the core in the halt state.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module z80_tb;

    localparam int A = 16;
    localparam int D = 8;
    localparam int TIMEOUT_CYCLES = 512;
    localparam int SW_TIMEOUT_CYCLES = 50000;

    reg          clk;
    reg          rst_n;
    reg          wait_n;
    reg          int_n;
    reg          nmi_n;
    reg          busrq_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         m1_n_o;
    wire         mreq_n_o;
    wire         iorq_n_o;
    wire         rd_n_o;
    wire         wr_n_o;
    wire         rfsh_n_o;
    wire         halt_n_o;
    wire         busak_n_o;
    integer      cycle_count;
    bit          test_done;
    bit          use_sw_image;

    reg [7:0] mem [0:65535];

    task automatic load_mem_init_file(input string init_path);
        integer fd;
        integer r;
        integer addr;
        integer data;
        reg [8*256-1:0] line;

        fd = $fopen(init_path, "r");
        if (fd == 0) begin
            $error("Unable to open software mem init file: %s", init_path);
            $finish;
        end

        while (!$feof(fd)) begin
            line = '0;
            r = $fgets(line, fd);
            if (r != 0) begin
                if ($sscanf(line, "mem[16'h%h] = 8'h%h;", addr, data) == 2)
                    mem[addr[15:0]] = data[7:0];
            end
        end

        $fclose(fd);
    endtask

    z80 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk    ( clk      ),
        .i_rstn   ( rst_n    ),
        .i_wait_n ( wait_n   ),
        .i_int_n  ( int_n    ),
        .i_nmi_n  ( nmi_n    ),
        .i_busrq_n( busrq_n  ),
        .i_dat    ( dat_i    ),
        .o_dat    ( dat_o    ),
        .o_adr    ( adr_o    ),
        .o_m1_n   ( m1_n_o   ),
        .o_mreq_n ( mreq_n_o ),
        .o_iorq_n ( iorq_n_o ),
        .o_rd_n   ( rd_n_o   ),
        .o_wr_n   ( wr_n_o   ),
        .o_rfsh_n ( rfsh_n_o ),
        .o_halt_n ( halt_n_o ),
        .o_busak_n( busak_n_o)
    );

    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!wr_n_o)
            mem[adr_o] <= dat_o;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        integer i;
        integer sw_cycles;
        string sw_mem_init_path;

        rst_n = 1'b0;
        wait_n = 1'b1;
        int_n = 1'b1;
        nmi_n = 1'b1;
        busrq_n = 1'b1;
        cycle_count = 0;
        test_done = 1'b0;
        use_sw_image = $test$plusargs("USE_SW_IMAGE");

        for (i = 0; i < 32; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h2000] = 8'h00;

        // Prefix chain followed by a CB payload byte, then HALT.
        mem[16'h0000] = 8'hDD;
        mem[16'h0001] = 8'hFD;
        mem[16'h0002] = 8'hED;
        mem[16'h0003] = 8'hCB;
        mem[16'h0004] = 8'h76;
        mem[16'h0005] = 8'h76;

        if ($test$plusargs("DUMP")) begin
            $dumpfile("z80_tb.vcd");
            $dumpvars(0, z80_tb);
        end

        #20;
        rst_n = 1'b1;
        $display("[z80_tb] reset released at t=%0t", $time);

        #1;
        if (adr_o !== 16'h0000) begin
            $error("Reset fetch address mismatch. Expected 0000, got %h", adr_o);
            $finish;
        end

        // Verify each prefix fetch is observed in order and the prefix latch tracks it.
        begin
            int idx;
            reg [7:0] expected_opcode;
            reg [7:0] latched_prefix;

            for (idx = 0; idx < 6; idx = idx + 1) begin
                expected_opcode = mem[idx];

                #1;
                if (adr_o !== idx[15:0]) begin
                    $error("Fetch address mismatch at step %0d. Expected %h, got %h", idx, idx[15:0], adr_o);
                    $finish;
                end

                if (dat_i !== expected_opcode) begin
                    $error("Fetch data mismatch at step %0d. Expected %h, got %h", idx, expected_opcode, dat_i);
                    $finish;
                end

                if (idx < 4) begin
                    if (m1_n_o !== 1'b0 || mreq_n_o !== 1'b0 || rd_n_o !== 1'b0 ||
                        wr_n_o !== 1'b1 || iorq_n_o !== 1'b1 || rfsh_n_o !== 1'b0) begin
                        $error("Prefix fetch bus mismatch at step %0d. m1_n=%b mreq_n=%b rd_n=%b wr_n=%b iorq_n=%b rfsh_n=%b",
                               idx, m1_n_o, mreq_n_o, rd_n_o, wr_n_o, iorq_n_o, rfsh_n_o);
                        $finish;
                    end
                end

                @(posedge clk);
                #1;

                // Prefix is retained through decode of the post-prefix opcode and
                // cleared before fetching the following instruction.
                if (idx < 4)
                    latched_prefix = mem[idx];
                else if (idx == 4)
                    latched_prefix = mem[3];
                else
                    latched_prefix = 8'h00;

                if (idx <= 5) begin
                    if (dut.r_prefix_q !== latched_prefix) begin
                        $error("Prefix latch mismatch after step %0d. Expected %h, got %h", idx, latched_prefix, dut.r_prefix_q);
                        $finish;
                    end
                end
            end
        end

        repeat (4) @(posedge clk);
        #1;
        if (halt_n_o !== 1'b0) begin
            $error("HALT mismatch. Expected o_halt_n low after HALT opcode, got %b", halt_n_o);
            $finish;
        end

        if (m1_n_o !== 1'b1 && mreq_n_o !== 1'b1) begin
            $display("[z80_tb] halt bus state: m1_n=%b mreq_n=%b iorq_n=%b rd_n=%b wr_n=%b rfsh_n=%b busak_n=%b",
                     m1_n_o, mreq_n_o, iorq_n_o, rd_n_o, wr_n_o, rfsh_n_o, busak_n_o);
        end

        $display("[z80_tb] prefix/halt smoke pass");

        //-------------------------------------------------------------------------
        // Optional software-image mode
        //-------------------------------------------------------------------------
        if (use_sw_image) begin
            rst_n = 1'b0;
            cycle_count = 0;
            test_done = 1'b0;

            for (i = 0; i < 65536; i = i + 1)
                mem[i] = 8'h00;

            sw_mem_init_path = "sw/out/z80_prog_mem_init.svh";
            if (!$value$plusargs("SW_MEM_INIT=%s", sw_mem_init_path)) begin
            end
            $display("[z80_tb] loading software image from %s", sw_mem_init_path);
            load_mem_init_file(sw_mem_init_path);

            #20;
            rst_n = 1'b1;

            sw_cycles = 0;
            while ((sw_cycles < SW_TIMEOUT_CYCLES) && (halt_n_o !== 1'b0)) begin
                @(posedge clk);
                #1;
                sw_cycles = sw_cycles + 1;
            end

            if (halt_n_o !== 1'b0)
                $fatal(1,
                       "Software image did not reach HALT within %0d cycles (PC=%h A=%h B=%h C=%h)",
                       SW_TIMEOUT_CYCLES, dut.r_pc_q, dut.w_a_q, dut.w_b_q, dut.w_c_q);

            $display("[z80_tb] SW IMAGE TEST PASS (A=%h PC=%h)", dut.w_a_q, dut.r_pc_q);
            test_done = 1'b1;
            $finish;
        end

        //-------------------------------------------------------------------------
        // Directed arithmetic + memory-immediate program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h2000] = 8'h00;

        // 0000: 3E 12    LD A,12
        // 0002: C6 05    ADD A,05  -> 17
        // 0004: D6 02    SUB 02    -> 15
        // 0006: E6 0F    AND 0F    -> 05
        // 0008: F6 10    OR 10     -> 15
        // 000A: EE 05    XOR 05    -> 10
        // 000C: FE 10    CP 10     -> Z=1
        // 000E: 26 20    LD H,20
        // 0010: 2E 00    LD L,00
        // 0012: 36 5A    LD (HL),5A
        // 0014: 7E       LD A,(HL)
        // 0015: 46       LD B,(HL)
        // 0016: 4E       LD C,(HL)
        // 0017: 3E 10    LD A,10
        // 0019: 86       ADD A,(HL)
        // 001A: A6       AND (HL)
        // 001B: B6       OR (HL)
        // 001C: BE       CP (HL)
        // 001D: AE       XOR (HL)
        // 001E: 96       SUB (HL)
        // 001F: 34       INC (HL)
        // 0020: 7E       LD A,(HL)   -> A7
        // 0021: 35       DEC (HL)
        // 0022: 7E       LD A,(HL)   -> A6
        // 0023: 70       LD (HL),B
        // 0024: 7E       LD A,(HL)   -> 5A
        // 0025: 71       LD (HL),C
        // 0026: 7E       LD A,(HL)   -> 5A
        // 0027: 16 A1    LD D,A1
        // 0029: 72       LD (HL),D
        // 002A: 7E       LD A,(HL)   -> A1
        // 002B: 1E C3    LD E,C3
        // 002D: 73       LD (HL),E
        // 002E: 7E       LD A,(HL)   -> C3
        // 002F: 74       LD (HL),H
        // 0030: 7E       LD A,(HL)   -> 20
        // 0031: 75       LD (HL),L
        // 0032: 7E       LD A,(HL)   -> 00
        // 0033: 76       HALT
        mem[16'h0000] = 8'h3E; mem[16'h0001] = 8'h12;
        mem[16'h0002] = 8'hC6; mem[16'h0003] = 8'h05;
        mem[16'h0004] = 8'hD6; mem[16'h0005] = 8'h02;
        mem[16'h0006] = 8'hE6; mem[16'h0007] = 8'h0F;
        mem[16'h0008] = 8'hF6; mem[16'h0009] = 8'h10;
        mem[16'h000A] = 8'hEE; mem[16'h000B] = 8'h05;
        mem[16'h000C] = 8'hFE; mem[16'h000D] = 8'h10;
        mem[16'h000E] = 8'h26; mem[16'h000F] = 8'h20;
        mem[16'h0010] = 8'h2E; mem[16'h0011] = 8'h00;
        mem[16'h0012] = 8'h36; mem[16'h0013] = 8'h5A;
        mem[16'h0014] = 8'h7E;
        mem[16'h0015] = 8'h46;
        mem[16'h0016] = 8'h4E;
        mem[16'h0017] = 8'h3E; mem[16'h0018] = 8'h10;
        mem[16'h0019] = 8'h86;
        mem[16'h001A] = 8'hA6;
        mem[16'h001B] = 8'hB6;
        mem[16'h001C] = 8'hBE;
        mem[16'h001D] = 8'hAE;
        mem[16'h001E] = 8'h96;
        mem[16'h001F] = 8'h34;
        mem[16'h0020] = 8'h7E;
        mem[16'h0021] = 8'h35;
        mem[16'h0022] = 8'h7E;
        mem[16'h0023] = 8'h70;
        mem[16'h0024] = 8'h7E;
        mem[16'h0025] = 8'h71;
        mem[16'h0026] = 8'h7E;
        mem[16'h0027] = 8'h16; mem[16'h0028] = 8'hA1;
        mem[16'h0029] = 8'h72;
        mem[16'h002A] = 8'h7E;
        mem[16'h002B] = 8'h1E; mem[16'h002C] = 8'hC3;
        mem[16'h002D] = 8'h73;
        mem[16'h002E] = 8'h7E;
        mem[16'h002F] = 8'h74;
        mem[16'h0030] = 8'h7E;
        mem[16'h0031] = 8'h75;
        mem[16'h0032] = 8'h7E;
        mem[16'h0033] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (260) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("Directed program did not reach HALT");
            $finish;
        end

        if (dut.w_a_q !== 8'h00) begin
            $error("Accumulator mismatch. Expected 00, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.w_h_q !== 8'h20 || dut.w_l_q !== 8'h00) begin
            $error("HL mismatch. Expected 2000, got %h%h", dut.w_h_q, dut.w_l_q);
            $finish;
        end

        if (dut.w_b_q !== 8'h5A || dut.w_c_q !== 8'h5A) begin
            $error("LD r,(HL) mismatch. Expected B=C=5A, got B=%h C=%h", dut.w_b_q, dut.w_c_q);
            $finish;
        end

        if (mem[16'h2000] !== 8'h00) begin
            $error("Memory write mismatch. Expected mem[2000]=00, got %h", mem[16'h2000]);
            $finish;
        end

        if (dut.w_f_q[1] !== 1'b1) begin
            $error("N flag mismatch after DEC (HL). Expected N=1, got %b", dut.w_f_q[1]);
            $finish;
        end

        if (dut.w_f_q[6] !== 1'b0) begin
            $display("[z80_tb] note: Z flag after final LD A,(HL) is %b", dut.w_f_q[6]);
        end

        //-------------------------------------------------------------------------
        // Directed absolute-address load/store program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h3456] = 8'hA5;

        // 0000: 3E 5C       LD A,5C
        // 0002: 32 56 34    LD (3456),A
        // 0005: 3E 00       LD A,00
        // 0007: 3A 56 34    LD A,(3456)
        // 000A: 76          HALT
        mem[16'h0000] = 8'h3E; mem[16'h0001] = 8'h5C;
        mem[16'h0002] = 8'h32; mem[16'h0003] = 8'h56; mem[16'h0004] = 8'h34;
        mem[16'h0005] = 8'h3E; mem[16'h0006] = 8'h00;
        mem[16'h0007] = 8'h3A; mem[16'h0008] = 8'h56; mem[16'h0009] = 8'h34;
        mem[16'h000A] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (160) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("Absolute-address load/store program did not reach HALT");
            $finish;
        end

        if (mem[16'h3456] !== 8'h5C) begin
            $error("Absolute-address store mismatch. Expected mem[3456]=5C, got %h", mem[16'h3456]);
            $finish;
        end

        if (dut.w_a_q !== 8'h5C) begin
            $error("Absolute-address load mismatch. Expected A=5C, got %h", dut.w_a_q);
            $finish;
        end

        $display("[z80_tb] ABSOLUTE LD TEST PASS");

        //-------------------------------------------------------------------------
        // Directed JP (HL) program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;

        // 0000: 26 00    LD H,00
        // 0002: 2E 08    LD L,08
        // 0004: E9       JP (HL)
        // 0005: 3E 11    LD A,11      (should be skipped)
        // 0007: 76       HALT         (should be skipped)
        // 0008: 3E 66    LD A,66
        // 000A: 76       HALT
        mem[16'h0000] = 8'h26; mem[16'h0001] = 8'h00;
        mem[16'h0002] = 8'h2E; mem[16'h0003] = 8'h08;
        mem[16'h0004] = 8'hE9;
        mem[16'h0005] = 8'h3E; mem[16'h0006] = 8'h11;
        mem[16'h0007] = 8'h76;
        mem[16'h0008] = 8'h3E; mem[16'h0009] = 8'h66;
        mem[16'h000A] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (140) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("JP (HL) program did not reach HALT");
            $finish;
        end

        if (dut.w_a_q !== 8'h66) begin
            $error("JP (HL) accumulator mismatch. Expected 66, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.r_pc_q !== 16'h000B) begin
            $error("JP (HL) PC mismatch. Expected 000B after HALT fetch, got %h", dut.r_pc_q);
            $finish;
        end

        $display("[z80_tb] JP_HL TEST PASS");

        //-------------------------------------------------------------------------
        // Directed DJNZ program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;

        // 0000: 06 03    LD B,03
        // 0002: 3E 20    LD A,20
        // 0004: 3C       INC A
        // 0005: 10 FD    DJNZ -3 (to 0004)
        // 0007: 76       HALT
        mem[16'h0000] = 8'h06; mem[16'h0001] = 8'h03;
        mem[16'h0002] = 8'h3E; mem[16'h0003] = 8'h20;
        mem[16'h0004] = 8'h3C;
        mem[16'h0005] = 8'h10; mem[16'h0006] = 8'hFD;
        mem[16'h0007] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (200) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("DJNZ program did not reach HALT");
            $finish;
        end

        if (dut.w_b_q !== 8'h00) begin
            $error("DJNZ B register mismatch. Expected 00, got %h", dut.w_b_q);
            $finish;
        end

        if (dut.w_a_q !== 8'h23) begin
            $error("DJNZ accumulator mismatch. Expected 23, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.r_pc_q !== 16'h0008) begin
            $error("DJNZ PC mismatch. Expected 0008 after HALT fetch, got %h", dut.r_pc_q);
            $finish;
        end

        $display("[z80_tb] DJNZ TEST PASS");

        //-------------------------------------------------------------------------
        // Directed conditional-branch program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;

        // 0000: 3E 00    LD A,00
        // 0002: FE 00    CP 00      -> Z=1
        // 0004: 20 02    JR NZ,+2   -> not taken
        // 0006: 3E 11    LD A,11
        // 0008: 28 02    JR Z,+2    -> taken (skip LD A,22)
        // 000A: 3E 22    LD A,22
        // 000C: C2 12 00 JP NZ,0012 -> not taken
        // 000F: CA 14 00 JP Z,0014  -> taken
        // 0012: 3E 33    LD A,33
        // 0014: 76       HALT
        mem[16'h0000] = 8'h3E; mem[16'h0001] = 8'h00;
        mem[16'h0002] = 8'hFE; mem[16'h0003] = 8'h00;
        mem[16'h0004] = 8'h20; mem[16'h0005] = 8'h02;
        mem[16'h0006] = 8'h3E; mem[16'h0007] = 8'h11;
        mem[16'h0008] = 8'h28; mem[16'h0009] = 8'h02;
        mem[16'h000A] = 8'h3E; mem[16'h000B] = 8'h22;
        mem[16'h000C] = 8'hC2; mem[16'h000D] = 8'h12; mem[16'h000E] = 8'h00;
        mem[16'h000F] = 8'hCA; mem[16'h0010] = 8'h14; mem[16'h0011] = 8'h00;
        mem[16'h0012] = 8'h3E; mem[16'h0013] = 8'h33;
        mem[16'h0014] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (140) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("Conditional branch program did not reach HALT");
            $finish;
        end

        if (dut.w_a_q !== 8'h11) begin
            $error("Conditional branch accumulator mismatch. Expected 11, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.r_pc_q !== 16'h0015) begin
            $error("Conditional branch PC mismatch. Expected 0015 after HALT fetch, got %h", dut.r_pc_q);
            $finish;
        end

        $display("[z80_tb] CONDITIONAL BRANCH TEST PASS");

        //-------------------------------------------------------------------------
        // Directed LD transfer matrix program (r<->r and (HL) interactions)
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h2010] = 8'h00;

        begin
            int op_idx;
            reg [7:0] rr_ops [0:9];

            rr_ops[0] = 8'h41; // LD B,C
            rr_ops[1] = 8'h53; // LD D,E
            rr_ops[2] = 8'h58; // LD E,B
            rr_ops[3] = 8'h4A; // LD C,D
            rr_ops[4] = 8'h7B; // LD A,E
            rr_ops[5] = 8'h42; // LD B,D
            rr_ops[6] = 8'h4F; // LD C,A
            rr_ops[7] = 8'h57; // LD D,A
            rr_ops[8] = 8'h5A; // LD E,D
            rr_ops[9] = 8'h78; // LD A,B

            // 0000: 06 11    LD B,11
            // 0002: 0E 22    LD C,22
            // 0004: 16 33    LD D,33
            // 0006: 1E 44    LD E,44
            // 0008: 26 20    LD H,20
            // 000A: 2E 10    LD L,10
            // 000C: 3E 77    LD A,77
            // 000E: 77       LD (HL),A   -> mem=77
            // 000F: 4E       LD C,(HL)   -> C=77
            // 0010: 72       LD (HL),D   -> mem=33
            // 0011: 7E       LD A,(HL)   -> A=33
            // 0012-001B: table-driven LD r,r opcodes (no (HL) src/dst)
            // 001C: 75       LD (HL),L   -> mem=10
            // 001D: 46       LD B,(HL)   -> B=10
            // 001E: 70       LD (HL),B   -> mem=10
            // 001F: 7E       LD A,(HL)   -> A=10
            // 0020: 76       HALT
            mem[16'h0000] = 8'h06; mem[16'h0001] = 8'h11;
            mem[16'h0002] = 8'h0E; mem[16'h0003] = 8'h22;
            mem[16'h0004] = 8'h16; mem[16'h0005] = 8'h33;
            mem[16'h0006] = 8'h1E; mem[16'h0007] = 8'h44;
            mem[16'h0008] = 8'h26; mem[16'h0009] = 8'h20;
            mem[16'h000A] = 8'h2E; mem[16'h000B] = 8'h10;
            mem[16'h000C] = 8'h3E; mem[16'h000D] = 8'h77;
            mem[16'h000E] = 8'h77;
            mem[16'h000F] = 8'h4E;
            mem[16'h0010] = 8'h72;
            mem[16'h0011] = 8'h7E;

            for (op_idx = 0; op_idx < 10; op_idx = op_idx + 1)
                mem[16'h0012 + op_idx] = rr_ops[op_idx];

            mem[16'h001C] = 8'h75;
            mem[16'h001D] = 8'h46;
            mem[16'h001E] = 8'h70;
            mem[16'h001F] = 8'h7E;
            mem[16'h0020] = 8'h76;
        end

        #20;
        rst_n = 1'b1;

        repeat (220) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("LD matrix program did not reach HALT");
            $finish;
        end

        if (dut.w_a_q !== 8'h10 || dut.w_b_q !== 8'h10 || dut.w_c_q !== 8'h77 ||
            dut.w_d_q !== 8'h77 || dut.w_e_q !== 8'h77 || dut.w_h_q !== 8'h20 ||
            dut.w_l_q !== 8'h10) begin
            $error("LD matrix register mismatch. A=%h B=%h C=%h D=%h E=%h H=%h L=%h",
                   dut.w_a_q, dut.w_b_q, dut.w_c_q, dut.w_d_q, dut.w_e_q, dut.w_h_q, dut.w_l_q);
            $finish;
        end

        if (mem[16'h2010] !== 8'h10) begin
            $error("LD matrix memory mismatch. Expected mem[2010]=10, got %h", mem[16'h2010]);
            $finish;
        end

        $display("[z80_tb] LD MATRIX TEST PASS");

        //-------------------------------------------------------------------------
        // Stack operations: PUSH/POP/CALL/RET
        //
        // Program layout:
        //   0x0000: 31 FE 3F    LD SP, 0x3FFE
        //   0x0003: 01 34 12    LD BC, 0x1234  (B=0x12, C=0x34)
        //   0x0006: C5          PUSH BC
        //   0x0007: 01 00 00    LD BC, 0x0000  (clear BC to prove POP restores)
        //   0x000A: C1          POP BC         (expect B=0x12, C=0x34)
        //   0x000B: CD 0F 00    CALL 0x000F    (return addr = 0x000E)
        //   0x000E: 76          HALT
        //   0x000F: 3E BB       LD A, 0xBB
        //   0x0011: C9          RET            (jumps to 0x000E)
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;

        mem[16'h0000] = 8'h31; mem[16'h0001] = 8'hFE; mem[16'h0002] = 8'h3F; // LD SP,0x3FFE
        mem[16'h0003] = 8'h01; mem[16'h0004] = 8'h34; mem[16'h0005] = 8'h12; // LD BC,0x1234
        mem[16'h0006] = 8'hC5;                                                 // PUSH BC
        mem[16'h0007] = 8'h01; mem[16'h0008] = 8'h00; mem[16'h0009] = 8'h00; // LD BC,0x0000
        mem[16'h000A] = 8'hC1;                                                 // POP BC
        mem[16'h000B] = 8'hCD; mem[16'h000C] = 8'h0F; mem[16'h000D] = 8'h00; // CALL 0x000F
        mem[16'h000E] = 8'h76;                                                 // HALT
        mem[16'h000F] = 8'h3E; mem[16'h0010] = 8'hBB;                         // LD A,0xBB
        mem[16'h0011] = 8'hC9;                                                 // RET

        #20;
        rst_n = 1'b1;

        repeat (120) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("Stack test: did not reach HALT (A=%h B=%h C=%h SP=%h PC=%h)",
                   dut.w_a_q, dut.w_b_q, dut.w_c_q, dut.w_sp_q, dut.r_pc_q);
            $finish;
        end

        if (dut.w_a_q !== 8'hBB) begin
            $error("Stack test: A mismatch after CALL/RET. Expected BB, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.w_b_q !== 8'h12 || dut.w_c_q !== 8'h34) begin
            $error("Stack test: BC mismatch after PUSH/POP. Expected B=12 C=34, got B=%h C=%h",
                   dut.w_b_q, dut.w_c_q);
            $finish;
        end

        if (dut.w_sp_q !== 16'h3FFE) begin
            $error("Stack test: SP not balanced after CALL/RET. Expected 3FFE, got %h", dut.w_sp_q);
            $finish;
        end

        $display("[z80_tb] STACK TEST PASS");

        test_done = 1'b1;
        $display("[z80_tb] DIRECTED TEST PASS");
        $finish;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_count <= cycle_count + 1;
            if (cycle_count < 8) begin
                $display("[z80_tb] cycle=%0d adr=%h dat_i=%h dat_o=%h m1_n=%b mreq_n=%b iorq_n=%b rd_n=%b wr_n=%b halt_n=%b",
                         cycle_count, adr_o, dat_i, dat_o, m1_n_o, mreq_n_o, iorq_n_o, rd_n_o, wr_n_o, halt_n_o);
            end
            if (cycle_count >= (use_sw_image ? SW_TIMEOUT_CYCLES : TIMEOUT_CYCLES) && !test_done)
                $fatal(1, "z80_tb timeout after %0d cycles",
                       (use_sw_image ? SW_TIMEOUT_CYCLES : TIMEOUT_CYCLES));
        end
    end

endmodule : z80_tb
`default_nettype wire
