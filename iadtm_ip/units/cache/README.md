
> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼


**Direct-mapped (1 way):** the index picks exactly one line, so there's one comparator and no way mux — cheapest and lowest hit latency, but any two hot addresses that map to the same set evict each other (conflict misses).

'''
┌───────┬───────┬────────┐
│  Tag  │ Index │ Offset │
└───────┴───────┴────────┘
 31   14 13    6 5      0
 
 
Selected set -  
'''
 
 
 
 
 
 N-way set-associative: N comparators plus an N:1 mux per access, with far fewer conflicts. 4- and 8-way are the usual L1/L2 sweet spots.
Fully associative (1 set): a line can sit anywhere, needing a comparator per entry — effectively a CAM. Only practical for small structures, which is exactly why TLBs and victim caches are fully or highly associative.


            ┌───────────┐
            │ Registers │
            └───────────┘
        ┌───────────────────┐
        │    L1 (I + D)     │
        └───────────────────┘

// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼

// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼




Here's the whole thing. A cache geometry is fixed by four inputs: the address width A (use your physical address width, since the tag is physical in a PIPT/VIPT design), the total data capacity C in bytes, the line size B in bytes, and the associativity N (ways per set). Everything else is derived:

offset bits = log₂ B  — enough to address a byte inside one line
number of sets S = C / (B × N)  — total lines C/B, divided across the ways
index bits = log₂ S
tag bits = A − index − offset  — whatever's left over

// Worked example — a 32 KB, 64-byte-line, 4-way L1 on a 32-bit address:
// offset = log₂ 64        = 6
// lines  = 32768 / 64     = 512
// sets   = 512 / 4        = 128
// index  = log₂ 128       = 7
// tag    = 32 − 7 − 6     = 19
                  check:  6 + 7 + 19 = 32 ✓
The thing to notice is that offset is log₂ B and nothing else — capacity and associativity don't appear in it. So changing C or N can never touch the offset; all it can do is slide the boundary between index and tag. Here's that same 32 KB / 64 B cache swept across associativities:
//                     17             9      6     offset = log₂ 64     = 6
//            ┌─────────────────┬─────────┬─────┐  lines  = 32,768 / 64 = 512
// 1-Way (DM) │       TAG       │   IDX   │ OFF │  sets   = 512 / 1-Way = 512
//            └─────────────────┴─────────┴─────┘  index  = log₂ 512    = 9
//             31             14 13      6 5   0   tag    = 32 - 9 - 6  = 17

//                 


//
//                     18             8      6     offset = log₂ 64 bytes       = 6 bits
//            ┌──────────────────┬────────┬─────┐  lines  = 32,768 / 64 bytes  = 512 lines
// 2-Way      │       TAG        │  IDX   │ OFF │  sets   = 512 lines / 2-Way  = 256 indices
//            └──────────────────┴────────┴─────┘  index  = log₂ 256            = 8 bits
//             31              13 12     6 5   0   tag    = 32 - 8 - 6         = 18 bits
//
//
//            ┌───────────────────┬───────┬─────┐
// 3-Way      │       TAG         │  IDX  │ OFF │
//            └───────────────────┴───────┴─────┘
//             31               12 11     6 5   0
//
//                                                 offset = log₂ 64 bytes       = 6 bits
//            ┌────────────────────┬──────┬─────┐  lines  = 32,768 / 64        = 512 lines
// 4-Way      │       TAG          │ IDX  │ OFF │  sets   = 512 lines / 4-Way  = 128 sets (indices)
//            └────────────────────┴──────┴─────┘  index  = log₂ 128           = 7 bits
//             31                11 10   6 5   0   tag    = 32 - 7 - 6        = 19-bits

//             Address Space                      TAG Region
//            ┌─────────┐                       ┌───────┐
//            │ tag = 0 │                       │ set 0 │
//            │   8KB   │                       │  64B  │
//            └─────────┘                       └───────┘
//            ┌─────────┐                       ┌───────┐
//            │ tag = 1 │                       │ set 1 │
//            │   8KB   ├───────────────────────┤  64B  │
//            └─────────┘                       └───────┘
//            ┌─────────┐                       ┌───────┐
//            │ tag = 2 │                       │ set 2 │
//            │   8KB   │                       │  64B  │
//            └─────────┘                       └───────┘


//                         26                6    offset  = log₂ 64 bytes       = 6 bits
//            ┌───────────────────────────┬─────┐ lines   = 4,294,967,296 lines / 64 bytes = 67,108,864
// Fully      │          TAG              │ OFF │ sets    = 0 lines             = 
//            └───────────────────────────┴─────┘ index   = 0
//             31                        6        tag     = 26

// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼


// offset = log₂ 64        = 6
// lines  = 32768 / 64     = 512
// sets   = 512 / 4        = 128
// index  = log₂ 128       = 7
// tag    = 32 − 7 − 6     = 19
                  check:  6 + 7 + 19 = 32 ✓


Each input moves a boundary in a predictable direction (doubling one, holding the others):

Double the line size B → offset gains a bit, and since there are now half as many lines there are half as many sets, so index loses a bit. Tag is unchanged; the offset/index boundary is the one that moves.
Double the associativity N → half as many sets, so index loses a bit and tag gains one (the sweep above). Offset never moves; the index/tag boundary slides.
Double the capacity C → twice as many sets, so index gains a bit and tag loses one. Offset unchanged again.

The reason the tag is what you physically store comes straight out of this. The index and offset are never written into the array — a line's position in the SRAM already encodes them: which set it sits in is its index, and which byte you read within the line is the offset. The only address information you can't recover from position is the tag, so that's what rides alongside the data, plus a handful of status bits.
So per line the metadata SRAM holds tag + 1 (valid) + 1 (dirty, write-back) + state bits — for the 4-way example, 19 + 1 + 1 + 2 (MESI) = 23 bits sitting next to each 512-bit data line. Per set you also keep a little replacement state (e.g. N−1 = 3 bits for tree-PLRU). Totals:
data array     = S × N × (B × 8)        = 512 × 512    = 262,144 bits  (= 32 KB, as expected)
tag/status      = S × N × (tag+V+D+state) = 512 × 23      =  11,776 bits
replacement     = S × replacement_bits    = 128 × 3       =     384 bits
overhead        ≈ 12,160 / 262,144        ≈ 4.6 %
That ~4–5% is the number you actually care about when you're fitting the arrays into block RAM — the data goes in wide LSRAM/BRAM, and the narrow tag+status array is a separate, much smaller memory you size from S × N × (tag+V+D+state). Bump the associativity and the tag array grows on two fronts at once: one more tag bit per line and the wider way-mux feeding the data path.
Happy to turn this into a small parameterized sizing calculator (plug in A, C, B, N, state bits → bit-fields, array depths/widths, overhead), or to show the way-mux + tag-compare as actual RTL for whichever target you're building on.


