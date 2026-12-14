`ifndef AXIS_INPUT_FIFO
`define AXIS_INPUT_FIFO
// Входной AXI-Stream FIFO с выдачей головного слова до чтения (FWFT).
module axis_input_fifo #(
    parameter int WIDTH = 32, // Разрядность входных данных
    parameter int DEPTH = 16  // Глубина FIFO
)(
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  clear,  // Синхронная очистка очереди

    // Порт AXI-Stream Slave
    input  logic [WIDTH-1:0]      tdata,
    input  logic                  tvalid,
    output logic                  tready,

    // Выходной интерфейс чтения для FSM кодера передатчика
    input  logic                  r_en,   // Сигнал чтения
    output logic [WIDTH-1:0]      r_data, // Головное слово при empty=0
    output logic                  empty,  // Флаг отсутствия данных
    output logic                  full    // Свободных мест нет
);

    // При full чтение освобождает место для записи только со следующего такта.
    assign tready = !full && !clear;

    fifo #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH)
    ) fifo_inst (
        .clk   (clk   ),
        .rst_n (rst_n ),
        .clear (clear ),
        .w_en  (tvalid && !clear),
        .w_data(tdata ),
        .r_en  (r_en  ),
        .r_data(r_data),
        .full  (full  ),
        .empty (empty )
    );

`ifndef SYNTHESIS
    // Проверки параметров при запуске моделирования.
    initial begin
        assert (WIDTH > 0)
            else $error("axis_input_fifo requires WIDTH > 0");
        assert (DEPTH >= 2)
            else $error("axis_input_fifo requires DEPTH >= 2");
    end
`endif

endmodule
`endif
