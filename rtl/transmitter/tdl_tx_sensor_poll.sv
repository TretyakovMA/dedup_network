`ifndef TDL_TX_SENSOR_POLL
`define TDL_TX_SENSOR_POLL

module tdl_tx_sensor_poll #(
    parameter int unsigned STARTUP_CYCLES    = 5_000_000,
    parameter int unsigned POLL_UNIT_CYCLES  = 500_000
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              block_new,
    input  logic              i2c_en,
    input  logic              poll_en,
    input  logic [3:0]        sensor_en,
    input  var logic [3:0][6:0] sensor_addr,
    input  logic [7:0]        poll_period,
    input  logic              poll_period_write,

    output logic              req_valid,
    input  logic              req_ready,
    output logic [6:0]        req_addr,
    input  logic              result_valid,
    output logic              result_ready,
    input  logic [15:0]       result_data,
    input  logic              result_nack,
    input  logic              result_timeout,
    input  logic              result_bus_err,

    output logic              sample_valid,
    input  logic              sample_ready,
    output logic [1:0]        sample_slot,
    output logic [15:0]       sample_raw,
    input  logic              fifo_ready,
    input  logic              fifo_full,

    output logic              poll_busy,
    output logic              poll_paused,
    output logic [3:0]        nack_event,
    output logic [3:0]        timeout_event
);

    localparam longint unsigned MAX_POLL_CYCLES = 64'd255 * POLL_UNIT_CYCLES;
    localparam int STARTUP_WIDTH = STARTUP_CYCLES == 0 ? 1 : $clog2(64'd1 + STARTUP_CYCLES);
    localparam int POLL_COUNT_WIDTH = MAX_POLL_CYCLES == 0 ? 1 : $clog2(MAX_POLL_CYCLES + 64'd1);

    typedef logic [POLL_COUNT_WIDTH-1:0] poll_count_t;
    logic [STARTUP_WIDTH-1:0] startup_left;
    logic [3:0][POLL_COUNT_WIDTH-1:0] cooldown;
    poll_count_t poll_cycles;
    logic poll_period_load;
    logic [7:0] poll_period_bits;
    logic [3:0] poll_period_bits_left;

    logic [3:0] slot_due;
    logic [1:0] next_slot, selected_slot, active_slot;
    logic slot_selected, period_ready, poll_due;
    logic request_accept, result_accept, result_error;

    // Новое значение CSR доступно на следующем фронте после строба записи.
    // За такт обрабатываем один бит периода, начиная со старшего.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            poll_period_load      <= 1'b1;
            poll_period_bits      <= '0;
            poll_period_bits_left <= '0;
            poll_cycles           <= '0;
        end else begin
            poll_period_load <= poll_period_write;
            if (poll_period_load) begin
                poll_period_bits      <= poll_period;
                poll_period_bits_left <= (poll_period == 0) ? 4'd0 : 4'd8;
                poll_cycles           <= '0;
            end else if (poll_period_bits_left != 0) begin
                poll_cycles <= (poll_cycles << 1) +
                               (poll_period_bits[7] ? poll_count_t'(POLL_UNIT_CYCLES) : '0);
                poll_period_bits      <= {poll_period_bits[6:0], 1'b0};
                poll_period_bits_left <= poll_period_bits_left - 4'd1;
            end
        end
    end

    for (genvar slot = 0; slot < 4; slot++) begin : gen_slot_due
        // Остаток 1 истекает на том же фронте, на котором возможен новый START.
        assign slot_due[slot] = sensor_en[slot] && (cooldown[slot] <= poll_count_t'(1));
    end

    always_comb begin
        logic [1:0] candidate;
        slot_selected = 1'b0;
        selected_slot = next_slot;
        for (int offset = 0; offset < 4; offset++) begin
            candidate = next_slot + 2'(offset);
            if (!slot_selected && slot_due[candidate]) begin
                slot_selected = 1'b1;
                selected_slot = candidate;
            end
        end
    end

    assign period_ready = !poll_period_write && !poll_period_load && (poll_period_bits_left == 0);
    assign poll_due = i2c_en && poll_en && !poll_busy && (startup_left == 0) &&
                      period_ready && slot_selected;
    // Reader формирует req_ready независимо от req_valid. Запрос и START
    // принимаются на одном фронте при готовности всего тракта.
    assign req_valid = rst_n && !block_new && poll_due && req_ready && sample_ready && fifo_ready;
    assign req_addr  = sensor_addr[selected_slot];
    assign request_accept = req_valid && req_ready;

    // При программном сбросе завершаем начатое чтение и сохраняем только ошибки.
    assign result_error  = result_nack || result_timeout || result_bus_err;
    assign result_ready  = rst_n && poll_busy && (block_new || result_error || sample_ready);
    assign result_accept = result_valid && result_ready;
    assign sample_valid  = rst_n && poll_busy && result_valid && !block_new && !result_error;
    assign sample_slot   = active_slot;
    assign sample_raw    = result_data;

    assign nack_event    = (result_accept && result_nack)    ? (4'b0001 << active_slot) : '0;
    assign timeout_event = (result_accept && result_timeout) ? (4'b0001 << active_slot) : '0;
    assign poll_paused   = rst_n && !block_new && fifo_full && (!sample_ready || poll_due);

    // block_new сохраняет позицию обхода и не останавливает отсчёт интервалов.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            startup_left <= STARTUP_WIDTH'(STARTUP_CYCLES);
            cooldown     <= '0;
            next_slot    <= '0;
            active_slot  <= '0;
            poll_busy    <= 1'b0;
        end else begin
            if (startup_left != 0)
                startup_left <= startup_left - 1'b1;

            for (int slot = 0; slot < 4; slot++) begin
                if (request_accept && selected_slot == 2'(slot))
                    cooldown[slot] <= poll_cycles;
                else if (cooldown[slot] != 0)
                    cooldown[slot] <= cooldown[slot] - 1'b1;
            end

            if (request_accept) begin
                next_slot   <= selected_slot + 2'd1;
                active_slot <= selected_slot;
                poll_busy   <= 1'b1;
            end else if (result_accept) begin
                poll_busy <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (STARTUP_CYCLES > 0)
            else $error("tdl_tx_sensor_poll requires STARTUP_CYCLES > 0");
        assert (POLL_UNIT_CYCLES > 0)
            else $error("tdl_tx_sensor_poll requires POLL_UNIT_CYCLES > 0");
    end
`endif
endmodule
`endif
