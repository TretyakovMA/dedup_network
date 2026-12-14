`ifndef TDL_TX_REFRESH
`define TDL_TX_REFRESH
// Число подтверждённых KEY для каждой физической строки словаря TX.
module tdl_tx_refresh
    import tdl_tx_pkg::*;
#(
    parameter int DICT_SIZE = 256,
    localparam int INDEX_WIDTH = $clog2(DICT_SIZE)
) (
    input  logic                   clk,
    input  logic                   rst_n,
    input  logic                   clear,

    input  logic                   refresh_en,
    input  logic [1:0]             refresh_period,
    input  logic                   hit,
    input  logic [INDEX_WIDTH-1:0] hit_key,
    output logic                   refresh_due,

    input  logic                   commit,
    input  frame_t                 commit_type,
    input  logic [INDEX_WIDTH-1:0] commit_key
);
    logic [DICT_SIZE-1:0][5:0] refresh_cnt;
    logic [5:0] threshold;

    function automatic logic key_in_range(input logic [INDEX_WIDTH-1:0] key);
        return {1'b0, key} < (INDEX_WIDTH+1)'(DICT_SIZE);
    endfunction

    // Сравниваем с P-1 до commit. При уменьшении периода порог уже может быть пройден.
    always_comb begin
        case (refresh_period)
            2'b00: threshold = 6'd15;
            2'b01: threshold = 6'd7;
            2'b10: threshold = 6'd31;
            2'b11: threshold = 6'd63;
            default: threshold = 'x;
        endcase

        refresh_due = 1'b0;
        if (rst_n && !clear && hit && refresh_en && key_in_range(hit_key))
            refresh_due = refresh_cnt[hit_key] >= threshold;
    end

    // При замене строки индекс даёт политика. Для RAW ключ не используется.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            refresh_cnt <= '0;
        end else if (clear) begin
            refresh_cnt <= '0;
        end else if (commit && key_in_range(commit_key)) begin
            case (commit_type)
                FRAME_SYNC, FRAME_REFRESH_SYNC: refresh_cnt[commit_key] <= '0;
                FRAME_KEY: if (refresh_en)
                    refresh_cnt[commit_key] <= refresh_cnt[commit_key] + 6'd1;
                default: ;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (DICT_SIZE >= 2 && DICT_SIZE <= 256)
            else $error("tdl_tx_refresh requires 2 <= DICT_SIZE <= 256");
    end

    always @(posedge clk) begin
        if (rst_n && !clear) begin
            if (hit)
                assert (key_in_range(hit_key))
                    else $error("tdl_tx_refresh invalid hit_key=%0d", hit_key);
            if (commit && commit_type != FRAME_RAW)
                assert (key_in_range(commit_key))
                    else $error("tdl_tx_refresh invalid commit_key=%0d", commit_key);
        end
    end
`endif
endmodule
`endif
