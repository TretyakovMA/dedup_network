`ifndef TDL_I2C_PKG
`define TDL_I2C_PKG

package tdl_i2c_pkg;
    typedef logic [2:0] i2c_cmd_op_t;
    typedef logic [1:0] i2c_rsp_status_t;

    localparam i2c_cmd_op_t CMD_START   = 3'd0;
    localparam i2c_cmd_op_t CMD_RESTART = 3'd1;
    localparam i2c_cmd_op_t CMD_WRITE   = 3'd2;
    localparam i2c_cmd_op_t CMD_READ    = 3'd3;
    localparam i2c_cmd_op_t CMD_STOP    = 3'd4;

    localparam i2c_rsp_status_t RSP_OK      = 2'd0;
    localparam i2c_rsp_status_t RSP_NACK    = 2'd1;
    localparam i2c_rsp_status_t RSP_TIMEOUT = 2'd2;
    localparam i2c_rsp_status_t RSP_BUS_ERR = 2'd3;
endpackage

`endif
