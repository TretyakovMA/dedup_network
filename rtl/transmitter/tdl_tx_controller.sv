`ifndef TDL_TX_CONTROLLER
`define TDL_TX_CONTROLLER
// Захватывает слова из FWFT FIFO, опрашивает словарь и политику и формирует дескрипторы.
module tdl_tx_controller
    import tdl_tx_pkg::*;
#(
    parameter int DATA_WIDTH = 13,
    parameter int DICT_SIZE  = 256,
    localparam int INDEX_WIDTH = $clog2(DICT_SIZE)
) (
    // Такт контроллера и активный низкий сброс.
    input  logic                    clk,
    input  logic                    rst_n,

    // Управление обработкой новых слов. Bypass пропускает слово как RAW
    // и не требует готовности алгоритмического backend.
    input  logic                    clear,
    input  logic                    cancel_tx,
    input  logic                    take_en,
    input  logic                    bypass_en,
    // Снимок активных настроек политики; фиксируется при извлечении слова.
    input  logic [31:0]             policy_cfg,
    input  logic                    refresh_en,
    input  logic [1:0]              refresh_period,
    input  logic                    backend_ready,
    // busy относится только к текущему слову, обрабатываемому контроллером.
    output logic                    busy,
    // Код текущего состояния для диагностического регистра.
    output logic [2:0]              state_code,

    // FWFT FIFO: fifo_rdata захватывается на том же фронте, что и pop.
    input  logic                    fifo_empty,
    input  logic [DATA_WIDTH-1:0]   fifo_rdata,
    output logic                    fifo_rd_en,

    // Канал поиска: запрос удерживается до valid/ready, ответ принимается
    // только в состоянии ожидания результата.
    output logic                    lookup_req_valid,
    output logic [DATA_WIDTH-1:0]   lookup_word,
    input  logic                    lookup_req_ready,
    input  logic                    lookup_rsp_valid,
    input  logic                    lookup_hit,
    input  logic [INDEX_WIDTH-1:0]  lookup_key,
    output logic                    lookup_rsp_ready,

    // Канал политики. Политика вызывается и при hit, чтобы обновить
    // метаданные совпавшей строки.
    output logic                    policy_req_valid,
    output logic [31:0]             policy_word,
    output logic                    policy_hit,
    output logic [INDEX_WIDTH-1:0]  policy_hit_key,
    output logic [31:0]             policy_req_cfg,
    input  logic                    policy_req_ready,
    input  logic                    policy_rsp_valid,
    input  logic                    policy_admit,
    input  logic [INDEX_WIDTH-1:0]  policy_key,
    input  logic                    policy_bf_filtered,
    output logic                    policy_rsp_ready,
    // Подтверждает подготовленные изменения только при приеме дескриптора.
    output logic                    policy_commit,

    // Счётчик проверяется по policy_hit_key, обновляется по commit_key.
    output logic                    refresh_en_q,
    output logic [1:0]              refresh_period_q,
    input  logic                    refresh_due,
    output logic [INDEX_WIDTH-1:0]  commit_key,

    // Дескриптор удерживается неизменным, пока следующий блок не готов его принять.
    output logic                    desc_valid,
    output frame_t                  desc_type,
    output logic [7:0]              desc_key,
    output logic [DATA_WIDTH-1:0]   desc_data,
    input  logic                    desc_ready,

    // Запись словаря выполняется одновременно с commit только для SYNC.
    output logic                    dict_wr_en,
    output logic [INDEX_WIDTH-1:0]  dict_wr_key,
    output logic [DATA_WIDTH-1:0]   dict_wr_data,
    // Однотактные события приема дескриптора и отсева Bloom Filter.
    output logic                    word_committed,
    output logic                    bf_filtered_event
);

    // Числовые коды состояний соответствуют state_code.
    typedef enum logic [2:0] {
        ST_IDLE        = 3'd0,
        ST_LOOKUP_REQ  = 3'd1,
        ST_LOOKUP_WAIT = 3'd2,
        ST_POLICY_REQ  = 3'd3,
        ST_POLICY_WAIT = 3'd4,
        ST_OUTPUT      = 3'd5
    } state_t;

    state_t state;
    frame_t desc_type_q;
    logic [DATA_WIDTH-1:0]  word_data;
    logic [31:0]            cfg_q;
    logic                   bypass_q, hit_q, bf_filtered_q;
    logic [INDEX_WIDTH-1:0] hit_key_q, decision_key_q;
    logic                   decision_key_valid_q;
    logic                   active, word_take, commit;

    function automatic logic key_in_range(input logic [INDEX_WIDTH-1:0] key);
        return {1'b0, key} < (INDEX_WIDTH+1)'(DICT_SIZE);
    endfunction

    // DRAIN снимает только take_en. FORCE блокирует также незавершённый обмен.
    assign active     = rst_n && !clear && !cancel_tx;
    assign word_take  = active && (state == ST_IDLE) && take_en &&
                        !fifo_empty && (bypass_en || backend_ready);
    assign fifo_rd_en = word_take;
    assign busy       = (state != ST_IDLE);
    assign state_code = state;

    assign lookup_req_valid = active && (state == ST_LOOKUP_REQ);
    assign lookup_word      = word_data;
    assign lookup_rsp_ready = active && (state == ST_LOOKUP_WAIT);

    assign policy_req_valid = active && (state == ST_POLICY_REQ);
    assign policy_word      = 32'(word_data);
    assign policy_hit       = hit_q;
    assign policy_hit_key   = hit_key_q;
    assign policy_req_cfg   = cfg_q;
    assign policy_rsp_ready = active && (state == ST_POLICY_WAIT);

    assign desc_valid = active && (state == ST_OUTPUT) &&
                        ((desc_type_q == FRAME_RAW) || decision_key_valid_q);
    assign desc_type  = desc_type_q;
    assign desc_key   = 8'(decision_key_q);
    assign desc_data  = word_data;

    assign commit            = desc_valid && desc_ready;
    assign word_committed    = commit;
    assign commit_key        = decision_key_q;
    assign dict_wr_en        = commit && (desc_type_q == FRAME_SYNC);
    assign dict_wr_key       = decision_key_q;
    assign dict_wr_data      = word_data;
    assign policy_commit     = commit && !bypass_q;
    assign bf_filtered_event = policy_commit && bf_filtered_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state                <= ST_IDLE;
            word_data            <= '0;
            cfg_q                <= '0;
            bypass_q             <= 1'b0;
            refresh_en_q         <= 1'b0;
            refresh_period_q     <= '0;
            hit_q                <= 1'b0;
            hit_key_q            <= '0;
            bf_filtered_q        <= 1'b0;
            desc_type_q          <= FRAME_RAW;
            decision_key_q       <= '0;
            decision_key_valid_q <= 1'b0;
        end else if (clear) begin
            state                <= ST_IDLE;
            word_data            <= '0;
            cfg_q                <= '0;
            bypass_q             <= 1'b0;
            refresh_en_q         <= 1'b0;
            refresh_period_q     <= '0;
            hit_q                <= 1'b0;
            hit_key_q            <= '0;
            bf_filtered_q        <= 1'b0;
            desc_type_q          <= FRAME_RAW;
            decision_key_q       <= '0;
            decision_key_valid_q <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: if (word_take) begin
                    word_data            <= fifo_rdata;
                    bypass_q             <= bypass_en;
                    cfg_q                <= policy_cfg;
                    refresh_en_q         <= refresh_en;
                    refresh_period_q     <= refresh_period;
                    hit_q                <= 1'b0;
                    hit_key_q            <= '0;
                    bf_filtered_q        <= 1'b0;
                    desc_type_q          <= FRAME_RAW;
                    decision_key_q       <= '0;
                    decision_key_valid_q <= 1'b0;
                    state                <= bypass_en ? ST_OUTPUT : ST_LOOKUP_REQ;
                end

                ST_LOOKUP_REQ: if (lookup_req_valid && lookup_req_ready)
                    state <= ST_LOOKUP_WAIT;

                ST_LOOKUP_WAIT: if (lookup_rsp_valid && lookup_rsp_ready) begin
                    // Недопустимый индекс не должен попасть в политику или счётчики.
                    // Заблокированный дескриптор остаётся в ST_OUTPUT до очистки.
                    if (lookup_hit && !key_in_range(lookup_key)) begin
                        desc_type_q          <= FRAME_KEY;
                        decision_key_q       <= lookup_key;
                        decision_key_valid_q <= 1'b0;
                        state                <= ST_OUTPUT;
                    end else begin
                        hit_q     <= lookup_hit;
                        hit_key_q <= lookup_key;
                        state     <= ST_POLICY_REQ;
                    end
                end

                ST_POLICY_REQ: if (policy_req_valid && policy_req_ready)
                    state <= ST_POLICY_WAIT;

                ST_POLICY_WAIT: if (policy_rsp_valid && policy_rsp_ready) begin
                    // При отказе остаётся RAW с нулевым ключом, подготовленный на word_take.
                    bf_filtered_q <= policy_bf_filtered;
                    if (hit_q) begin
                        desc_type_q          <= (refresh_en_q && refresh_due) ?
                                                FRAME_REFRESH_SYNC : FRAME_KEY;
                        decision_key_q       <= hit_key_q;
                        decision_key_valid_q <= 1'b1;
                    end else if (policy_admit) begin
                        desc_type_q          <= FRAME_SYNC;
                        decision_key_q       <= policy_key;
                        decision_key_valid_q <= key_in_range(policy_key);
                    end
                    state <= ST_OUTPUT;
                end

                ST_OUTPUT: if (commit) begin
                    hit_q <= 1'b0;
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (DATA_WIDTH == 13)
            else $error("tdl_tx_controller requires DATA_WIDTH == 13");
        assert (DICT_SIZE >= 2 && DICT_SIZE <= 256)
            else $error("tdl_tx_controller requires 2 <= DICT_SIZE <= 256");
    end

    always @(posedge clk) begin
        if (lookup_rsp_valid && lookup_rsp_ready && lookup_hit)
            assert (key_in_range(lookup_key))
                else $error("tdl_tx_controller invalid lookup_key=%0d", lookup_key);
        if (policy_rsp_valid && policy_rsp_ready && !hit_q && policy_admit)
            assert (key_in_range(policy_key))
                else $error("tdl_tx_controller invalid policy_key=%0d", policy_key);
    end
`endif
endmodule
`endif
