`ifndef TDL_LM75A_READER
`define TDL_LM75A_READER

module tdl_lm75a_reader (
    input  logic        clk,
    input  logic        rst_n,
    output logic        busy,

    input  logic        req_valid,
    output logic        req_ready,
    input  logic [6:0]  req_addr,

    output logic        result_valid,
    input  logic        result_ready,
    output logic [15:0] result_data,
    output logic        result_nack,
    output logic        result_timeout,
    output logic        result_bus_err,

    output logic        cmd_valid,
    input  logic        cmd_ready,
    output tdl_i2c_pkg::i2c_cmd_op_t cmd_op,
    output logic [7:0]  cmd_wdata,
    output logic        cmd_read_ack,

    input  logic        rsp_valid,
    output logic        rsp_ready,
    input  tdl_i2c_pkg::i2c_rsp_status_t rsp_status,
    input  logic [7:0]  rsp_rdata
);

    import tdl_i2c_pkg::*;

    localparam logic [7:0] TEMP_POINTER = 8'h00;

    typedef enum logic [1:0] { ST_IDLE, ST_SEND, ST_RESPONSE, ST_RESULT } state_t;
    // Порядок значений задаёт последовательность чтения при ответах OK.
    typedef enum logic [2:0] {
        STEP_START, STEP_ADDR_WRITE, STEP_POINTER, STEP_RESTART,
        STEP_ADDR_READ, STEP_MSB, STEP_LSB, STEP_STOP
    } step_t;

    state_t state;
    step_t step;
    logic [6:0] sensor_addr;
    logic [15:0] temp_raw;

    // Принятие запроса и START происходят на одном фронте. Мастер формирует
    // cmd_ready по операции независимо от cmd_valid.
    assign req_ready    = rst_n && (state == ST_IDLE) && cmd_ready;
    assign cmd_valid    = rst_n && ((state == ST_IDLE && req_valid) || state == ST_SEND);
    assign rsp_ready    = rst_n && (state == ST_RESPONSE);
    assign result_valid = rst_n && (state == ST_RESULT);
    assign busy         = rst_n && (state != ST_IDLE);
    assign result_data  = (result_valid && !(result_nack || result_timeout || result_bus_err))
                          ? temp_raw : 16'd0;

    always_comb begin
        cmd_op       = CMD_START;
        cmd_wdata    = '0;
        cmd_read_ack = 1'b0;

        if (state == ST_SEND) begin
            case (step)
                STEP_ADDR_WRITE: begin
                    cmd_op    = CMD_WRITE;
                    cmd_wdata = {sensor_addr, 1'b0};
                end
                STEP_POINTER: begin
                    cmd_op    = CMD_WRITE;
                    cmd_wdata = TEMP_POINTER;
                end
                STEP_RESTART: cmd_op = CMD_RESTART;
                STEP_ADDR_READ: begin
                    cmd_op    = CMD_WRITE;
                    cmd_wdata = {sensor_addr, 1'b1};
                end
                STEP_MSB: begin
                    cmd_op       = CMD_READ;
                    cmd_read_ack = 1'b1;
                end
                STEP_LSB: cmd_op = CMD_READ;
                STEP_STOP: cmd_op = CMD_STOP;
                default: cmd_op = CMD_START;
            endcase
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= ST_IDLE;
            step           <= STEP_START;
            sensor_addr    <= '0;
            temp_raw       <= '0;
            result_nack    <= 1'b0;
            result_timeout <= 1'b0;
            result_bus_err <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: begin
                    if (req_valid && req_ready) begin
                        state          <= ST_RESPONSE;
                        step           <= STEP_START;
                        sensor_addr    <= req_addr;
                        temp_raw       <= '0;
                        result_nack    <= 1'b0;
                        result_timeout <= 1'b0;
                        result_bus_err <= 1'b0;
                    end
                end

                ST_SEND: begin
                    if (cmd_ready)
                        state <= ST_RESPONSE;
                end

                ST_RESPONSE: begin
                    if (rsp_valid) begin
                        case (rsp_status)
                            RSP_OK: begin
                                if (step == STEP_MSB)
                                    temp_raw[15:8] <= rsp_rdata;
                                if (step == STEP_LSB)
                                    temp_raw[7:0] <= rsp_rdata;

                                if (step == STEP_STOP) begin
                                    state <= ST_RESULT;
                                end else begin
                                    step  <= step_t'(step + 3'd1);
                                    state <= ST_SEND;
                                end
                            end
                            RSP_NACK: begin
                                // После NACK на WRITE шина остаётся у мастера до STOP.
                                result_nack <= 1'b1;
                                if (step == STEP_STOP) begin
                                    state <= ST_RESULT;
                                end else begin
                                    step  <= STEP_STOP;
                                    state <= ST_SEND;
                                end
                            end
                            RSP_TIMEOUT, RSP_BUS_ERR: begin
                                // Мастер уже прервал обмен. Сохраняем и предыдущий NACK,
                                // если сбой произошёл на завершающем STOP.
                                result_timeout <= rsp_status == RSP_TIMEOUT;
                                result_bus_err <= rsp_status == RSP_BUS_ERR;
                                state          <= ST_RESULT;
                            end
                        endcase
                    end
                end

                ST_RESULT: begin
                    if (result_ready)
                        state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
`endif
