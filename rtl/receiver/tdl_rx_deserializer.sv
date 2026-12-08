`ifndef TDL_RX_DESERIALIZER
`define TDL_RX_DESERIALIZER
// Собирает кадры RAW, KEY и SYNC из однобитного SDR-потока.
module tdl_rx_deserializer (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        channel_en,
    input  logic        sdr_clk,
    input  logic        sdr_data,
    output logic        sdr_ready,

    output logic        frame_valid,
    input  logic        frame_ready,
    output logic [1:0]  frame_type,
    output logic [7:0]  frame_key,
    output logic [31:0] frame_data,
    output logic        frame_busy
);

    import tdl_tx_pkg::*;

    logic       sdr_clk_q;
    logic       sdr_rise;
    logic [2:0] bit_count_q;
    logic [6:0] byte_shift_q;
    logic [7:0] received_byte;
    // Ноль означает, что очередной байт будет заголовком.
    logic [2:0] payload_left_q;

    assign sdr_ready     = rst_n && channel_en && !frame_valid;
    assign sdr_rise      = sdr_clk && !sdr_clk_q;
    assign received_byte = {byte_shift_q, sdr_data};
    assign frame_busy    = frame_valid || (bit_count_q != 3'd0) || (payload_left_q != 3'd0);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sdr_clk_q      <= 1'b0;
            bit_count_q    <= 3'd0;
            byte_shift_q   <= 7'd0;
            payload_left_q <= 3'd0;
            frame_valid    <= 1'b0;
            frame_type     <= FRAME_RAW;
            frame_key      <= 8'd0;
            frame_data     <= 32'd0;
        end
        else begin
            sdr_clk_q <= sdr_clk;

            if (frame_valid && frame_ready) begin
                frame_valid <= 1'b0;
            end

            // sdr_ready запрещает будущий подъём. Уже сформированный подъём захватываем.
            if (sdr_rise && !frame_valid) begin
                byte_shift_q <= received_byte[6:0];
                bit_count_q  <= bit_count_q + 3'd1;

                if (bit_count_q == 3'd7) begin
                    if (payload_left_q == 3'd0) begin
                        case (received_byte)
                            8'hA1: begin
                                frame_type     <= FRAME_RAW;
                                frame_key      <= 8'd0;
                                payload_left_q <= 3'd4;
                            end
                            8'hB2: begin
                                frame_type     <= FRAME_KEY;
                                frame_data     <= 32'd0;
                                payload_left_q <= 3'd1;
                            end
                            8'hC3: begin
                                frame_type     <= FRAME_SYNC;
                                payload_left_q <= 3'd5;
                            end
                            default: begin
`ifndef SYNTHESIS
                                $error("tdl_rx_deserializer received unknown header 0x%02h", received_byte);
`endif
                            end
                        endcase
                    end
                    else begin
                        // Ключ занимает весь KEY или первый из пяти байтов полезной нагрузки SYNC.
                        if ((frame_type == FRAME_KEY) || (payload_left_q == 3'd5)) begin
                            frame_key <= received_byte;
                        end
                        else begin
                            frame_data <= {frame_data[23:0], received_byte};
                        end

                        payload_left_q <= payload_left_q - 3'd1;
                        if (payload_left_q == 3'd1) begin
                            frame_valid <= 1'b1;
                        end
                    end
                end
            end
        end
    end

endmodule
`endif
