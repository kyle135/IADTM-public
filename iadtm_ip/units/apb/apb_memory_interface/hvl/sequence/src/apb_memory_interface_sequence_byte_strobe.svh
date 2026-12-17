// Author: Kyle D. Gilsdorf
        //---------------------------------------------------------------------
        // Byte-Strobe Partial Write Tests
        //
        // Verify that individual byte lanes are written independently using
        // the pstrb (write strobe) signal. Unmasked bytes should retain
        // their previous values (read-modify-write behavior).
        //---------------------------------------------------------------------

        //── 2a. Write full word, then overwrite individual byte lanes ────
        // Write 0xAABBCCDD to address 200
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b1;
            wdata == 32'hAABB_CCDD;
            strb  == 4'b1111;
        })

        // Overwrite byte 0 only (bits [7:0]): DD → FF
        // Expected result: 0xAABBCCFF
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b1;
            wdata == 32'h0000_00FF;
            strb  == 4'b0001;
        })
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b0;
        })

        // Overwrite byte 1 only (bits [15:8]): CC → EE
        // Expected result: 0xAABBEEFF
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b1;
            wdata == 32'h0000_EE00;
            strb  == 4'b0010;
        })
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b0;
        })

        // Overwrite byte 2 only (bits [23:16]): BB → 11
        // Expected result: 0xAA11EEFF
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b1;
            wdata == 32'h0011_0000;
            strb  == 4'b0100;
        })
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b0;
        })

        // Overwrite byte 3 only (bits [31:24]): AA → 99
        // Expected result: 0x9911EEFF
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b1;
            wdata == 32'h9900_0000;
            strb  == 4'b1000;
        })
        `uvm_do_with(item, {
            addr  == 200;
            write == 1'b0;
        })

        //── 2b. Upper-half and lower-half writes ────────────────────────
        // Write initial value to address 201
        `uvm_do_with(item, {
            addr  == 201;
            write == 1'b1;
            wdata == 32'h1234_5678;
            strb  == 4'b1111;
        })

        // Lower half write (bytes 0-1): 5678 → ABCD
        // Expected: 0x1234ABCD
        `uvm_do_with(item, {
            addr  == 201;
            write == 1'b1;
            wdata == 32'h0000_ABCD;
            strb  == 4'b0011;
        })
        `uvm_do_with(item, {
            addr  == 201;
            write == 1'b0;
        })

        // Upper half write (bytes 2-3): 1234 → DEAD
        // Expected: 0xDEADABCD
        `uvm_do_with(item, {
            addr  == 201;
            write == 1'b1;
            wdata == 32'hDEAD_0000;
            strb  == 4'b1100;
        })
        `uvm_do_with(item, {
            addr  == 201;
            write == 1'b0;
        })

        //── 2c. No-strobe write (strb=0000) — should not change memory ──
        `uvm_do_with(item, {
            addr  == 202;
            write == 1'b1;
            wdata == 32'hBEEF_CAFE;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 202;
            write == 1'b1;
            wdata == 32'hFFFF_FFFF;
            strb  == 4'b0000;
        })
        `uvm_do_with(item, {
            addr  == 202;
            write == 1'b0;
        })

        //── 2d. Alternating strobe patterns ─────────────────────────────
        // Even bytes only
        `uvm_do_with(item, {
            addr  == 203;
            write == 1'b1;
            wdata == 32'h0000_0000;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 203;
            write == 1'b1;
            wdata == 32'hFF00_FF00;
            strb  == 4'b0101;
        })
        `uvm_do_with(item, {
            addr  == 203;
            write == 1'b0;
        })

        // Odd bytes only
        `uvm_do_with(item, {
            addr  == 204;
            write == 1'b1;
            wdata == 32'h0000_0000;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 204;
            write == 1'b1;
            wdata == 32'h00FF_00FF;
            strb  == 4'b1010;
        })
        `uvm_do_with(item, {
            addr  == 204;
            write == 1'b0;
        })
