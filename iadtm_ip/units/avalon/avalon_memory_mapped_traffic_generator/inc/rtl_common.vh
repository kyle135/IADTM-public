// Author: Kyle D. Gilsdorf
// rtl_common.vh — Shared type definitions for avalon_memory_mapped_traffic_generator
//
// Included inside the module body of avalon_memory_mapped_traffic_generator.sv.
// Defines the transaction-type enum and the ENABLE constant used by the FSM.

// Transaction type encoding. These are the values of cfg_transaction[2:0], sampled while
// the generator is idle and again after every burst, with cfg_enable = 1:
//
//   3'd0  DO_NOTHING              no traffic
//   3'd1  READ_CONTINUOUSLY       read bursts back to back
//   3'd2  WRITE_CONTINUOUSLY      write bursts back to back
//   3'd3  WRITE_READ_CONTINUOUSLY alternate write burst, read burst, write burst, ...
//                                 starting with a write
//   3'd4  MEMORY_TEST             write the memoryTestBytes window from address 0, read it back
//                                 comparing every beat, repeat with the data inverted
//   3'd5..3'd7                    reserved: treated like DO_NOTHING (no traffic)
//
// A burst that is already running always completes. A different cfg_transaction value
// then ends the current mode and is picked up from idle; cfg_enable = 0 returns the
// generator to idle after the current burst.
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
