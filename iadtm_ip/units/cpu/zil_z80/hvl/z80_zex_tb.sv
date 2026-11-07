//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  z80_zex_tb
// Description:
//   Runs a CP/M .COM image, such as the ZEXDOC instruction exerciser, on the z80
//   core. The image is not part of this repository: pass its path with
//   +IMAGE=<path>. The bench provides the two CP/M services these programs use,
//   console output through BDOS functions 2 and 9, and ends when the program
//   jumps to address 0.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module z80_zex_tb;

    localparam logic [15:0] COM_BASE   = 16'h0100;
    localparam logic [15:0] BDOS_ENTRY = 16'h0005;
    localparam logic [15:0] STACK_TOP  = 16'hF000;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic [7:0]  mem [0:65535];
    wire  [7:0]  dat_i;
    wire  [7:0]  dat_o;
    wire  [15:0] adr;
    wire         m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, halt_n, busak_n;
    logic        started = 1'b0;

    always #5 clk = ~clk;

    assign dat_i = mem[adr];

    always @(posedge clk) begin
        if (!mreq_n && !wr_n)
            mem[adr] = dat_o;
    end

    z80 #(
        .A ( 16 ),
        .D ( 8  )
    ) dut (
        .i_clk     ( clk     ),
        .i_rst_n   ( rst_n   ),
        .i_ce      ( 1'b1    ),
        .i_wait_n  ( 1'b1    ),
        .i_int_n   ( 1'b1    ),
        .i_nmi_n   ( 1'b1    ),
        .i_busrq_n ( 1'b1    ),
        .i_dat     ( dat_i   ),
        .o_dat     ( dat_o   ),
        .o_adr     ( adr     ),
        .o_m1_n    ( m1_n    ),
        .o_mreq_n  ( mreq_n  ),
        .o_iorq_n  ( iorq_n  ),
        .o_rd_n    ( rd_n    ),
        .o_wr_n    ( wr_n    ),
        .o_rfsh_n  ( rfsh_n  ),
        .o_halt_n  ( halt_n  ),
        .o_busak_n ( busak_n )
    );

    wire [7:0]  c  = dut.u_register_file.r_c_q;
    wire [7:0]  e  = dut.u_register_file.r_e_q;
    wire [15:0] de = {dut.u_register_file.r_d_q, dut.u_register_file.r_e_q};

    // Each instruction starts in S_FETCH at T1, so this runs once per fetch.
    wire new_fetch = (dut.r_state_q == z80_pkg::S_FETCH) && (dut.r_tstate_q == 2'd0) && rst_n;

    // These programs print nothing for long stretches, so report progress on stderr.
    longint unsigned cycles = 0;

    always @(negedge clk) begin
        cycles = cycles + 1;
        if ((cycles % 64'd1_000_000_000) == 0)
            $fdisplay(32'h8000_0002, "[z80_zex_tb] %0d cycles, PC=%04x", cycles, dut.r_pc_q);
        if (new_fetch) begin
            if (dut.r_pc_q == COM_BASE)
                started = 1'b1;
            if (dut.r_pc_q == BDOS_ENTRY) begin
                if (c == 8'd2) begin
                    $write("%c", e);
                end else if (c == 8'd9) begin
                    for (logic [15:0] i = de; mem[i] != "$"; i = i + 16'd1)
                        $write("%c", mem[i]);
                end
                $fflush();
            end
            if (started && (dut.r_pc_q == 16'h0000)) begin
                $display("\n[z80_zex_tb] program ended at %0t", $time);
                $finish;
            end
        end
    end

    initial begin
        string path;
        int    fd;
        int    count;
        if (!$value$plusargs("IMAGE=%s", path))
            $fatal(1, "[z80_zex_tb] pass the image with +IMAGE=<path>");
        foreach (mem[i]) mem[i] = 8'h00;
        fd = $fopen(path, "rb");
        if (fd == 0)
            $fatal(1, "[z80_zex_tb] cannot open %s", path);
        count = $fread(mem, fd, int'(COM_BASE));
        $fclose(fd);
        $display("[z80_zex_tb] loaded %0d bytes from %s", count, path);
        // Reset vector to the program; BDOS returns at once; the word at 6 tops the stack.
        {mem[0], mem[1], mem[2]} = {8'hC3, COM_BASE[7:0], COM_BASE[15:8]};
        mem[BDOS_ENTRY]          = 8'hC9;
        {mem[6], mem[7]}         = {STACK_TOP[7:0], STACK_TOP[15:8]};
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
    end

endmodule
