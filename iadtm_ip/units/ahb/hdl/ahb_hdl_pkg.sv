//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_hdl_pkg
// Description:  AHB-Lite type definitions, constants, and enumerations.
//               Shared across all AHB HDL units in this IP library.
//               Follows AMBA 3 AHB-Lite Protocol Specification (IHI0033A).
//-----------------------------------------------------------------------------
package ahb_hdl_pkg;

    //-------------------------------------------------------------------------
    // HTRANS — Transfer type encoding (Table 3-2)
    //-------------------------------------------------------------------------
    typedef enum logic [1:0] {
        AHB_IDLE   = 2'b00,   // No transfer, bus idle
        AHB_BUSY   = 2'b01,   // Busy: master not yet ready for next beat
        AHB_NONSEQ = 2'b10,   // Non-sequential: first (or only) beat
        AHB_SEQ    = 2'b11    // Sequential: continuation of a burst
    } ahb_htrans_e;

    //-------------------------------------------------------------------------
    // HSIZE — Transfer size encoding (Table 3-3)
    //-------------------------------------------------------------------------
    typedef enum logic [2:0] {
        AHB_BYTE     = 3'b000,   //   8-bit transfer
        AHB_HALFWORD = 3'b001,   //  16-bit transfer
        AHB_WORD     = 3'b010,   //  32-bit transfer
        AHB_DWORD    = 3'b011,   //  64-bit transfer
        AHB_4WORD    = 3'b100,   // 128-bit transfer
        AHB_8WORD    = 3'b101,   // 256-bit transfer
        AHB_16WORD   = 3'b110,   // 512-bit transfer
        AHB_32WORD   = 3'b111    //1024-bit transfer
    } ahb_hsize_e;

    //-------------------------------------------------------------------------
    // HBURST — Burst type encoding (Table 3-4)
    //-------------------------------------------------------------------------
    typedef enum logic [2:0] {
        AHB_SINGLE  = 3'b000,   // Single transfer
        AHB_INCR    = 3'b001,   // Incrementing burst, undefined length
        AHB_WRAP4   = 3'b010,   //  4-beat wrapping burst
        AHB_INCR4   = 3'b011,   //  4-beat incrementing burst
        AHB_WRAP8   = 3'b100,   //  8-beat wrapping burst
        AHB_INCR8   = 3'b101,   //  8-beat incrementing burst
        AHB_WRAP16  = 3'b110,   // 16-beat wrapping burst
        AHB_INCR16  = 3'b111    // 16-beat incrementing burst
    } ahb_hburst_e;

    //-------------------------------------------------------------------------
    // HRESP — Transfer response (2-cycle ERROR uses 2 bits in AHB; AHB-Lite
    //          uses 1-bit HRESP: 0=OKAY, 1=ERROR)
    //-------------------------------------------------------------------------
    typedef enum logic {
        AHB_OKAY    = 1'b0,   // Transfer successful
        AHB_ERROR   = 1'b1    // Transfer encountered an error
    } ahb_hresp_e;

    //-------------------------------------------------------------------------
    // HPROT — Protection control (Table 3-5)
    //   [3] : Cacheable      (1) / Non-cacheable  (0)
    //   [2] : Bufferable     (1) / Non-bufferable (0)
    //   [1] : Privileged     (1) / User           (0)
    //   [0] : Instruction    (1) / Data            (0)
    //-------------------------------------------------------------------------
    typedef struct packed {
        logic cacheable;      // HPROT[3]
        logic bufferable;     // HPROT[2]
        logic privileged;     // HPROT[1]
        logic instruction;    // HPROT[0]
    } ahb_hprot_s;

    //-------------------------------------------------------------------------
    // AHB5 extensions (AMBA 5 AHB Protocol Specification, IHI0033B)
    //-------------------------------------------------------------------------

    // HNONSEC — Security attribute (AHB5 §3.2.7)
    //   0 = Secure access
    //   1 = Non-secure access
    typedef enum logic {
        AHB_SECURE     = 1'b0,   // Secure access
        AHB_NON_SECURE = 1'b1    // Non-secure access
    } ahb_hnonsec_e;

    // HEXCL — Exclusive access indicator (AHB5 §7)
    //   0 = Normal transfer
    //   1 = Exclusive transfer (paired with EXOKAY response)
    typedef enum logic {
        AHB_EXCL_NORMAL    = 1'b0,   // Normal transfer
        AHB_EXCL_EXCLUSIVE = 1'b1    // Exclusive transfer
    } ahb_hexcl_e;

    // HMASTLOCK — Locked transfer indicator (AHB-Lite §3.2.6)
    //   0 = Transfer is not locked
    //   1 = Transfer is part of a locked sequence (bus cannot be granted to
    //       another master until the locked sequence completes)
    typedef enum logic {
        AHB_UNLOCKED = 1'b0,   // Normal (unlocked) transfer
        AHB_LOCKED   = 1'b1    // Locked sequence transfer
    } ahb_hmastlock_e;

endpackage : ahb_hdl_pkg
