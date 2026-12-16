`ifndef I2C_INTERFACE
`define I2C_INTERFACE
interface i2c_interface (
    input logic clk,
    input logic rst_n
);
    tri1 scl;
    tri1 sda;
    
    logic scl_drv = 1'b1;
    logic sda_drv = 1'b1;

    assign scl = scl_drv ? 1'bz : 1'b0;
    assign sda = sda_drv ? 1'bz : 1'b0;

    
    modport driver (
        input scl, clk, rst_n,
        output scl_drv, sda_drv
    );

    modport monitor (
        input scl, sda, clk, rst_n
    );
endinterface
`endif