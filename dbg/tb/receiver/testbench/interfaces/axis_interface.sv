`ifndef AXIS_INTERFACE
`define AXIS_INTERFACE
interface axis_interface (
    input logic clk,
    input logic rst_n
);
    logic [31:0] tdata;
    logic        tvalid;
    logic        tready;
    logic        tlast;
    logic [7:0]  tid;

    
    modport monitor (
        input tdata, tvalid, tlast, tready, tid,
        input clk, rst_n
    );

    
    modport driver (
        output tready, 
        input  tdata, tvalid, tlast, tid,
        input clk, rst_n
    );

endinterface
`endif
