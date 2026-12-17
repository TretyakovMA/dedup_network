`ifndef I2C_BUS_INTERFACE
`define I2C_BUS_INTERFACE
interface i2c_bus_interface #(
    parameter int N = 1
) (
    input logic clk,
    input logic rst_n
);
    wire [N-1:0] scl;
    wire [N-1:0] sda;

    i2c_interface channel[N](clk, rst_n);

endinterface
`endif
