`ifndef I2C_TYPES
`define I2C_TYPES

typedef enum {
    I2C_WR = 0,
    I2C_RD = 1
} i2c_op_t;

typedef enum {
    ACK  = 0,
    NACK = 1
} i2c_ack_t;

typedef enum {
    I2C_DRIVE_ACK,  
    I2C_DRIVE_DATA
} i2c_action_t;

`endif