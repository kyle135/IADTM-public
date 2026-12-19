// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_video_bus_tb;
    logic clk;
    logic rst_n;
    wire video_access;
    wire video_vdc_select;
    wire video_write;
    wire [2:0] video_addr;
    wire [7:0] video_wdata;
    integer access_count;
    integer cycles;

    tg16_system #(
        .ROM_HEX("../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_video_bus.hex")
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'hFF),
        .i_video_rdat(8'hA5),
        .o_gpio(),
        .o_phy_adr(),
        .o_rd_n(),
        .o_wr_n(),
        .o_video_acc(video_access),
        .o_video_vdc_sel(video_vdc_select),
        .o_video_wr(video_write),
        .o_video_adr(video_addr),
        .o_video_wdat(video_wdata),
        .o_sync(),
        .o_high_speed(),
        .o_audio(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (video_access) begin
            case (access_count)
                0: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b1, 3'd0, 8'h05})
                    $fatal(1, "bad VDC select write");
                1: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b1, 3'd1, 8'h03})
                    $fatal(1, "bad VDC data write");
                2: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b0, 3'd2, 8'h35})
                    $fatal(1, "bad VCE address-low write");
                3: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b0, 3'd3, 8'h00})
                    $fatal(1, "bad VCE address-high write");
                4: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b0, 3'd4, 8'h1C})
                    $fatal(1, "bad VCE color-low write");
                5: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b1, 1'b0, 3'd5, 8'h01})
                    $fatal(1, "bad VCE color-high write");
                6: if ({video_write, video_vdc_select, video_addr, video_wdata} !== {1'b0, 1'b0, 3'd0, 8'hA5})
                    $fatal(1, "bad VCE read data");
                default: $fatal(1, "video access repeated");
            endcase
            access_count <= access_count + 1;
        end
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        access_count = 0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        for (cycles = 0; cycles < 5000 && access_count < 7; cycles = cycles + 1)
            @(posedge clk);
        repeat (100) @(posedge clk);

        if (access_count != 7)
            $fatal(1, "expected 6 writes and 1 read, got %0d accesses", access_count);

        $display("[PASS] tg16_video_bus_tb VDC/VCE decode, one-shot writes, and readback");
        $finish;
    end
endmodule : tg16_video_bus_tb
`default_nettype wire