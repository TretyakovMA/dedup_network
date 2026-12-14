`ifndef TDL_TX_SERIALIZER
`define TDL_TX_SERIALIZER
// Передаёт кадры SDR старшим битом вперёд. CRC вычисляется на подъёмах защищённых битов.
module tdl_tx_serializer
    import tdl_tx_pkg::*;
#(
    parameter int SAMPLE_WIDTH = 13,
    parameter int DICT_SIZE    = 256
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    send_en,
    input  logic                    clear,
    input  logic [15:0]             sdr_clk_div,
    output logic                    busy,
    output logic                    frame_done,
    output frame_t                  frame_done_type,

    input  logic                    desc_valid,
    output logic                    desc_ready,
    input  frame_t                  desc_type,
    input  logic [7:0]              desc_key,
    input  logic [SAMPLE_WIDTH-1:0] desc_data,

    output logic                    sdr_data,
    output logic                    sdr_clk,
    input  logic                    sdr_ready
);

    typedef enum logic [1:0] {
        ST_IDLE,
        ST_ACTIVE,
        ST_LAST_HIGH,
        ST_ERROR
    } state_t;

    state_t state;

    // Поля кадра и делитель фиксируются вместе в момент приёма дескриптора.
    frame_t                  type_q;
    logic [7:0]              key_q;
    logic [SAMPLE_WIDTH-1:0] data_q;
    logic [15:0]             div_q;
    logic [4:0]              bit_index_q;
    logic [31:0]             frame_bits;
    logic [7:0]              crc_value;
    logic                    frame_end, desc_accept, desc_is_valid;
    logic                    timing_active, allow_rise, rise_ce, fall_ce;
    logic                    short_frame, protected_part;

    assign busy        = (state != ST_IDLE);
    assign frame_end   = (state == ST_LAST_HIGH) && fall_ce;
    assign desc_ready  = rst_n && !clear && send_en && ((state == ST_IDLE) || frame_end);
    assign desc_accept = desc_valid && desc_ready;
    assign short_frame = (desc_type == FRAME_KEY);

    always_comb begin
        case (desc_type)
            FRAME_RAW: desc_is_valid = 1'b1;
            FRAME_KEY, FRAME_SYNC, FRAME_REFRESH_SYNC:
                desc_is_valid = {1'b0, desc_key} < 9'(DICT_SIZE);
            default: desc_is_valid = 1'b0;
        endcase
    end

    // Комбинационный выбор из сохранённых полей. Для KEY используются только биты 15:0.
    always @* begin
        case (type_q)
            FRAME_RAW:          frame_bits = {type_q, 8'b0, data_q, crc_value};
            FRAME_KEY:          frame_bits = {16'b0, type_q[2:1], key_q, crc_value[5:0]};
            FRAME_SYNC,
            FRAME_REFRESH_SYNC: frame_bits = {type_q, key_q, data_q, crc_value};
            default:            frame_bits = '0;
        endcase
    end

    assign protected_part = (type_q == FRAME_KEY) ? (bit_index_q >= 5'd6)
                                                  : (bit_index_q >= 5'd8);

    tdl_tx_crc u_tdl_tx_crc (
        .clk         (clk),
        .rst_n       (rst_n),
        .clear       (clear),
        .start       (desc_accept && desc_is_valid),
        .short_frame (short_frame),
        .step        (rise_ce && protected_part),
        .data_bit    (sdr_data),
        .crc_value   (crc_value)
    );

    // Снятие разрешения блокирует только новые подъёмы. Высокая фаза завершается по div_q.
    assign timing_active = (state == ST_ACTIVE) || (state == ST_LAST_HIGH);
    assign allow_rise = send_en && sdr_ready && (state == ST_ACTIVE);

    tdl_sdr_timing u_tdl_sdr_timing (
        .clk           (clk),
        .rst_n         (rst_n),
        .clear         (clear),
        .timing_active (timing_active),
        .timing_div    (div_q),
        .allow_rise    (allow_rise),
        .sdr_clk       (sdr_clk),
        .rise_ce       (rise_ce),
        .fall_ce       (fall_ce)
    );

    task automatic reset_serializer();
        state           <= ST_IDLE;
        type_q          <= FRAME_RAW;
        key_q           <= '0;
        data_q          <= '0;
        div_q           <= '0;
        bit_index_q     <= '0;
        sdr_data        <= 1'b0;
        frame_done      <= 1'b0;
        frame_done_type <= FRAME_RAW;
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reset_serializer();
        end else if (clear) begin
            reset_serializer();
        end else begin
            // На последнем спаде завершаем старый кадр даже при ошибке следующего.
            frame_done <= frame_end;
            if (frame_end) frame_done_type <= type_q;

            case (state)
                ST_IDLE, ST_LAST_HIGH: begin
                    if (desc_accept) begin
                        if (desc_is_valid) begin
                            type_q      <= desc_type;
                            key_q       <= desc_key;
                            data_q      <= desc_data;
                            div_q       <= sdr_clk_div;
                            bit_index_q <= short_frame ? 5'd15 : 5'd31;
                            sdr_data    <= desc_type[2];
                            state       <= ST_ACTIVE;
                        end else begin
                            state <= ST_ERROR;
                        end
                    end else if (frame_end) begin
                        state <= ST_IDLE;
                    end
                end

                ST_ACTIVE: begin
                    if (rise_ce && bit_index_q == 0)
                        state <= ST_LAST_HIGH;
                    // После последнего защищённого бита CRC уже учитывает его подъём.
                    if (fall_ce) begin
                        bit_index_q <= bit_index_q - 5'd1;
                        sdr_data    <= frame_bits[bit_index_q - 5'd1];
                    end
                end

                default: state <= ST_ERROR;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (SAMPLE_WIDTH == 13)
            else $error("tdl_tx_serializer requires SAMPLE_WIDTH == 13");
        assert (DICT_SIZE >= 2 && DICT_SIZE <= 256)
            else $error("tdl_tx_serializer requires 2 <= DICT_SIZE <= 256");
    end

    always @(posedge clk)
        if (desc_accept)
            assert (desc_is_valid)
                else $error("tdl_tx_serializer invalid type=%b key=%h", desc_type, desc_key);
`endif
endmodule
`endif
