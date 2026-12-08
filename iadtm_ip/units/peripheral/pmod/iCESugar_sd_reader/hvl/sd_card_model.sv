//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sd_card_model.sv
// Module:      sd_card_model
// Description: SD card in SPI mode for benches (sd_reader_tb, sd_zedboard_tb). Samples
//              MOSI on SCLK rising, changes MISO after SCLK falling, answers CMD0, CMD8,
//              CMD55/ACMD41, CMD58, CMD16 and CMD17 (block 0: byte i = i*37+11, then 55 AA),
//              checks CRC7 on CMD0/CMD8, flags write/erase commands, and logs every command
//              in log_cmd. `errors` counts protocol problems. MISO reads 1 while CS is high.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sd_card_model #(
    parameter bit PRESENT   = 1,
    parameter bit V2        = 1,     // answers CMD8
    parameter bit CCS       = 1,     // OCR CCS (SDHC/SDXC)
    parameter bit BAD_ECHO  = 0,     // CMD8 echoes $55 instead of $AA
    parameter bit BAD_TOKEN = 0,     // CMD17 answers with data error token $01
    parameter int ACMD_BUSY = 2      // ACMD41 answers "idle" this many times first
)(
    input  wire  cs,
    input  wire  sclk,
    input  wire  mosi,
    output logic miso
);
    logic [7:0]  outq [$];
    logic [7:0]  cur = 8'hFF;
    int          obit = 7;
    logic [7:0]  inb;
    int          ibits = 0;
    logic [7:0]  cmdb [6];
    int          cmd_n = 0;
    bit          app = 0;                 // last command was CMD55
    int          acmd_seen = 0;
    int          pre_clocks = 0;          // SCLK rises with CS high before the first command
    bit          pre_mosi_low = 0;
    bit          any_cmd = 0;

    int          log_cmd [$];             // command indices; ACMD41 logged as 41
    int          errors = 0;
    bit          quiet = 0;              // count errors without printing them
    logic [7:0]  data [512];
    initial begin
        for (int i = 0; i < 512; i++) data[i] = 8'(i * 37 + 11);
        data[510] = 8'h55;
        data[511] = 8'hAA;
    end

    function automatic logic [6:0] crc7(input logic [7:0] b [6]);
        logic [6:0] c = 0;
        for (int i = 0; i < 5; i++)
            for (int k = 7; k >= 0; k--) begin
                logic fb = c[6] ^ b[i][k];
                c = {c[5:0], 1'b0};
                if (fb) c = c ^ 7'h09;
            end
        return c;
    endfunction

    function automatic void respond(input logic [7:0] r [$]);
        outq.push_back(8'hFF);                    // NCR = 1 byte
        foreach (r[i]) outq.push_back(r[i]);
    endfunction

    function automatic void process();
        int          idx = cmdb[0][5:0];
        logic [31:0] arg = {cmdb[1], cmdb[2], cmdb[3], cmdb[4]};
        bit          was_app = app;
        app = 0;
        if (!cmdb[5][0]) begin errors++; if (!quiet) $display("[MODEL] CMD%0d end bit clear", idx); end
        if ((idx == 0 || idx == 8) && cmdb[5][7:1] !== crc7(cmdb)) begin
            errors++; if (!quiet) $display("[MODEL] CMD%0d CRC7 %h, expected %h", idx, cmdb[5][7:1], crc7(cmdb));
        end
        if (idx == 24 || idx == 25 || idx == 32 || idx == 33 || idx == 38) begin
            errors++; if (!quiet) $display("[MODEL] write/erase command CMD%0d", idx);
        end
        if (!PRESENT) return;
        log_cmd.push_back(idx);
        case (idx)
            0:  respond('{8'h01});
            8:  if (!V2) respond('{8'h05});
                else if (arg !== 32'h0000_01AA) begin errors++; respond('{8'h05}); end
                else respond('{8'h01, 8'h00, 8'h00, 8'h01, BAD_ECHO ? 8'h55 : 8'hAA});
            55: begin app = 1; respond('{8'h01}); end
            41: begin
                    if (!was_app) begin errors++; if (!quiet) $display("[MODEL] ACMD41 without CMD55"); end
                    if (arg[30] !== V2) begin errors++; if (!quiet) $display("[MODEL] ACMD41 HCS %0d for a v%0d card", arg[30], V2 ? 2 : 1); end
                    respond('{(acmd_seen < ACMD_BUSY) ? 8'h01 : 8'h00});
                    acmd_seen++;
                end
            58: respond('{8'h00, CCS ? 8'hC0 : 8'h80, 8'hFF, 8'h80, 8'h00});
            16: begin
                    if (arg !== 32'd512) begin errors++; if (!quiet) $display("[MODEL] CMD16 block length %0d", arg); end
                    respond('{8'h00});
                end
            17: begin
                    if (arg !== 32'd0) begin errors++; if (!quiet) $display("[MODEL] CMD17 address %h", arg); end
                    respond('{8'h00});
                    repeat (5) outq.push_back(8'hFF);
                    if (BAD_TOKEN) outq.push_back(8'h01);
                    else begin
                        outq.push_back(8'hFE);
                        for (int i = 0; i < 512; i++) outq.push_back(data[i]);
                        outq.push_back(8'h12); outq.push_back(8'h34);
                    end
                end
            default: begin errors++; if (!quiet) $display("[MODEL] unexpected CMD%0d", idx); respond('{8'h04}); end
        endcase
    endfunction

    always @(posedge sclk) begin
        if (cs) begin
            if (!any_cmd) begin pre_clocks++; if (!mosi) pre_mosi_low = 1; end
        end else begin
            inb = {inb[6:0], mosi};
            ibits++;
            if (ibits == 8) begin
                ibits = 0;
                if (cmd_n > 0 || inb[7:6] == 2'b01) begin
                    cmdb[cmd_n] = inb;
                    cmd_n++;
                    if (cmd_n == 6) begin cmd_n = 0; any_cmd = 1; process(); end
                end
            end
        end
    end

    always @(negedge sclk) if (!cs) begin
        if (ibits == 0) begin
            cur  = (outq.size() > 0) ? outq.pop_front() : 8'hFF;
            miso = PRESENT ? cur[7] : 1'b1;
            obit = 6;
        end else begin
            miso = PRESENT ? cur[obit] : 1'b1;
            obit--;
        end
    end

    always @(negedge cs) begin
        ibits = 0;
        cur   = (outq.size() > 0) ? outq.pop_front() : 8'hFF;
        miso  = PRESENT ? cur[7] : 1'b1;
        obit  = 6;
    end
    always @(posedge cs) begin
        miso = 1'b1;
        outq.delete();                            // deselect ends any reply or data block
        if (ibits != 0) begin errors++; if (!quiet) $display("[MODEL] CS raised mid-byte"); end
        cmd_n = 0;
    end
    initial miso = 1'b1;
endmodule

`default_nettype wire
