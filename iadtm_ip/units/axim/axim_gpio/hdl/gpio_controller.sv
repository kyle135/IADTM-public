

`default_nettype none
module gpio_controller
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int N  = 8,               // GPIO pin count
    parameter int A  = 32,              // AXI address width in bits
    parameter int D  = 32               // AXI data width in bits
)
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          clk,               // Clock
    input  wire          rstn,              // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // AXI4-Lite Write Address Channel      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_awvalid,     // Write address valid
    output logic         s_axi_awready,     // Write address ready
    input  wire  [A-1:0] s_axi_awaddr,      // Write address
    //--------------------------------------//-------------------------------------------
    // AXI4-Lite Write Data Channel         // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_wvalid,      // Write data valid
    output logic         s_axi_wready,      // Write data ready
    input  wire  [D-1:0] s_axi_wdata,       // Write data
    input  wire [D/8-1:0] s_axi_wstrb,      // Write byte strobes
    //--------------------------------------//-------------------------------------------
    // AXI4-Lite Write Response Channel     // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic         s_axi_bvalid,      // Write response valid
    input  wire          s_axi_bready,      // Write response ready
    output logic [1:0]   s_axi_bresp,       // Write response (00=OKAY)
    //--------------------------------------//-------------------------------------------
    // AXI4-Lite Read Address Channel       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_arvalid,     // Read address valid
    output logic         s_axi_arready,     // Read address ready
    input  wire  [A-1:0] s_axi_araddr,      // Read address
    //--------------------------------------//-------------------------------------------
    // AXI4-Lite Read Data Channel          // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic         s_axi_rvalid,      // Read data valid
    input  wire          s_axi_rready,      // Read data ready
    output logic [D-1:0] s_axi_rdata,       // Read data
    output logic [1:0]   s_axi_rresp,       // Read response (00=OKAY)
    //--------------------------------------//-------------------------------------------
    // GPIO                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire  [N-1:0] gpio_in,           // GPIO input pins
    output logic [N-1:0] gpio_out,          // GPIO output value
    output logic [N-1:0] gpio_oe            // GPIO output enable (1=output)
);

    // -------------------------------------------------------------------------
    // Register Map
    //   0x00  OUTPUT_DATA   — GPIO output register    (R/W)
    //   0x04  OUTPUT_ENABLE — GPIO direction register (R/W, 1=output, 0=input)
    //   0x08  INPUT_STATUS  — GPIO input read-back    (RO)
    // -------------------------------------------------------------------------
    logic [D-1:0] reg_output_data;
    logic [D-1:0] reg_output_enable;

    assign gpio_out = reg_output_data  [N-1:0];
    assign gpio_oe  = reg_output_enable[N-1:0];

    // -------------------------------------------------------------------------
    // Write path — latch AW and W independently, commit when both received
    // -------------------------------------------------------------------------
    logic          aw_done;
    logic          w_done;
    logic [A-1:0]  waddr_r;
    logic [D-1:0]  wdata_r;
    logic [D/8-1:0] wstrb_r;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            s_axi_awready    <= 1'b1;
            s_axi_wready     <= 1'b1;
            s_axi_bvalid     <= 1'b0;
            s_axi_bresp      <= 2'b00;
            aw_done          <= 1'b0;
            w_done           <= 1'b0;
            reg_output_data   <= '0;
            reg_output_enable <= '0;
            waddr_r          <= '0;
            wdata_r          <= '0;
            wstrb_r          <= '0;
        end else begin
            // Accept write address
            if (s_axi_awvalid && s_axi_awready) begin
                waddr_r       <= s_axi_awaddr;
                s_axi_awready <= 1'b0;
                aw_done       <= 1'b1;
            end
            // Accept write data
            if (s_axi_wvalid && s_axi_wready) begin
                wdata_r      <= s_axi_wdata;
                wstrb_r      <= s_axi_wstrb;
                s_axi_wready <= 1'b0;
                w_done       <= 1'b1;
            end
            // Commit write when both address and data are held
            if (aw_done && w_done) begin
                case (waddr_r[3:0])
                    4'h0: begin   // OUTPUT_DATA
                        for (int b = 0; b < D/8; b++)
                            if (wstrb_r[b])
                                reg_output_data[b*8 +: 8] <= wdata_r[b*8 +: 8];
                    end
                    4'h4: begin   // OUTPUT_ENABLE
                        for (int b = 0; b < D/8; b++)
                            if (wstrb_r[b])
                                reg_output_enable[b*8 +: 8] <= wdata_r[b*8 +: 8];
                    end
                    default: ;    // 0x08 INPUT_STATUS is read-only; ignore writes
                endcase
                s_axi_bvalid  <= 1'b1;
                s_axi_bresp   <= 2'b00;   // OKAY
                aw_done       <= 1'b0;
                w_done        <= 1'b0;
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
            end
            // Clear bvalid when master accepts
            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // -------------------------------------------------------------------------
    // Read path — single-cycle response
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            s_axi_arready <= 1'b1;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= '0;
            s_axi_rresp   <= 2'b00;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_arready <= 1'b0;
                s_axi_rvalid  <= 1'b1;
                s_axi_rresp   <= 2'b00;
                case (s_axi_araddr[3:0])
                    4'h0:    s_axi_rdata <= reg_output_data;
                    4'h4:    s_axi_rdata <= reg_output_enable;
                    4'h8:    s_axi_rdata <= {{(D-N){1'b0}}, gpio_in};
                    default: s_axi_rdata <= '0;
                endcase
            end
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid  <= 1'b0;
                s_axi_arready <= 1'b1;
            end
        end
    end

endmodule : gpio_controller
`default_nettype wire
