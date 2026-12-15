`ifndef SDR_BUS_INTERFACE
`define SDR_BUS_INTERFACE
interface sdr_bus_interface #(
    parameter int N = 4
) (
    input logic clk,
    input logic rst_n
);
    logic [N-1:0] sdr_clk;
    logic [N-1:0] sdr_data;
    logic [N-1:0] sdr_ready;

    sdr_interface channel[N](clk, rst_n);

    generate
        for (genvar i = 0; i < N; i++) begin : gen_channel
            assign sdr_clk[i]           = channel[i].sdr_clk;
            assign sdr_data[i]          = channel[i].sdr_data;
            assign channel[i].sdr_ready = sdr_ready[i];
        end
    endgenerate
endinterface
`endif
