// rtl_common.vh — Shared type definitions for avalon_memory_mapped_traffic_generator
//
// Included inside the module body of avalon_memory_mapped_traffic_generator.sv.
// Defines the transaction-type enum and the ENABLE constant used by the FSM.

// Transaction type encoding (matches cfg_transaction[2:0] input)
typedef enum logic [2:0] {
    TRANSACTION_DO_NOTHING              = 3'd0,
    TRANSACTION_READ_CONTINUOUSLY       = 3'd1,
    TRANSACTION_WRITE_CONTINUOUSLY      = 3'd2,
    TRANSACTION_WRITE_READ_CONTINUOUSLY = 3'd3,
    TRANSACTION_MEMORY_TEST             = 3'd4
} traffic_generator_transaction_type_t;

// cfg_enable active value — used in case-concatenation: {cfg_enable, transaction}
localparam bit ENABLE = 1'b1;

// Boolean convenience constants
localparam bit TRUE  = 1'b1;
localparam bit FALSE = 1'b0;
