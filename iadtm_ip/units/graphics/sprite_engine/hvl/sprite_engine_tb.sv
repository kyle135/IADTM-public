// Author: Kyle D. Gilsdorf

`default_nettype none
//---------------------------------------------------------------------------------------
// Module:      sprite_engine_tb
// Description: Wishbone B3 testbench for the Sprite Engine.
//              Includes a cycle-accurate Wishbone B3 BFM and a test sequence that
//              configures a single sprite and starts a frame render.
//
// NOTE: No DUT exists yet — the sprite_engine HDL has not been written.
//       A combinational stub is wired to the Wishbone signals so that the BFM
//       tasks compile and elaborate.  Replace the stub with the real DUT once
//       the RTL is available.
//---------------------------------------------------------------------------------------
module sprite_engine_tb;

    //-----------------------------------------------------------------------------------
    // Wishbone B3 shared-bus signals (master drives; stub slave responds)
    //-----------------------------------------------------------------------------------
    bit          wb_clk  = 1'b0;   // Bus clock
    bit          wb_rst  = 1'b0;   // Synchronous reset, active-high (B3)
    logic [31:0] wb_adr  = '0;     // Address output from master
    logic [31:0] wb_dat_o = '0;    // Data output from master (write data)
    logic [31:0] wb_dat_i;         // Data input to master (read data)
    logic        wb_we   = 1'b0;   // Write enable: 1 = write, 0 = read
    logic        wb_stb  = 1'b0;   // Strobe: valid address/data on bus
    logic        wb_cyc  = 1'b0;   // Bus cycle active
    logic        wb_ack;           // Acknowledge from slave

    //-----------------------------------------------------------------------------------
    // Local variables
    //-----------------------------------------------------------------------------------
    logic [31:0] RegisterReadData;

    //-----------------------------------------------------------------------------------
    // Clock generation — 50 MHz
    //-----------------------------------------------------------------------------------
    initial forever #10ns wb_clk = ~wb_clk;

    //-----------------------------------------------------------------------------------
    // Reset — hold for 4 clock cycles
    //-----------------------------------------------------------------------------------
    initial begin : RESET
        wb_rst = 1'b1;
        repeat (4) @(posedge wb_clk);
        @(negedge wb_clk);
        wb_rst = 1'b0;
    end : RESET

    //-----------------------------------------------------------------------------------
    // Stub DUT — single-cycle combinational acknowledge, fixed read-data.
    // Replace this block with the sprite_engine module instance once available.
    //-----------------------------------------------------------------------------------
    assign wb_ack   = wb_stb & wb_cyc & ~wb_rst;
    assign wb_dat_i = 32'hDEAD_BEEF;    // placeholder read-data

    //-----------------------------------------------------------------------------------
    // Wishbone register address constants (from README memory map)
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SE_CTRL    = 32'h0200_0000;
    localparam logic [31:0] SE_SP_INDX = 32'h0200_0004;
    localparam logic [31:0] SE_TF_0    = 32'h0200_0008;
    localparam logic [31:0] SE_TF_1    = 32'h0200_000C;
    localparam logic [31:0] SE_TF_2    = 32'h0200_0010;
    localparam logic [31:0] SE_TF_3    = 32'h0200_0014;
    localparam logic [31:0] SE_FRM     = 32'h0200_0018;
    localparam logic [31:0] SE_FRM_SZ  = 32'h0200_001C;
    localparam logic [31:0] SE_FRM_CLR = 32'h0200_0020;

    //-----------------------------------------------------------------------------------
    // Task: Wishbone_WriteRegister
    //   Performs a single Wishbone B3 write cycle to the given address.
    //   Waits for ACK before releasing the bus.
    //-----------------------------------------------------------------------------------
    task automatic Wishbone_WriteRegister(
        input logic [31:0] addr,
        input logic [31:0] data
    );
        @(posedge wb_clk);
        wb_adr   <= addr;
        wb_dat_o <= data;
        wb_we    <= 1'b1;
        wb_stb   <= 1'b1;
        wb_cyc   <= 1'b1;
        do @(posedge wb_clk); while (!wb_ack);
        wb_stb   <= 1'b0;
        wb_we    <= 1'b0;
        wb_cyc   <= 1'b0;
    endtask : Wishbone_WriteRegister

    //-----------------------------------------------------------------------------------
    // Task: Wishbone_ReadRegister
    //   Performs a single Wishbone B3 read cycle from the given address.
    //   The sampled data is returned through the output argument.
    //-----------------------------------------------------------------------------------
    task automatic Wishbone_ReadRegister(
        input  logic [31:0] addr,
        output logic [31:0] data
    );
        @(posedge wb_clk);
        wb_adr   <= addr;
        wb_dat_o <= '0;
        wb_we    <= 1'b0;
        wb_stb   <= 1'b1;
        wb_cyc   <= 1'b1;
        do @(posedge wb_clk); while (!wb_ack);
        data     = wb_dat_i;
        wb_stb   <= 1'b0;
        wb_cyc   <= 1'b0;
    endtask : Wishbone_ReadRegister

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        // Wait for reset to de-assert
        @(negedge wb_rst);
        repeat (4) @(posedge wb_clk);

        //----------------------------------------------------------------------
        // Configure the frame buffer
        //----------------------------------------------------------------------
        Wishbone_WriteRegister(SE_FRM,     32'h0000_0000); // render buffer at address 0
        Wishbone_WriteRegister(SE_FRM_SZ,  32'h0280_01E0); // 640 (H) x 480 (V)
        Wishbone_WriteRegister(SE_FRM_CLR, 32'h0000_0000); // black background

        //----------------------------------------------------------------------
        // Configure sprite 0: 32x32 pixels, no flip, 1:1 scale, SPRITE_VALID
        // SE_TF_0 [31:24]=V_SIZE=32, [23:16]=H_SIZE=32, [15:8]=ALPHA=0, [7:0]=ANGLE=0
        // SE_TF_1 [20]=SPRITE_VALID, [17]=X_SCALE_DIR=upscale, [16:9]=X_SCALE=1,
        //         [8]=Y_SCALE_DIR=upscale, [7:0]=Y_SCALE=1
        //----------------------------------------------------------------------
        Wishbone_WriteRegister(SE_SP_INDX, 32'h0000_0000); // select sprite slot 0
        Wishbone_WriteRegister(SE_TF_0,    32'h2020_0000); // 32x32, alpha=0, angle=0
        Wishbone_WriteRegister(SE_TF_1,    32'h0010_0201); // valid, upscale x1/y1
        Wishbone_WriteRegister(SE_TF_2,    32'h0300_0000); // source: sprite buffer base
        Wishbone_WriteRegister(SE_TF_3,    32'h0000_0000); // destination: render buffer base

        //----------------------------------------------------------------------
        // Start the rendering engine (SE_CTRL[0] = START, auto-resets after 1 clk)
        //----------------------------------------------------------------------
        Wishbone_WriteRegister(SE_CTRL, 32'h0000_0001);

        //----------------------------------------------------------------------
        // Poll SE_CTRL[1] (SE_INT_STAT) for frame-complete interrupt
        //----------------------------------------------------------------------
        begin : POLL_LOOP
            logic [31:0] ctrl_val;
            int poll_count;
            poll_count = 0;
            forever begin
                Wishbone_ReadRegister(SE_CTRL, ctrl_val);
                if (ctrl_val[1]) begin
                    $display("[TB] SE_CTRL[1] set (SE_CTRL=0x%08X)", ctrl_val);
                    break;
                end
                if (poll_count >= 1000)
                    $fatal(1, "[TB] TIMEOUT waiting for SE_INT_STAT");
                poll_count++;
                repeat (10) @(posedge wb_clk);
            end
        end : POLL_LOOP

        //----------------------------------------------------------------------
        // Read back the sprite index register to confirm read path works
        //----------------------------------------------------------------------
        Wishbone_ReadRegister(SE_SP_INDX, RegisterReadData);
        if (RegisterReadData !== 32'h0000_0000)
            $fatal(1, "[TB] SE_SP_INDX readback = 0x%08X, expected 0x00000000 (the bench drives a stub slave; sprite_engine has no RTL yet)",
                   RegisterReadData);
        $display("[TB] SE_SP_INDX readback = 0x%08X", RegisterReadData);

        repeat (10) @(posedge wb_clk);
        $display("[TB] PASS");
        $finish;
    end : TEST

endmodule : sprite_engine_tb
`default_nettype wire