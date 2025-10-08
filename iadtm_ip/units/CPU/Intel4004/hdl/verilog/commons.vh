


// +----------+-------------+-------------+-----------------------------------------------+
// |          |     OPR     |     OPA     |                                               |
// | MNEMONIC | D3 D2 D1 D0 | D3 D2 D1 D0 |        Description of Operation               |
// +----------+-------------+-------------+-----------------------------------------------+
// |   NOP    |  0  0  0  0 |  0  0  0  0 | No operation.                                 |
// +----------+-------------+-------------+-----------------------------------------------+
parameter OP_NOP = 8'b0000_0000;
// +----------+-------------+-------------+-----------------------------------------------+
// |          |     OPR     |     OPA     |                                               |
// | MNEMONIC | D3 D2 D1 D0 | D3 D2 D1 D0 |        Description of Operation               |
// +----------+-------------+-------------+-----------------------------------------------+
// |  *JCN    |  0  0  0  1 | C1 C2 C3 C4 | Jump to ROM address A2 A2 A2 A2, A1 A1 A1 A1  |
// |          | A2 A2 A2 A2 | A1 A1 A1 A1 | within the same ROM that contains this JCN    |
// |          |             |             | instruction) if condition C1 C2 C3 C4 is true,|
// |          |             |             | otherwise skip (go to the next instruction in |
// |          |             |             | sequence).                                    |
// +----------+-------------+-------------+-----------------------------------------------+
parameter OP_JCN = 8'b0001_????, INDEX_JCN = 0;
// +----------+-------------+-------------+-----------------------------------------------+
// |          |     OPR     |     OPA     |                                               |
// | MNEMONIC | D3 D2 D1 D0 | D3 D2 D1 D0 |        Description of Operation               |
// +----------+-------------+-------------+-----------------------------------------------+
// |  *FIM    |  0  0  1  0 |  R  R  R  0 | Fetch immediate (direct) from ROM Data D2, D1 |
// |          | D2 D2 D2 D2 | D1 D1 D1 D1 | to index register pair location RRR.          |
// +----------+-------------+-------------+-----------------------------------------------+
parameter OP_FIM = 8'b0010_???0, INDEX_FIM = 1;
// +----------+-------------+-------------+-----------------------------------------------+
// |          |     OPR     |     OPA     |                                               |
// | MNEMONIC | D3 D2 D1 D0 | D3 D2 D1 D0 |        Description of Operation               |
// +----------+-------------+-------------+-----------------------------------------------+
// |  *SRC    |  0  0  1  0 |  R  R  R  1 | Send the address (contents of index register  |
// |          |             |             | pair RRR) to ROM and RAM at X2 and X3 time in |
// |          |             |             | the Instruction Cycle.
// +----------+-------------+-------------+-----------------------------------------------+
parameter OP_SRC = 8'b0010_???1, INDEX_SRC = 1;