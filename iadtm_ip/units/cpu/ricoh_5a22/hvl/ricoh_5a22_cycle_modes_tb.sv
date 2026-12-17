// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Table-driven cycle counts for the 65C816 addressing modes (WDC W65C816S datasheet
// cycle tables). Each case resets the core, runs a setup sequence in native mode that
// loads D, X, Y and the M/X flags, jumps to the instruction under test at $8100, and
// counts the clocks from its opcode fetch to the next opcode fetch.
module ricoh_5a22_cycle_modes_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] data_in;
    wire  [7:0] data_out;
    wire [23:0] address;
    wire rwb, vda, vpa, vpb, mlb, mx, emulation;

    logic [7:0] memory [0:65535];

    always #5 clk = ~clk;

    // With stall_mode set, /RDY drops at random; only cycles with /RDY high are counted, so
    // every count and trace must match the unstalled run.
    bit stall_mode = 1'b0;
    logic rdy = 1'b1;
    always @(negedge clk) rdy <= !stall_mode || ($urandom % 3 != 0);
    assign data_in = memory[address[15:0]];

    rico_5a22 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_be(1'b1), .i_rdy(rdy),
        .i_irq_n(1'b1), .i_nmi_n(1'b1), .i_abort_n(1'b1),
        .i_dat(data_in), .o_dat(data_out), .o_adr(address), .o_rd_wr_n(rwb),
        .o_vda(vda), .o_vpa(vpa), .o_vp_n(vpb), .o_ml_n(mlb), .o_mx(mx), .o_e(emulation)
    );

    localparam logic [15:0] TEST_PC = 16'h8100;

    // Per-case extras: stay in emulation mode, and flag bits to set/clear fails_in the test.
    bit emu_mode = 1'b0;
    logic [7:0] p_set = 8'h00;
    logic [7:0] p_clr = 8'h00;

    int pass_count = 0;
    int fail_count = 0;
    int cycle;
    int test_fetch;
    int next_fetch;
    string trace;     // Per cycle: D=VDA, P=VPA, L=MLB low, separated by spaces

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle      <= 0;
            test_fetch <= -1;
            next_fetch <= -1;
            trace      <= "";
        end else if (rdy) begin
            cycle <= cycle + 1;
            if ((vda && vpa && rwb && address[15:0] == TEST_PC && test_fetch < 0)
                || (test_fetch >= 0 && next_fetch < 0 && !(vda && vpa && rwb)))
                trace <= {trace, (trace == "") ? "" : " ", vda ? "D" : "-", vpa ? "P" : "-", !mlb ? "L" : "-"};
            if (vda && vpa && rwb) begin
                if (address[15:0] == TEST_PC && test_fetch < 0)
                    test_fetch <= cycle;
                else if (test_fetch >= 0 && next_fetch < 0)
                    next_fetch <= cycle;
            end
        end
    end

    task automatic put(input logic [15:0] at, input logic [7:0] b);
        memory[at] = b;
    endtask

    // m16/x16 select 16-bit accumulator and index registers.
    task automatic run_case(
        input string name,
        input logic [7:0] op,
        input logic [7:0] b1,
        input logic [7:0] b2,
        input logic [7:0] b3,
        input int len,
        input logic [15:0] d_reg,
        input logic [15:0] x_reg,
        input logic [15:0] y_reg,
        input bit m16,
        input bit x16,
        input int expected
    );
        logic [15:0] a;
        int got;
        int guard;

        for (int i = 0; i < 65536; i++) memory[i] = 8'hEA;
        put(16'hFFFC, 8'h00); put(16'hFFFD, 8'h80);

        // Pointers and data targeted by the cases below.
        put(16'h0010, 8'h00); put(16'h0011, 8'h20); put(16'h0012, 8'h00);   // ptr -> $2000
        put(16'h0110, 8'h00); put(16'h0111, 8'h20); put(16'h0112, 8'h00);   // D=$0100 pointer
        put(16'h0001, 8'h00); put(16'h0002, 8'h20); put(16'h0003, 8'h00);   // D=1 pointer at 0
        put(16'h2000, 8'h11); put(16'h2001, 8'h22);
        put(16'h20FF, 8'h33); put(16'h2100, 8'h44);
        put(16'h0014, 8'hFF); put(16'h0015, 8'h20); put(16'h0016, 8'h00);   // ptr -> $20FF
        put(16'h0114, 8'hFF); put(16'h0115, 8'h20); put(16'h0116, 8'h00);

        a = 16'h8000;
        if (!emu_mode) begin
            put(a++, 8'h18);                             // CLC
            put(a++, 8'hFB);                             // XCE
            put(a++, 8'hC2); put(a++, 8'h30);            // REP #$30
            put(a++, 8'hA9); put(a++, d_reg[7:0]); put(a++, d_reg[15:8]);   // LDA #D
            put(a++, 8'h5B);                             // TCD
            put(a++, 8'hA2); put(a++, x_reg[7:0]); put(a++, x_reg[15:8]);   // LDX #X
            put(a++, 8'hA0); put(a++, y_reg[7:0]); put(a++, y_reg[15:8]);   // LDY #Y
            if (!m16 || !x16) begin
                put(a++, 8'hE2);                         // SEP
                put(a++, {2'b00, !m16, !x16, 4'b0000});
            end
        end
        put(a++, 8'hC2); put(a++, p_clr);                // REP #p_clr
        put(a++, 8'hE2); put(a++, p_set);                // SEP #p_set
        put(a++, 8'h4C); put(a++, TEST_PC[7:0]); put(a++, TEST_PC[15:8]);   // JMP TEST_PC

        put(TEST_PC,      op);
        put(TEST_PC + 1,  b1);
        put(TEST_PC + 2,  b2);
        put(TEST_PC + 3,  b3);
        put(TEST_PC + len, 8'hEA);

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        guard = 0;
        while ((next_fetch < 0) && guard < 400) begin
            @(posedge clk);
            guard++;
        end
        @(posedge clk);

        got = (test_fetch >= 0 && next_fetch >= 0) ? next_fetch - test_fetch : -1;
        if (got == expected) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %s: %0d cycles, expected %0d", name, got, expected);
        end
    endtask

    // Per-cycle VDA/VPA/MLB trace; each token is one cycle of the datasheet table.
    task automatic trace_case(input string name, input logic [7:0] op, input logic [7:0] b1,
                              input logic [7:0] b2, input logic [7:0] b3, input int len,
                              input bit m16, input string expected);
        int n = (expected.len() + 1) / 4;
        int fails_in = fail_count;
        run_case(name, op, b1, b2, b3, len, 16'h0000, 16'h0000, 16'h0000, m16, 1'b0, n);
        if (fail_count == fails_in && trace != expected) begin
            fail_count++;
            $display("[FAIL] %s trace: %s, expected %s", name, trace, expected);
        end else if (fail_count == fails_in) pass_count++;
    endtask

    task automatic trace_matrix();
        trace_case("NOP",          8'hEA, 0, 0, 0, 1, 0, "DP- ---");
        trace_case("LDA #",        8'hA9, 8'h01, 0, 0, 2, 0, "DP- -P-");
        trace_case("LDA abs",      8'hAD, 8'h00, 8'h20, 0, 3, 0, "DP- -P- -P- D--");
        trace_case("LDA abs M16",  8'hAD, 8'h00, 8'h20, 0, 3, 1, "DP- -P- -P- D-- D--");
        trace_case("STA abs",      8'h8D, 8'h00, 8'h20, 0, 3, 0, "DP- -P- -P- D--");
        trace_case("LDA dp",       8'hA5, 8'h10, 0, 0, 2, 0, "DP- -P- D--");
        trace_case("INC abs",      8'hEE, 8'h00, 8'h20, 0, 3, 0, "DP- -P- -P- D-L --L D-L");
        trace_case("INC abs M16",  8'hEE, 8'h00, 8'h20, 0, 3, 1, "DP- -P- -P- D-L D-L --L D-L D-L");
        trace_case("ASL dp",       8'h06, 8'h10, 0, 0, 2, 0, "DP- -P- D-L --L D-L");
        trace_case("JMP abs",      8'h4C, 8'h00, 8'h82, 0, 3, 0, "DP- -P- -P-");
        trace_case("JSR abs",      8'h20, 8'h00, 8'h82, 0, 3, 0, "DP- -P- -P- --- D-- D--");
        trace_case("RTS",          8'h60, 0, 0, 0, 1, 0, "DP- --- --- D-- D-- ---");
        trace_case("PHA",          8'h48, 0, 0, 0, 1, 0, "DP- --- D--");
        trace_case("PLA",          8'h68, 0, 0, 0, 1, 0, "DP- --- --- D--");
        trace_case("BRA",          8'h80, 8'h02, 0, 0, 2, 0, "DP- -P- ---");
        trace_case("XBA",          8'hEB, 0, 0, 0, 1, 0, "DP- --- ---");
        trace_case("MVN",          8'h54, 8'h00, 8'h00, 0, 3, 1, "DP- -P- -P- D-- D-- --- ---");
    endtask

    // Each conditional branch tests one flag; "taken when set" decides which polarity takes it.
    task automatic branch_case(input string name, input logic [7:0] op, input logic [7:0] flag,
                               input bit taken_when_set);
        string tag;
        for (int emu = 0; emu < 2; emu++) begin
            emu_mode = emu[0];
            tag = emu ? "emu" : "native";
            p_set = taken_when_set ? flag : 8'h00;
            p_clr = taken_when_set ? 8'h00 : flag;
            run_case({name, " taken ", tag},        op, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
            run_case({name, " taken cross ", tag},  op, 8'hF0, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, emu ? 4 : 3);
            p_set = taken_when_set ? 8'h00 : flag;
            p_clr = taken_when_set ? flag : 8'h00;
            run_case({name, " not taken ", tag},    op, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        end
        emu_mode = 1'b0;
        p_set = 8'h00;
        p_clr = 8'h00;
    endtask

    task automatic branch_matrix();
        branch_case("BPL", 8'h10, 8'h80, 1'b0);
        branch_case("BMI", 8'h30, 8'h80, 1'b1);
        branch_case("BVC", 8'h50, 8'h40, 1'b0);
        branch_case("BVS", 8'h70, 8'h40, 1'b1);
        branch_case("BCC", 8'h90, 8'h01, 1'b0);
        branch_case("BCS", 8'hB0, 8'h01, 1'b1);
        branch_case("BNE", 8'hD0, 8'h02, 1'b0);
        branch_case("BEQ", 8'hF0, 8'h02, 1'b1);
        emu_mode = 1'b0;
        p_set = 8'h00;
        p_clr = 8'h00;
        for (int emu = 0; emu < 2; emu++) begin
            emu_mode = emu[0];
            run_case("BRA",        8'h80, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
            run_case("BRA cross",  8'h80, 8'hF0, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, emu ? 4 : 3);
        end
        emu_mode = 1'b0;
    endtask

    // Stack, jump, call, return, implied, and block-move instructions (native mode unless noted).
    task automatic stack_control_matrix();
        // Push
        run_case("PHA",   8'h48, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PHA M16", 8'h48, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 1, 0, 4);
        run_case("PHX",   8'hDA, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PHX X16", 8'hDA, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 1, 4);
        run_case("PHY",   8'h5A, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PHP",   8'h08, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PHD",   8'h0B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("PHB",   8'h8B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PHK",   8'h4B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("PEA",   8'hF4, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("PEI",   8'hD4, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("PEI D!=0", 8'hD4, 8'h0F, 8'h00, 8'h00, 2, 16'h0001, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("PER",   8'h62, 8'h10, 8'h00, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        // Pull
        run_case("PLA",   8'h68, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("PLA M16", 8'h68, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 1, 0, 5);
        run_case("PLX",   8'hFA, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("PLY",   8'h7A, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("PLP",   8'h28, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("PLD",   8'h2B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("PLB",   8'hAB, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        // Jumps and calls
        run_case("JMP abs",    8'h4C, 8'h00, 8'h90, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("JMP long",   8'h5C, 8'h00, 8'h90, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("JMP (abs)",  8'h6C, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("JMP (abs,X)",8'h7C, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("JML [abs]",  8'hDC, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("JSR abs",    8'h20, 8'h00, 8'h90, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("JSL",        8'h22, 8'h00, 8'h90, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 8);
        run_case("JSR (abs,X)",8'hFC, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 8);
        run_case("RTS",        8'h60, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("RTL",        8'h6B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("RTI native", 8'h40, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("BRK native", 8'h00, 8'h00, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 8);
        run_case("COP native", 8'h02, 8'h00, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 8);
        // Implied and register transfers
        run_case("NOP",   8'hEA, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("INX",   8'hE8, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("TAX",   8'hAA, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("TCS",   8'h1B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("TSC",   8'h3B, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("XBA",   8'hEB, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("XCE",   8'hFB, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("WDM",   8'h42, 8'h00, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        // Block move: seven cycles per byte, one byte with C = 0
        run_case("MVN",   8'h54, 8'h00, 8'h00, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("MVP",   8'h44, 8'h00, 8'h00, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        // Emulation-mode variants
        emu_mode = 1'b1;
        run_case("RTI emu", 8'h40, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("BRK emu", 8'h00, 8'h00, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("COP emu", 8'h02, 8'h00, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        emu_mode = 1'b0;
    endtask

    task automatic all_cases();
        // Reads, M=8 X=8, D=0
        run_case("LDA #imm",        8'hA9, 8'h01, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);
        run_case("LDA #imm M16",    8'hA9, 8'h01, 8'h00, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 1, 0, 3);
        run_case("LDA abs",         8'hAD, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDA abs M16",     8'hAD, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 1, 0, 5);
        run_case("LDA abs,X",       8'hBD, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDA abs,X cross", 8'hBD, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDA abs,X X16",   8'hBD, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 1, 5);
        run_case("LDA abs,Y",       8'hB9, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDA abs,Y cross", 8'hB9, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDX abs,Y",       8'hBE, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDX abs,Y cross", 8'hBE, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDY abs,X",       8'hBC, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDY abs,X cross", 8'hBC, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDA long",        8'hAF, 8'h00, 8'h20, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDA long,X",      8'hBF, 8'h00, 8'h20, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDA dp M16",      8'hA5, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 1, 0, 4);
        run_case("LDA (dp,X)",      8'hA1, 8'h0E, 8'h00, 8'h00, 2, 16'h0000, 16'h0002, 16'h0001, 0, 0, 6);
        run_case("LDA (dp,X) D!=0", 8'hA1, 8'h0E, 8'h00, 8'h00, 2, 16'h0101, 16'h0002, 16'h0001, 0, 0, 7);
        run_case("LDA (dp),Y no cross",8'hB1, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("LDA (dp),Y cross",8'hB1, 8'h14, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("LDA (dp),Y X16",  8'hB1, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 1, 6);
        run_case("LDA (dp),Y D!=0 cross", 8'hB1, 8'h14, 8'h00, 8'h00, 2, 16'h0100, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("LDA [dp]",        8'hA7, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("LDA [dp] D!=0",   8'hA7, 8'h0F, 8'h00, 8'h00, 2, 16'h0001, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("LDA [dp],Y",      8'hB7, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("LDA [dp],Y D!=0", 8'hB7, 8'h0F, 8'h00, 8'h00, 2, 16'h0001, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("LDA sr",          8'hA3, 8'h01, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("LDA (sr),Y",      8'hB3, 8'h01, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);

        // Writes: indexed forms always take the extra cycle.
        run_case("STA dp",          8'h85, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 3);
        run_case("STA dp D!=0",     8'h85, 8'h0F, 8'h00, 8'h00, 2, 16'h0001, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("STA dp,X",        8'h95, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("STA abs",         8'h8D, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("STA abs,X",       8'h9D, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA abs,X cross", 8'h9D, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA abs,Y",       8'h99, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA long",        8'h8F, 8'h00, 8'h20, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA long,X",      8'h9F, 8'h00, 8'h20, 8'h00, 4, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA (dp)",        8'h92, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("STA (dp,X)",      8'h81, 8'h0E, 8'h00, 8'h00, 2, 16'h0000, 16'h0002, 16'h0001, 0, 0, 6);
        run_case("STA (dp),Y",      8'h91, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("STA (dp),Y cross",8'h91, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h00FF, 0, 0, 6);
        run_case("STA [dp]",        8'h87, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("STA [dp],Y",      8'h97, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("STA sr",          8'h83, 8'h01, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("STA (sr),Y",      8'h93, 8'h01, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("STA abs M16",     8'h8D, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 1, 0, 5);

        // Read-modify-write
        run_case("INC dp",          8'hE6, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 5);
        run_case("INC dp M16",      8'hE6, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 1, 0, 7);
        run_case("INC dp,X",        8'hF6, 8'h10, 8'h00, 8'h00, 2, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("INC abs",         8'hEE, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 6);
        run_case("INC abs,X",       8'hFE, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("INC abs,X cross", 8'hFE, 8'hFF, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 7);
        run_case("INC abs,X M16",   8'hFE, 8'h00, 8'h20, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 1, 0, 9);
        run_case("INC A",           8'h1A, 8'h00, 8'h00, 8'h00, 1, 16'h0000, 16'h0001, 16'h0001, 0, 0, 2);

        // Conditional branches: 2 cycles not taken, 3 taken, +1 for a page cross in emulation
        // mode only. The cross cases branch backwards from $8102 into page $80.
        branch_matrix();
        run_case("BRL",             8'h82, 8'h10, 8'h00, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);
        run_case("BRL back",        8'h82, 8'h00, 8'hFF, 8'h00, 3, 16'h0000, 16'h0001, 16'h0001, 0, 0, 4);

        stack_control_matrix();
        trace_matrix();
    endtask

    initial begin
        all_cases();
        stall_mode = 1'b1;
        all_cases();
        $display("[ricoh_5a22_cycle_modes_tb] %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "cycle-count mismatches");
        $finish;
    end

    initial begin
        #50000000;
        $fatal(1, "timeout");
    end
endmodule
