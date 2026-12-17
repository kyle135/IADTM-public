// Author: Kyle D. Gilsdorf
// Direct-mapped write-back cache controller — shared parameter package.
// Import this package in both the HDL (DUT) and HVL (testbench) to guarantee
// they always use the same address geometry.
package direct_mapped_cache_controller_pkg;

    // ── Configurable parameters ───────────────────────────────────────────────
    parameter int ADDR_WIDTH     = 32;   // CPU address bus width
    parameter int DATA_WIDTH     = 32;   // word size (bits); must equal CPU data bus width
    parameter int NUM_LINES      = 4;    // number of cache sets; must be a power of 2
    parameter int WORDS_PER_LINE = 4;    // words per cache line; must be a power of 2

    // ── Derived address field widths ──────────────────────────────────────────
    //
    //  Address layout (low bits → high bits):
    //
    //    [BYTE_OFF_W-1 : 0]                      byte offset within a word
    //    [BYTE_OFF_W+BLK_OFF_W-1 : BYTE_OFF_W]  block offset (selects word within line)
    //    [... + INDEX_W - 1 : ...]               set index (selects which cache line)
    //    [ADDR_WIDTH-1 : ...]                    tag (identifies which memory block)
    //
    localparam int BYTE_OFF_W = $clog2(DATA_WIDTH / 8);                           // 2
    localparam int BLK_OFF_W  = $clog2(WORDS_PER_LINE);                           // 2
    localparam int INDEX_W    = $clog2(NUM_LINES);                                 // 4
    localparam int TAG_W      = ADDR_WIDTH - INDEX_W - BLK_OFF_W - BYTE_OFF_W;    // 24

    // ── Cache line type ───────────────────────────────────────────────────────
    //
    //  Packed struct so the synthesizer maps it to a contiguous register array.
    //  data[0] holds the lowest-addressed word in the cache line;
    //  data[WORDS_PER_LINE-1] holds the highest.
    //
    typedef struct packed {
        logic                                      valid;
        logic                                      dirty;
        logic [TAG_W-1:0]                          tag;
        logic [WORDS_PER_LINE-1:0][DATA_WIDTH-1:0] data;
    } cache_entry_t;

endpackage : direct_mapped_cache_controller_pkg
