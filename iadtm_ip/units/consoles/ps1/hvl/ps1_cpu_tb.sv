// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module ps1_cpu_tb;
    logic        clk;
    logic        rst_n;
    logic [31:0] bus_adr;
    logic [31:0] bus_wdat;
    logic [31:0] bus_rdat;
    logic [ 3:0] bus_byte_en;
    logic        bus_we;
    logic        bus_re;
    logic        bus_ack;
    logic        irq;
    logic [ 4:0] cop2_reg_adr;
    logic        cop2_cn;
    logic        cop2_wr;
    logic        cop2_rd;
    logic [31:0] cop2_wdat;
    logic [31:0] cop2_rdat;
    logic [24:0] cop2_cmd;
    logic        cop2_cmd_valid;
    logic        cop2_busy;

    logic [31:0] bios [0:1023];
    logic [31:0] mem  [0:4095];
    logic [1:0]  bus_wait_count;
    int          failures;
    int          wait_state_cycles;

    localparam logic [1:0] BUS_WAIT_CYCLES = 2'd2;

    ps1_cpu uut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .o_bus_adr(bus_adr),
        .o_bus_wdat(bus_wdat),
        .i_bus_rdat(bus_rdat),
        .i_bus_rdat_hi(32'd0),
        .i_bus_pair(1'b0),
        .o_bus_byte_en(bus_byte_en),
        .o_bus_we(bus_we),
        .o_bus_re(bus_re),
        .i_bus_ack(bus_ack),
        .i_snoop_we(1'b0),
        .i_snoop_adr(21'd0),
        .i_irq(irq),
        .o_cop2_reg_adr(cop2_reg_adr),
        .o_cop2_cn(cop2_cn),
        .o_cop2_wr(cop2_wr),
        .o_cop2_rd(cop2_rd),
        .o_cop2_wdat(cop2_wdat),
        .i_cop2_rdat(cop2_rdat),
        .o_cop2_cmd(cop2_cmd),
        .o_cop2_cmd_valid(cop2_cmd_valid),
        .i_cop2_busy(cop2_busy)
    );

    task automatic mem_write_word(input logic [31:0] addr, input logic [31:0] data);
        begin
            if ((addr & 32'h1FFF_FFFF) >= 32'h1FC0_0000) begin
                bios[(addr & 32'h0000_0FFF) >> 2] = data;
            end else begin
                mem[(addr & 32'h0000_0FFF) >> 2] = data;
            end
        end
    endtask

    always_comb begin
        if (bus_adr >= 32'h1FC0_0000) begin
            bus_rdat = bios[(bus_adr & 32'h0000_0FFF) >> 2];
        end else begin
            bus_rdat = mem[(bus_adr & 32'h0000_0FFF) >> 2];
        end
        bus_ack = (bus_we || bus_re) && (bus_wait_count == BUS_WAIT_CYCLES);
    end

    always_ff @(posedge clk, negedge rst_n) begin
        if (!rst_n) begin
            bus_wait_count   <= 2'd0;
            wait_state_cycles <= 0;
        end else if (!(bus_we || bus_re)) begin
            bus_wait_count <= 2'd0;
        end else if (!bus_ack) begin
            wait_state_cycles <= wait_state_cycles + 1;
            if (bus_wait_count != BUS_WAIT_CYCLES) begin
                bus_wait_count <= bus_wait_count + 2'd1;
            end
        end
    end

    // Byte enables matter: the CPU has no data cache, so the disabled lanes of a
    // sub-word store carry no meaningful data.
    always_ff @(posedge clk) begin
        if (bus_we && bus_ack) begin
            for (int lane = 0; lane < 4; lane++) begin
                if (bus_byte_en[lane]) begin
                    mem[(bus_adr & 32'h00000FFF) >> 2][8*lane +: 8] <= bus_wdat[8*lane +: 8];
                end
            end
        end
    end

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        irq = 1'b0;
        cop2_rdat = 32'h0;
        cop2_busy = 1'b0;
        failures = 0;
        wait_state_cycles = 0;

        // PS1 BIOS reset vector: virtual 0xBFC00000 -> physical 0x1FC00000.
        mem_write_word(32'hBFC00000, 32'h3C0C8000);  // lui   $12,0x8000
        mem_write_word(32'hBFC00004, 32'h24080002);  // addiu $8,$0,2
        mem_write_word(32'hBFC00008, 32'h24090003);  // addiu $9,$0,3
        mem_write_word(32'hBFC0000C, 32'h01095021);  // addu  $10,$8,$9
        mem_write_word(32'hBFC00010, 32'h340B00F0);  // ori   $11,$0,0x00f0
        mem_write_word(32'hBFC00014, 32'h396B0FF0);  // xori  $11,$11,0x0ff0
        mem_write_word(32'hBFC00018, 32'h00086900);  // sll   $13,$8,4
        mem_write_word(32'hBFC0001C, 32'h01090018);  // mult  $8,$9
        mem_write_word(32'hBFC00020, 32'h00007012);  // mflo  $14
        mem_write_word(32'hBFC00024, 32'h24000001);  // addiu $0,$0,1
        mem_write_word(32'hBFC00028, 32'h240F0007);  // addiu $15,$0,7
        mem_write_word(32'hBFC0002C, 32'h15490002);  // bne   $10,$9,2
        mem_write_word(32'hBFC00030, 32'hAD8F0004);  // sw    $15,4($12), delay slot
        mem_write_word(32'hBFC00034, 32'hAD800004);  // skipped if branch is taken
        mem_write_word(32'hBFC00038, 32'hAD8A0000);  // sw    $10,0($12), branch target
        mem_write_word(32'hBFC0003C, 32'hAD8B0008);  // sw    $11,8($12)
        mem_write_word(32'hBFC00040, 32'hAD8D000C);  // sw    $13,12($12)
        mem_write_word(32'hBFC00044, 32'h0BF00014);  // j     0xBFC00050
        mem_write_word(32'hBFC00048, 32'hAD8D0010);  // sw    $13,16($12), delay slot
        mem_write_word(32'hBFC0004C, 32'hAD800010);  // skipped by jump
        mem_write_word(32'hBFC00050, 32'hAD8E0014);  // sw    $14,20($12), target
        mem_write_word(32'hBFC00054, 32'hAD800018);  // sw    $0,24($12)
        mem_write_word(32'hBFC00058, 32'h11090002);  // beq   $8,$9,2 (not taken)
        mem_write_word(32'hBFC0005C, 32'hAD88001C);  // sw    $8,28($12), delay slot
        mem_write_word(32'hBFC00060, 32'hAD890020);  // sw    $9,32($12), fallthrough
        mem_write_word(32'hBFC00064, 32'h0FF0001D);  // jal   0xBFC00074
        mem_write_word(32'hBFC00068, 32'h00000000);  // nop, delay slot
        mem_write_word(32'hBFC0006C, 32'hAD800024);  // skipped by JAL
        mem_write_word(32'hBFC00070, 32'h00000000);  // nop
        mem_write_word(32'hBFC00074, 32'hAD9F0024);  // sw    $31,36($12), target
        mem_write_word(32'hBFC00078, 32'hAD890028);  // sw    $9,40($12), target
        mem_write_word(32'hBFC0007C, 32'h341100FF);  // ori   $17,$0,0x00ff
        mem_write_word(32'hBFC00080, 32'hA1910002);  // sb    $17,2($12)
        // Each loaded register is stored two instructions after its load: the R3000A
        // gives the instruction in a load's delay slot the register's old value.
        mem_write_word(32'hBFC00084, 32'h91920002);  // lbu   $18,2($12)
        mem_write_word(32'hBFC00088, 32'h81950002);  // lb    $21,2($12)
        mem_write_word(32'hBFC0008C, 32'hAD92002C);  // sw    $18,44($12)
        mem_write_word(32'hBFC00090, 32'hAD950038);  // sw    $21,56($12)
        mem_write_word(32'hBFC00094, 32'h3C138001);  // lui   $19,0x8001
        mem_write_word(32'hBFC00098, 32'h367380FF);  // ori   $19,$19,0x80ff
        mem_write_word(32'hBFC0009C, 32'hA5930032);  // sh    $19,50($12)
        mem_write_word(32'hBFC000A0, 32'h95940032);  // lhu   $20,50($12)
        mem_write_word(32'hBFC000A4, 32'h0128B004);  // sllv  $22,$8,$9
        mem_write_word(32'hBFC000A8, 32'hAD940034);  // sw    $20,52($12)
        mem_write_word(32'hBFC000AC, 32'hAD96003C);  // sw    $22,60($12)
        mem_write_word(32'hBFC000B0, 32'h3C17BFC0);  // lui   $23,0xbfc0
        mem_write_word(32'hBFC000B4, 32'h36F700C8);  // ori   $23,$23,0x00c8
        mem_write_word(32'hBFC000B8, 32'h02E00008);  // jr    $23
        mem_write_word(32'hBFC000BC, 32'hAD960040);  // sw    $22,64($12), delay slot
        mem_write_word(32'hBFC000C0, 32'hAD800040);  // skipped by JR
        mem_write_word(32'hBFC000C4, 32'h00000000);  // nop
        mem_write_word(32'hBFC000C8, 32'hAD890044);  // sw    $9,68($12), JR target
        mem_write_word(32'hBFC000CC, 32'h3C18BFC0);  // lui   $24,0xbfc0
        mem_write_word(32'hBFC000D0, 32'h371800E0);  // ori   $24,$24,0x00e0
        mem_write_word(32'hBFC000D4, 32'h0300F809);  // jalr  $31,$24
        mem_write_word(32'hBFC000D8, 32'hAD960048);  // sw    $22,72($12), delay slot
        mem_write_word(32'hBFC000DC, 32'hAD800048);  // skipped by JALR
        mem_write_word(32'hBFC000E0, 32'hAD9F004C);  // sw    $31,76($12), JALR target
        mem_write_word(32'hBFC000E4, 32'hAD890050);  // sw    $9,80($12), JALR target
        mem_write_word(32'h00000000, 32'h00000000);  // keep data RAM quiet otherwise
        mem_write_word(32'h00000004, 32'h00000000);
        mem_write_word(32'h00000008, 32'h00000000);
        mem_write_word(32'h0000000C, 32'h00000000);
        mem_write_word(32'h00000010, 32'h00000000);
        mem_write_word(32'h00000014, 32'h00000000);
        mem_write_word(32'h00000018, 32'hFFFF_FFFF);
        mem_write_word(32'h0000001C, 32'h00000000);
        mem_write_word(32'h00000020, 32'h00000000);
        mem_write_word(32'h00000024, 32'h00000000);
        mem_write_word(32'h00000028, 32'h00000000);
        mem_write_word(32'h0000002C, 32'h00000000);
        mem_write_word(32'h00000030, 32'h00000000);
        mem_write_word(32'h00000034, 32'h00000000);
        mem_write_word(32'h00000038, 32'h00000000);
        mem_write_word(32'h0000003C, 32'h00000000);
        mem_write_word(32'h00000040, 32'h00000000);
        mem_write_word(32'h00000044, 32'h00000000);
        mem_write_word(32'h00000048, 32'h00000000);
        mem_write_word(32'h0000004C, 32'h00000000);
        mem_write_word(32'h00000050, 32'h00000000);

        #20;
        rst_n = 1'b1;

        repeat (1000) @(posedge clk);

        if (mem[(32'h00000000 & 32'h00000FFF) >> 2] !== 32'h00FF_0005) begin
            $error("Arithmetic/SB mismatch: expected 00ff0005, got %08h", mem[(32'h00000000 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000004 & 32'h00000FFF) >> 2] !== 32'd7) begin
            $error("Branch-delay mismatch: expected delay-slot store value 7, got %0d", mem[(32'h00000004 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000008 & 32'h00000FFF) >> 2] !== 32'h0000_0F00) begin
            $error("Logic mismatch: expected XORI value 00000f00, got %08h", mem[(32'h00000008 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h0000000C & 32'h00000FFF) >> 2] !== 32'd32) begin
            $error("Shift mismatch: expected SLL value 32, got %0d", mem[(32'h0000000C & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000010 & 32'h00000FFF) >> 2] !== 32'd32) begin
            $error("Jump-delay mismatch: expected delay-slot store value 32, got %0d", mem[(32'h00000010 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000014 & 32'h00000FFF) >> 2] !== 32'd6) begin
            $error("HI/LO mismatch: expected MFLO value 6, got %0d", mem[(32'h00000014 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000018 & 32'h00000FFF) >> 2] !== 32'd0) begin
            $error("R0 mismatch: expected immutable zero, got %08h", mem[(32'h00000018 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h0000001C & 32'h00000FFF) >> 2] !== 32'd2
            || mem[(32'h00000020 & 32'h00000FFF) >> 2] !== 32'd3) begin
            $error("Not-taken BEQ mismatch: delay=%08h fallthrough=%08h",
                   mem[(32'h0000001C & 32'h00000FFF) >> 2],
                   mem[(32'h00000020 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000024 & 32'h00000FFF) >> 2] !== 32'hBFC0_006C) begin
            $error("JAL link mismatch: expected bfc0006c, got %08h", mem[(32'h00000024 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000028 & 32'h00000FFF) >> 2] !== 32'd3) begin
            $error("JAL target mismatch: expected 3, got %0d", mem[(32'h00000028 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h0000002C & 32'h00000FFF) >> 2] !== 32'h0000_00FF) begin
            $error("LBU mismatch: expected 000000ff, got %08h", mem[(32'h0000002C & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000038 & 32'h00000FFF) >> 2] !== 32'hFFFF_FFFF) begin
            $error("LB sign-extension mismatch: expected ffffffff, got %08h", mem[(32'h00000038 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000030 & 32'h00000FFF) >> 2] !== 32'h80FF_0000) begin
            $error("SH high-lane mismatch: expected 80ff0000, got %08h", mem[(32'h00000030 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000034 & 32'h00000FFF) >> 2] !== 32'h0000_80FF) begin
            $error("LHU mismatch: expected 000080ff, got %08h", mem[(32'h00000034 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h0000003C & 32'h00000FFF) >> 2] !== 32'd16) begin
            $error("SLLV mismatch: expected 16, got %0d", mem[(32'h0000003C & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000040 & 32'h00000FFF) >> 2] !== 32'd16
            || mem[(32'h00000044 & 32'h00000FFF) >> 2] !== 32'd3) begin
            $error("JR mismatch: delay=%08h target=%08h",
                   mem[(32'h00000040 & 32'h00000FFF) >> 2],
                   mem[(32'h00000044 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (mem[(32'h00000048 & 32'h00000FFF) >> 2] !== 32'd16
            || mem[(32'h0000004C & 32'h00000FFF) >> 2] !== 32'hBFC0_00DC
            || mem[(32'h00000050 & 32'h00000FFF) >> 2] !== 32'd3) begin
            $error("JALR mismatch: delay=%08h link=%08h target=%08h",
                   mem[(32'h00000048 & 32'h00000FFF) >> 2],
                   mem[(32'h0000004C & 32'h00000FFF) >> 2],
                   mem[(32'h00000050 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (wait_state_cycles == 0) begin
            $error("CPU smoke did not exercise bus wait states");
            failures++;
        end

        if (failures == 0) begin
            $display("PASS: ps1_cpu (mips32_1, R3000A mode) executed MIPS I ALU, sub-word memory, control-flow, and wait-state checks");
        end else begin
            $display("FAIL: %0d mismatches", failures);
        end

        $finish;
    end
endmodule
`default_nettype wire
