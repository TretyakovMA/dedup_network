`ifndef TX_TYPES
`define TX_TYPES

typedef struct packed {
    logic [11:0] bf1;
    logic [11:0] bf2;
    logic [7:0]  cms1;
    logic [7:0]  cms2;
} tx_hashes_t;



typedef enum {
    VERY_SLOW, 
    SLOW, 
    MEDIUM, 
    FAST, 
    VERY_FAST
} sdr_speed_t;

typedef enum {
    AGING_OFF, 
    AGING_VERY_SHORT, 
    AGING_SHORT, 
    AGING_MEDIUM,
    AGING_NORMAL, 
    AGING_LONG
} aging_period_mode_t;

typedef enum {
    SLRU_TINY, 
    SLRU_SMALL, 
    SLRU_NORMAL, 
    SLRU_BALANCED,
    SLRU_LARGE
} slru_thresh_mode_t;

localparam int TX_DICT_SIZE        = 256;
localparam int TX_INPUT_FIFO_DEPTH = 16;

`endif
