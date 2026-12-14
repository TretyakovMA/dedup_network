`ifndef TDL_RX_DESERIALIZER
`define TDL_RX_DESERIALIZER
// Собирает кадр SDR из очереди битов и выдаёт проверенный дескриптор.
module tdl_rx_deserializer
    import tdl_tx_pkg::*;
(
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    ch_soft_reset,
    input  logic                    bit_valid,
    input  logic                    bit_data,
    output logic                    bit_ready,
    output logic                    frame_lost_next,

    output logic                    frame_valid,
    input  logic                    frame_ready,
    output frame_t                  frame_type,
    output logic [KEY_WIDTH-1:0]    frame_key,
    output logic [SAMPLE_WIDTH-1:0] frame_data,

    output logic [1:0]              ch_fsm_state,
    output logic                    crc_err_event,
    output logic                    frame_lost_event,
    output logic                    dict_invalidate
);
    logic active, step, holding_q, lost_q;
    logic [4:0] bit_pos_q;
    logic [30:0] shift_q;
    logic [31:0] assembled;
    logic short_q, raw_q;
    logic bad_prefix, bad_raw_header, bad_header, suspect_raw;
    logic crc_valid, crc_ok;

    assign active      = rst_n && !ch_soft_reset;
    assign bit_ready   = active && !lost_q && !holding_q;
    assign step        = bit_valid && bit_ready;
    assign frame_valid = active && holding_q;
    assign assembled   = {shift_q, bit_data};

    assign bad_prefix     = (bit_pos_q == 5'd1) && (assembled[1:0] == 2'b10);
    assign bad_raw_header = raw_q && (bit_pos_q >= 5'd2) && (bit_pos_q <= 5'd10) && bit_data;
    assign bad_header     = step && (bad_prefix || bad_raw_header);

    tdl_rx_crc u_crc (
        .clk,
        .rst_n,
        .clear (ch_soft_reset || bad_header),
        .step,
        .bit_pos (bit_pos_q),
        .data_bit(bit_data),
        .crc_valid,
        .crc_ok
    );

    assign crc_err_event    = crc_valid && !crc_ok;
    assign suspect_raw      = crc_err_event && short_q && (assembled[15:5] == 11'b11000000000);
    assign frame_lost_event = bad_header || suspect_raw;
    assign frame_lost_next  = active && (lost_q || frame_lost_event);
    assign dict_invalidate  = frame_lost_event || (crc_err_event && !short_q);

    always_comb begin
        ch_fsm_state = 2'b00;
        if (rst_n) begin
            if (lost_q) begin
                ch_fsm_state = 2'b11;
            end
            else if (holding_q || bit_valid || (bit_pos_q != '0)) begin
                ch_fsm_state = 2'b01;
            end
        end
    end

    // CRC и разбор используют значения до фронта, включая текущий бит из FIFO.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bit_pos_q  <= '0;
            shift_q    <= '0;
            short_q    <= 1'b0;
            raw_q      <= 1'b0;
            lost_q     <= 1'b0;
            holding_q  <= 1'b0;
            frame_type <= FRAME_RAW;
            frame_key  <= '0;
            frame_data <= '0;
        end
        else if (ch_soft_reset) begin
            bit_pos_q  <= '0;
            shift_q    <= '0;
            short_q    <= 1'b0;
            raw_q      <= 1'b0;
            lost_q     <= 1'b0;
            holding_q  <= 1'b0;
            frame_type <= FRAME_RAW;
            frame_key  <= '0;
            frame_data <= '0;
        end
        else begin
            if (frame_valid && frame_ready) begin
                holding_q <= 1'b0;
            end
            if (frame_lost_event) begin
                lost_q <= 1'b1;
            end
            if (step) begin
                if (bad_header || crc_valid) begin
                    bit_pos_q <= '0;
                end
                else begin
                    shift_q   <= assembled[30:0];
                    bit_pos_q <= bit_pos_q + 1'b1;
                    if (bit_pos_q == 5'd1) begin
                        short_q <= (assembled[1:0] == 2'b11);
                        raw_q   <= (assembled[1:0] == 2'b01);
                    end
                end
                if (crc_valid && crc_ok) begin
                    holding_q  <= 1'b1;
                    frame_type <= short_q ? FRAME_KEY : frame_t'(assembled[31:29]);
                    frame_data <= short_q ? '0 : assembled[20:8];
                    frame_key  <= short_q ? assembled[13:6] : (raw_q ? '0 : assembled[28:21]);
                end
            end
        end
    end
endmodule
`endif
