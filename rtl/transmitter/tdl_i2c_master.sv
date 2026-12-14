`ifndef TDL_I2C_MASTER
`define TDL_I2C_MASTER

module tdl_i2c_master #(
    // Значения по умолчанию для 50 МГц. В TX вычисляются из SYS_CLK_HZ.
    parameter int unsigned MIN_DIV      = 64,
    parameter int unsigned STANDARD_DIV = 249,
    parameter int unsigned FAST_BUF     = 65,
    parameter int unsigned STANDARD_BUF = 235
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    input  logic [15:0] clk_div,
    input  logic [7:0]  timeout_scl,

    input  logic        cmd_valid,
    output logic        cmd_ready,
    input  tdl_i2c_pkg::i2c_cmd_op_t cmd_op,
    input  logic [7:0]  cmd_wdata,
    input  logic        cmd_read_ack,

    output logic        rsp_valid,
    input  logic        rsp_ready,
    output tdl_i2c_pkg::i2c_rsp_status_t rsp_status,
    output logic [7:0]  rsp_rdata,

    input  logic        scl_i,
    input  logic        sda_i,
    output logic        scl_drive_low,
    output logic        sda_drive_low,
    output logic        bus_free,
    output logic        busy,
    output logic        bus_recovery,
    output logic        bus_err_event
);

    import tdl_i2c_pkg::*;

    localparam i2c_cmd_op_t OP_CLEAR = 3'd5;

    localparam logic [16:0] MIN_HALF      = 17'(MIN_DIV) + 17'd1;
    localparam logic [16:0] STANDARD_HALF = 17'(STANDARD_DIV) + 17'd1;
    localparam int BUF_WIDTH = STANDARD_BUF == 0 ? 1 : $clog2(64'd1 + STANDARD_BUF);
    typedef logic [BUF_WIDTH-1:0] buf_count_t;

    typedef enum logic [3:0] {
        ST_IDLE, ST_START_HOLD, ST_BETWEEN, ST_LOW_SETUP, ST_LOW_HOLD,
        ST_WAIT_SCL, ST_HIGH_HOLD, ST_WAIT_SDA, ST_RESTART_SETUP, ST_CLEAR_CHECK
    } state_t;

    state_t state;
    logic [1:0] scl_sync, sda_sync;
    logic scl_high, sda_high, lines_high;

    logic [16:0] configured_half, active_half, phase_count;
    logic [7:0] configured_timeout_periods, active_timeout_periods;
    logic [16:0] wait_tick_count, wait_last_tick;
    logic [7:0] wait_period_count;
    buf_count_t free_limit, free_count;
    logic phase_timed, phase_done, pin_waiting, pin_timeout, scl_timeout;
    logic idle_waiting, wait_period_done, wait_timeout;
    logic fault_seen, previous_standard_mode;

    i2c_cmd_op_t active_op;
    logic [7:0] shift_data;
    logic [3:0] bit_index, clear_index;
    logic read_ack;

    assign scl_high   = scl_sync[1];
    assign sda_high   = sda_sync[1];
    assign lines_high = scl_high && sda_high;

    assign configured_half = clk_div < 16'(MIN_DIV) ? MIN_HALF : {1'b0, clk_div} + 17'd1;
    assign configured_timeout_periods = (timeout_scl == 0) ? 8'd1 : timeout_scl;
    // Между обменами с разными скоростями выдерживаем больший tBUF.
    assign free_limit = (configured_half >= STANDARD_HALF || previous_standard_mode)
                      ? buf_count_t'(STANDARD_BUF) : buf_count_t'(FAST_BUF);
    assign bus_free = rst_n && (state == ST_IDLE) && lines_high && (free_count >= free_limit);

    assign cmd_ready = rst_n && !rsp_valid &&
        ((state == ST_IDLE && enable && bus_free && cmd_op == CMD_START) ||
         (state == ST_BETWEEN && (cmd_op == CMD_RESTART || cmd_op == CMD_WRITE ||
                                 cmd_op == CMD_READ || cmd_op == CMD_STOP)));

    assign phase_timed = state == ST_START_HOLD || state == ST_LOW_HOLD || state == ST_HIGH_HOLD;
    assign phase_done = phase_count == active_half - 17'd1;

    always_comb begin
        case (state)
            ST_LOW_SETUP:               pin_waiting = scl_high;
            ST_WAIT_SCL, ST_CLEAR_CHECK: pin_waiting = !scl_high;
            ST_WAIT_SDA:                pin_waiting = !lines_high;
            ST_RESTART_SETUP:           pin_waiting = !sda_high;
            default:                    pin_waiting = 1'b0;
        endcase
    end

    assign idle_waiting = (state == ST_IDLE) && enable && !lines_high && !fault_seen;
    // Полный период занимает до 18 бит, индекс последнего такта помещается в 17.
    assign wait_last_tick = 17'({active_half, 1'b0} - 18'd1);
    assign wait_period_done = (wait_tick_count == wait_last_tick);
    assign wait_timeout = wait_period_done && (wait_period_count == active_timeout_periods - 8'd1);
    assign pin_timeout = pin_waiting && wait_timeout;
    assign scl_timeout = (state == ST_WAIT_SCL || state == ST_WAIT_SDA) && !scl_high;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scl_sync <= '0;
            sda_sync <= '0;
        end else begin
            scl_sync <= {scl_sync[0], scl_i};
            sda_sync <= {sda_sync[0], sda_i};
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            free_count <= '0;
        else if (state != ST_IDLE || !lines_high)
            free_count <= '0;
        else if (free_count < buf_count_t'(STANDARD_BUF))
            free_count <= free_count + 1'b1;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= ST_IDLE;
            active_op      <= CMD_START;
            active_half    <= MIN_HALF;
            active_timeout_periods <= 8'd1;
            phase_count    <= '0;
            wait_tick_count   <= '0;
            wait_period_count <= '0;
            previous_standard_mode <= 1'b0;
            shift_data     <= '0;
            bit_index      <= '0;
            clear_index    <= '0;
            read_ack       <= 1'b0;
            fault_seen     <= 1'b0;
            scl_drive_low  <= 1'b0;
            sda_drive_low  <= 1'b0;
            rsp_valid      <= 1'b0;
            rsp_status     <= RSP_OK;
            rsp_rdata      <= '0;
            busy           <= 1'b0;
            bus_recovery   <= 1'b0;
            bus_err_event  <= 1'b0;
        end 
        else begin
            if (rsp_valid && rsp_ready)
                rsp_valid <= 1'b0;

            bus_err_event <= 1'b0;
            if (bus_free)
                fault_seen <= 1'b0;

            if (phase_timed && !phase_done)
                phase_count <= phase_count + 17'd1;
            else
                phase_count <= '0;

            if (!(pin_waiting || idle_waiting) || wait_timeout) begin
                wait_tick_count   <= '0;
                wait_period_count <= '0;
            end 
            else if (wait_period_done) begin
                wait_tick_count   <= '0;
                wait_period_count <= wait_period_count + 8'd1;
            end 
            else begin
                wait_tick_count <= wait_tick_count + 17'd1;
            end

            if (pin_timeout) begin
                scl_drive_low <= 1'b0;
                sda_drive_low <= 1'b0;
                busy          <= 1'b0;
                state         <= ST_IDLE;
                bus_recovery  <= 1'b0;
                if (!bus_recovery) begin
                    rsp_valid  <= 1'b1;
                    rsp_status <= scl_timeout ? RSP_TIMEOUT : RSP_BUS_ERR;
                    rsp_rdata  <= '0;
                    if (!scl_timeout) begin
                        bus_err_event <= !fault_seen;
                        fault_seen    <= 1'b1;
                        bus_recovery  <= 1'b1;
                        clear_index   <= '0;
                        state         <= ST_CLEAR_CHECK;
                    end
                end
            end 
            else begin
                case (state)
                    ST_IDLE: begin
                        if (cmd_valid && cmd_ready) begin
                            // Делитель и порог сохраняются и для повторного START.
                            active_half    <= configured_half;
                            active_timeout_periods <= configured_timeout_periods;
                            previous_standard_mode <= configured_half >= STANDARD_HALF;
                            busy           <= 1'b1;
                            sda_drive_low  <= 1'b1;
                            state          <= ST_START_HOLD;
                        end 
                        else if (idle_waiting) begin
                            if (wait_timeout) begin
                                fault_seen     <= 1'b1;
                                bus_err_event  <= 1'b1;
                                bus_recovery   <= 1'b1;
                                previous_standard_mode <= active_half >= STANDARD_HALF;
                                clear_index    <= '0;
                                state          <= ST_CLEAR_CHECK;
                            end 
                            else if (wait_tick_count == 0 && wait_period_count == 0) begin
                                // Фиксируем настройки в начале непрерывного ожидания в простое.
                                active_half            <= configured_half;
                                active_timeout_periods <= configured_timeout_periods;
                            end
                        end
                    end

                    ST_START_HOLD: begin
                        if (phase_done) begin
                            scl_drive_low <= 1'b1;
                            rsp_valid     <= 1'b1;
                            rsp_status    <= RSP_OK;
                            rsp_rdata     <= '0;
                            state         <= ST_BETWEEN;
                        end
                    end

                    ST_BETWEEN: begin
                        if (cmd_valid && cmd_ready) begin
                            active_op  <= cmd_op;
                            shift_data <= cmd_wdata;
                            bit_index  <= '0;
                            read_ack   <= cmd_read_ack;
                            state      <= ST_LOW_SETUP;
                        end
                    end

                    ST_LOW_SETUP: begin
                        // Меняем SDA только после подтверждения низкого уровня SCL.
                        if (!scl_high) begin
                            case (active_op)
                                CMD_WRITE: sda_drive_low <= (bit_index != 4'd8) && !shift_data[7];
                                CMD_READ:  sda_drive_low <= (bit_index == 4'd8) && read_ack;
                                CMD_STOP:  sda_drive_low <= 1'b1;
                                default:   sda_drive_low <= 1'b0;
                            endcase
                            state <= ST_LOW_HOLD;
                        end
                    end

                    ST_LOW_HOLD: begin
                        if (phase_done) begin
                            if (active_op == OP_CLEAR && sda_high) begin
                                // Датчик мог отпустить SDA на спаде предыдущего импульса.
                                active_op <= CMD_STOP;
                                state     <= ST_LOW_SETUP;
                            end 
                            else if (active_op == CMD_RESTART && !sda_high) begin
                                state <= ST_RESTART_SETUP;
                            end 
                            else begin
                                scl_drive_low <= 1'b0;
                                state         <= ST_WAIT_SCL;
                            end
                        end
                    end

                    ST_RESTART_SETUP: begin
                        // Подъём SDA после отпускания датчиком должен произойти при низком SCL.
                        if (sda_high)
                            state <= ST_LOW_HOLD;
                    end

                    ST_WAIT_SCL: begin
                        if (scl_high)
                            state <= active_op == CMD_RESTART ? ST_WAIT_SDA : ST_HIGH_HOLD;
                    end

                    ST_HIGH_HOLD: begin
                        if (phase_done) begin
                            case (active_op)
                                CMD_RESTART: begin
                                    sda_drive_low <= 1'b1;
                                    state         <= ST_START_HOLD;
                                end
                                CMD_STOP: begin
                                    sda_drive_low <= 1'b0;
                                    state         <= ST_WAIT_SDA;
                                end
                                OP_CLEAR: begin
                                    if (sda_high || clear_index != 4'd8) begin
                                        scl_drive_low <= 1'b1;
                                        clear_index   <= clear_index + 4'd1;
                                        if (sda_high)
                                            active_op <= CMD_STOP;
                                        state <= ST_LOW_SETUP;
                                    end 
                                    else begin
                                        bus_recovery <= 1'b0;
                                        state        <= ST_IDLE;
                                    end
                                end
                                default: begin // WRITE или READ
                                    scl_drive_low <= 1'b1;
                                    if (bit_index == 4'd8) begin
                                        rsp_valid  <= 1'b1;
                                        rsp_status <= (active_op == CMD_WRITE && sda_high) ? RSP_NACK : RSP_OK;
                                        rsp_rdata  <= active_op == CMD_READ ? shift_data : 8'd0;
                                        state      <= ST_BETWEEN;
                                    end 
                                    else begin
                                        shift_data <= {shift_data[6:0], (active_op == CMD_READ) && sda_high};
                                        bit_index  <= bit_index + 4'd1;
                                        state      <= ST_LOW_SETUP;
                                    end
                                end
                            endcase
                        end
                    end

                    ST_WAIT_SDA: begin
                        if (lines_high) begin
                            if (active_op == CMD_RESTART) begin
                                state <= ST_HIGH_HOLD;
                            end 
                            else begin
                                busy         <= 1'b0;
                                bus_recovery <= 1'b0;
                                state        <= ST_IDLE;
                                if (!bus_recovery) begin
                                    rsp_valid  <= 1'b1;
                                    rsp_status <= RSP_OK;
                                    rsp_rdata  <= '0;
                                end
                            end
                        end
                    end

                    ST_CLEAR_CHECK: begin
                        if (scl_high) begin
                            if (sda_high) begin
                                bus_recovery <= 1'b0;
                                state        <= ST_IDLE;
                            end 
                            else begin
                                active_op     <= OP_CLEAR;
                                scl_drive_low <= 1'b1;
                                state         <= ST_LOW_SETUP;
                            end
                        end
                    end

                    default: state <= ST_IDLE;
                endcase
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (MIN_DIV <= STANDARD_DIV && STANDARD_DIV <= 65535)
            else $error("tdl_i2c_master requires MIN_DIV <= STANDARD_DIV <= 65535");
        assert (FAST_BUF >= 1 && FAST_BUF <= STANDARD_BUF)
            else $error("tdl_i2c_master requires 1 <= FAST_BUF <= STANDARD_BUF");
    end
`endif
endmodule
`endif
