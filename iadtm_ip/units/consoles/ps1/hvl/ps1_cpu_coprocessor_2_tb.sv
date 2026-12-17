// Author: Kyle D. Gilsdorf
module ps1_cpu_coprocessor_2_tb;
    reg           i_clk;
    reg           i_rst_n;
    reg  [ 4:0] i_reg_adr;
    reg           i_cn;
    reg           i_wr;
    reg           i_rd;
    reg  [31:0] i_wdat;
    wire [31:0] o_rdat;
    wire           i_cmd_valid;
    wire  [24:0] i_cmd;
    wire           o_busy;

    ps1_cpu_coprocessor_2 uut (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_reg_adr(i_reg_adr),
        .i_cn(i_cn),
        .i_wr(i_wr),
        .i_rd(i_rd),
        .i_wdat(i_wdat),
        .o_rdat(o_rdat),
        .i_cmd_valid(i_cmd_valid),
        .i_cmd(i_cmd),
        .o_busy(o_busy)
    );

    initial begin
        // Initialize inputs
        i_clk = 0;
        i_rst_n = 1;
        i_reg_adr = 0;
        i_cn = 0;
        i_wr = 0;
        i_rd = 0;
        i_wdat = 0;
        i_cmd_valid = 0;
        i_cmd = 0;

        // Reset the system
        #10;
        i_rst_n = 0;
        #10;
        i_rst_n = 1;

        // Write data to registers
        i_reg_adr = 0;
        i_wdat = 10;
        i_wr = 1;
        #10;
        i_wr = 0;

        i_reg_adr = 1;
        i_wdat = 20;
        i_wr = 1;
        #10;
        i_wr = 0;

        i_reg_adr = 2;
        i_wdat = 30;
        i_wr = 1;
        #10;
        i_wr = 0;

        i_reg_adr = 3;
        i_wdat = 40;
        i_wr = 1;
        #10;
        i_wr = 0;

        // Issue RTPS command
        i_reg_adr = 4;
        i_cmd = 4'b0000;
        i_cmd_valid = 1;
        #10;
        i_cmd_valid = 0;

        // Read result
        i_reg_adr = 4;
        i_rd = 1;
        #10;
        i_rd = 0;

        $display("RTPS Result: %d", o_rdat);

        // Issue NCLIP command
        i_reg_adr = 4;
        i_cmd = 4'b0001;
        i_cmd_valid = 1;
        #10;
        i_cmd_valid = 0;

        // Read result
        i_reg_adr = 4;
        i_rd = 1;
        #10;
        i_rd = 0;

        $display("NCLIP Result: %d", o_rdat);

        // Issue AVSZ3 command
        i_reg_adr = 4;
        i_cmd = 4'b0010;
        i_cmd_valid = 1;
        #10;
        i_cmd_valid = 0;

        // Read result
        i_reg_adr = 4;
        i_rd = 1;
        #10;
        i_rd = 0;

        $display("AVSZ3 Result: %d", o_rdat);

        $finish;
    end

    always #5 i_clk = ~i_clk;
endmodule