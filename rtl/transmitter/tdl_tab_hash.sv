`ifndef TDL_TAB_HASH
`define TDL_TAB_HASH
// Вычисляет и регистрирует четыре табличных хэша слова для Bloom Filter и CMS.
module tdl_tab_hash (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        clear,
    input  logic        in_valid,
    output logic        in_ready,
    input  logic [12:0] data_in,
    output logic        out_valid,
    input  logic        out_ready,
    output logic [11:0] h_bf1,
    output logic [11:0] h_bf2,
    output logic [7:0]  h_cms1,
    output logic [7:0]  h_cms2
);
    import tdl_tab_hash_pkg::*;

    logic active, valid_q;
    logic [11:0] h_bf1_comb;
    logic [11:0] h_bf2_comb;
    logic [7:0]  h_cms1_comb;
    logic [7:0]  h_cms2_comb;

    // Регистр результата может принять новое слово на фронте выдачи предыдущих хэшей.
    assign active    = rst_n && !clear;
    assign in_ready  = active && (!valid_q || out_ready);
    assign out_valid = active && valid_q;

    // Младшие 8 и старшие 5 бит измерения адресуют две таблицы каждого хеша.
    assign h_bf1_comb  = BF1_LO[data_in[7:0]]  ^ BF1_HI[data_in[12:8]];
    assign h_bf2_comb  = BF2_LO[data_in[7:0]]  ^ BF2_HI[data_in[12:8]];
    assign h_cms1_comb = CMS1_LO[data_in[7:0]] ^ CMS1_HI[data_in[12:8]];
    assign h_cms2_comb = CMS2_LO[data_in[7:0]] ^ CMS2_HI[data_in[12:8]];

    // Сброс сразу блокирует обмен и на фронте отменяет даже удерживаемый результат.
    always_ff @(posedge clk) begin
        if (!active) begin
            valid_q <= 1'b0;
            h_bf1   <= '0;
            h_bf2   <= '0;
            h_cms1  <= '0;
            h_cms2  <= '0;
        end else if (in_ready) begin
            valid_q <= in_valid;
            if (in_valid) begin
                h_bf1  <= h_bf1_comb;
                h_bf2  <= h_bf2_comb;
                h_cms1 <= h_cms1_comb;
                h_cms2 <= h_cms2_comb;
            end
        end
    end

endmodule
`endif
