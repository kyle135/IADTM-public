// ============================================================================
// File:     performance_counter.sv
// Module:   performance_counter
// iverilog-compatible rewrite
// ============================================================================
module performance_counter
#(  parameter integer EPOCH_LIMIT = 'd100_000_000
)  (input  wire         signal_clk,
    input  wire         signal_rst,
    input  wire         signal_event,
    output reg   [31:0] signal_count,
    output reg   [31:0] signal_average,
    input  wire         timer_clk
);

    wire           timer_rst;
    reg  [31:0]    timer_cnt;
    wire           timer_epoch;
    reg            timer_epoch_req;
    wire           signal_epoch_req;
    reg            signal_epoch_req_r;
    wire           timer_epoch_ack;

    // 2-FF sync: signal_rst → timer_rst
    reg [1:0] rst_sync_ff;
    always @(posedge timer_clk or posedge signal_rst) begin
        if (signal_rst) rst_sync_ff <= 2'b11;
        else            rst_sync_ff <= {rst_sync_ff[0], 1'b0};
    end
    assign timer_rst = rst_sync_ff[1];

    // Timer epoch counter
    assign timer_epoch = (timer_cnt == (EPOCH_LIMIT - 1));

    always @(posedge timer_clk or posedge timer_rst) begin
        if      (timer_rst   ) timer_cnt <= 32'd0;
        else if (timer_epoch ) timer_cnt <= 32'd0;
        else                   timer_cnt <= timer_cnt + 32'd1;
    end

    // timer_epoch_req toggle: set on epoch, clear once acked
    // 2-FF sync: timer_epoch_req → timer_epoch_ack (already in timer domain)
    // We sync it to signal domain, ack comes back automatically when signal
    // domain sees it. Here we use a simpler pulse approach: generate a level
    // that lasts one epoch period.
    always @(posedge timer_clk or posedge timer_rst) begin
        if      (timer_rst   ) timer_epoch_req <= 1'b0;
        else if (timer_epoch ) timer_epoch_req <= ~timer_epoch_req;
    end

    // 2-FF sync: timer_epoch_req → signal_epoch_req (signal_clk)
    reg [1:0] sepreq_sync_ff;
    always @(posedge signal_clk or posedge signal_rst) begin
        if (signal_rst) sepreq_sync_ff <= 2'b00;
        else            sepreq_sync_ff <= {sepreq_sync_ff[0], timer_epoch_req};
    end
    assign signal_epoch_req = sepreq_sync_ff[1];

    // Edge detect: rising or falling edge of signal_epoch_req = new epoch
    always @(posedge signal_clk or posedge signal_rst) begin
        if (signal_rst) signal_epoch_req_r <= 1'b0;
        else            signal_epoch_req_r <= signal_epoch_req;
    end

    wire epoch_edge;
    assign epoch_edge = (signal_epoch_req != signal_epoch_req_r);

    // On epoch edge: update average from completed count, reset count
    always @(posedge signal_clk or posedge signal_rst) begin
        if      (signal_rst ) signal_average <= 32'd0;
        else if (epoch_edge  ) begin
            if (signal_average == 32'd0)
                signal_average <= signal_count;
            else
                signal_average <= (signal_count + signal_average) >> 1;
        end
    end

    always @(posedge signal_clk or posedge signal_rst) begin
        if      (signal_rst ) signal_count <= 32'd0;
        else if (epoch_edge  ) signal_count <= {31'd0, signal_event};
        else                   signal_count <= signal_count + {31'd0, signal_event};
    end

endmodule
