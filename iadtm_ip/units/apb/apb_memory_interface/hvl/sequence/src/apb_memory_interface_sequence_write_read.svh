// Author: Kyle D. Gilsdorf
        //---------------------------------------------------------------------
        // Basic Write / Read Tests
        //
        // 1. Write known data to a set of addresses with all byte strobes.
        // 2. Read each address back and verify data matches.
        // 3. Write to address 0 (boundary) and max address (boundary).
        //---------------------------------------------------------------------

        //── 1a. Sequential write then read to multiple addresses ─────────
        for (int i = 0; i < T; i++) begin
            // Write
            `uvm_do_with(item, {
                addr  == i;
                write == 1'b1;
                wdata == (32'hA5A5_0000 + i);
                strb  == 4'b1111;
            })
            // Read back
            `uvm_do_with(item, {
                addr  == i;
                write == 1'b0;
            })
        end

        //── 1b. Write to address 0 (lower boundary) ─────────────────────
        `uvm_do_with(item, {
            addr  == 0;
            write == 1'b1;
            wdata == 32'hDEAD_BEEF;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 0;
            write == 1'b0;
        })

        //── 1c. Write to max address (upper boundary) ───────────────────
        `uvm_do_with(item, {
            addr  == (N - 1);
            write == 1'b1;
            wdata == 32'hCAFE_BABE;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == (N - 1);
            write == 1'b0;
        })

        //── 1d. Read from an unwritten address (should be 0) ────────────
        `uvm_do_with(item, {
            addr  == 500;
            write == 1'b0;
        })

        //── 1e. Write then overwrite same address ────────────────────────
        `uvm_do_with(item, {
            addr  == 42;
            write == 1'b1;
            wdata == 32'h1111_1111;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 42;
            write == 1'b1;
            wdata == 32'h2222_2222;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 42;
            write == 1'b0;
        })

        //── 1f. All-ones and all-zeros data patterns ─────────────────────
        `uvm_do_with(item, {
            addr  == 100;
            write == 1'b1;
            wdata == 32'hFFFF_FFFF;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 100;
            write == 1'b0;
        })

        `uvm_do_with(item, {
            addr  == 101;
            write == 1'b1;
            wdata == 32'h0000_0000;
            strb  == 4'b1111;
        })
        `uvm_do_with(item, {
            addr  == 101;
            write == 1'b0;
        })
