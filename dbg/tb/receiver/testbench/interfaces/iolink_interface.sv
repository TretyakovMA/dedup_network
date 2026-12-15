`ifndef IOLINK_INTERFACE
`define IOLINK_INTERFACE
interface iolink_interface (
    input logic clk,
    input logic rst_n
);
    logic       iolink_rx_val;
    logic[31:0] iolink_rx_data;
    logic       iolink_rx_rdy;

    logic       iolink_tx_val;
    logic[31:0] iolink_tx_data;
    logic       iolink_tx_rdy;

    modport driver (
        output iolink_rx_val, iolink_rx_data, iolink_tx_rdy,
        input  iolink_tx_val, iolink_tx_data, iolink_rx_rdy,
        input  clk, rst_n
    );

    modport monitor (
        input  iolink_rx_val, iolink_rx_data, iolink_tx_rdy,
        input  iolink_tx_val, iolink_tx_data, iolink_rx_rdy,
        input  clk, rst_n
    );
endinterface
`endif