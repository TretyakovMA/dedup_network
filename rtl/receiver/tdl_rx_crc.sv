`ifndef TDL_RX_CRC
`define TDL_RX_CRC
// Покадровая проверка CRC-6 для KEY и CRC-8 для длинных кадров SDR.
module tdl_rx_crc (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       clear,
    input  logic       step,
    input  logic [4:0] bit_pos,
    input  logic       data_bit,
    output logic       crc_valid,
    output logic       crc_ok
);
    logic       short_q, short_frame;
    logic       first_bit, protected_bit;
    logic [4:0] last_pos;
    logic [7:0] remainder_q, base, shifted;
    logic       feedback;
    logic [7:0] received_q, received_next, expected;

    // У KEY первый бит равен единице. У всех длинных кадров он равен нулю.
    assign first_bit     = (bit_pos == 5'd0);
    assign short_frame   = first_bit ? data_bit : short_q;
    assign protected_bit = (bit_pos < (short_frame ? 5'd10 : 5'd24));
    assign last_pos      = short_frame ? 5'd15 : 5'd31;

    // Полиномы обеих CRC имеют младшие члены x^2 + x + 1.
    assign base     = first_bit ? (short_frame ? 8'h3f : 8'h00) : remainder_q;
    assign feedback = data_bit ^ (short_frame ? base[5] : base[7]);
    assign shifted  = short_frame ? {2'b00, base[4:0], 1'b0} : {base[6:0], 1'b0};
    assign expected = short_frame ? remainder_q : (remainder_q ^ 8'h55);

    // В сравнение на последнем фронте входит бит, ещё не сохранённый в регистре.
    assign received_next = short_frame ? {2'b00, received_q[4:0], data_bit}
                                       : {received_q[6:0], data_bit};
    assign crc_valid = rst_n && !clear && step && (bit_pos == last_pos);
    assign crc_ok    = crc_valid && (received_next == expected);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            short_q     <= 1'b0;
            remainder_q <= '0;
            received_q  <= '0;
        end
        else if (clear) begin
            short_q     <= 1'b0;
            remainder_q <= '0;
            received_q  <= '0;
        end
        else if (step) begin
            if (first_bit) begin
                short_q    <= short_frame;
                received_q <= '0;
            end
            if (protected_bit) begin
                remainder_q <= shifted ^ (feedback ? 8'h07 : 8'h00);
            end
            else begin
                received_q <= received_next;
            end
        end
    end
endmodule
`endif
