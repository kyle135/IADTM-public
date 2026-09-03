`timescale 1ns/1ps
`default_nettype none
module mot_68000_gate7_tb;
    logic clk;
    logic rst_n;
    logic dtack_n;
    logic [2:0] ipl_n;
    logic berr_n;
    logic br_n;
    logic bgack_n;
    logic vpa_n;
    logic as_n;
    logic rd_wr_n;
    logic uds_n;
    logic lds_n;
    logic [23:1] adr;
    tri [15:0] dat;
    logic [2:0] fc;
    logic bg_n;
    logic e;
    logic vma_n;
    logic [15:0] fetch_word;
    logic fetch_en;
    logic [15:0] ext1;
    logic [15:0] ext2;
    tri halt_n;
    logic [15:0] stack_memory [0:2];
    logic [15:0] read_data;
    logic [31:0] branch_pc_before;

    assign halt_n = 1'bz;
    assign dtack_n = as_n;
    assign berr_n = 1'b1;
    assign read_data = (adr == 23'h000052) ? stack_memory[0] :
                       (adr == 23'h000053) ? stack_memory[1] :
                       (adr == 23'h000054) ? stack_memory[2] : 16'h0000;
    assign dat = (!as_n && rd_wr_n) ? read_data : 16'hzzzz;

    mot_68000 dut (
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_fetch_en   ( fetch_en   ),
        .i_fetch_word ( fetch_word ),
        .i_ext1       ( ext1       ),
        .i_ext2       ( ext2       ),
        .o_as_n       ( as_n       ),
        .o_rd_wr_n    ( rd_wr_n    ),
        .o_uds_n      ( uds_n      ),
        .o_lds_n      ( lds_n      ),
        .i_dtack_n    ( dtack_n    ),
        .o_adr        ( adr        ),
        .t_dat        ( dat        ),
        .o_fc         ( fc         ),
        .i_ipl_n      ( ipl_n      ),
        .i_berr_n     ( berr_n     ),
        .t_halt_n     ( halt_n     ),
        .i_br_n       ( br_n       ),
        .o_bg_n       ( bg_n       ),
        .i_bgack_n    ( bgack_n    ),
        .o_e          ( e          ),
        .o_vma_n      ( vma_n      ),
        .i_vpa_n      ( vpa_n      )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) begin
            if (adr == 23'h000052) stack_memory[0] <= dat;
            if (adr == 23'h000053) stack_memory[1] <= dat;
        end
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic fetch_word_pulse(input logic [15:0] word_in);
        fetch_word = word_in;
        fetch_en = 1'b1;
        tick;
        fetch_en = 1'b0;
        tick;
    endtask

    task automatic wait_stack;
        while (dut.u_stack_unit.o_busy) tick;
        tick;
    endtask

    initial begin
        rst_n = 1'b0;
        fetch_en = 1'b0;
        fetch_word = 16'h0000;
        ext1 = 16'h0000;
        ext2 = 16'h0000;
        ipl_n = 3'b111;
        br_n = 1'b1;
        bgack_n = 1'b1;
        vpa_n = 1'b1;
        stack_memory[0] = 16'h0000;
        stack_memory[1] = 16'h0000;
        stack_memory[2] = 16'h0000;
        repeat (3) tick;
        rst_n = 1'b1;

        dut.u_register_file.o_ssp = 32'h00000108;
        fetch_word_pulse(16'h6102); // BSR +2
        wait_stack;
        if (stack_memory[0] !== 16'h0000 || stack_memory[1] !== 16'h0002)
            $fatal(1, "BSR return-PC push mismatch: %h %h", stack_memory[0], stack_memory[1]);
        if (dut.u_program_counter.o_pc !== 32'h00000002)
            $fatal(1, "BSR target PC mismatch: %h", dut.u_program_counter.o_pc);
        if (dut.u_register_file.o_ssp !== 32'h00000104)
            $fatal(1, "BSR stack pointer mismatch: %h", dut.u_register_file.o_ssp);

        fetch_word_pulse(16'h4E75); // RTS
        wait_stack;
        if (dut.u_program_counter.o_pc !== 32'h00000002 ||
            dut.u_register_file.o_ssp !== 32'h00000108)
            $fatal(1, "RTS result mismatch: PC=%h SP=%h", dut.u_program_counter.o_pc, dut.u_register_file.o_ssp);

        stack_memory[0] = 16'h001F; // RTR CCR
        stack_memory[1] = 16'h1234; // RTR PC high
        stack_memory[2] = 16'h5678; // RTR PC low
        dut.u_register_file.o_ssp = 32'h00000100;
        fetch_word_pulse(16'h4E77); // RTR
        wait_stack;
        if (dut.u_program_counter.o_pc !== 32'h12345678 ||
            dut.u_status_register.o_ccr !== 8'h1F ||
            dut.u_register_file.o_ssp !== 32'h00000106)
            $fatal(1, "RTR result mismatch: PC=%h CCR=%h SP=%h", dut.u_program_counter.o_pc,
                   dut.u_status_register.o_ccr, dut.u_register_file.o_ssp);

        stack_memory[0] = 16'h0000;
        stack_memory[1] = 16'h0000;
        dut.u_register_file.o_ssp = 32'h00000108;
        ext1 = 16'h0000;
        ext2 = 16'h0120;
        fetch_word_pulse(16'h4EB9); // JSR ($00000120).L
        wait_stack;
        if (stack_memory[0] !== 16'h0000 || stack_memory[1] !== 16'h0006)
            $fatal(1, "JSR return-PC push mismatch: %h %h", stack_memory[0], stack_memory[1]);
        if (dut.u_program_counter.o_pc !== 32'h00000120 ||
            dut.u_register_file.o_ssp !== 32'h00000104)
            $fatal(1, "JSR result mismatch: PC=%h SP=%h", dut.u_program_counter.o_pc,
                   dut.u_register_file.o_ssp);

        ext1 = 16'h0000;
        ext2 = 16'h0240;
        fetch_word_pulse(16'h4EF9); // JMP ($00000240).L
        fetch_word_pulse(16'h4E71); // Retire JMP
        if (dut.u_program_counter.o_pc !== 32'h00000240)
            $fatal(1, "JMP absolute-long target mismatch: PC=%h", dut.u_program_counter.o_pc);

        stack_memory[0] = 16'h0000;
        stack_memory[1] = 16'h0000;
        dut.u_register_file.o_ssp = 32'h00000108;
        branch_pc_before = dut.u_program_counter.o_pc;
        fetch_word_pulse(16'h61FF); // Unsupported 68020 long-displacement BSR
        fetch_word_pulse(16'h4E71); // Fall through without stack activity
        if (stack_memory[0] !== 16'h0000 || stack_memory[1] !== 16'h0000 ||
            dut.u_program_counter.o_pc !== branch_pc_before + 32'd4)
            $fatal(1, "illegal long BSR executed: stack=%h/%h PC=%h", stack_memory[0],
                   stack_memory[1], dut.u_program_counter.o_pc);

        branch_pc_before = dut.u_program_counter.o_pc;
        fetch_word_pulse(16'h60FF); // Unsupported 68020 long-displacement BRA
        fetch_word_pulse(16'h4E71); // Fall through after rejected encoding
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd4)
            $fatal(1, "illegal long branch redirected PC: got %h expected %h",
                   dut.u_program_counter.o_pc, branch_pc_before + 32'd4);

        $display("[mot_68000_gate7_tb] PASS: integrated BSR, JSR, RTS, RTR, JMP, and branch checks");
        $finish;
    end
endmodule : mot_68000_gate7_tb
`default_nettype wire
