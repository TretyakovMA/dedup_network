`ifndef TDL_TX_FRAME_BUFFER
`define TDL_TX_FRAME_BUFFER
// Одноэлементный буфер дескрипторов между контроллером и сериализатором.
module tdl_tx_frame_buffer
    import tdl_tx_pkg::*;
#(
    parameter int SAMPLE_WIDTH = 13,
    parameter int DICT_SIZE    = 256,
    parameter int KEY_WIDTH    = 8
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    cancel_tx,
    input  logic                    clear,

    input  logic                    s_desc_valid,
    output logic                    s_desc_ready,
    input  frame_t                  s_desc_type,
    input  logic [KEY_WIDTH-1:0]    s_desc_key,
    input  logic [SAMPLE_WIDTH-1:0] s_desc_data,

    output logic                    m_desc_valid,
    input  logic                    m_desc_ready,
    output frame_t                  m_desc_type,
    output logic [KEY_WIDTH-1:0]    m_desc_key,
    output logic [SAMPLE_WIDTH-1:0] m_desc_data
);

    logic                    full_q;
    frame_t                  type_q;
    logic [KEY_WIDTH-1:0]    key_q;
    logic [SAMPLE_WIDTH-1:0] data_q;
    logic                    push, pop;

    // FORCE запрещает commit даже в пустом буфере. На выходе готовность
    // снимает сериализатор через send_en, дескриптор остаётся до clear.
    assign m_desc_valid = rst_n && !clear && full_q;
    assign s_desc_ready = rst_n && !cancel_tx && !clear && (!full_q || m_desc_ready);

    // Передача каждого дескриптора происходит только при valid и ready.
    assign push = s_desc_valid && s_desc_ready;
    assign pop  = m_desc_valid && m_desc_ready;

    assign m_desc_type = type_q;
    assign m_desc_key  = key_q;
    assign m_desc_data = data_q;

    task automatic empty_buffer();
        full_q <= 1'b0;
        type_q <= FRAME_RAW;
        key_q  <= '0;
        data_q <= '0;
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            empty_buffer();
        end else if (clear) begin
            empty_buffer();
        end else if (push) begin
            // При одновременной выдаче старого дескриптора сразу сохраняем новый.
            full_q <= 1'b1;
            type_q <= s_desc_type;
            key_q  <= s_desc_key;
            data_q <= s_desc_data;
        end else if (pop) begin
            full_q <= 1'b0;
        end
    end

`ifndef SYNTHESIS
    // Проверки параметров при запуске моделирования.
    initial begin
        assert (SAMPLE_WIDTH == 13 && KEY_WIDTH == 8)
            else $error("tdl_tx_frame_buffer requires SAMPLE_WIDTH == 13 and KEY_WIDTH == 8");
        assert ((DICT_SIZE >= 2) && (DICT_SIZE <= 256))
            else $error("tdl_tx_frame_buffer requires 2 <= DICT_SIZE <= 256");
    end
`endif

endmodule
`endif
