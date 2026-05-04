


module common_tb;

    //-------------------------------------------------------------------------
    // Local Parameter(s)
    //-------------------------------------------------------------------------
    localparam int N  = 32;
    localparam int Ns = $clog2(N);

    //-------------------------------------------------------------------------
    // Local Net(s)
    //-------------------------------------------------------------------------
    bit  [ N-1:0] ror_x, shl_x, shr_x;
    bit  [Ns-1:0] ror_y, shl_y, shr_y;
    bit  [ N-1:0] maj_x, maj_y, maj_z;
    bit  [ N-1:0] ch_x,  ch_y,  ch_z;
    bit  [ N-1:0] ror_gld, shl_gld, shr_gld, maj_gld, ch_gld;
    wire [ N-1:0] ror_act, shl_act, shr_act, maj_act, ch_act;

    //-------------------------------------------------------------------------
    // Module Instance(s)
    //-------------------------------------------------------------------------
    ror #(N) u_ROR (.x ( ror_x ), .y ( ror_y ),               .ror ( ror_act )); // Rotate Right
    shl #(N) u_SHL (.x ( shl_x ), .y ( shl_y ),               .shl ( shl_act )); // Shift Left
    shr #(N) u_SHR (.x ( shr_x ), .y ( shr_y ),               .shr ( shr_act )); // Shift Right
    maj #(N) u_Maj (.x ( maj_x ), .y ( maj_y ), .z ( maj_z ), .maj ( maj_act )); // Majority
    ch  #(N) u_Ch  (.x ( ch_x  ), .y ( ch_y  ), .z ( ch_z  ), .ch  ( ch_act  )); // Choose

    //-------------------------------------------------------------------------
    // Stimulus
    //-------------------------------------------------------------------------
    initial begin : STIMULUS_BLCOK
        //---------------------------------------------------------------------
        // Rotate-Right, Shift-Left, and Shift-Right
        //---------------------------------------------------------------------
        // Value to be rotated
        ror_x = {N {1'b0}};
        shl_x = {N {1'b0}};
        shr_x = {N {1'b0}};
        // Amount to rotate
        ror_y = {Ns{1'b0}};
        shl_y = {Ns{1'b0}};
        shr_y = {Ns{1'b0}};

        for (int i = 0; i < N; i = i + 1) begin
            // Generate stimulus
            ror_x = $random();
            shl_x = ror_x;
            shr_x = ror_x;
            ror_y = i;
            shl_y = i;
            shr_y = i;
            // Compute Golden
            ror_gld = N'(ror_x >> Ns'(ror_y)) | N'(ror_x << Ns'(N - ror_y));
            shl_gld = N'(shl_x << Ns'(shl_y));
            shr_gld = N'(shr_x >> Ns'(shr_y));
            // compare Actual vs. Golden
            
            if (ror_act !== ror_gld)
                $error("[ERROR][ror] 0x%08x >> %2d = 0x%08x (0x%08x)", ror_x, ror_y, ror_act, ror_gld);
            if (shl_act !== shl_gld)
                $error("[ERROR][shl] 0x%08x << %2d = 0x%08x (0x%08x)", shl_x, shl_y, shl_act, shl_gld);
            if (shr_act !== shr_gld)
                $error("[ERROR][shr] 0x%08x >> %2d = 0x%08x (0x%08x)", shr_x, shr_y, shr_act, shr_gld);
            #1ns;
        end
        //---------------------------------------------------------------------
        // Majority
        //---------------------------------------------------------------------
        for (int j = 0; j < 16; j = j + 1) begin
            maj_x = $random();
            maj_y = $random();
            maj_z = $random();
        
            for (int i = 0; i < N; i = i + 1) begin
                if ($countones({maj_x[i], maj_y[i], maj_z[i]}) >= 2)
                    maj_gld[i] = 1'b1;
                else
                    maj_gld[i] = 1'b0;
            end
            $display("[maj] maj(0x%08x, 0x%08x, 0x%08x) = 0x%08x (0x%08x)", maj_x, maj_y, maj_z, maj_act, maj_gld);
            if (maj_act !== maj_gld)
                $error("[ERROR][maj] maj(0x%08x, 0x%08x, 0x%08x) = 0x%08x (0x%08x)", maj_x, maj_y, maj_z, maj_act, maj_gld);
        end

        //---------------------------------------------------------------------
        // Choose
        //---------------------------------------------------------------------
        for (int j = 0; j < 16; j = j + 1) begin
            ch_x = $random();
            ch_y = $random();
            ch_z = $random();
            // Bitwise choose: if x[i]=1 take y[i], else take z[i]
            for (int i = 0; i < N; i = i + 1) begin
                ch_gld[i] = ch_x[i] ? ch_y[i] : ch_z[i];
            end
            #1ns;
            $display("[ch]  ch(0x%08x, 0x%08x, 0x%08x) = 0x%08x (0x%08x)", ch_x, ch_y, ch_z, ch_act, ch_gld);
            if (ch_act !== ch_gld)
                $error("[ERROR][ch]  ch(0x%08x, 0x%08x, 0x%08x) = 0x%08x (0x%08x)", ch_x, ch_y, ch_z, ch_act, ch_gld);
        end

        $display("[TEST] common_tb complete.");
        $finish;

    end : STIMULUS_BLCOK

endmodule : common_tb
