`ifndef TDL_RX_CHANNEL
`define TDL_RX_CHANNEL
// Декодирует кадры SDR и выдаёт проверенные измерения через FWFT FIFO.
module tdl_rx_channel #(
    parameter int SAMPLE_WIDTH  = 13,
    parameter int DICT_SIZE     = 256,
    parameter int RX_FIFO_DEPTH = 16
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    channel_en_next,
    input  logic                    ch_soft_reset,
    input  logic                    flush_ch_dict,
    input  logic                    clr_ch_counters,
    input  logic                    sdr_clk,
    input  logic                    sdr_data,
    output logic                    sdr_ready,

    output logic [SAMPLE_WIDTH-1:0] fifo_data,
    output logic                    fifo_valid,
    input  logic                    fifo_pop,
    output logic                    word_commit,

    output logic                    bit_arrival,
    output logic                    fifo_empty,
    output logic                    fifo_full,
    output logic [1:0]              ch_fsm_state,
    output logic [6:0]              fifo_level,
    output logic [8:0]              valid_entries,
    output logic                    crc_err_event,
    output logic                    key_oor_event,
    output logic                    invalid_key_event,
    output logic                    frame_lost_event,
    output logic [31:0]             cnt_ch_decoded,
    output logic [31:0]             cnt_ch_dropped,
    output logic [31:0]             cnt_ch_crc_errors,
    output logic [31:0]             cnt_ch_invalid_key
);

    import tdl_tx_pkg::*;

    typedef enum logic [1:0] {
        KEY_IDLE,
        KEY_READING,
        KEY_HELD
    } key_state_t;

    key_state_t key_state_q;

    logic                    bit_valid, bit_ready, bit_data;
    logic                    frame_lost_next;
    logic                    dict_invalidate;
    logic                    frame_valid, frame_ready;
    frame_t                  frame_type;
    logic [KEY_WIDTH-1:0]    frame_key;
    logic [SAMPLE_WIDTH-1:0] frame_data;
    logic                    frame_key_oor, updates_dict;

    logic                    dict_wr_en, dict_rd_en;
    logic                    dict_rd_valid, dict_rd_entry_valid;
    logic [SAMPLE_WIDTH-1:0] dict_rd_data, held_key_data_q;
    logic                    key_reply, key_available;
    logic                    sample_valid, sample_ready, fifo_full_next;
    logic [SAMPLE_WIDTH-1:0] fifo_write_data;

    assign updates_dict  = (frame_type == FRAME_SYNC) || (frame_type == FRAME_REFRESH_SYNC);
    assign frame_key_oor = (frame_type != FRAME_RAW) && ({1'b0, frame_key} >= 9'(DICT_SIZE));

    assign dict_rd_en = frame_valid && (frame_type == FRAME_KEY) && !frame_key_oor &&
                        (key_state_q == KEY_IDLE);
    // Только ответ на текущее чтение KEY может завершить дескриптор.
    assign key_reply = (key_state_q == KEY_READING) && dict_rd_valid;
    assign key_available = (key_reply && dict_rd_entry_valid) || (key_state_q == KEY_HELD);
    assign invalid_key_event = frame_valid && key_reply && !dict_rd_entry_valid;
    assign key_oor_event = frame_valid && frame_key_oor;
    assign sample_valid = frame_valid && !frame_key_oor &&
                          ((frame_type != FRAME_KEY) || key_available);
    assign frame_ready = word_commit || key_oor_event || invalid_key_event;
    assign dict_wr_en = word_commit && updates_dict;

    assign fifo_write_data = (frame_type != FRAME_KEY) ? frame_data :
                             (key_state_q == KEY_HELD) ? held_key_data_q : dict_rd_data;

    tdl_rx_sdr_input u_sdr_input (
        .clk,
        .rst_n,
        .ch_soft_reset,
        .sdr_clk,
        .sdr_data,
        .sdr_ready,
        .channel_en_next,
        .fifo_full_next,
        .sample_pending_next(sample_valid && !sample_ready),
        .frame_lost_next,
        .bit_valid,
        .bit_data,
        .bit_ready,
        .bit_level          (),
        .bit_arrival
    );

    tdl_rx_deserializer u_deserializer (
        .clk,
        .rst_n,
        .ch_soft_reset,
        .bit_valid,
        .bit_ready,
        .bit_data,
        .frame_lost_next,
        .frame_valid,
        .frame_ready,
        .frame_type,
        .frame_key,
        .frame_data,
        .ch_fsm_state,
        .crc_err_event,
        .frame_lost_event,
        .dict_invalidate
    );

    tdl_rx_dict #(
        .SAMPLE_WIDTH (SAMPLE_WIDTH),
        .DICT_SIZE    (DICT_SIZE)
    ) u_dict (
        .clk            (clk),
        .rst_n          (rst_n),
        .clear          (ch_soft_reset || flush_ch_dict || dict_invalidate),
        .wr_en          (dict_wr_en),
        .wr_key         (frame_key),
        .wr_data        (frame_data),
        .rd_en          (dict_rd_en),
        .rd_key         (frame_key),
        .rd_valid       (dict_rd_valid),
        .rd_entry_valid (dict_rd_entry_valid),
        .rd_data        (dict_rd_data),
        .valid_entries  (valid_entries)
    );

    // Извлечение доступно независимо от разрешения приёма канала.
    tdl_rx_fifo #(
        .SAMPLE_WIDTH  (SAMPLE_WIDTH),
        .RX_FIFO_DEPTH (RX_FIFO_DEPTH)
    ) u_fifo (
        .clk,
        .rst_n,
        .ch_soft_reset,
        .sample_valid,
        .sample_data   (fifo_write_data),
        .sample_ready,
        .word_commit,
        .fifo_valid,
        .fifo_data,
        .fifo_pop,
        .fifo_level,
        .fifo_empty,
        .fifo_full,
        .fifo_full_next
    );

    // При готовом FIFO ответ сразу идёт на запись. В паузе сохраняем
    // измерение один раз и удерживаем дескриптор до word_commit.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_state_q     <= KEY_IDLE;
            held_key_data_q <= '0;
        end
        else if (ch_soft_reset || frame_ready) begin
            key_state_q <= KEY_IDLE;
        end
        else if (dict_rd_en) begin
            key_state_q <= KEY_READING;
        end
        else if (key_reply && dict_rd_entry_valid && !sample_ready) begin
            held_key_data_q <= dict_rd_data;
            key_state_q     <= KEY_HELD;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_ch_decoded     <= '0;
            cnt_ch_dropped     <= '0;
            cnt_ch_crc_errors  <= '0;
            cnt_ch_invalid_key <= '0;
        end
        else if (clr_ch_counters) begin
            cnt_ch_decoded     <= '0;
            cnt_ch_dropped     <= '0;
            cnt_ch_crc_errors  <= '0;
            cnt_ch_invalid_key <= '0;
        end
        else begin
            if (word_commit && !(&cnt_ch_decoded)) begin
                cnt_ch_decoded <= cnt_ch_decoded + 32'd1;
            end
            if ((key_oor_event || invalid_key_event || crc_err_event || frame_lost_event) &&
                !(&cnt_ch_dropped)) begin
                cnt_ch_dropped <= cnt_ch_dropped + 32'd1;
            end
            if (crc_err_event && !(&cnt_ch_crc_errors)) begin
                cnt_ch_crc_errors <= cnt_ch_crc_errors + 32'd1;
            end
            if (invalid_key_event && !(&cnt_ch_invalid_key)) begin
                cnt_ch_invalid_key <= cnt_ch_invalid_key + 32'd1;
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (SAMPLE_WIDTH == 13)
            else $error("tdl_rx_channel requires SAMPLE_WIDTH == 13");
    end

`endif

endmodule
`endif
