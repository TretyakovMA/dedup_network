`ifndef TDL_RX_DICT
`define TDL_RX_DICT
// Адресный словарь одного канала RX с синхронным чтением.
module tdl_rx_dict #(
    parameter  int DATA_WIDTH  = 32,
    parameter  int DICT_SIZE   = 256,
    localparam int KEY_WIDTH   = $clog2(DICT_SIZE),
    localparam int COUNT_WIDTH = $clog2(DICT_SIZE + 1)
) (
    input  logic                   clk,
    input  logic                   rst_n,

    input  logic                   wr_en,
    input  logic [7:0]             wr_key,
    input  logic [DATA_WIDTH-1:0]  wr_data,

    input  logic                   rd_en,
    input  logic [7:0]             rd_key,
    output logic                   rd_valid,
    output logic                   rd_entry_valid,
    output logic [DATA_WIDTH-1:0]  rd_data,

    output logic [COUNT_WIDTH-1:0] occupied_count,
    output logic                   dict_full
);

    logic [DATA_WIDTH-1:0] words [DICT_SIZE];
    logic [DICT_SIZE-1:0]  entry_valid_q;
    logic [KEY_WIDTH-1:0]  wr_index;
    logic [KEY_WIDTH-1:0]  rd_index;
    logic                  wr_accept;
    logic                  rd_accept;

    // Проверяем весь SDR-ключ перед обращением по физическому индексу.
    assign wr_accept = rst_n && wr_en && (int'(wr_key) < DICT_SIZE);
    assign rd_accept = rst_n && rd_en && (int'(rd_key) < DICT_SIZE);
    assign wr_index  = wr_key[KEY_WIDTH-1:0];
    assign rd_index  = rd_key[KEY_WIDTH-1:0];
    assign dict_full = (occupied_count == COUNT_WIDTH'(DICT_SIZE));

    // Данные памяти не требуют сброса. При чтении и записи в одну строку
    // на одном фронте результат чтения содержит прежнее слово.
    always_ff @(posedge clk) begin
        if (wr_accept) begin
            words[wr_index] <= wr_data;
        end
        if (rd_accept) begin
            rd_data <= words[rd_index];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            entry_valid_q  <= '0;
            occupied_count <= '0;
            rd_valid       <= 1'b0;
            rd_entry_valid <= 1'b0;
        end
        else begin
            rd_valid       <= rd_accept;
            rd_entry_valid <= rd_accept ? entry_valid_q[rd_index] : 1'b0;

            if (wr_accept) begin
                entry_valid_q[wr_index] <= 1'b1;
                if (!entry_valid_q[wr_index]) begin
                    occupied_count <= occupied_count + 1'b1;
                end
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (DATA_WIDTH > 0)
            else $error("tdl_rx_dict requires DATA_WIDTH > 0");
        assert ((DICT_SIZE >= 2) && (DICT_SIZE <= 256))
            else $error("tdl_rx_dict requires 2 <= DICT_SIZE <= 256");
    end
`endif

endmodule
`endif
