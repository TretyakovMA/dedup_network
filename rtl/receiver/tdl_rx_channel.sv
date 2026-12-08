`ifndef TDL_RX_CHANNEL
`define TDL_RX_CHANNEL
// Декодирует RAW, KEY и SYNC и выдаёт восстановленные слова через FWFT FIFO.
module tdl_rx_channel #(
    parameter int DATA_WIDTH    = 32,
    parameter int DICT_SIZE     = 256,
    parameter int RX_FIFO_DEPTH = 16
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  channel_en,
    input  logic                  sdr_clk,
    input  logic                  sdr_data,
    output logic                  sdr_ready,

    output logic [DATA_WIDTH-1:0] fifo_data,
    output logic                  fifo_valid,
    input  logic                  fifo_pop,
    output logic                  word_commit,

    output logic                  rx_fifo_full,
    output logic                  key_out_of_range,
    output logic [1:0]            ch_fsm_state,
    output logic                  sync_active,
    output logic                  key_oor_event,
    output logic                  fifo_ovf_event,
    output logic [6:0]            occupied_entries_scaled,
    output logic                  dict_full,
    output logic [31:0]           cnt_ch_decoded,
    output logic [31:0]           cnt_ch_desync
);

    import tdl_tx_pkg::*;

    typedef enum logic [1:0] {
        KEY_IDLE,
        KEY_READING,
        KEY_HELD
    } key_state_t;

    key_state_t key_state_q;

    logic        frame_busy;
    logic        frame_valid;
    logic        frame_ready;
    logic [1:0]  frame_type;
    logic [7:0]  frame_key;
    logic [31:0] frame_data;
    logic        process_frame;
    logic        frame_key_oor;
    logic        key_miss;

    logic                  dict_wr_en;
    logic                  dict_rd_en;
    logic                  dict_rd_valid;
    logic                  dict_rd_entry_valid;
    logic [DATA_WIDTH-1:0] dict_rd_data;
    logic                  key_result_ready;
    logic                  key_entry_valid;
    logic                  key_entry_valid_q;
    logic [$clog2(DICT_SIZE+1)-1:0] occupied_count;
    logic [7:0]                    occupied_pairs;

    logic                  fifo_empty;
    logic [DATA_WIDTH-1:0] fifo_write_data;

    assign process_frame = rst_n && channel_en && frame_valid;
    assign frame_key_oor = ((frame_type == FRAME_KEY) || (frame_type == FRAME_SYNC)) &&
                           (int'(frame_key) >= DICT_SIZE);

    assign dict_rd_en = process_frame && (frame_type == FRAME_KEY) && !frame_key_oor &&
                        (key_state_q == KEY_IDLE);
    // Словарь держит rd_data до следующего запроса. При паузе сохраняем валидность строки.
    assign key_result_ready = dict_rd_valid || (key_state_q == KEY_HELD);
    assign key_entry_valid = dict_rd_valid ? dict_rd_entry_valid : key_entry_valid_q;
    assign key_miss = process_frame && (frame_type == FRAME_KEY) && key_result_ready && !key_entry_valid;

    assign key_oor_event = process_frame && frame_key_oor;
    assign word_commit = process_frame && !rx_fifo_full && !frame_key_oor &&
                         ((frame_type == FRAME_RAW) || (frame_type == FRAME_SYNC) ||
                          ((frame_type == FRAME_KEY) && key_result_ready && key_entry_valid));
    assign frame_ready = word_commit || key_oor_event || key_miss;
    assign dict_wr_en = word_commit && (frame_type == FRAME_SYNC);

    assign fifo_write_data = (frame_type == FRAME_KEY) ? dict_rd_data : DATA_WIDTH'(frame_data);
    assign fifo_valid = !fifo_empty;
    // Заполненное FIFO задерживает кадр в десериализаторе, поэтому потери слова нет.
    assign fifo_ovf_event = 1'b0;
    assign ch_fsm_state = {1'b0, frame_busy};
    assign occupied_pairs = 8'(occupied_count >> 1);
    assign occupied_entries_scaled = occupied_pairs[7] ? 7'd127 : occupied_pairs[6:0];

    tdl_rx_deserializer u_deserializer (
        .clk         (clk),
        .rst_n       (rst_n),
        .channel_en  (channel_en),
        .sdr_clk     (sdr_clk),
        .sdr_data    (sdr_data),
        .sdr_ready   (sdr_ready),
        .frame_valid (frame_valid),
        .frame_ready (frame_ready),
        .frame_type  (frame_type),
        .frame_key   (frame_key),
        .frame_data  (frame_data),
        .frame_busy  (frame_busy)
    );

    tdl_rx_dict #(
        .DATA_WIDTH (DATA_WIDTH),
        .DICT_SIZE  (DICT_SIZE)
    ) u_dict (
        .clk            (clk),
        .rst_n          (rst_n),
        .wr_en          (dict_wr_en),
        .wr_key         (frame_key),
        .wr_data        (fifo_write_data),
        .rd_en          (dict_rd_en),
        .rd_key         (frame_key),
        .rd_valid       (dict_rd_valid),
        .rd_entry_valid (dict_rd_entry_valid),
        .rd_data        (dict_rd_data),
        .occupied_count (occupied_count),
        .dict_full      (dict_full)
    );

    // Поп уже выставленного арбитром слова разрешён и после выключения канала.
    fifo #(
        .WIDTH (DATA_WIDTH),
        .DEPTH (RX_FIFO_DEPTH)
    ) u_fifo (
        .clk    (clk),
        .rst_n  (rst_n),
        .w_en   (word_commit),
        .w_data (fifo_write_data),
        .r_en   (fifo_pop),
        .r_data (fifo_data),
        .full   (rx_fifo_full),
        .empty  (fifo_empty)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_state_q       <= KEY_IDLE;
            key_entry_valid_q <= 1'b0;
        end
        else if (frame_ready) begin
            key_state_q <= KEY_IDLE;
        end
        else if (dict_rd_en) begin
            key_state_q <= KEY_READING;
        end
        else if (dict_rd_valid) begin
            key_state_q       <= KEY_HELD;
            key_entry_valid_q <= dict_rd_entry_valid;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_out_of_range <= 1'b0;
            sync_active      <= 1'b0;
            cnt_ch_decoded   <= 32'd0;
            cnt_ch_desync    <= 32'd0;
        end
        else begin
            // Статус диапазона относится к последнему обработанному кадру.
            if (frame_ready) begin
                key_out_of_range <= key_oor_event;
            end
            if (word_commit) begin
                cnt_ch_decoded <= cnt_ch_decoded + 32'd1;
            end

            // SYNC устанавливает признак синхронизации, ошибки ключа его сбрасывают.
            if (key_oor_event || key_miss) begin
                sync_active   <= 1'b0;
                cnt_ch_desync <= cnt_ch_desync + 32'd1;
            end
            else if (dict_wr_en) begin
                sync_active <= 1'b1;
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (DATA_WIDTH == 32)
            else $error("tdl_rx_channel requires DATA_WIDTH == 32");
    end

    always @(posedge clk) begin
        if (key_miss) begin
            $warning("tdl_rx_channel received KEY for empty row 0x%02h", frame_key);
        end
    end
`endif

endmodule
`endif
