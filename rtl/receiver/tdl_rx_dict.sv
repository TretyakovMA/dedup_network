`ifndef TDL_RX_DICT
`define TDL_RX_DICT
// Адресный словарь одного канала RX с синхронным чтением.
module tdl_rx_dict #(
    parameter  int SAMPLE_WIDTH = 13,
    parameter  int DICT_SIZE   = 256,
    localparam int ADDR_WIDTH  = $clog2(DICT_SIZE),
    localparam int COUNT_WIDTH = $clog2(DICT_SIZE + 1)
) (
    input  logic                   clk,
    input  logic                   rst_n,
    input  logic                   clear,

    input  logic                   wr_en,
    input  logic [7:0]             wr_key,
    input  logic [SAMPLE_WIDTH-1:0] wr_data,

    input  logic                   rd_en,
    input  logic [7:0]             rd_key,
    output logic                   rd_valid,
    output logic                   rd_entry_valid,
    output logic [SAMPLE_WIDTH-1:0] rd_data,

    output logic [8:0]              valid_entries
);

    logic [SAMPLE_WIDTH-1:0] dictionary [DICT_SIZE];
    logic [DICT_SIZE-1:0]    valid_bits;
    logic [COUNT_WIDTH-1:0]  valid_count_q;
    logic [ADDR_WIDTH-1:0]   wr_index;
    logic [ADDR_WIDTH-1:0]   rd_index;
    logic                    wr_accept;
    logic                    rd_accept;

    // Проверяем весь SDR-ключ перед обращением по физическому индексу.
    assign wr_accept = rst_n && !clear && wr_en && ({1'b0, wr_key} < 9'(DICT_SIZE));
    assign rd_accept = rst_n && !clear && rd_en && ({1'b0, rd_key} < 9'(DICT_SIZE));
    assign wr_index  = wr_key[ADDR_WIDTH-1:0];
    assign rd_index  = rd_key[ADDR_WIDTH-1:0];
    assign valid_entries = 9'(valid_count_q);

    // Данные памяти не требуют сброса. При чтении и записи в одну строку
    // на одном фронте результат чтения содержит прежнее слово.
    always_ff @(posedge clk) begin
        if (wr_accept) begin
            dictionary[wr_index] <= wr_data;
        end
        if (rd_accept) begin
            rd_data <= dictionary[rd_index];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_bits     <= '0;
            valid_count_q  <= '0;
            rd_valid       <= 1'b0;
            rd_entry_valid <= 1'b0;
        end
        else if (clear) begin
            valid_bits     <= '0;
            valid_count_q  <= '0;
            rd_valid       <= 1'b0;
            rd_entry_valid <= 1'b0;
        end
        else begin
            rd_valid       <= rd_accept;
            rd_entry_valid <= rd_accept ? valid_bits[rd_index] : 1'b0;

            if (wr_accept) begin
                valid_bits[wr_index] <= 1'b1;
                if (!valid_bits[wr_index]) begin
                    valid_count_q <= valid_count_q + 1'b1;
                end
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (SAMPLE_WIDTH > 0)
            else $error("tdl_rx_dict requires SAMPLE_WIDTH > 0");
        assert ((DICT_SIZE >= 2) && (DICT_SIZE <= 256))
            else $error("tdl_rx_dict requires 2 <= DICT_SIZE <= 256");
    end
`endif

endmodule
`endif
