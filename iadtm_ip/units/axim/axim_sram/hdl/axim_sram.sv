// Company:    It's All Digital To Me
// Module:     axim_sram
// NOTE: Original design was authored in VHDL (library IEEE). Body replaced with a
//       registered SystemVerilog SRAM controller (see state machine below). Despite
//       the historical unit name, this is a strobe/go_i interface, not AXI.
`default_nettype none

module axim_sram
#(
    parameter ADDR_WIDTH = 26,
    parameter DATA_WIDTH = 16
)  (//----------------------------------------------//------------------------
    // Clock and Reset(s)                           //
    //----------------------------------------------//------------------------
    output wire                  clk_o,             //
    input  wire                  rst_n_i,           // Active-low async reset (new; was absent from the original stub)
    //----------------------------------------------//-------------------------------
    //
    //----------------------------------------------//-------------------------------
    output wire [ADDR_WIDTH-1:0] addr_o,            //
    output wire                  addr_valid_o,      //
    output wire                  cntl_reg_enable_o, //
    output wire                  chip_enable_o,     //
    output wire                  output_enable_o,   //
    output wire                  write_en_o,        //
    output wire                  lower_byte_en_o,   //
    output wire                  upper_byte_en_o,   //
    inout  wire [DATA_WIDTH-1:0] data_io,           //
    input  wire                  wait_i,            // Externally asserted to hold the access open an extra cycle
    //----------------------------------------------//----------------------------------
    //
    //----------------------------------------------//---------------------------------------
    input  wire                  clk_i ,              //
    input  wire [ADDR_WIDTH-1:0] addr_i,              //
    input  wire                  we_i,                //
    input  wire [DATA_WIDTH-1:0] data_i,              //
    output wire [DATA_WIDTH-1:0] data_o,             //
    input  wire                  go_i,               // Pulse for one cycle to start a transaction; ignored while busy.
    output wire                  done_o              // New; pulses for one cycle when data_o/write is valid.
);

    // Registered controller: on go_i (only accepted from IDLE), latch the request and
    // drive chip/address/enables for the access; wait_i can hold the access open for
    // extra cycles (emulating slow external SRAM / wait-state insertion). done_o pulses
    // on the final access cycle (wait_i low), the same cycle data_o is valid for a read.
    typedef enum logic [1:0] { S_IDLE, S_ACCESS } state_t;
    state_t r_state;

    logic [ADDR_WIDTH-1:0] r_addr;
    logic                  r_we;
    logic [DATA_WIDTH-1:0] r_wdata;
    logic [DATA_WIDTH-1:0] r_rdata;

    wire w_accessing = (r_state == S_ACCESS);
    wire w_last_cycle = w_accessing & ~wait_i;

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            r_state <= S_IDLE;
            r_addr  <= '0;
            r_we    <= 1'b0;
            r_wdata <= '0;
            r_rdata <= '0;
        end else begin
            unique case (r_state)
                S_IDLE: begin
                    if (go_i) begin
                        r_addr  <= addr_i;
                        r_we    <= we_i;
                        r_wdata <= data_i;
                        r_state <= S_ACCESS;
                    end
                end
                S_ACCESS: begin
                    if (!r_we) r_rdata <= data_io;   // keep sampling; last sample (w_last_cycle) is the valid one
                    if (w_last_cycle) r_state <= S_IDLE;
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end

    assign clk_o             = clk_i;
    assign addr_o            = r_addr;
    assign addr_valid_o      = w_accessing;
    assign cntl_reg_enable_o = 1'b0;
    assign chip_enable_o     = w_accessing;
    assign output_enable_o   = w_accessing & ~r_we;
    assign write_en_o        = w_accessing &  r_we;
    assign lower_byte_en_o   = w_accessing;
    assign upper_byte_en_o   = w_accessing;
    assign data_o             = r_rdata;
    assign data_io            = (w_accessing & r_we) ? r_wdata : {DATA_WIDTH{1'bz}};
    assign done_o             = w_last_cycle;

endmodule : axim_sram
`default_nettype wire

