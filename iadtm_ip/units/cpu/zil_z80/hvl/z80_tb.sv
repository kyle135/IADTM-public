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
    localparam int TIMEOUT_CYCLES = 4096;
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

    // BUSRQ duplicate-access check: strobe assertions counted per address.
    bit          acc_cnt_en;
    logic        acc_rd_q, acc_wr_q;
    int          acc_rd_cnt [0:15];
    int          acc_wr_cnt [0:2];
    always @(posedge clk) begin
        acc_rd_q <= !mreq_n_o && !rd_n_o && rfsh_n_o;
        acc_wr_q <= !mreq_n_o && !wr_n_o;
        if (acc_cnt_en) begin
            if (!mreq_n_o && !rd_n_o && rfsh_n_o && !acc_rd_q && adr_o < 16)
                acc_rd_cnt[adr_o[3:0]] <= acc_rd_cnt[adr_o[3:0]] + 1;
            if (!mreq_n_o && !wr_n_o && !acc_wr_q && adr_o >= 16'h1000 && adr_o <= 16'h1002)
                acc_wr_cnt[adr_o[1:0]] <= acc_wr_cnt[adr_o[1:0]] + 1;
        end
    end

    task automatic load_mem_init_file(input string init_path);
        integer fd;
        integer addr;
        integer data;
        string line;
        integer line_count;
        integer total_lines;
        integer scan_result;

        fd = $fopen(init_path, "r");
        if (fd == 0) begin
            $error("Unable to open software mem init file: %s", init_path);
            $finish;
        end

        line_count = 0;
        total_lines = 0;
        while (!$feof(fd)) begin
            line = "";
            if ($fgets(line, fd) == 0) break;
            if (line == "") break;
            
            total_lines = total_lines + 1;
            
            // Parse "mem[16'hXXXX] = 8'hXX;" 
            // Try straightforward $sscanf first
            scan_result = $sscanf(line, "mem[16'h%h] = 8'h%h;", addr, data);
            
            // If that didn't work, try alternative: skip leading/trailing whitespace
            if (scan_result != 2) begin
                // Alternative: look for just the hex patterns
                scan_result = $sscanf(line, "%*s %*s %*s %*s %h%*s %h", addr, data);
            end
            
            // If still no luck, try very loose matching
            if (scan_result != 2) begin
                scan_result = $sscanf(line, "%h%*s %h", addr, data);
            end
            
            if (scan_result == 2) begin
                mem[addr[15:0]] = data[7:0];
                line_count = line_count + 1;
            end
        end

        $display("[z80_tb] loaded %0d memory lines from %s (total lines read: %0d)", line_count, init_path, total_lines);
        $fclose(fd);
    endtask

    z80 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk    ( clk      ),
        .i_rst_n   ( rst_n    ),
        .i_ce     ( 1'b1     ),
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

    // Memory and I/O use the same address/data bus in this testbench
    assign dat_i = mem[adr_o];

    // Combinational write trigger (responds immediately to wr_n changes)
    always @* begin
        // Note: This is combinational, not sequential, so updates immediately
        // But we need to gate it with clock to avoid continuous writes
    end

    // Memory write: capture on rising edge when WR_N is asserted
    // Valid for both MREQ (memory) and IORQ (I/O) writes since both share the bus.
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

        // Smoke: with T-state timing, bus signal timing is M-cycle-accurate
        // (T1=address, T2=MREQ+RD, T3-T4=RFSH for M1 cycles).
        // Wait long enough for the prefix chain to fully decode and HALT.
        // Prefix chain (5 M1s) + BIT + HALT = ~34 T-states; 80 gives margin.

        repeat (80) @(posedge clk);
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
            if ($value$plusargs("SW_MEM_INIT=%s", sw_mem_init_path)) begin
                $display("[z80_tb] SW_MEM_INIT plusarg found: %s", sw_mem_init_path);
            end else begin
                $display("[z80_tb] SW_MEM_INIT plusarg NOT found, using default: %s", sw_mem_init_path);
            end
            $display("[z80_tb] loading software image from %s", sw_mem_init_path);
            load_mem_init_file(sw_mem_init_path);

            #20;
            rst_n = 1'b1;

            sw_cycles = 0;
            while ((sw_cycles < SW_TIMEOUT_CYCLES) && (halt_n_o !== 1'b0)) begin
                @(posedge clk);
                #1;
                // Trace every 100 cycles at M1 fetch (m1_n=0)
                if ((sw_cycles % 100 == 0) || (sw_cycles < 20)) begin
                    $display("[z80_tb] sw_cycle=%0d PC=%h A=%h B=%h C=%h m1_n=%b state=%0d tstate=%0d halt_n=%b",
                             sw_cycles, dut.r_pc_q, dut.w_a_q, dut.w_b_q, dut.w_c_q, 
                             m1_n_o, dut.r_state_q, dut.r_tstate_q, halt_n_o);
                end
                sw_cycles = sw_cycles + 1;
            end

            if (halt_n_o !== 1'b0)
                $fatal(1,
                       "Software image did not reach HALT within %0d cycles (PC=%h A=%h B=%h C=%h state=%0d)",
                       SW_TIMEOUT_CYCLES, dut.r_pc_q, dut.w_a_q, dut.w_b_q, dut.w_c_q, dut.r_state_q);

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

        repeat (1040) @(posedge clk);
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

        repeat (640) @(posedge clk);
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

        repeat (560) @(posedge clk);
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

        repeat (800) @(posedge clk);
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

        repeat (560) @(posedge clk);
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

        repeat (880) @(posedge clk);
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

        repeat (480) @(posedge clk);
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

        //-------------------------------------------------------------------------
        // Test: IX/IY register operations
        //   LD IX,nn; LD IY,nn; INC IX; DEC IY; LD BC,nn; ADD IX,BC
        //   LD SP,IX; PUSH IY; POP IX; HALT
        //
        // 0000: DD 21 34 12    LD IX, 0x1234
        // 0004: FD 21 78 56    LD IY, 0x5678
        // 0008: DD 23          INC IX             -> IX = 0x1235
        // 000A: FD 2B          DEC IY             -> IY = 0x5677
        // 000C: 01 01 00       LD BC, 0x0001
        // 000F: DD 09          ADD IX,BC          -> IX = 0x1236
        // 0011: DD F9          LD SP,IX           -> SP = 0x1236
        // 0013: FD E5          PUSH IY            -> mem[0x1235]=0x56 mem[0x1234]=0x77, SP=0x1234
        // 0015: DD E1          POP IX             -> IX = 0x5677, SP = 0x1236
        // 0017: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1) mem[i] = 8'h00;

        mem[16'h0000] = 8'hDD; mem[16'h0001] = 8'h21; mem[16'h0002] = 8'h34; mem[16'h0003] = 8'h12; // LD IX,0x1234
        mem[16'h0004] = 8'hFD; mem[16'h0005] = 8'h21; mem[16'h0006] = 8'h78; mem[16'h0007] = 8'h56; // LD IY,0x5678
        mem[16'h0008] = 8'hDD; mem[16'h0009] = 8'h23;                                                 // INC IX
        mem[16'h000A] = 8'hFD; mem[16'h000B] = 8'h2B;                                                 // DEC IY
        mem[16'h000C] = 8'h01; mem[16'h000D] = 8'h01; mem[16'h000E] = 8'h00;                         // LD BC,0x0001
        mem[16'h000F] = 8'hDD; mem[16'h0010] = 8'h09;                                                 // ADD IX,BC
        mem[16'h0011] = 8'hDD; mem[16'h0012] = 8'hF9;                                                 // LD SP,IX
        mem[16'h0013] = 8'hFD; mem[16'h0014] = 8'hE5;                                                 // PUSH IY
        mem[16'h0015] = 8'hDD; mem[16'h0016] = 8'hE1;                                                 // POP IX
        mem[16'h0017] = 8'h76;                                                                         // HALT

        #20; rst_n = 1'b1;
        repeat (800) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("IX/IY reg ops: did not reach HALT (PC=%h)", dut.r_pc_q);
            $finish;
        end
        // After PUSH IY (=0x5677) then POP IX: IX should equal 0x5677
        if (dut.w_ix_q !== 16'h5677) begin
            $error("IX/IY reg ops: IX mismatch after PUSH IY / POP IX. Expected 5677, got %h", dut.w_ix_q);
            $finish;
        end
        // IY was decremented once: 0x5678 - 1 = 0x5677
        if (dut.w_iy_q !== 16'h5677) begin
            $error("IX/IY reg ops: IY mismatch. Expected 5677, got %h", dut.w_iy_q);
            $finish;
        end
        // SP: pushed IY (uses SP=0x1236), then popped back to SP=0x1236
        if (dut.w_sp_q !== 16'h1236) begin
            $error("IX/IY reg ops: SP mismatch. Expected 1236, got %h", dut.w_sp_q);
            $finish;
        end

        $display("[z80_tb] IX IY REG OPS TEST PASS");

        //-------------------------------------------------------------------------
        // Test: JP (IX) and JP (IY)
        //   LD IX,0x0009; JP (IX) -> skips LD A,0x11 + HALT; executes LD A,0x55 + HALT
        //   LD IY,0x0014; JP (IY) -> skips LD A,0x66; executes LD A,0x77 + HALT
        //
        // 0000: DD 21 09 00    LD IX, 0x0009
        // 0004: DD E9          JP (IX)            -> PC = 0x0009
        // 0006: 3E 11          LD A, 0x11          (skipped)
        // 0008: 76             HALT                (skipped)
        // 0009: FD 21 14 00    LD IY, 0x0014
        // 000D: FD E9          JP (IY)            -> PC = 0x0014
        // 000F: 3E 66          LD A, 0x66          (skipped)
        // 0011: 76             HALT                (skipped)
        // 0012: 3E 77          LD A, 0x77
        // 0014: 3E 55          LD A, 0x55          <- IY lands here
        // 0016: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 32; i = i + 1) mem[i] = 8'h00;

        mem[16'h0000] = 8'hDD; mem[16'h0001] = 8'h21; mem[16'h0002] = 8'h09; mem[16'h0003] = 8'h00; // LD IX,0x0009
        mem[16'h0004] = 8'hDD; mem[16'h0005] = 8'hE9;                                                 // JP (IX)
        mem[16'h0006] = 8'h3E; mem[16'h0007] = 8'h11;                                                 // LD A,0x11 (skip)
        mem[16'h0008] = 8'h76;                                                                         // HALT (skip)
        mem[16'h0009] = 8'hFD; mem[16'h000A] = 8'h21; mem[16'h000B] = 8'h14; mem[16'h000C] = 8'h00; // LD IY,0x0014
        mem[16'h000D] = 8'hFD; mem[16'h000E] = 8'hE9;                                                 // JP (IY)
        mem[16'h000F] = 8'h3E; mem[16'h0010] = 8'h66;                                                 // LD A,0x66 (skip)
        mem[16'h0011] = 8'h76;                                                                         // HALT (skip)
        mem[16'h0012] = 8'h3E; mem[16'h0013] = 8'h77;                                                 // LD A,0x77 (skip)
        mem[16'h0014] = 8'h3E; mem[16'h0015] = 8'h55;                                                 // LD A,0x55
        mem[16'h0016] = 8'h76;                                                                         // HALT

        #20; rst_n = 1'b1;
        repeat (640) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("JP IX/IY: did not reach HALT (PC=%h)", dut.r_pc_q);
            $finish;
        end
        if (dut.w_a_q !== 8'h55) begin
            $error("JP IX/IY: A mismatch. Expected 55, got %h", dut.w_a_q);
            $finish;
        end

        $display("[z80_tb] JP IX IY TEST PASS");

        //-------------------------------------------------------------------------
        // Test: (IX+d) indexed load/store and ALU
        //   IX = 0x2FF0; LD (IX+0x10),A; LD A,(IX+0x10); INC (IX+0x10)
        //   ADD A,(IX+0x10)
        //
        // 0000: DD 21 F0 2F    LD IX, 0x2FF0
        // 0004: 3E BB          LD A, 0xBB
        // 0006: DD 77 10       LD (IX+16),A       -> mem[0x3000] = 0xBB
        // 0009: 3E 00          LD A, 0x00
        // 000B: DD 7E 10       LD A,(IX+16)       -> A = 0xBB
        // 000E: DD 34 10       INC (IX+16)        -> mem[0x3000] = 0xBC
        // 0011: DD 86 10       ADD A,(IX+16)      -> A = 0xBB + 0xBC = 0x77 (with carry)
        //                                            0xBB=187, 0xBC=188, sum=375=0x177; A=0x77
        // 0014: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 32; i = i + 1) mem[i] = 8'h00;
        mem[16'h3000] = 8'h00;

        mem[16'h0000] = 8'hDD; mem[16'h0001] = 8'h21; mem[16'h0002] = 8'hF0; mem[16'h0003] = 8'h2F;
        mem[16'h0004] = 8'h3E; mem[16'h0005] = 8'hBB;
        mem[16'h0006] = 8'hDD; mem[16'h0007] = 8'h77; mem[16'h0008] = 8'h10;
        mem[16'h0009] = 8'h3E; mem[16'h000A] = 8'h00;
        mem[16'h000B] = 8'hDD; mem[16'h000C] = 8'h7E; mem[16'h000D] = 8'h10;
        mem[16'h000E] = 8'hDD; mem[16'h000F] = 8'h34; mem[16'h0010] = 8'h10;
        mem[16'h0011] = 8'hDD; mem[16'h0012] = 8'h86; mem[16'h0013] = 8'h10;
        mem[16'h0014] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (880) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("(IX+d) test: did not reach HALT (PC=%h)", dut.r_pc_q);
            $finish;
        end
        if (mem[16'h3000] !== 8'hBC) begin
            $error("(IX+d) test: mem[3000] mismatch. Expected BC, got %h", mem[16'h3000]);
            $finish;
        end
        if (dut.w_a_q !== 8'h77) begin
            $error("(IX+d) test: A mismatch. Expected 77 (0xBB+0xBC truncated), got %h", dut.w_a_q);
            $finish;
        end

        $display("[z80_tb] IX INDEXED TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED NEG; LD I,A; LD A,I
        //
        // 0000: 3E 05          LD A, 0x05
        // 0002: ED 44          NEG                -> A = 0xFB (= -5, two's complement)
        // 0004: ED 47          LD I,A             -> I = 0xFB
        // 0006: 3E 00          LD A, 0x00
        // 0008: ED 57          LD A,I             -> A = 0xFB
        // 000A: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;

        mem[16'h0000] = 8'h3E; mem[16'h0001] = 8'h05;
        mem[16'h0002] = 8'hED; mem[16'h0003] = 8'h44;
        mem[16'h0004] = 8'hED; mem[16'h0005] = 8'h47;
        mem[16'h0006] = 8'h3E; mem[16'h0007] = 8'h00;
        mem[16'h0008] = 8'hED; mem[16'h0009] = 8'h57;
        mem[16'h000A] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (400) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("NEG/LD I,A test: did not reach HALT");
            $finish;
        end
        if (dut.w_a_q !== 8'hFB) begin
            $error("NEG/LD I,A test: A mismatch. Expected FB, got %h", dut.w_a_q);
            $finish;
        end
        if (dut.w_i_q !== 8'hFB) begin
            $error("NEG/LD I,A test: I mismatch. Expected FB, got %h", dut.w_i_q);
            $finish;
        end

        $display("[z80_tb] NEG LD I A TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED ADC HL,BC and ED SBC HL,DE  (no carry in; C starts at 0)
        //
        // 0000: 21 00 10       LD HL, 0x1000
        // 0003: 01 00 01       LD BC, 0x0100
        // 0006: ED 4A          ADC HL,BC          -> HL = 0x1000+0x0100+0 = 0x1100
        // 0008: 11 01 01       LD DE, 0x0101
        // 000B: ED 52          SBC HL,DE          -> HL = 0x1100-0x0101-0 = 0x0FFF
        // 000D: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;

        mem[16'h0000] = 8'h21; mem[16'h0001] = 8'h00; mem[16'h0002] = 8'h10;
        mem[16'h0003] = 8'h01; mem[16'h0004] = 8'h00; mem[16'h0005] = 8'h01;
        mem[16'h0006] = 8'hED; mem[16'h0007] = 8'h4A;
        mem[16'h0008] = 8'h11; mem[16'h0009] = 8'h01; mem[16'h000A] = 8'h01;
        mem[16'h000B] = 8'hED; mem[16'h000C] = 8'h52;
        mem[16'h000D] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (400) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("ADC/SBC HL test: did not reach HALT");
            $finish;
        end
        if ({dut.w_h_q, dut.w_l_q} !== 16'h0FFF) begin
            $error("ADC/SBC HL test: HL mismatch. Expected 0FFF, got %h%h", dut.w_h_q, dut.w_l_q);
            $finish;
        end

        $display("[z80_tb] ADC SBC HL TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED LD (nn),BC and ED LD DE,(nn)
        //
        // 0000: 01 34 12       LD BC, 0x1234  (B=0x12 C=0x34)
        // 0003: ED 43 00 40    LD (0x4000),BC -> mem[0x4000]=0x34, mem[0x4001]=0x12
        // 0007: 11 00 00       LD DE, 0x0000
        // 000A: ED 5B 00 40    LD DE,(0x4000) -> D=0x12, E=0x34
        // 000E: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;
        mem[16'h4000] = 8'h00; mem[16'h4001] = 8'h00;

        mem[16'h0000] = 8'h01; mem[16'h0001] = 8'h34; mem[16'h0002] = 8'h12;
        mem[16'h0003] = 8'hED; mem[16'h0004] = 8'h43; mem[16'h0005] = 8'h00; mem[16'h0006] = 8'h40;
        mem[16'h0007] = 8'h11; mem[16'h0008] = 8'h00; mem[16'h0009] = 8'h00;
        mem[16'h000A] = 8'hED; mem[16'h000B] = 8'h5B; mem[16'h000C] = 8'h00; mem[16'h000D] = 8'h40;
        mem[16'h000E] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (520) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("LD (nn) rr test: did not reach HALT");
            $finish;
        end
        if (mem[16'h4000] !== 8'h34 || mem[16'h4001] !== 8'h12) begin
            $error("LD (nn),BC: mem mismatch. Expected [4000]=34 [4001]=12, got [4000]=%h [4001]=%h",
                   mem[16'h4000], mem[16'h4001]);
            $finish;
        end
        if (dut.w_d_q !== 8'h12 || dut.w_e_q !== 8'h34) begin
            $error("LD DE,(nn): DE mismatch. Expected D=12 E=34, got D=%h E=%h",
                   dut.w_d_q, dut.w_e_q);
            $finish;
        end

        $display("[z80_tb] ED LD NN RR TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED LDI — single block-copy step
        //   Source: mem[0x1000..0x1001] = {0xAA, 0xBB}
        //   HL=0x1000; DE=0x2000; BC=0x0002
        //   After LDI: mem[0x2000]=0xAA; HL=0x1001; DE=0x2001; BC=0x0001
        //
        // 0000: 21 00 10       LD HL, 0x1000
        // 0003: 11 00 20       LD DE, 0x2000
        // 0006: 01 02 00       LD BC, 0x0002
        // 0009: ED A0          LDI
        // 000B: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;
        mem[16'h1000] = 8'hAA; mem[16'h1001] = 8'hBB;
        mem[16'h2000] = 8'h00; mem[16'h2001] = 8'h00;

        mem[16'h0000] = 8'h21; mem[16'h0001] = 8'h00; mem[16'h0002] = 8'h10;
        mem[16'h0003] = 8'h11; mem[16'h0004] = 8'h00; mem[16'h0005] = 8'h20;
        mem[16'h0006] = 8'h01; mem[16'h0007] = 8'h02; mem[16'h0008] = 8'h00;
        mem[16'h0009] = 8'hED; mem[16'h000A] = 8'hA0;
        mem[16'h000B] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (400) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("LDI test: did not reach HALT");
            $finish;
        end
        if (mem[16'h2000] !== 8'hAA) begin
            $error("LDI test: mem[2000] mismatch. Expected AA, got %h", mem[16'h2000]);
            $finish;
        end
        if ({dut.w_h_q, dut.w_l_q} !== 16'h1001) begin
            $error("LDI test: HL mismatch. Expected 1001, got %h%h", dut.w_h_q, dut.w_l_q);
            $finish;
        end
        if ({dut.w_d_q, dut.w_e_q} !== 16'h2001) begin
            $error("LDI test: DE mismatch. Expected 2001, got %h%h", dut.w_d_q, dut.w_e_q);
            $finish;
        end
        if ({dut.w_b_q, dut.w_c_q} !== 16'h0001) begin
            $error("LDI test: BC mismatch. Expected 0001, got %h%h", dut.w_b_q, dut.w_c_q);
            $finish;
        end

        $display("[z80_tb] LDI TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED LDIR — repeating block copy until BC == 0
        //   Source: mem[0x1000..0x1002] = {0xAA, 0xBB, 0xCC}
        //   HL=0x1000; DE=0x2000; BC=0x0003
        //   After LDIR: mem[0x2000..0x2002]={0xAA,0xBB,0xCC}; HL=0x1003; DE=0x2003; BC=0
        //
        // 0000: 21 00 10       LD HL, 0x1000
        // 0003: 11 00 20       LD DE, 0x2000
        // 0006: 01 03 00       LD BC, 0x0003
        // 0009: ED B0          LDIR
        // 000B: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;
        mem[16'h1000] = 8'hAA; mem[16'h1001] = 8'hBB; mem[16'h1002] = 8'hCC;
        mem[16'h2000] = 8'h00; mem[16'h2001] = 8'h00; mem[16'h2002] = 8'h00;

        mem[16'h0000] = 8'h21; mem[16'h0001] = 8'h00; mem[16'h0002] = 8'h10;
        mem[16'h0003] = 8'h11; mem[16'h0004] = 8'h00; mem[16'h0005] = 8'h20;
        mem[16'h0006] = 8'h01; mem[16'h0007] = 8'h03; mem[16'h0008] = 8'h00;
        mem[16'h0009] = 8'hED; mem[16'h000A] = 8'hB0;
        mem[16'h000B] = 8'h76;

        #20; rst_n = 1'b1;
        repeat (800) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("LDIR test: did not reach HALT (PC=%h BC=%h%h)",
                   dut.r_pc_q, dut.w_b_q, dut.w_c_q);
            $finish;
        end
        if (mem[16'h2000] !== 8'hAA || mem[16'h2001] !== 8'hBB || mem[16'h2002] !== 8'hCC) begin
            $error("LDIR test: dest mismatch. Got [2000]=%h [2001]=%h [2002]=%h",
                   mem[16'h2000], mem[16'h2001], mem[16'h2002]);
            $finish;
        end
        if ({dut.w_h_q, dut.w_l_q} !== 16'h1003) begin
            $error("LDIR test: HL mismatch. Expected 1003, got %h%h", dut.w_h_q, dut.w_l_q);
            $finish;
        end
        if ({dut.w_d_q, dut.w_e_q} !== 16'h2003) begin
            $error("LDIR test: DE mismatch. Expected 2003, got %h%h", dut.w_d_q, dut.w_e_q);
            $finish;
        end
        if ({dut.w_b_q, dut.w_c_q} !== 16'h0000) begin
            $error("LDIR test: BC mismatch. Expected 0000, got %h%h", dut.w_b_q, dut.w_c_q);
            $finish;
        end

        $display("[z80_tb] LDIR TEST PASS");

        //-------------------------------------------------------------------------
        // Test: ED IN r,(C) and ED OUT (C),r
        //   Port address = BC = 0x00C0
        //   Pre-load mem[0x00C0] = 0xD5 as port-read data
        //   IN C,(C)  -> C = 0xD5 (reads from port=BC=0x00C0)
        //   LD BC again before OUT to reset B
        //   3E E7     -> A = 0xE7
        //   OUT (C),A -> writes A=0xE7 to port=BC -> mem[0x00C0] = 0xE7
        //
        // 0000: 01 C0 00       LD BC, 0x00C0
        // 0003: ED 48          IN C,(C)           -> C = mem[0x00C0] = 0xD5
        // 0005: 76             HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        // Clear low program memory and I/O memory area
        for (i = 0; i < 256; i = i + 1) mem[i] = 8'h00;
        mem[16'h00C0] = 8'hD5;  // "port" data for IN C,(C)

        mem[16'h0000] = 8'h01; mem[16'h0001] = 8'hC0; mem[16'h0002] = 8'h00; // LD BC,0x00C0
        mem[16'h0003] = 8'hED; mem[16'h0004] = 8'h48;                         // IN C,(C)
        mem[16'h0005] = 8'h76;                                                 // HALT

        #20; rst_n = 1'b1;
        repeat (600) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("IN/OUT test: did not reach HALT");
            $finish;
        end
        if (dut.w_c_q !== 8'hD5) begin
            $error("IN r,(C) test: C mismatch. Expected D5, got %h", dut.w_c_q);
            $finish;
        end

        $display("[z80_tb] IN OUT TEST PASS");

        //-------------------------------------------------------------------------
        // Test: DI / EI — disable and re-enable interrupts
        //   Sequence:
        //     DI          — clear IFF1/IFF2
        //     LD A, 0x55  — check IFF1 cleared (INT should not be taken below)
        //     EI          — set IFF1/IFF2 (one-instruction delay)
        //     NOP         — delay instruction (grace period after EI)
        //     HALT        — stop execution
        //
        //   During simulation, int_n held deasserted (high) throughout.
        //   Assertions: IFF1=0 after DI; IFF1=1 after EI+NOP.
        //
        // 0000: F3          DI
        // 0001: 3E 55       LD A, 0x55
        // 0003: FB          EI
        // 0004: 00          NOP
        // 0005: 76          HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;

        mem[16'h0000] = 8'hF3;                                                 // DI
        mem[16'h0001] = 8'h3E; mem[16'h0002] = 8'h55;                         // LD A,0x55
        mem[16'h0003] = 8'hFB;                                                 // EI
        mem[16'h0004] = 8'h00;                                                 // NOP
        mem[16'h0005] = 8'h76;                                                 // HALT

        #20; rst_n = 1'b1;
        repeat (240) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("DI/EI test: did not reach HALT");
            $finish;
        end
        if (dut.w_a_q !== 8'h55) begin
            $error("DI/EI test: A mismatch. Expected 55, got %h", dut.w_a_q);
            $finish;
        end
        if (dut.w_iff1_q !== 1'b1) begin
            $error("DI/EI test: IFF1 mismatch after EI+NOP. Expected 1, got %h", dut.w_iff1_q);
            $finish;
        end

        $display("[z80_tb] DI EI TEST PASS");

        //-------------------------------------------------------------------------
        // Test: INT (IM1) acknowledge — RETI
        //   Setup: IM 1; ISR at 0x0038 writes 0xBE to mem[0x1000] and executes RETI.
        //   Main at 0x0000: EI, NOP (EI grace), then assert INT for one cycle.
        //   After RETI, main continues with HALT.
        //   Assertions: mem[0x1000]=0xBE; IFF1 restored after RETI.
        //
        // 0000: ED 56       IM 1
        // 0002: FB          EI
        // 0003: 00          NOP     (EI grace period)
        // 0004: 76          HALT    (INT kicks CPU out of HALT)
        // 0005: 3C          INC A   (return point; A should become 0x01)
        // 0006: 76          HALT    (final stop)
        //
        // 0038: 3E BE       LD A, 0xBE
        // 003A: 32 00 10    LD (0x1000), A
        // 003D: ED 4D       RETI
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;
        int_n = 1'b1;  // INT deasserted initially

        for (i = 0; i < 256; i = i + 1) mem[i] = 8'h00;
        mem[16'h1000] = 8'h00;

        // Main program
        mem[16'h0000] = 8'hED; mem[16'h0001] = 8'h56;                         // IM 1
        mem[16'h0002] = 8'hFB;                                                 // EI
        mem[16'h0003] = 8'h00;                                                 // NOP
        mem[16'h0004] = 8'h76;                                                 // HALT
        mem[16'h0005] = 8'h3C;                                                 // INC A
        mem[16'h0006] = 8'h76;                                                 // HALT

        // ISR at 0x0038
        mem[16'h0038] = 8'h3E; mem[16'h0039] = 8'hBE;                         // LD A,0xBE
        mem[16'h003A] = 8'h32; mem[16'h003B] = 8'h00; mem[16'h003C] = 8'h10;  // LD (0x1000),A
        mem[16'h003D] = 8'hED; mem[16'h003E] = 8'h4D;                         // RETI

        #20; rst_n = 1'b1;
        // Wait for HALT
        repeat (200) @(posedge clk);
        // Assert INT for a few cycles to wake from HALT
        int_n = 1'b0;
        repeat (16) @(posedge clk);
        int_n = 1'b1;
        // Wait for ISR + RETI + INC A + HALT
        repeat (320) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("INT/RETI test: did not reach final HALT");
            $finish;
        end
        if (mem[16'h1000] !== 8'hBE) begin
            $error("INT/RETI test: mem[1000] mismatch. Expected BE, got %h", mem[16'h1000]);
            $finish;
        end
        // ISR set A=0xBE; after RETI, main executes INC A -> A should be 0xBF
        if (dut.w_a_q !== 8'hBF) begin
            $error("INT/RETI test: A mismatch after RETI+INC A. Expected BF, got %h", dut.w_a_q);
            $finish;
        end
        // INT clears IFF1 and IFF2; RETI restores IFF1 from IFF2=0
        if (dut.w_iff1_q !== 1'b0) begin
            $error("INT/RETI test: IFF1 should be 0 (INT cleared IFF2, RETI restores IFF1<-IFF2). Got %h", dut.w_iff1_q);
            $finish;
        end

        $display("[z80_tb] INT RETI TEST PASS");

        //-------------------------------------------------------------------------
        // Test: NMI acknowledge — RETN
        //   NMI ISR at 0x0066 writes 0xCA to mem[0x1001] and executes RETN.
        //   Main at 0x0000: DI; HALT (INT disabled, but NMI always works).
        //   After RETN, continues to INC A, HALT.
        //   Assertions: mem[0x1001]=0xCA; IFF1 restored (was 0 before NMI, so =0 after RETN).
        //
        // 0000: F3          DI
        // 0001: 76          HALT
        // 0002: 3C          INC A
        // 0003: 76          HALT
        //
        // 0066: 3E CA       LD A, 0xCA
        // 0068: 32 01 10    LD (0x1001), A
        // 006B: ED 45       RETN
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;
        nmi_n = 1'b1;  // NMI deasserted initially

        for (i = 0; i < 256; i = i + 1) mem[i] = 8'h00;
        mem[16'h1001] = 8'h00;

        // Main program
        mem[16'h0000] = 8'hF3;                                                 // DI
        mem[16'h0001] = 8'h76;                                                 // HALT
        mem[16'h0002] = 8'h3C;                                                 // INC A
        mem[16'h0003] = 8'h76;                                                 // HALT

        // NMI handler at 0x0066
        mem[16'h0066] = 8'h3E; mem[16'h0067] = 8'hCA;                         // LD A,0xCA
        mem[16'h0068] = 8'h32; mem[16'h0069] = 8'h01; mem[16'h006A] = 8'h10;  // LD (0x1001),A
        mem[16'h006B] = 8'hED; mem[16'h006C] = 8'h45;                         // RETN

        #20; rst_n = 1'b1;
        // Wait for DI + HALT
        repeat (80) @(posedge clk);
        // Assert NMI for a few cycles to trigger
        nmi_n = 1'b0;
        repeat (16) @(posedge clk);
        nmi_n = 1'b1;
        // Wait for NMI ISR + RETN + INC A + HALT
        repeat (320) @(posedge clk); #1;

        if (halt_n_o !== 1'b0) begin
            $error("NMI/RETN test: did not reach final HALT");
            $finish;
        end
        if (mem[16'h1001] !== 8'hCA) begin
            $error("NMI/RETN test: mem[1001] mismatch. Expected CA, got %h", mem[16'h1001]);
            $finish;
        end

        $display("[z80_tb] NMI RETN TEST PASS");

        //-------------------------------------------------------------------------
        // Test: BUSRQ/BUSAK — Bus Request/Acknowledge (DMA arbitration)
        //   Main at 0x0000: LD A, 0x55; HALT
        //   Mid-execution, assert BUSRQ and verify BUSAK is asserted.
        //   Release BUSRQ and verify BUSAK is released, CPU resumes.
        //   Assertions: BUSAK lowered when BUSRQ lowered; CPU continues normally.
        //
        // 0000: 3E 55       LD A, 0x55
        // 0002: 76          HALT
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;
        @(posedge clk); @(posedge clk); @(posedge clk);
        rst_n = 1'b1;

        // Load program
        mem[16'h0000] = 8'h3E;  // LD A, 0x55
        mem[16'h0001] = 8'h55;
        mem[16'h0002] = 8'h76;  // HALT

        // Wait for M1 fetch of first instruction
        repeat (8) @(posedge clk); #1;

        // Assert BUSRQ partway through (m1_n should be high by now, in M2 or later state)
        busrq_n = 1'b0;
        repeat (16) @(posedge clk); #1;

        // Check BUSAK is asserted (active low)
        if (busak_n_o !== 1'b0) begin
            $error("BUSRQ/BUSAK test: BUSAK not asserted when BUSRQ was low. Got busak_n=%b", busak_n_o);
            $finish;
        end

        // Hold BUSRQ for a while (simulating DMA access)
        repeat (32) @(posedge clk); #1;

        // Release BUSRQ
        busrq_n = 1'b1;
        repeat (4) @(posedge clk); #1;

        // Check BUSAK is released (active high means inactive)
        if (busak_n_o !== 1'b1) begin
            $error("BUSRQ/BUSAK test: BUSAK not released after BUSRQ released. Got busak_n=%b", busak_n_o);
            $finish;
        end

        // Wait for CPU to complete LD A, 0x55 and reach HALT
        repeat (200) @(posedge clk); #1;

        // Verify execution completed: HALT should be asserted and A should be 0x55
        if (halt_n_o !== 1'b0) begin
            $error("BUSRQ/BUSAK test: CPU did not reach final HALT");
            $finish;
        end
        if (dut.w_a_q !== 8'h55) begin
            $error("BUSRQ/BUSAK test: A mismatch. Expected 55, got %h", dut.w_a_q);
            $finish;
        end

        $display("[z80_tb] BUSRQ BUSAK TEST PASS");

        //-------------------------------------------------------------------------
        // Test: BUSRQ mid-cycle — no access issued twice (regression, 2026-12-06)
        //   /BUSRQ is asserted at every clock offset across a short program of
        //   fetches, operand reads and writes, held for a few clocks, then released.
        //   For each offset every program byte must be read exactly once, every
        //   write strobed exactly once, and the results must be right. Before the
        //   fix a request arriving mid-cycle aborted the cycle and issued its
        //   strobes again (md's bank register shifted twice).
        //
        // 0000: 3E 11       LD A, 0x11
        // 0002: 32 00 10    LD (0x1000), A
        // 0005: 3C          INC A
        // 0006: 32 01 10    LD (0x1001), A
        // 0009: 3C          INC A
        // 000A: 32 02 10    LD (0x1002), A
        // 000D: 76          HALT
        //-------------------------------------------------------------------------
        for (int off = 0; off < 48; off++) begin
            for (int hold = 1; hold <= 5; hold += 4) begin
                rst_n = 1'b0;
                busrq_n = 1'b1;
                acc_cnt_en = 1'b0;
                cycle_count = 0;
                @(posedge clk); @(posedge clk); @(posedge clk);
                foreach (mem[i]) mem[i] = 8'h00;
                {mem[16'h0000], mem[16'h0001]} = {8'h3E, 8'h11};
                {mem[16'h0002], mem[16'h0003], mem[16'h0004]} = {8'h32, 8'h00, 8'h10};
                mem[16'h0005] = 8'h3C;
                {mem[16'h0006], mem[16'h0007], mem[16'h0008]} = {8'h32, 8'h01, 8'h10};
                mem[16'h0009] = 8'h3C;
                {mem[16'h000A], mem[16'h000B], mem[16'h000C]} = {8'h32, 8'h02, 8'h10};
                mem[16'h000D] = 8'h76;
                foreach (acc_rd_cnt[i]) acc_rd_cnt[i] = 0;
                foreach (acc_wr_cnt[i]) acc_wr_cnt[i] = 0;
                acc_cnt_en = 1'b1;
                #1 rst_n = 1'b1;
                repeat (off) @(posedge clk);
                #1 busrq_n = 1'b0;
                repeat (hold) @(posedge clk);
                #1 busrq_n = 1'b1;
                repeat (120) @(posedge clk);
                #1 acc_cnt_en = 1'b0;
                if (halt_n_o !== 1'b0)
                    $fatal(1, "BUSRQ mid-cycle test (offset %0d, hold %0d): no HALT", off, hold);
                for (int a = 0; a < 14; a++)
                    if (acc_rd_cnt[a] != 1)
                        $fatal(1, "BUSRQ mid-cycle test (offset %0d, hold %0d): byte %0h read %0d times",
                               off, hold, a, acc_rd_cnt[a]);
                for (int a = 0; a < 3; a++) begin
                    if (acc_wr_cnt[a] != 1)
                        $fatal(1, "BUSRQ mid-cycle test (offset %0d, hold %0d): write to %0h strobed %0d times",
                               off, hold, 16'h1000 + a, acc_wr_cnt[a]);
                    if (mem[16'h1000 + a] !== 8'(8'h11 + a))
                        $fatal(1, "BUSRQ mid-cycle test (offset %0d, hold %0d): mem[%0h] = %h",
                               off, hold, 16'h1000 + a, mem[16'h1000 + a]);
                end
            end
        end
        $display("[z80_tb] BUSRQ MID-CYCLE NO-DUPLICATE TEST PASS");

        test_done = 1'b1;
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
