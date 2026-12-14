`ifndef TDL_TX_CRC
`define TDL_TX_CRC
// Последовательный расчёт CRC-6/CDMA2000-B для KEY и CRC-8/I-432-1 для длинных кадров.
module tdl_tx_crc (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       clear,
    input  logic       start,
    input  logic       short_frame,
    input  logic       step,
    input  logic       data_bit,
    output logic [7:0] crc_value
);
    logic       short_q;
    logic [7:0] remainder_q;
    logic       feedback;
    logic [7:0] shifted;

    // У обоих полиномов младшие члены x^2 + x + 1. Биты поступают старшим вперёд.
    assign feedback = data_bit ^ (short_q ? remainder_q[5] : remainder_q[7]);
    assign shifted  = short_q ? {2'b00, remainder_q[4:0], 1'b0}
                              : {remainder_q[6:0], 1'b0};

    // Финальный XOR не участвует в обратной связи.
    assign crc_value = short_q ? remainder_q : (remainder_q ^ 8'h55);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            short_q     <= 1'b0;
            remainder_q <= '0;
        end else if (clear) begin
            short_q     <= 1'b0;
            remainder_q <= '0;
        end else if (start) begin
            short_q     <= short_frame;
            remainder_q <= short_frame ? 8'h3f : 8'h00;
        end else if (step) begin
            remainder_q <= shifted ^ (feedback ? 8'h07 : 8'h00);
        end
    end
endmodule
`endif
