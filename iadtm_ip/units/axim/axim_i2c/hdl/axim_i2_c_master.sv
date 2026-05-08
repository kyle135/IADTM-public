// ============================================================================
// axim_i2_c_master.sv — AXI4-Lite to I2C master bridge (iverilog-compatible)
// I2C sequence: START(SDA fall while SCL=1), 7-bit addr + W, ACK, 1 data byte,
//               ACK, STOP(SDA rise while SCL=1).
// ============================================================================
`timescale 1ns/1ps
module axim_i2_c_master
#(  parameter integer A        = 32,
    parameter integer D        = 32,
    parameter integer R        = 3,
    parameter [7:0]   I2C_ADDR = 8'h50,
    parameter integer SCL_DIV  = 4
)  (input  wire          s_axi_aclk,
    input  wire          s_axi_aresetn,
    input  wire          s_axi_awvalid,
    output reg           s_axi_awready,
    input  wire  [A-1:0] s_axi_awaddr,
    input  wire          s_axi_wvalid,
    output reg           s_axi_wready,
    input  wire  [D-1:0] s_axi_wdata,
    output reg           s_axi_bvalid,
    input  wire          s_axi_bready,
    output reg   [1:0]   s_axi_bresp,
    input  wire          s_axi_arvalid,
    output reg           s_axi_arready,
    input  wire  [A-1:0] s_axi_araddr,
    output reg           s_axi_rvalid,
    input  wire          s_axi_rready,
    output reg   [D-1:0] s_axi_rdata,
    output reg   [1:0]   s_axi_rresp,
    output reg           scl,
    inout  wire          sda
);

    // AXI states
    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_GOT_AW = 3'd1;
    localparam [2:0] ST_BPHASE = 3'd2;
    localparam [2:0] ST_I2C    = 3'd3;

    // I2C states
    localparam [4:0] I2C_IDLE      = 5'd0;
    localparam [4:0] I2C_START_SDA = 5'd1;  // SDA falls, SCL still 1 (START)
    localparam [4:0] I2C_START_SCL = 5'd2;  // SCL falls, pre-load bit 6
    localparam [4:0] I2C_ABIT6     = 5'd3;
    localparam [4:0] I2C_ABIT5     = 5'd4;
    localparam [4:0] I2C_ABIT4     = 5'd5;
    localparam [4:0] I2C_ABIT3     = 5'd6;
    localparam [4:0] I2C_ABIT2     = 5'd7;
    localparam [4:0] I2C_ABIT1     = 5'd8;
    localparam [4:0] I2C_ABIT0     = 5'd9;
    localparam [4:0] I2C_ARW       = 5'd10;
    localparam [4:0] I2C_AACK      = 5'd11;
    localparam [4:0] I2C_DBIT7     = 5'd12;
    localparam [4:0] I2C_DBIT6     = 5'd13;
    localparam [4:0] I2C_DBIT5     = 5'd14;
    localparam [4:0] I2C_DBIT4     = 5'd15;
    localparam [4:0] I2C_DBIT3     = 5'd16;
    localparam [4:0] I2C_DBIT2     = 5'd17;
    localparam [4:0] I2C_DBIT1     = 5'd18;
    localparam [4:0] I2C_DBIT0     = 5'd19;
    localparam [4:0] I2C_DACK      = 5'd20;
    localparam [4:0] I2C_STOP_SCL  = 5'd21; // SCL rises before SDA (for STOP)
    localparam [4:0] I2C_STOP_SDA  = 5'd22; // SDA rises while SCL=1 (STOP)
    localparam [4:0] I2C_DONE      = 5'd23;

    reg [2:0]   axi_state;
    reg [D-1:0] wdata_lat;
    reg [4:0]   i2c_state;
    reg [7:0]   i2c_byte;
    reg         sda_out;
    reg         sda_oe;
    assign sda = sda_oe ? sda_out : 1'bz;

    localparam SCL_W = $clog2(SCL_DIV + 1);
    reg [SCL_W-1:0] scl_cnt;
    wire scl_tick = (scl_cnt == SCL_DIV - 1);

    // SCL divider — only runs during active I2C
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (~s_axi_aresetn) scl_cnt <= {SCL_W{1'b0}};
        else if (i2c_state != I2C_IDLE && i2c_state != I2C_DONE) begin
            if (scl_tick) scl_cnt <= {SCL_W{1'b0}};
            else          scl_cnt <= scl_cnt + 1;
        end else           scl_cnt <= {SCL_W{1'b0}};
    end

    // AXI-Lite write state machine
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (~s_axi_aresetn) begin
            axi_state    <= ST_IDLE;
            s_axi_awready<= 1'b1;
            s_axi_wready <= 1'b0;
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
            wdata_lat    <= {D{1'b0}};
        end else case (axi_state)
            ST_IDLE: begin
                s_axi_awready <= 1'b1; s_axi_wready <= 1'b0;
                if (s_axi_awvalid && s_axi_awready) begin
                    s_axi_awready <= 1'b0; s_axi_wready <= 1'b1;
                    axi_state <= ST_GOT_AW;
                end
            end
            ST_GOT_AW: begin
                if (s_axi_wvalid && s_axi_wready) begin
                    wdata_lat <= s_axi_wdata; s_axi_wready <= 1'b0;
                    s_axi_bvalid <= 1'b1; s_axi_bresp <= 2'b00;
                    axi_state <= ST_BPHASE;
                end
            end
            ST_BPHASE: begin
                if (s_axi_bready && s_axi_bvalid) begin
                    s_axi_bvalid <= 1'b0; axi_state <= ST_I2C;
                end
            end
            ST_I2C: begin
                if (i2c_state == I2C_DONE) begin
                    axi_state <= ST_IDLE; s_axi_awready <= 1'b1;
                end
            end
            default: axi_state <= ST_IDLE;
        endcase
    end

    // AXI read (stub: always returns 0)
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (~s_axi_aresetn) begin
            s_axi_arready<=1'b1; s_axi_rvalid<=1'b0;
            s_axi_rdata<={D{1'b0}}; s_axi_rresp<=2'b00;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_arready<=1'b0; s_axi_rvalid<=1'b1;
                s_axi_rdata<={D{1'b0}};
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid<=1'b0; s_axi_arready<=1'b1;
            end
        end
    end

    // I2C state machine
    // Each bit-state invariant:
    //   - At state entry: SCL=0, SDA = bit value for this bit
    //   - scl_tick #1: SCL 0→1 (slave samples SDA)
    //   - scl_tick #2: SCL 1→0, SDA → next bit value, advance state
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (~s_axi_aresetn) begin
            i2c_state <= I2C_IDLE;
            scl <= 1'b1; sda_out <= 1'b1; sda_oe <= 1'b0;
            i2c_byte <= 8'd0;
        end else case (i2c_state)
            I2C_IDLE: begin
                scl <= 1'b1; sda_out <= 1'b1; sda_oe <= 1'b0;
                if (axi_state == ST_I2C) begin
                    i2c_byte <= wdata_lat[7:0];
                    sda_oe   <= 1'b1;
                    i2c_state<= I2C_START_SDA;
                end
            end
            // START: SDA falls while SCL=1
            I2C_START_SDA: begin
                if (scl_tick) begin
                    sda_out   <= 1'b0;         // SDA falls (SCL still 1)
                    i2c_state <= I2C_START_SCL;
                end
            end
            // START: SCL falls, pre-load bit 6
            I2C_START_SCL: begin
                if (scl_tick) begin
                    scl       <= 1'b0;
                    sda_out   <= I2C_ADDR[6];  // pre-load bit 6 for ABIT6
                    i2c_state <= I2C_ABIT6;
                end
            end
            // Address + R/W bits (SCL=0 at entry, SDA=bit already loaded)
            I2C_ABIT6: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[5]; i2c_state<=I2C_ABIT5; end end end
            I2C_ABIT5: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[4]; i2c_state<=I2C_ABIT4; end end end
            I2C_ABIT4: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[3]; i2c_state<=I2C_ABIT3; end end end
            I2C_ABIT3: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[2]; i2c_state<=I2C_ABIT2; end end end
            I2C_ABIT2: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[1]; i2c_state<=I2C_ABIT1; end end end
            I2C_ABIT1: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=I2C_ADDR[0]; i2c_state<=I2C_ABIT0; end end end
            I2C_ABIT0: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=1'b0; i2c_state<=I2C_ARW; end end end  // R/W=0
            I2C_ARW:   begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_oe<=1'b0; i2c_state<=I2C_AACK; end end end  // release for ACK
            // Addr ACK: one SCL pulse (slave drives SDA low for ACK)
            I2C_AACK: begin
                if (scl_tick) begin
                    scl <= ~scl;
                    if (scl) begin  // SCL falling: re-take SDA, pre-load data[7]
                        sda_oe    <= 1'b1;
                        sda_out   <= i2c_byte[7];
                        i2c_state <= I2C_DBIT7;
                    end
                end
            end
            // Data bits
            I2C_DBIT7: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[6]; i2c_state<=I2C_DBIT6; end end end
            I2C_DBIT6: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[5]; i2c_state<=I2C_DBIT5; end end end
            I2C_DBIT5: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[4]; i2c_state<=I2C_DBIT4; end end end
            I2C_DBIT4: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[3]; i2c_state<=I2C_DBIT3; end end end
            I2C_DBIT3: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[2]; i2c_state<=I2C_DBIT2; end end end
            I2C_DBIT2: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[1]; i2c_state<=I2C_DBIT1; end end end
            I2C_DBIT1: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_out<=i2c_byte[0]; i2c_state<=I2C_DBIT0; end end end
            I2C_DBIT0: begin if (scl_tick) begin scl<=~scl; if (scl) begin sda_oe<=1'b0; i2c_state<=I2C_DACK; end end end  // release for ACK
            // Data ACK: one SCL pulse
            I2C_DACK: begin
                if (scl_tick) begin
                    scl <= ~scl;
                    if (scl) begin
                        sda_oe    <= 1'b1;
                        sda_out   <= 1'b0;  // SDA low before STOP
                        i2c_state <= I2C_STOP_SCL;
                    end
                end
            end
            // STOP: SCL rises first (SDA still 0)
            I2C_STOP_SCL: begin
                if (scl_tick) begin
                    scl       <= 1'b1;  // SCL goes high
                    i2c_state <= I2C_STOP_SDA;
                end
            end
            // STOP: SDA rises while SCL=1
            I2C_STOP_SDA: begin
                if (scl_tick) begin
                    sda_out   <= 1'b1;  // SDA rises (STOP condition)
                    i2c_state <= I2C_DONE;
                end
            end
            I2C_DONE: begin
                sda_oe    <= 1'b0;
                i2c_state <= I2C_IDLE;
            end
            default: i2c_state <= I2C_IDLE;
        endcase
    end

endmodule
