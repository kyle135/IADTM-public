// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The disc image behind tg16_cd_drive's image port, in simulation: a file from
// sw/tg16_cd_image.py, named by +CD_IMAGE=<file> (or the IMAGE parameter). Without one,
// o_present stays low (no disc). A request is answered LATENCY clocks later with its 512
// (header) or 2352 (sector) bytes, one every BYTE_CLKS clocks.
module tg16_cd_disc_model #(
    parameter string IMAGE     = "",
    parameter int    LATENCY   = 64,
    parameter int    BYTE_CLKS = 2
) (
    input  wire        i_clk,
    input  wire        i_req,
    input  wire        i_hdr,
    input  wire [19:0] i_lba,
    output logic       o_present,
    output logic       o_valid,
    output logic [7:0] o_data
);
    int    fd = 0;
    string name;
    int    left = 0, wait_n = 0, gap = 0;

    initial begin
        o_present = 1'b0; o_valid = 1'b0; o_data = 8'h00;
        name = IMAGE;
        void'($value$plusargs("CD_IMAGE=%s", name));
        if (name != "") begin
            fd = $fopen(name, "rb");
            if (fd == 0) $fatal(1, "tg16_cd_disc_model: cannot open %s", name);
            o_present = 1'b1;
            $display("tg16_cd_disc_model: %s", name);
        end
    end

    always @(posedge i_clk) begin
        o_valid <= 1'b0;
        if (i_req && fd != 0) begin
            int off;                            // A 99-minute disc is under 2 GB
            off = i_hdr ? 0 : 512 + int'(i_lba) * 2560;
            void'($fseek(fd, off, 0));
            left   = i_hdr ? 512 : 2352;
            wait_n = LATENCY;
            gap    = 0;
        end else if (left > 0) begin
            if (wait_n > 0) wait_n--;
            else if (gap > 0) gap--;
            else begin
                int c;
                c = $fgetc(fd);
                o_data  <= (c < 0) ? 8'h00 : 8'(c);
                o_valid <= 1'b1;
                left--;
                gap = BYTE_CLKS - 1;
            end
        end
    end
endmodule
`default_nettype wire
