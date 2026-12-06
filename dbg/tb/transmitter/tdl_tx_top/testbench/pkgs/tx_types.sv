`ifndef TX_TYPES
`define TX_TYPES

typedef struct packed {
    logic [11:0] bf1;
    logic [11:0] bf2;
    logic [7:0]  cms1;
    logic [7:0]  cms2;
} tx_hashes_t;

localparam int TX_DICT_SIZE        = 256;
localparam int TX_INPUT_FIFO_DEPTH = 16;

`endif
