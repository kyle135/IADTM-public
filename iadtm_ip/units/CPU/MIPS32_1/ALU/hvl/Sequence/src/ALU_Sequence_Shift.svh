       //--------------------------------------------------------------------------------
        //    31         26 25       21 20       16 15       11 10       6  5           0
        //   .-------------.-----------.-----------.-----------.-----------.-------------.
        // R | 0 0 0 0 0 0 | 0 0 0 0 0 | b b b b b | c c c c c | s s s s s | 1 0 1 0 1 0 |
        //   '-------------'-----------'-----------'-----------'-----------'-------------'
        //         |6|          |5|         |5|         |5|         |5|          |6|
        // [Name]        Shift Left Logical
        // [Assembly]    
        // [Operation]
        // [Description] The contents of the low-order 32-bit word of GPR[b] are shifted
        // left, inserting zeros into the emptied bits; the word ALUOut is placed in 
        // GPR[c]. The bit shift count is specified by s.
        // The sign-bit (bit 31) in the emptied bits; the word ALUOut is placed in GPR[c]. The 
        // bit shift count is specified by shift amount (s).                                                

        // SLLV     Shift Logical Left Logical Variable


        // SRA      Shift Right Arithmetic
        //--------------------------------------------------------------------------------
        //    31         26 25       21 20       16 15       11 10       6  5           0
        //   .-------------.-----------.-----------.-----------.-----------.-------------.
        // R | 0 0 0 0 0 0 | 0 0 0 0 0 | b b b b b | c c c c c | s s s s s | 0 0 0 0 1 1 | SRA
        //   '-------------'-----------'-----------'-----------'-----------'-------------'
        //         |6|          |5|         |5|         |5|         |5|          |6|
        // [Name]        Shift Word Right Arithmetic
        // [Assembly]    SRA c, a, s
        // [Operation]   GPR[c] = GPR[b] >> s
        // [Description] The contents of general register GPR[b] are shifted 
        // right by s bits, sign-extending the high order bit. The 32-bit result 
        // is placed in GPR[c].
        
        
        //-------------------------------------------------------------------------------------
        //    31         26 25       21 20       16 15       11 10       6  5           0
        //   .-------------.-----------.-----------.-----------.-----------.-------------.
        // R | 0 0 0 0 0 0 | a a a a a | b b b b b | c c c c c | 0 0 0 0 0 | 0 0 0 1 1 1 | SRAV
        //   '-------------'-----------'-----------'-----------'-----------'-------------'
        //         |6|          |5|         |5|         |5|         |5|          |6|
        // [Name]        Shift Word Right Arithmetic Variable
        // [Assembly]    SRAV c, a, b
        // [Operation]   GPR[c] = GPR[b] >> GPR[a]
        // [Description] The contents of the low-order 32-bit word of GPR[b] are shifted right,
        // duplicating the sign-bit (bit 31) in the emptied bits; the word result is placed in
        // GPR[c]. The bit-shift amount is specified by the low-order 5 bits of GPR[a].

        //--------------------------------------------------------------------------------
        //    31         26 25       21 20       16 15       11 10       6  5           0
        //   .-------------.-----------.-----------.-----------.-----------.-------------.
        // R | 0 0 0 0 0 0 | 0 0 0 0 0 | b b b b b | c c c c c | s s s s s | 0 0 0 0 1 0 | SRL
        //   '-------------'-----------'-----------'-----------'-----------'-------------'
        //         |6|          |5|         |5|         |5|         |5|          |6|
        // [Name]           Shift Word Right Logical
        // [Assembly]       SRL c, b, s
        // [Description]    rd <- rt >> sa (arithmetic)
        // The contents of the low-order 32-bit word of GPR rt are shifted right,
        // inserting zeros into the emptied bits; the word ALUOut is placed in GPR
        // rd. The bit shift count is specified by sa.


        //--------------------------------------------------------------------------------
        //    31         26 25       21 20       16 15       11 10       6  5           0
        //   .-------------.-----------.-----------.-----------.-----------.-------------.
        // R | 0 0 0 0 0 0 | a a a a a | b b b b b | c c c c c | 0 0 0 0 0 | 0 0 0 1 1 0 | SRLV
        //   '-------------'-----------'-----------'-----------'-----------'-------------'
        //         |6|          |5|         |5|         |5|         |5|          |6|
        // [Name]        Shift Word Right Logical
        // [Assembly]    SRLV c, b, a
        // [Operations]  GPR[c] = 
        // [Description] The contents of general register GPR[b] are shifted 
        // right by GPR[a] bits, sign-extending the high order bit. The 32-bit result is placed in general
