`ifndef RX_TYPES
`define RX_TYPES

typedef enum {
    VERY_SLOW,
    SLOW,
    MEDIUM,
    FAST,
    VERY_FAST
} sdr_speed_t;

typedef enum logic [3:0] {
    IOLINK_READ_REQ     = 4'h1,
    IOLINK_WRITE_REQ    = 4'h2,
    IOLINK_POSTED_WRITE = 4'h3,
    IOLINK_READ_RESP    = 4'h8,
    IOLINK_WRITE_RESP   = 4'h9
} iolink_opcode_t;

typedef enum logic [3:0] {
    IOLINK_OKAY   = 4'h0,
    IOLINK_DECERR = 4'h1,
    IOLINK_HW_ERR = 4'h2
} iolink_status_t;

typedef logic [31:0] iolink_words_t[$];

`endif
