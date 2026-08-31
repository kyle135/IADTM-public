`timescale 1ns/1ps
`default_nettype none
module tg16_line_buffer_tb;
    localparam integer WIDTH = 16;
    localparam integer DATA_W = 9;
    localparam integer COL_W = $clog2(WIDTH);

    logic clk;
    logic rst_n;
    logic new_line;
    logic [COL_W-1:0] wadr;
    logic [DATA_W-1:0] wdat;
    logic we;
    logic [COL_W-1:0] radr;
    wire [DATA_W-1:0] rdat;

    tg16_line_buffer #(.WIDTH(WIDTH), .DATA_W(DATA_W)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_new_line(new_line),
        .i_wadr(wadr), .i_wdat(wdat), .i_we(we),
        .i_radr(radr), .o_rdat(rdat)
    );

    always #5 clk = ~clk;

    integer c;

    task automatic write_line(input [8:0] tag);
        begin
            for (c = 0; c < WIDTH; c = c + 1) begin
                wadr = c[COL_W-1:0];
                wdat = tag + c[DATA_W-1:0];
                we = 1'b1;
                @(posedge clk);
            end
            we = 1'b0;
        end
    endtask

    task automatic pulse_new_line;
        begin
            // Land solidly mid-cycle (clear of any pending posedge) before
            // asserting, and likewise clear of the triggering posedge
            // before de-asserting, so this blocking-write stimulus can't
            // race the DUT's always_ff sampling of i_new_line on either
            // edge's simulation delta.
            @(negedge clk);
            new_line = 1'b1;
            @(posedge clk);
            @(negedge clk);
            new_line = 1'b0;
        end
    endtask

    task automatic expect_line(input [8:0] tag, input string label);
        begin
            for (c = 0; c < WIDTH; c = c + 1) begin
                radr = c[COL_W-1:0];
                @(posedge clk);
                #1;
                if (rdat !== (tag + c[DATA_W-1:0]))
                    $fatal(1, "%s col=%0d exp=%03h got=%03h", label, c, tag + c[DATA_W-1:0], rdat);
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        new_line = 1'b0;
        wadr = '0;
        wdat = '0;
        we = 1'b0;
        radr = '0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Line A into bank 0 (the reset write bank).
        write_line(9'h100);

        // Swap to bank 1 and write line B; bank 0 (line A) should now be
        // stable and readable.
        pulse_new_line();
        write_line(9'h000);
        expect_line(9'h100, "line_A_after_first_swap");

        // Swap back to bank 0 and write line C; bank 1 (line B) should now
        // be the stable, readable one.
        pulse_new_line();
        write_line(9'h050);
        expect_line(9'h000, "line_B_after_second_swap");

        $display("[PASS] tg16_line_buffer_tb");
        $finish;
    end
endmodule : tg16_line_buffer_tb
`default_nettype wire
