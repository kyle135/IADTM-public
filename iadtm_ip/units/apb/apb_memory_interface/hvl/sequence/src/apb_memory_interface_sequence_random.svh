// Author: Kyle D. Gilsdorf
        //---------------------------------------------------------------------
        // Random write/read Tests
        //
        // 3a. Random writes followed by random reads.
        // 3b. Interleaved random write/read mix.
        // 3c. Fully randomized transactions (solver picks write/read).
        //---------------------------------------------------------------------

        //── 3a. Burst of random writes, then burst of random reads ───────
        for (int i = 0; i < T; i++) begin
            `uvm_do_with(item, {
                write == 1'b1;
                strb  == 4'b1111;
            })
        end
        for (int i = 0; i < T; i++) begin
            `uvm_do_with(item, {
                write == 1'b0;
            })
        end

        //── 3b. Interleaved write-read to same random address ────────────
        for (int i = 0; i < T; i++) begin
            // Randomize an address and data, write it, then read it back
            `uvm_do_with(item, {
                addr  inside {[300:399]};
                write == 1'b1;
                strb  == 4'b1111;
            })
            // Read back from same address (capture addr from write above)
            `uvm_do_with(item, {
                addr  == item.addr;
                write == 1'b0;
            })
        end

        //── 3c. Random byte-strobe writes followed by full read ──────────
        for (int i = 0; i < T; i++) begin
            `uvm_do_with(item, {
                addr  inside {[400:499]};
                write == 1'b1;
                // Let the solver pick random strobe patterns
            })
        end
        for (int i = 400; i < 410; i++) begin
            `uvm_do_with(item, {
                addr  == i;
                write == 1'b0;
            })
        end

        //── 3d. Fully randomized transactions ────────────────────────────
        repeat(T * 5) begin
            `uvm_do(item)
        end
