// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_cycle_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic rdy = 1'b1;
    logic nmi_n = 1'b1;
    logic wai_nmi_test = 1'b0;
    logic [7:0] data_in;
    wire [7:0] data_out;
    wire [23:0] address;
    wire rwb;
    wire vda;
    wire vpa;
    wire vpb;
    wire mlb;
    wire mx;
    wire emulation;

    logic [7:0] memory [0:65535];
    int cycle = 0;
    int dp_zero_fetch = -1;
    int dp_zero_read = -1;
    int dp_zero_x_fetch = -1;
    int dp_zero_x_read = -1;
    int dp_offset_fetch = -1;
    int dp_offset_read = -1;
    int dp_offset_x_fetch = -1;
    int dp_offset_x_read = -1;
    int dpy_zero_fetch = -1;
    int dpy_zero_read = -1;
    int dpy_offset_fetch = -1;
    int dpy_offset_read = -1;
    int dpi_zero_fetch = -1;
    int dpi_zero_read = -1;
    int dpi_offset_fetch = -1;
    int dpi_offset_read = -1;
    int dpiy_zero_fetch = -1;
    int dpiy_zero_read = -1;
    int dpiy_offset_fetch = -1;
    int dpiy_offset_read = -1;
    int bne_not_fetch = -1;
    int bne_not_next_fetch = -1;
    int bne_taken_fetch = -1;
    int bne_taken_target_fetch = -1;
    int bne_cross_fetch = -1;
    int bne_cross_target_fetch = -1;
    int native_nop_fetch = -1;
    int bra_same_fetch = -1;
    int bra_same_target_fetch = -1;
    int brl_same_fetch = -1;
    int brl_same_target_fetch = -1;
    int bra_cross_fetch = -1;
    int bra_cross_target_fetch = -1;
    int brl_cross_fetch = -1;
    int brl_cross_target_fetch = -1;
    int nmi_vector_low = -1;
    int nmi_vector_high = -1;
    int wai_nmi_vector_low = -1;
    int wai_nmi_vector_high = -1;
    int rmw_read_cycle = -1;
    int rmw_write_cycle = -1;
    int branch_rdy_stalls = 0;
    logic [23:0] branch_rdy_address;
    logic [7:0] dp_zero_value = 8'h00;
    logic [7:0] dp_offset_value = 8'h00;
    logic [7:0] dp_zero_x_value = 8'h00;
    logic [7:0] dp_offset_x_value = 8'h00;
    logic [7:0] dpy_zero_value = 8'h00;
    logic [7:0] dpy_offset_value = 8'h00;
    logic [23:0] dpy_zero_address = 24'hFFFFFF;
    logic [23:0] dpy_offset_address = 24'hFFFFFF;
    logic [7:0] dpi_zero_value = 8'h00;
    logic [7:0] dpi_offset_value = 8'h00;
    logic [7:0] dpiy_zero_value = 8'h00;
    logic [7:0] dpiy_offset_value = 8'h00;

    always #5 clk = ~clk;
    assign data_in = memory[address[15:0]];

    rico_5a22 dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_be(1'b1),
        .i_rdy(rdy),
        .i_irq_n(1'b1),
        .i_nmi_n(nmi_n),
        .i_abort_n(1'b1),
        .i_dat(data_in),
        .o_dat(data_out),
        .o_adr(address),
        .o_rd_wr_n(rwb),
        .o_vda(vda),
        .o_vpa(vpa),
        .o_vp_n(vpb),
        .o_ml_n(mlb),
        .o_mx(mx),
        .o_e(emulation)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle = 0;
        end else begin
            if (dut.u_core.r_state == 5'd3 && address == 24'h00800A && (!vda || !vpa || !rwb))
                $fatal(1, "opcode fetch must assert VDA and VPA");
            if (dut.u_core.r_state == 5'd4 && address == 24'h00800B && (vda || !vpa || !rwb))
                $fatal(1, "direct-page operand fetch must assert VPA only");
            if (dut.u_core.r_state == 5'd9
                && (address == 24'h000010 || address == 24'h000011) && (!vda || vpa || !rwb))
                $fatal(1, "direct-page data read must assert VDA only");
            if (!vpb && address != 24'h00FFFC && address != 24'h00FFFD) begin
                if (!vda || vpa || !rwb)
                    $fatal(1, "interrupt vector read must assert VDA only");
                if (address == 24'h00FFEA) begin
                    if (wai_nmi_test) wai_nmi_vector_low = cycle;
                    else              nmi_vector_low = cycle;
                end else if (address == 24'h00FFEB) begin
                    if (wai_nmi_test) wai_nmi_vector_high = cycle;
                    else              nmi_vector_high = cycle;
                end
                else
                    $fatal(1, "unexpected VPB vector address %06h", address);
            end
            if (nmi_vector_high >= 0 && vda && address == 24'h000010 && rwb) begin
                if (mlb)
                    $fatal(1, "RMW data read must assert MLB");
                rmw_read_cycle = cycle;
            end
            if (nmi_vector_high >= 0 && vda && address == 24'h000010 && !rwb) begin
                if (mlb)
                    $fatal(1, "RMW data write must assert MLB");
                rmw_write_cycle = cycle;
            end
            if (bne_cross_fetch >= 0 && cycle == bne_cross_fetch + 1
                && (address != 24'h0080F5 || vda || !vpa || !rwb))
                $fatal(1, "branch displacement fetch must assert VPA only");
            if (bne_cross_fetch >= 0 && cycle == bne_cross_fetch + 2 && (vda || vpa))
                $fatal(1, "branch page-cross penalty cycle must have invalid VDA/VPA");
            if (dp_offset_fetch >= 0 && cycle == dp_offset_fetch + 2 && (vda || vpa))
                $fatal(1, "D misalignment penalty cycle must have invalid VDA/VPA");
            if (vpa && vda && rwb && address == 24'h00800A)
                dp_zero_fetch = cycle;
            if (vda && !vpa && rwb && address == 24'h000010) begin
                if (dp_zero_x_fetch >= 0 && dp_zero_x_read < 0) begin
                    dp_zero_x_read = cycle;
                    dp_zero_x_value = data_in;
                end else if (dp_zero_read < 0) begin
                    dp_zero_read = cycle;
                    dp_zero_value = data_in;
                end
            end
            if (vpa && vda && rwb && address == 24'h008016)
                dp_offset_fetch = cycle;
            if (vda && !vpa && rwb && address == 24'h000011) begin
                if (dp_offset_x_fetch >= 0 && dp_offset_x_read < 0) begin
                    dp_offset_x_read = cycle;
                    dp_offset_x_value = data_in;
                end else if (dp_offset_read < 0) begin
                    dp_offset_read = cycle;
                    dp_offset_value = data_in;
                end
            end
            if (vda && !vpa && rwb && dpy_zero_fetch >= 0 && dpy_zero_read < 0) begin
                dpy_zero_read = cycle;
                dpy_zero_value = data_in;
                dpy_zero_address = address;
            end
            if (vda && !vpa && rwb && dpy_offset_fetch >= 0 && dpy_offset_read < 0) begin
                dpy_offset_read = cycle;
                dpy_offset_value = data_in;
                dpy_offset_address = address;
            end
            if (vda && !vpa && rwb && address == 24'h000030
                && dpi_zero_fetch >= 0 && dpi_zero_read < 0) begin
                dpi_zero_read = cycle;
                dpi_zero_value = data_in;
            end
            if (vda && !vpa && rwb && address == 24'h000040
                && dpi_offset_fetch >= 0 && dpi_offset_read < 0) begin
                dpi_offset_read = cycle;
                dpi_offset_value = data_in;
            end
            if (vda && !vpa && rwb && address == 24'h000031
                && dpiy_zero_fetch >= 0 && dpiy_zero_read < 0) begin
                dpiy_zero_read = cycle;
                dpiy_zero_value = data_in;
            end
            if (vda && !vpa && rwb && address == 24'h000041
                && dpiy_offset_fetch >= 0 && dpiy_offset_read < 0) begin
                dpiy_offset_read = cycle;
                dpiy_offset_value = data_in;
            end
            if (vpa && vda && rwb && address == 24'h00800C)
                dp_zero_x_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008018)
                dp_offset_x_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00801C)
                bne_not_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00801E)
                bne_not_next_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008020)
                bne_taken_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008024)
                bne_taken_target_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h0080F4)
                bne_cross_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008100)
                bne_cross_target_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008102)
                native_nop_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009003)
                bra_same_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009007) begin
                bra_same_target_fetch = cycle;
                brl_same_fetch = cycle;
            end
            if (vpa && vda && rwb && address == 24'h00900C)
                brl_same_target_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h0090F0)
                bra_cross_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009100) begin
                bra_cross_target_fetch = cycle;
            end
            if (vpa && vda && rwb && address == 24'h0090F8)
                brl_cross_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009104)
                brl_cross_target_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009110)
                dpiy_zero_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009112)
                dpi_zero_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00911E)
                dpi_offset_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00910E)
                dpy_zero_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00911C)
                dpy_offset_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h009120)
                dpiy_offset_fetch = cycle;
            cycle = cycle + 1;
        end
    end

    always @(posedge clk) begin
        if (rst_n && vda && !rwb)
            memory[address[15:0]] <= data_out;
    end

    initial begin
        foreach (memory[index]) memory[index] = 8'hEA;
        memory[16'hFFFC] = 8'h00;
        memory[16'hFFFD] = 8'h80;
        memory[16'hFFEA] = 8'h00;
        memory[16'hFFEB] = 8'h90;
        memory[16'h0010] = 8'hA1;
        memory[16'h0011] = 8'hB2;
        memory[16'h0012] = 8'hC3;
        memory[16'h0020] = 8'h30;
        memory[16'h0021] = 8'h00;
        memory[16'h0030] = 8'h5D;
        memory[16'h0031] = 8'h40;
        memory[16'h0032] = 8'h00;
        memory[16'h0040] = 8'h6E;
        memory[16'h0041] = 8'h9A;

        memory[16'h8000] = 8'h18; // CLC
        memory[16'h8001] = 8'hFB; // XCE: enter native mode
        memory[16'h8002] = 8'hC2; // REP #$20: 16-bit accumulator
        memory[16'h8003] = 8'h20;
        memory[16'h8004] = 8'hA9; // LDA #$0000; TCD: D = 0
        memory[16'h8005] = 8'h00;
        memory[16'h8006] = 8'h00;
        memory[16'h8007] = 8'h5B;
        memory[16'h8008] = 8'hE2; // SEP #$20: 8-bit accumulator
        memory[16'h8009] = 8'h20;
        memory[16'h800A] = 8'hA5; // LDA $10 with D = 0
        memory[16'h800B] = 8'h10;
        memory[16'h800C] = 8'hB5; // LDA $10,X with D = 0
        memory[16'h800D] = 8'h10;
        memory[16'h800E] = 8'hC2; // REP #$20; LDA #$0001; TCD: D = 1
        memory[16'h800F] = 8'h20;
        memory[16'h8010] = 8'hA9;
        memory[16'h8011] = 8'h01;
        memory[16'h8012] = 8'h00;
        memory[16'h8013] = 8'h5B;
        memory[16'h8014] = 8'hE2; // SEP #$20
        memory[16'h8015] = 8'h20;
        memory[16'h8016] = 8'hA5; // LDA $10 with D = 1
        memory[16'h8017] = 8'h10;
        memory[16'h8018] = 8'hB5; // LDA $10,X with D = 1
        memory[16'h8019] = 8'h10;
        memory[16'h801A] = 8'hA9; // LDA #$00 makes Z=1
        memory[16'h801B] = 8'h00;
        memory[16'h801C] = 8'hD0; // BNE not taken: two cycles
        memory[16'h801D] = 8'h02;
        memory[16'h801E] = 8'hA9; // LDA #$01 makes Z=0
        memory[16'h801F] = 8'h01;
        memory[16'h8020] = 8'hD0; // BNE taken within the same page
        memory[16'h8021] = 8'h02;
        memory[16'h8022] = 8'hEA; // skipped
        memory[16'h8023] = 8'hEA; // skipped
        memory[16'h8024] = 8'h4C; // JMP $80F0
        memory[16'h8025] = 8'hF0;
        memory[16'h8026] = 8'h80;
        memory[16'h80F0] = 8'h38; // SEC; XCE: the page-cross cycle exists in emulation mode only
        memory[16'h80F1] = 8'hFB;
        memory[16'h80F2] = 8'hA9; // LDA #$01 makes Z=0
        memory[16'h80F3] = 8'h01;
        memory[16'h80F4] = 8'hD0; // BNE across a page to $8100
        memory[16'h80F5] = 8'h0A;
        memory[16'h8100] = 8'h18; // CLC; XCE: back to native mode before the NMI
        memory[16'h8101] = 8'hFB;
        memory[16'h8102] = 8'hEA; // NOP; the NMI is taken after this fetch
        memory[16'h8103] = 8'hDB; // STP after the NMI boundary
        memory[16'h9000] = 8'h0E; // ASL $0010: check MLB on RMW read/write
        memory[16'h9001] = 8'h10;
        memory[16'h9002] = 8'h00;
        memory[16'h9003] = 8'h80; // BRA within the same page
        memory[16'h9004] = 8'h02;
        memory[16'h9005] = 8'hEA; // skipped
        memory[16'h9006] = 8'hEA; // skipped
        memory[16'h9007] = 8'h82; // BRL within the same page
        memory[16'h9008] = 8'h02;
        memory[16'h9009] = 8'h00;
        memory[16'h900A] = 8'hEA; // skipped
        memory[16'h900B] = 8'hEA; // skipped
        memory[16'h900C] = 8'h4C; // JMP $90F0
        memory[16'h900D] = 8'hF0;
        memory[16'h900E] = 8'h90;
        memory[16'h90F0] = 8'h80; // BRA across a page to $9100
        memory[16'h90F1] = 8'h0E;
        memory[16'h9100] = 8'h4C; // JMP $90F8 to test crossing BRL
        memory[16'h9101] = 8'hF8;
        memory[16'h9102] = 8'h90;
        memory[16'h90F8] = 8'h82; // BRL across a page to $9104
        memory[16'h90F9] = 8'h09;
        memory[16'h90FA] = 8'h00;
        memory[16'h9104] = 8'hC2; // REP #$20; LDA #$0000; TCD: D=0
        memory[16'h9105] = 8'h20;
        memory[16'h9106] = 8'hA9;
        memory[16'h9107] = 8'h00;
        memory[16'h9108] = 8'h00;
        memory[16'h9109] = 8'h5B;
        memory[16'h910A] = 8'hE2; // SEP #$30; set Y=1
        memory[16'h910B] = 8'h30;
        memory[16'h910C] = 8'hA0;
        memory[16'h910D] = 8'h01;
        memory[16'h910E] = 8'hB6; // LDX $10,Y with D=0, reads $0011
        memory[16'h910F] = 8'h10;
        memory[16'h9110] = 8'hB1; // LDA ($20),Y with D=0, reads $0031
        memory[16'h9111] = 8'h20;
        memory[16'h9112] = 8'hB2; // LDA ($20) with D=0, pointer at $0020
        memory[16'h9113] = 8'h20;
        memory[16'h9114] = 8'hC2; // REP #$20; LDA #$0001; TCD: D=1
        memory[16'h9115] = 8'h20;
        memory[16'h9116] = 8'hA9;
        memory[16'h9117] = 8'h01;
        memory[16'h9118] = 8'h00;
        memory[16'h9119] = 8'h5B;
        memory[16'h911A] = 8'hE2; // SEP #$30
        memory[16'h911B] = 8'h30;
        memory[16'h911C] = 8'hB6; // LDX $10,Y with D=1, reads $0012
        memory[16'h911D] = 8'h10;
        memory[16'h911E] = 8'hB2; // LDA ($30) with D=1, pointer at $0031
        memory[16'h911F] = 8'h30;
        memory[16'h9120] = 8'hB1; // LDA ($30),Y with D=1, reads $0041
        memory[16'h9121] = 8'h30;
        memory[16'h9122] = 8'hCB; // WAI for the RDY/NMI interaction check
        memory[16'h9200] = 8'hDB; // STP at the post-WAI NMI vector

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        wait (dp_zero_read >= 0 && dp_zero_x_read >= 0
           && dp_offset_read >= 0 && dp_offset_x_read >= 0
           && bne_not_next_fetch >= 0 && bne_taken_target_fetch >= 0
           && bne_cross_target_fetch >= 0 && native_nop_fetch >= 0);
          @(negedge clk);
          nmi_n = 1'b0;
          @(negedge clk);
          nmi_n = 1'b1;
          wait (nmi_vector_low >= 0 && nmi_vector_high >= 0);
          wait (rmw_read_cycle >= 0 && rmw_write_cycle >= 0
              && bra_same_target_fetch >= 0 && brl_same_target_fetch >= 0
              && bra_cross_target_fetch >= 0 && brl_cross_target_fetch >= 0
              && dpy_zero_read >= 0 && dpy_offset_read >= 0
              && dpi_zero_read >= 0 && dpi_offset_read >= 0
              && dpiy_zero_read >= 0 && dpiy_offset_read >= 0);
        #1;

        if (dp_zero_read - dp_zero_fetch != 2)
            $fatal(1, "D=0 direct-page LDA used %0d cycles, expected 3",
                   dp_zero_read - dp_zero_fetch + 1);
        if (dp_zero_x_read - dp_zero_x_fetch != 3)
            $fatal(1, "D=0 direct-page indexed LDA used %0d cycles, expected 4",
                   dp_zero_x_read - dp_zero_x_fetch + 1);
        if (dp_offset_read - dp_offset_fetch != 3)
            $fatal(1, "D low byte nonzero direct-page LDA used %0d cycles, expected 4",
                   dp_offset_read - dp_offset_fetch + 1);
        if (dp_offset_x_read - dp_offset_x_fetch != 4)
            $fatal(1, "D low byte nonzero direct-page indexed LDA used %0d cycles, expected 5",
                   dp_offset_x_read - dp_offset_x_fetch + 1);
        if (bne_not_next_fetch - bne_not_fetch != 2)
            $fatal(1, "not-taken BNE used %0d cycles, expected 2",
                   bne_not_next_fetch - bne_not_fetch);
        if (bne_taken_target_fetch - bne_taken_fetch != 3)
            $fatal(1, "taken same-page BNE used %0d cycles, expected 3",
                   bne_taken_target_fetch - bne_taken_fetch);
        if (bne_cross_target_fetch - bne_cross_fetch != 6)
            $fatal(1, "page-cross BNE used %0d cycles, expected 6 including RDY waits",
                   bne_cross_target_fetch - bne_cross_fetch);
        if (bra_same_target_fetch - bra_same_fetch != 3)
            $fatal(1, "same-page BRA used %0d cycles, expected 3",
                   bra_same_target_fetch - bra_same_fetch);
        if (brl_same_target_fetch - brl_same_fetch != 4)
            $fatal(1, "same-page BRL used %0d cycles, expected 4",
                   brl_same_target_fetch - brl_same_fetch);
        // Native mode: the page-cross cycle is emulation-only (cycle_modes covers it there).
        if (bra_cross_target_fetch - bra_cross_fetch != 3)
            $fatal(1, "native page-cross BRA used %0d cycles, expected 3",
                   bra_cross_target_fetch - bra_cross_fetch);
        if (brl_cross_target_fetch - brl_cross_fetch != 4)
            $fatal(1, "page-cross BRL used %0d cycles, expected 4",
                   brl_cross_target_fetch - brl_cross_fetch);
        if (dpy_zero_read - dpy_zero_fetch != 3)
            $fatal(1, "D=0 LDX dp,Y used %0d cycles, expected 4",
                   dpy_zero_read - dpy_zero_fetch + 1);
        if (dpy_offset_read - dpy_offset_fetch != 4)
            $fatal(1, "D low byte nonzero LDX dp,Y used %0d cycles, expected 5",
                   dpy_offset_read - dpy_offset_fetch + 1);
        if (dpi_zero_read - dpi_zero_fetch != 4)
            $fatal(1, "D=0 LDA (dp) used %0d cycles, expected 5",
                   dpi_zero_read - dpi_zero_fetch + 1);
        if (dpi_offset_read - dpi_offset_fetch != 5)
            $fatal(1, "D low byte nonzero LDA (dp) used %0d cycles, expected 6",
                   dpi_offset_read - dpi_offset_fetch + 1);
        if (dpiy_zero_read - dpiy_zero_fetch != 4)
            $fatal(1, "D=0 LDA (dp),Y used %0d cycles, expected 5",
                   dpiy_zero_read - dpiy_zero_fetch + 1);
        if (dpiy_offset_read - dpiy_offset_fetch != 5)
            $fatal(1, "D low byte nonzero LDA (dp),Y used %0d cycles, expected 6",
                   dpiy_offset_read - dpiy_offset_fetch + 1);
        if (branch_rdy_stalls != 2)
            $fatal(1, "branch penalty observed %0d RDY wait cycles, expected 2",
                   branch_rdy_stalls);
        if (nmi_vector_high - nmi_vector_low != 1)
            $fatal(1, "native NMI vector reads were not consecutive cycles");
        if (rmw_write_cycle - rmw_read_cycle != 2)
            $fatal(1, "RMW MLB phases were separated by %0d cycles, expected 2",
                   rmw_write_cycle - rmw_read_cycle);
        if (memory[16'h0010] != 8'h42)
            $fatal(1, "ASL RMW stored %02h, expected 42", memory[16'h0010]);
        if (dpy_zero_address != 24'h000011 || dpy_offset_address != 24'h000012
            || dpy_zero_value != 8'hB2 || dpy_offset_value != 8'hC3)
            $fatal(1, "LDX dp,Y read %02h at %06h and %02h at %06h",
                   dpy_zero_value, dpy_zero_address,
                   dpy_offset_value, dpy_offset_address);
        if (dpi_zero_value != 8'h5D || dpi_offset_value != 8'h6E)
            $fatal(1, "LDA (dp) reads returned %02h/%02h, expected 5D/6E",
                   dpi_zero_value, dpi_offset_value);
        if (dpiy_zero_value != 8'h40 || dpiy_offset_value != 8'h9A)
            $fatal(1, "LDA (dp),Y reads returned %02h/%02h, expected 40/9A",
                   dpiy_zero_value, dpiy_offset_value);
        if (dp_zero_value != 8'hA1 || dp_zero_x_value != 8'hA1
            || dp_offset_value != 8'hB2 || dp_offset_x_value != 8'hB2)
            $fatal(1, "direct-page reads returned %02h/%02h and %02h/%02h",
                   dp_zero_value, dp_zero_x_value, dp_offset_value, dp_offset_x_value);

        wait (dut.u_core.r_state == 5'd21);
        @(negedge clk);
        memory[16'hFFEB] = 8'h92;
        wai_nmi_test = 1'b1;
        rdy = 1'b0;
        nmi_n = 1'b0;
        repeat (2) @(negedge clk);
        if (dut.u_core.r_state != 5'd21 || !dut.u_core.r_nmi_pend
            || wai_nmi_vector_low >= 0)
            $fatal(1, "WAI did not hold and latch NMI while RDY was low");
        nmi_n = 1'b1;
        @(negedge clk);
        if (dut.u_core.r_state != 5'd21)
            $fatal(1, "WAI exited before RDY was released");
        rdy = 1'b1;
        wait (wai_nmi_vector_low >= 0 && wai_nmi_vector_high >= 0);
        #1;
        if (wai_nmi_vector_high - wai_nmi_vector_low != 1)
            $fatal(1, "WAI NMI vector reads were not consecutive cycles");

        $display("[ricoh_5a22_cycle_tb] RESULT: PASS (dp, branches, RDY/WAI, NMI VPB, RMW MLB)");
        $finish;
    end

    initial begin
        wait (rst_n && dut.u_core.r_state == 5'd23);
        @(negedge clk);
        branch_rdy_address = address;
        rdy = 1'b0;
        repeat (2) begin
            @(posedge clk);
            if (dut.u_core.r_state != 5'd23 || address != branch_rdy_address || vda || vpa)
                $fatal(1, "RDY wait failed to hold the branch penalty bus/state");
            branch_rdy_stalls = branch_rdy_stalls + 1;
        end
        @(negedge clk);
        rdy = 1'b1;
    end

    initial begin
        #100000;
        $fatal(1, "timeout waiting for direct-page accesses");
    end
endmodule

`default_nettype wire