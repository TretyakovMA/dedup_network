`ifndef TDL_TX_RESET_CTRL
`define TDL_TX_RESET_CTRL
// Программный сброс TX. Команды поступают на фронте завершения записи CMD_REG.
module tdl_tx_reset_ctrl (
    input  logic clk,
    input  logic rst_n,
    input  logic soft_req,
    input  logic force_req,

    input  logic controller_busy,
    input  logic policy_busy,
    input  logic sdr_desc_valid,
    input  logic serializer_busy,
    input  logic sdr_clk,
    input  logic i2c_busy,
    input  logic mem_init_done,

    output logic block_new,
    output logic drain_en,
    output logic force_accept,
    output logic cancel_tx,
    output logic datapath_clear,
    output logic reset_done
);
    typedef enum logic [1:0] {
        ST_IDLE, ST_DRAIN, ST_RESET, ST_WAIT_INIT
    } state_t;

    state_t state;
    logic soft_accept, drain_done;

    // Запрет новых захватов и отмена при FORCE действуют уже в такте команды.
    assign force_accept = rst_n && force_req && (state == ST_IDLE || state == ST_DRAIN);
    assign soft_accept  = rst_n && soft_req && state == ST_IDLE && !force_accept;
    assign block_new    = rst_n && (state != ST_IDLE || soft_accept || force_accept);
    assign drain_en     = rst_n && (state == ST_DRAIN || soft_accept) && !force_accept;
    assign cancel_tx    = rst_n && (force_accept || state == ST_RESET);

    // Остаток FIFO будет отброшен. Ждём только уже принятую работу.
    assign drain_done = !controller_busy && !policy_busy && !sdr_desc_valid &&
                        !serializer_busy && !sdr_clk && !i2c_busy;

    // sdr_clk — зарегистрированная фаза SDR в домене clk.
    assign datapath_clear = rst_n && state == ST_RESET && !sdr_clk;
    assign reset_done     = rst_n && state == ST_WAIT_INIT && mem_init_done && !i2c_busy;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
        end else begin
            case (state)
                ST_IDLE: begin
                    if (force_accept)
                        state <= ST_RESET;
                    else if (soft_accept)
                        state <= ST_DRAIN;
                end
                ST_DRAIN: begin
                    if (force_accept || drain_done)
                        state <= ST_RESET;
                end
                ST_RESET: begin
                    if (datapath_clear)
                        state <= ST_WAIT_INIT;
                end
                ST_WAIT_INIT: begin
                    if (reset_done)
                        state <= ST_IDLE;
                end
                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule
`endif
