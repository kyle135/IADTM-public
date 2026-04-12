`default_nettype none

module ddr_local_async_bridge
#(
    parameter int SRC_DATA_W = 64,
    parameter int SRC_ADDR_W = 24,
    parameter int DST_DATA_W = 128,
    parameter int DST_ADDR_W = 26,
    parameter int FIFO_DEPTH = 8
)
(
    input  wire                     i_src_clk,
    input  wire                     i_src_rst_n,
    input  wire [SRC_ADDR_W-1:0]    i_src_address,
    input  wire                     i_src_read,
    input  wire                     i_src_write,
    input  wire [7:0]               i_src_byteenable,
    input  wire                     i_src_size,
    input  wire                     i_src_burstbegin,
    input  wire [SRC_DATA_W-1:0]    i_src_writedata,
    output wire                     o_src_ready,
    output wire [SRC_DATA_W-1:0]    o_src_readdata,
    output wire                     o_src_readdatavalid,

    input  wire                     i_dst_clk,
    input  wire                     i_dst_rst_n,
    output reg  [DST_ADDR_W-1:0]    o_dst_address,
    output reg  [DST_DATA_W/8-1:0]  o_dst_be,
    output reg  [2:0]               o_dst_size,
    output reg                      o_dst_burstbegin,
    output reg                      o_dst_read_req,
    output reg                      o_dst_write_req,
    output reg  [DST_DATA_W-1:0]    o_dst_wdata,
    input  wire                     i_dst_ready,
    input  wire [DST_DATA_W-1:0]    i_dst_rdata,
    input  wire                     i_dst_rdata_valid
);

    localparam int REQ_W = SRC_ADDR_W + 1 + 1 + 8 + 1 + 1 + SRC_DATA_W;

    wire [REQ_W-1:0] req_fifo_rdat;
    wire             req_fifo_full;
    wire             req_fifo_empty;
    wire             req_fifo_wena;
    reg              req_fifo_rena;
    reg  [REQ_W-1:0] req_pipe_rdat;
    reg              req_pipe_valid;
    reg              req_fifo_read_pending;

    wire [SRC_DATA_W-1:0] rsp_fifo_rdat;
    wire                  rsp_fifo_full;
    wire                  rsp_fifo_empty;
    wire                  rsp_fifo_wena;
    wire                  rsp_fifo_rena;

    wire [SRC_ADDR_W-1:0] req_address;
    wire                  req_read;
    wire                  req_write;
    wire [7:0]            req_byteenable;
    wire                  req_size;
    wire                  req_burstbegin;
    wire [SRC_DATA_W-1:0] req_writedata;

    assign req_fifo_wena = (i_src_read | i_src_write) & i_src_burstbegin & ~req_fifo_full;
    assign o_src_ready = ~req_fifo_full;

    assign {
        req_address,
        req_read,
        req_write,
        req_byteenable,
        req_size,
        req_burstbegin,
        req_writedata
    } = req_pipe_rdat;

    assign rsp_fifo_wena = i_dst_rdata_valid & ~rsp_fifo_full;
    assign o_src_readdata = rsp_fifo_rdat;
    assign o_src_readdatavalid = ~rsp_fifo_empty;
    assign rsp_fifo_rena = ~rsp_fifo_empty;

    fifo_asynchronous
    #(
        .D         ( REQ_W ),
        .N         ( FIFO_DEPTH ),
        .SYNC_READ ( 1'b1 )
    )
    u_req_fifo
    (
        .i_wclk  ( i_src_clk ),
        .i_wrst_n( i_src_rst_n ),
        .i_wena  ( req_fifo_wena ),
        .i_wdat  ({
            i_src_address,
            i_src_read,
            i_src_write,
            i_src_byteenable,
            i_src_size,
            i_src_burstbegin,
            i_src_writedata
        }),
        .o_full  ( req_fifo_full ),
        .i_rclk  ( i_dst_clk ),
        .i_rrst_n( i_dst_rst_n ),
        .i_rena  ( req_fifo_rena ),
        .o_rdat  ( req_fifo_rdat ),
        .o_empty ( req_fifo_empty )
    );

    fifo_asynchronous
    #(
        .D         ( SRC_DATA_W ),
        .N         ( FIFO_DEPTH ),
        .SYNC_READ ( 1'b0 )
    )
    u_rsp_fifo
    (
        .i_wclk  ( i_dst_clk ),
        .i_wrst_n( i_dst_rst_n ),
        .i_wena  ( rsp_fifo_wena ),
        .i_wdat  ( i_dst_rdata[SRC_DATA_W-1:0] ),
        .o_full  ( rsp_fifo_full ),
        .i_rclk  ( i_src_clk ),
        .i_rrst_n( i_src_rst_n ),
        .i_rena  ( rsp_fifo_rena ),
        .o_rdat  ( rsp_fifo_rdat ),
        .o_empty ( rsp_fifo_empty )
    );

    always @(posedge i_dst_clk or negedge i_dst_rst_n) begin
        if (~i_dst_rst_n) begin
            req_fifo_rena         <= 1'b0;
            req_pipe_rdat         <= {REQ_W{1'b0}};
            req_pipe_valid        <= 1'b0;
            req_fifo_read_pending <= 1'b0;
        end else begin
            req_fifo_rena <= 1'b0;

            if (req_pipe_valid && i_dst_ready)
                req_pipe_valid <= 1'b0;

            if (req_fifo_read_pending) begin
                req_pipe_rdat         <= req_fifo_rdat;
                req_pipe_valid        <= 1'b1;
                req_fifo_read_pending <= 1'b0;
            end

            if ((~req_pipe_valid || i_dst_ready) && ~req_fifo_read_pending && ~req_fifo_empty) begin
                req_fifo_rena         <= 1'b1;
                req_fifo_read_pending <= 1'b1;
            end
        end
    end

    always @(*) begin
        o_dst_address   = {DST_ADDR_W{1'b0}};
        o_dst_be        = {(DST_DATA_W/8){1'b0}};
        o_dst_size      = 3'd0;
        o_dst_burstbegin= 1'b0;
        o_dst_read_req  = 1'b0;
        o_dst_write_req = 1'b0;
        o_dst_wdata     = {DST_DATA_W{1'b0}};

        if (req_pipe_valid) begin
            o_dst_address    = {{(DST_ADDR_W-SRC_ADDR_W){1'b0}}, req_address};
            o_dst_be         = {{((DST_DATA_W/8)-8){1'b0}}, req_byteenable};
            o_dst_size       = {2'b00, req_size};
            o_dst_burstbegin = req_burstbegin;
            o_dst_read_req   = req_read;
            o_dst_write_req  = req_write;
            o_dst_wdata      = {{(DST_DATA_W-SRC_DATA_W){1'b0}}, req_writedata};
        end
    end

endmodule

`default_nettype wire
