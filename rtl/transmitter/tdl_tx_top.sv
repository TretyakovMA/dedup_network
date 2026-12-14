`ifndef TDL_TX_TOP
`define TDL_TX_TOP
// Опрос датчиков I2C, дедупликация и передача по SDR с управлением через SPI.
module tdl_tx_top #(
    parameter int SAMPLE_WIDTH     = tdl_tx_pkg::SAMPLE_WIDTH,
    parameter int INPUT_FIFO_DEPTH = 16,
    parameter int DICT_SIZE        = 256,
    parameter longint unsigned SYS_CLK_HZ = 50_000_000,
    localparam int INDEX_WIDTH = $clog2(DICT_SIZE)
) (
    input  logic                  clk,
    input  logic                  rst_n,

    // Общая шина датчиков с открытым стоком
    inout  wire                   i2c_scl,
    inout  wire                   i2c_sda,

    // Однобитный SDR-интерфейс приемника
    output logic                  sdr_data,
    output logic                  sdr_clk,
    input  logic                  sdr_ready,

    // Физический интерфейс SPI Slave
    input  logic                  spi_sclk,
    input  logic                  spi_cs_n,
    input  logic                  spi_mosi,
    output logic                  spi_miso,
    output logic                  spi_irq
);

    import tdl_tx_pkg::KEY_WIDTH;

    // Выдержка 100 мс и единица периода 10 мс с округлением вверх до такта.
    localparam longint unsigned STARTUP_CYCLES   = 1 + (SYS_CLK_HZ - 1) / 10;
    localparam longint unsigned POLL_UNIT_CYCLES = 1 + (SYS_CLK_HZ - 1) / 100;

    // Минимальная низкая фаза и tBUF в Fast-mode равны 1,3 мкс, tBUF в Standard-mode — 4,7 мкс.
    localparam longint unsigned FAST_BUF     = 1 + (64'd13 * SYS_CLK_HZ - 1) / 10_000_000;
    localparam longint unsigned STANDARD_BUF = 1 + (64'd47 * SYS_CLK_HZ - 1) / 10_000_000;
    localparam longint unsigned MIN_DIV      = FAST_BUF - 1;
    localparam longint unsigned STANDARD_DIV = (SYS_CLK_HZ - 1) / 200_000;

    // Регистровый интерфейс и активные настройки тракта.
    tx_regs_pkg::tx_regs__in_t  hwif_in;
    tx_regs_pkg::tx_regs__out_t hwif_out;
    logic                      tx_en;
    logic                      bypass_en;
    logic                      refresh_en;
    logic [1:0]                refresh_period;
    tdl_tx_pkg::policy_cfg_t  policy_cfg;
    logic [15:0]               sdr_clk_div;

    // Настройки опроса, состояние шины и события I2C.
    logic             i2c_en, i2c_poll_en;
    logic [15:0]      i2c_clk_div;
    logic [7:0]       i2c_timeout, i2c_poll_period;
    logic             i2c_poll_period_write;
    logic [3:0]       i2c_sensor_en;
    logic [3:0][6:0]  i2c_sensor_addr;
    logic             scl_drive_low, sda_drive_low;
    logic             i2c_busy, i2c_poll_paused, i2c_bus_recovery, i2c_bus_err_event;
    logic [3:0]       i2c_nack_event, i2c_timeout_event;

    // Байтовые команды мастера и запросы чтения датчика.
    tdl_i2c_pkg::i2c_cmd_op_t     i2c_cmd_op;
    tdl_i2c_pkg::i2c_rsp_status_t i2c_rsp_status;
    logic       i2c_cmd_valid, i2c_cmd_ready, i2c_cmd_read_ack;
    logic [7:0] i2c_cmd_wdata, i2c_rsp_rdata;
    logic       i2c_rsp_valid, i2c_rsp_ready;

    logic        sensor_req_valid, sensor_req_ready;
    logic [6:0]  sensor_req_addr;
    logic        sensor_result_valid, sensor_result_ready;
    logic [15:0] sensor_result_data;
    logic        sensor_result_nack, sensor_result_timeout, sensor_result_bus_err;

    logic        sample_valid, sample_ready;
    logic [1:0]  sample_slot;
    logic [15:0] sample_raw;
    wire [31:0]  sensor_tdata;
    wire         sensor_tvalid;
    logic        sensor_tready;

    // Команды SPI и управление программным сбросом.
    logic soft_req, force_req, force_accept;
    logic block_new, drain_en, cancel_tx;
    logic datapath_clear, mem_init_done, reset_done;
    logic take_en, send_en;

    // Входное FIFO и состояние контроллера.
    logic                  fifo_tvalid, fifo_tready;
    logic                  fifo_empty;
    logic                  fifo_full;
    logic [SAMPLE_WIDTH-1:0] fifo_r_data;
    logic                  fifo_r_en;
    logic                  axis_accept;
    logic                  backend_ready;
    logic                  controller_busy;
    logic                  word_committed;
    logic [INDEX_WIDTH-1:0] commit_key;
    logic                  refresh_en_q, refresh_due;
    logic [1:0]            refresh_period_q;
    logic                  tx_busy;

    // Поиск и обновление словаря.
    logic                  lookup_req_valid;
    logic                  lookup_req_ready;
    logic [SAMPLE_WIDTH-1:0] lookup_word;
    logic                  lookup_rsp_valid;
    logic                  lookup_rsp_ready;
    logic                  lookup_hit;
    logic [INDEX_WIDTH-1:0] lookup_key;
    logic                  dict_wr_en;
    logic [INDEX_WIDTH-1:0] dict_wr_key;
    logic [SAMPLE_WIDTH-1:0] dict_wr_data;
    logic [DICT_SIZE-1:0]  dict_valid_bits;
    logic                  dict_full;
    logic [INDEX_WIDTH-1:0] dict_next_free_key;

    // Запрос к политике со снимком настроек и подтверждение результата.
    logic                  policy_req_valid;
    logic                  policy_req_ready;
    logic [SAMPLE_WIDTH-1:0] policy_word;
    logic                  policy_hit;
    logic [INDEX_WIDTH-1:0] policy_hit_key;
    logic [31:0]           policy_req_cfg;
    logic                  policy_rsp_valid;
    logic                  policy_rsp_ready;
    logic                  policy_admit;
    logic [INDEX_WIDTH-1:0] policy_key;
    logic                  policy_bf_filtered;
    logic                  policy_commit;
    logic                  policy_busy;
    logic                  aging_done;
    logic                  bf_filtered_event;

    // Дескрипторы до и после буфера кадров.
    logic                  ctrl_desc_valid;
    logic                  ctrl_desc_ready;
    tdl_tx_pkg::frame_t    ctrl_desc_type;
    logic [KEY_WIDTH-1:0]  ctrl_desc_key;
    logic [SAMPLE_WIDTH-1:0] ctrl_desc_data;
    logic                  sdr_desc_valid;
    logic                  sdr_desc_ready;
    tdl_tx_pkg::frame_t    sdr_desc_type;
    logic [KEY_WIDTH-1:0]  sdr_desc_key;
    logic [SAMPLE_WIDTH-1:0] sdr_desc_data;
    logic                  serializer_busy;
    logic                  frame_done;
    tdl_tx_pkg::frame_t    frame_done_type;

    // Счётчики и события для CSR.
    logic        clr_counters_cmd;
    logic [31:0] cnt_total_words;
    logic [31:0] cnt_key_frames;
    logic [31:0] cnt_raw_frames;
    logic [31:0] cnt_sync_frames;
    logic [31:0] cnt_refresh_frames;
    logic [31:0] cnt_bf_filtered;
    logic        fifo_full_event;
    logic        aging_event;
    logic        spi_addr_err_event;
    logic        spi_addr_err;

    assign i2c_scl = scl_drive_low ? 1'b0 : 1'bz;
    assign i2c_sda = sda_drive_low ? 1'b0 : 1'bz;

    // В DRAIN завершаем уже принятую работу при снятом TX_EN, не читая остаток FIFO.
    assign take_en = tx_en && !block_new;
    assign send_en = (take_en || drain_en) && !cancel_tx;

    // На фронте команды слово ещё в регистре упаковщика. Закрываем обе стороны AXI-Stream.
    assign fifo_tvalid   = sensor_tvalid && !block_new;
    assign sensor_tready = fifo_tready && !block_new;
    assign axis_accept   = rst_n && fifo_tvalid && fifo_tready;
    // При дедупликации новый захват ждёт готовности поиска и политики. Bypass обходит это условие.
    assign backend_ready = lookup_req_ready && policy_req_ready;
    assign tx_busy = !fifo_empty || controller_busy || policy_busy || sdr_desc_valid || serializer_busy;

    tdl_tx_reset_ctrl u_tdl_tx_reset_ctrl (
        .clk             (clk),
        .rst_n           (rst_n),
        .soft_req        (soft_req),
        .force_req       (force_req),
        .controller_busy (controller_busy),
        .policy_busy     (policy_busy),
        .sdr_desc_valid  (sdr_desc_valid),
        .serializer_busy (serializer_busy),
        .sdr_clk         (sdr_clk),
        .i2c_busy        (i2c_busy),
        .mem_init_done   (mem_init_done),
        .block_new       (block_new),
        .drain_en        (drain_en),
        .force_accept    (force_accept),
        .cancel_tx       (cancel_tx),
        .datapath_clear  (datapath_clear),
        .reset_done      (reset_done)
    );

    tdl_i2c_master #(
        .MIN_DIV      (32'(MIN_DIV)),
        .STANDARD_DIV (32'(STANDARD_DIV)),
        .FAST_BUF     (32'(FAST_BUF)),
        .STANDARD_BUF (32'(STANDARD_BUF))
    ) u_tdl_i2c_master (
        .clk           (clk),
        .rst_n         (rst_n),
        .enable        (i2c_en),
        .clk_div       (i2c_clk_div),
        .timeout_scl   (i2c_timeout),
        .cmd_valid     (i2c_cmd_valid),
        .cmd_ready     (i2c_cmd_ready),
        .cmd_op        (i2c_cmd_op),
        .cmd_wdata     (i2c_cmd_wdata),
        .cmd_read_ack  (i2c_cmd_read_ack),
        .rsp_valid     (i2c_rsp_valid),
        .rsp_ready     (i2c_rsp_ready),
        .rsp_status    (i2c_rsp_status),
        .rsp_rdata     (i2c_rsp_rdata),
        .scl_i         (i2c_scl),
        .sda_i         (i2c_sda),
        .scl_drive_low (scl_drive_low),
        .sda_drive_low (sda_drive_low),
        .bus_free      (),
        .busy          (),
        .bus_recovery  (i2c_bus_recovery),
        .bus_err_event (i2c_bus_err_event)
    );

    tdl_lm75a_reader u_tdl_lm75a_reader (
        .clk            (clk),
        .rst_n          (rst_n),
        .busy           (),
        .req_valid      (sensor_req_valid),
        .req_ready      (sensor_req_ready),
        .req_addr       (sensor_req_addr),
        .result_valid   (sensor_result_valid),
        .result_ready   (sensor_result_ready),
        .result_data    (sensor_result_data),
        .result_nack    (sensor_result_nack),
        .result_timeout (sensor_result_timeout),
        .result_bus_err (sensor_result_bus_err),
        .cmd_valid      (i2c_cmd_valid),
        .cmd_ready      (i2c_cmd_ready),
        .cmd_op         (i2c_cmd_op),
        .cmd_wdata      (i2c_cmd_wdata),
        .cmd_read_ack   (i2c_cmd_read_ack),
        .rsp_valid      (i2c_rsp_valid),
        .rsp_ready      (i2c_rsp_ready),
        .rsp_status     (i2c_rsp_status),
        .rsp_rdata      (i2c_rsp_rdata)
    );

    tdl_tx_sensor_poll #(
        .STARTUP_CYCLES   (32'(STARTUP_CYCLES)),
        .POLL_UNIT_CYCLES (32'(POLL_UNIT_CYCLES))
    ) u_tdl_tx_sensor_poll (
        .clk            (clk),
        .rst_n          (rst_n),
        .block_new      (block_new),
        .i2c_en         (i2c_en),
        .poll_en        (i2c_poll_en),
        .sensor_en      (i2c_sensor_en),
        .sensor_addr    (i2c_sensor_addr),
        .poll_period    (i2c_poll_period),
        .poll_period_write(i2c_poll_period_write),
        .req_valid      (sensor_req_valid),
        .req_ready      (sensor_req_ready),
        .req_addr       (sensor_req_addr),
        .result_valid   (sensor_result_valid),
        .result_ready   (sensor_result_ready),
        .result_data    (sensor_result_data),
        .result_nack    (sensor_result_nack),
        .result_timeout (sensor_result_timeout),
        .result_bus_err (sensor_result_bus_err),
        .sample_valid   (sample_valid),
        .sample_ready   (sample_ready),
        .sample_slot    (sample_slot),
        .sample_raw     (sample_raw),
        .fifo_ready     (sensor_tready),
        .fifo_full      (fifo_full),
        .poll_busy      (i2c_busy),
        .poll_paused    (i2c_poll_paused),
        .nack_event     (i2c_nack_event),
        .timeout_event  (i2c_timeout_event)
    );

    tdl_tx_sensor_axis u_tdl_tx_sensor_axis (
        .clk           (clk),
        .rst_n         (rst_n),
        .block_new     (block_new),
        .sample_valid  (sample_valid),
        .sample_ready  (sample_ready),
        .sample_slot   (sample_slot),
        .sample_raw    (sample_raw),
        .m_axis_tdata  (sensor_tdata),
        .m_axis_tvalid (sensor_tvalid),
        .m_axis_tready (sensor_tready),
        .m_axis_tlast  ()
    );

    axis_input_fifo #(
        .WIDTH(SAMPLE_WIDTH),
        .DEPTH(INPUT_FIFO_DEPTH)
    ) u_axis_input_fifo (
        .clk    (clk),
        .rst_n  (rst_n),
        .clear  (datapath_clear),
        .tdata  (sensor_tdata[SAMPLE_WIDTH-1:0]),
        .tvalid (fifo_tvalid),
        .tready (fifo_tready),
        .r_en   (fifo_r_en),
        .r_data (fifo_r_data),
        .empty  (fifo_empty),
        .full   (fifo_full)
    );

    tdl_tx_controller #(
        .DATA_WIDTH(SAMPLE_WIDTH),
        .DICT_SIZE (DICT_SIZE)
    ) u_tdl_tx_controller (
        .clk                (clk),
        .rst_n              (rst_n),
        .clear              (datapath_clear),
        .cancel_tx          (cancel_tx),
        .take_en            (take_en),
        .bypass_en          (bypass_en),
        .policy_cfg         (policy_cfg),
        .refresh_en         (refresh_en),
        .refresh_period     (refresh_period),
        .refresh_en_q       (refresh_en_q),
        .refresh_period_q   (refresh_period_q),
        .refresh_due        (refresh_due),
        .commit_key         (commit_key),
        .backend_ready      (backend_ready),
        .busy               (controller_busy),
        .state_code         (),
        .fifo_empty         (fifo_empty),
        .fifo_rdata         (fifo_r_data),
        .fifo_rd_en         (fifo_r_en),
        .lookup_req_valid   (lookup_req_valid),
        .lookup_req_ready   (lookup_req_ready),
        .lookup_word        (lookup_word),
        .lookup_rsp_valid   (lookup_rsp_valid),
        .lookup_rsp_ready   (lookup_rsp_ready),
        .lookup_hit         (lookup_hit),
        .lookup_key         (lookup_key),
        .policy_req_valid   (policy_req_valid),
        .policy_req_ready   (policy_req_ready),
        .policy_word        (policy_word),
        .policy_hit         (policy_hit),
        .policy_hit_key     (policy_hit_key),
        .policy_req_cfg     (policy_req_cfg),
        .policy_rsp_valid   (policy_rsp_valid),
        .policy_rsp_ready   (policy_rsp_ready),
        .policy_admit       (policy_admit),
        .policy_key         (policy_key),
        .policy_bf_filtered (policy_bf_filtered),
        .policy_commit      (policy_commit),
        .desc_valid         (ctrl_desc_valid),
        .desc_ready         (ctrl_desc_ready),
        .desc_type          (ctrl_desc_type),
        .desc_key           (ctrl_desc_key),
        .desc_data          (ctrl_desc_data),
        .dict_wr_en         (dict_wr_en),
        .dict_wr_key        (dict_wr_key),
        .dict_wr_data       (dict_wr_data),
        .word_committed     (word_committed),
        .bf_filtered_event  (bf_filtered_event)
    );

    tdl_tx_refresh #(.DICT_SIZE(DICT_SIZE)) u_tdl_tx_refresh (
        .clk            (clk),
        .rst_n          (rst_n),
        .clear          (datapath_clear),
        .refresh_en     (refresh_en_q),
        .refresh_period (refresh_period_q),
        .hit            (policy_hit),
        .hit_key        (policy_hit_key),
        .refresh_due    (refresh_due),
        .commit         (word_committed),
        .commit_type    (ctrl_desc_type),
        .commit_key     (commit_key)
    );

    tdl_dict_unit #(
        .DATA_WIDTH(SAMPLE_WIDTH),
        .DICT_SIZE (DICT_SIZE)
    ) u_tdl_dict_unit (
        .clk              (clk),
        .rst_n            (rst_n),
        .flush_dict       (datapath_clear),
        .search_data      (lookup_word),
        .hit              (),
        .hit_key          (),
        .add_en           (dict_wr_en),
        .use_custom_index (1'b1),
        .wr_key           (dict_wr_key),
        .wr_data          (dict_wr_data),
        .dict_full        (dict_full),
        .next_free_key    (dict_next_free_key),
        .occupied_count   (),
        .valid_bits       (dict_valid_bits),
        .lookup_req_valid (lookup_req_valid),
        .lookup_req_ready (lookup_req_ready),
        .lookup_rsp_valid (lookup_rsp_valid),
        .lookup_rsp_ready (lookup_rsp_ready),
        .lookup_hit       (lookup_hit),
        .lookup_key       (lookup_key)
    );

    tdl_tx_policy #(
        .DICT_SIZE(DICT_SIZE)
    ) u_tdl_tx_policy (
        .clk                (clk),
        .rst_n              (rst_n),
        .clear              (datapath_clear),
        .policy_cfg         (policy_cfg),
        .policy_req_valid   (policy_req_valid),
        .policy_req_ready   (policy_req_ready),
        .policy_word        (policy_word),
        .policy_hit         (policy_hit),
        .policy_hit_key     (policy_hit_key),
        .policy_req_cfg     (policy_req_cfg),
        .valid_bits         (dict_valid_bits),
        .dict_full          (dict_full),
        .next_free_key      (dict_next_free_key),
        .policy_rsp_valid   (policy_rsp_valid),
        .policy_rsp_ready   (policy_rsp_ready),
        .policy_admit       (policy_admit),
        .policy_key         (policy_key),
        .policy_bf_filtered (policy_bf_filtered),
        .policy_commit      (policy_commit),
        .policy_busy        (policy_busy),
        .aging_done         (aging_done),
        .mem_init_done      (mem_init_done)
    );

    tdl_tx_frame_buffer #(
        .SAMPLE_WIDTH(SAMPLE_WIDTH),
        .KEY_WIDTH   (KEY_WIDTH),
        .DICT_SIZE   (DICT_SIZE)
    ) u_tdl_tx_frame_buffer (
        .clk          (clk),
        .rst_n        (rst_n),
        .cancel_tx    (cancel_tx),
        .clear        (datapath_clear),
        .s_desc_valid (ctrl_desc_valid),
        .s_desc_ready (ctrl_desc_ready),
        .s_desc_type  (ctrl_desc_type),
        .s_desc_key   (ctrl_desc_key),
        .s_desc_data  (ctrl_desc_data),
        .m_desc_valid (sdr_desc_valid),
        .m_desc_ready (sdr_desc_ready),
        .m_desc_type  (sdr_desc_type),
        .m_desc_key   (sdr_desc_key),
        .m_desc_data  (sdr_desc_data)
    );

    tdl_tx_serializer #(
        .SAMPLE_WIDTH(SAMPLE_WIDTH),
        .DICT_SIZE   (DICT_SIZE)
    ) u_tdl_tx_serializer (
        .clk             (clk),
        .rst_n           (rst_n),
        .send_en         (send_en),
        .clear           (datapath_clear),
        .sdr_clk_div     (sdr_clk_div),
        .busy            (serializer_busy),
        .frame_done      (frame_done),
        .frame_done_type (frame_done_type),
        .desc_valid      (sdr_desc_valid),
        .desc_ready      (sdr_desc_ready),
        .desc_type       (sdr_desc_type),
        .desc_key        (sdr_desc_key),
        .desc_data       (sdr_desc_data),
        .sdr_data        (sdr_data),
        .sdr_clk         (sdr_clk),
        .sdr_ready       (sdr_ready)
    );

    tdl_tx_stats u_tdl_tx_stats (
        .clk                (clk),
        .rst_n              (rst_n),
        .clr_counters_cmd   (clr_counters_cmd),
        .axis_accept        (axis_accept),
        .frame_done         (frame_done),
        .frame_done_type    (frame_done_type),
        .bf_filtered_event  (bf_filtered_event),
        .fifo_full          (fifo_full),
        .aging_done         (aging_done),
        .spi_addr_err_event (spi_addr_err_event),
        .cnt_total_words    (cnt_total_words),
        .cnt_key_frames     (cnt_key_frames),
        .cnt_raw_frames     (cnt_raw_frames),
        .cnt_sync_frames    (cnt_sync_frames),
        .cnt_refresh_frames (cnt_refresh_frames),
        .cnt_bf_filtered    (cnt_bf_filtered),
        .fifo_full_event    (fifo_full_event),
        .aging_event        (aging_event),
        .spi_addr_err       (spi_addr_err)
    );

    tdl_tx_reg_bridge u_tdl_tx_reg_bridge (
        .clk              (clk),
        .rst_n            (rst_n),
        .hwif_out         (hwif_out),
        .hwif_in          (hwif_in),
        .block_new        (block_new),
        .force_accept     (force_accept),
        .reset_done       (reset_done),
        .datapath_clear   (datapath_clear),
        .word_take        (fifo_r_en),
        .fifo_empty       (fifo_empty),
        .fifo_full        (fifo_full),
        .tx_busy          (tx_busy),
        .cnt_total_words  (cnt_total_words),
        .cnt_key_frames   (cnt_key_frames),
        .cnt_raw_frames   (cnt_raw_frames),
        .cnt_sync_frames  (cnt_sync_frames),
        .cnt_refresh_frames(cnt_refresh_frames),
        .cnt_bf_filtered  (cnt_bf_filtered),
        .fifo_full_event  (fifo_full_event),
        .aging_event      (aging_event),
        .spi_addr_err     (spi_addr_err),
        .i2c_nack_event   (i2c_nack_event),
        .i2c_timeout_event(i2c_timeout_event),
        .i2c_bus_err_event(i2c_bus_err_event),
        .i2c_busy         (i2c_busy),
        .i2c_poll_paused  (i2c_poll_paused),
        .i2c_bus_recovery (i2c_bus_recovery),
        .tx_en            (tx_en),
        .bypass_en        (bypass_en),
        .refresh_en       (refresh_en),
        .refresh_period   (refresh_period),
        .policy_cfg       (policy_cfg),
        .sdr_clk_div      (sdr_clk_div),
        .i2c_en           (i2c_en),
        .i2c_poll_en      (i2c_poll_en),
        .i2c_clk_div      (i2c_clk_div),
        .i2c_timeout      (i2c_timeout),
        .i2c_poll_period  (i2c_poll_period),
        .i2c_poll_period_write(i2c_poll_period_write),
        .i2c_sensor_en    (i2c_sensor_en),
        .i2c_sensor_addr  (i2c_sensor_addr)
    );

    spi_tx_regs_wrapper u_spi_tx_regs_wrapper (
        .clk                (clk),
        .rst_n              (rst_n),
        .spi_sclk           (spi_sclk),
        .spi_cs_n           (spi_cs_n),
        .spi_mosi           (spi_mosi),
        .spi_miso           (spi_miso),
        .spi_irq            (spi_irq),
        .spi_addr_err_event (spi_addr_err_event),
        .soft_req           (soft_req),
        .clr_counters_cmd   (clr_counters_cmd),
        .force_req          (force_req),
        .hwif_in            (hwif_in),
        .hwif_out           (hwif_out)
    );

`ifndef SYNTHESIS
    // Упаковщик расширяет измерение нулями. FIFO хранит только значимые биты.
    sensor_sample_fits: assert property (@(posedge clk) disable iff (!rst_n)
        axis_accept |-> sensor_tdata[31:SAMPLE_WIDTH] == '0)
        else $error("tdl_tx_top nonzero bits above the sensor sample");

    no_write_when_full: assert property (@(posedge clk) disable iff (!rst_n)
        fifo_full |-> !axis_accept)
        else $error("tdl_tx_top write to a full input FIFO");

    reset_blocks_input: assert property (@(posedge clk) disable iff (!rst_n)
        block_new |-> !(axis_accept || fifo_r_en || (sensor_req_valid && sensor_req_ready)))
        else $error("tdl_tx_top accepted new work during reset");

    force_blocks_commit: assert property (@(posedge clk) disable iff (!rst_n)
        cancel_tx |-> !(word_committed || (sdr_desc_valid && sdr_desc_ready)))
        else $error("tdl_tx_top accepted a descriptor during cancellation");

    // При неверной квоте фасад блокирует захват до появления policy_req_valid.
    slru_quota_valid: assert property (@(posedge clk) disable iff (!rst_n)
        $rose(take_en && !bypass_en && !fifo_empty && !controller_busy &&
              policy_cfg.algo_sel == tdl_tx_pkg::POLICY_SLRU) |->
        (policy_cfg.n_prob != 0 && int'(policy_cfg.n_prob) < DICT_SIZE))
        else $error("tdl_tx_top SLRU requires 1 <= N_prob < DICT_SIZE");

    // Проверки параметров при запуске моделирования.
    initial begin
        assert (SAMPLE_WIDTH == tdl_tx_pkg::SAMPLE_WIDTH)
            else $error("tdl_tx_top requires SAMPLE_WIDTH == 13");
        assert ((DICT_SIZE >= 2) && (DICT_SIZE <= 256))
            else $error("tdl_tx_top requires 2 <= DICT_SIZE <= 256");
        assert ((INPUT_FIFO_DEPTH >= 8) && (INPUT_FIFO_DEPTH <= 64))
            else $error("tdl_tx_top requires 8 <= INPUT_FIFO_DEPTH <= 64");
        assert (SYS_CLK_HZ > 0 && STARTUP_CYCLES <= 64'hffff_ffff && POLL_UNIT_CYCLES <= 64'hffff_ffff)
            else $error("tdl_tx_top requires positive SYS_CLK_HZ and 32-bit polling intervals");
        assert (MIN_DIV <= STANDARD_DIV && STANDARD_DIV <= 65535)
            else $error("tdl_tx_top I2C dividers must fit in 16 bits");
        assert (FAST_BUF >= 1 && FAST_BUF <= STANDARD_BUF && STANDARD_BUF <= 64'hffff_ffff)
            else $error("tdl_tx_top invalid I2C bus free intervals");
    end
`endif

endmodule
`endif
