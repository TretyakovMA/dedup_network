`ifndef TDL_RX_FIFO
`define TDL_RX_FIFO
// Канальная очередь измерений с комбинационным чтением головы (FWFT).
module tdl_rx_fifo #(
    parameter int SAMPLE_WIDTH   = 13,
    parameter int RX_FIFO_DEPTH = 16
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    ch_soft_reset,

    input  logic                    sample_valid,
    input  logic [SAMPLE_WIDTH-1:0] sample_data,
    output logic                    sample_ready,
    output logic                    word_commit,

    output logic                    fifo_valid,
    output logic [SAMPLE_WIDTH-1:0] fifo_data,
    input  logic                    fifo_pop,

    output logic [6:0]              fifo_level,
    output logic                    fifo_empty,
    output logic                    fifo_full,
    output logic                    fifo_full_next
);
    localparam int ADDR_WIDTH  = $clog2(RX_FIFO_DEPTH);
    localparam int COUNT_WIDTH = $clog2(RX_FIFO_DEPTH + 1);
    typedef logic [ADDR_WIDTH-1:0] addr_t;

    addr_t waddr_q, raddr_q;
    logic [COUNT_WIDTH-1:0] count_q, count_next;
    logic [SAMPLE_WIDTH-1:0] mem [RX_FIFO_DEPTH];
    logic active, pop;

    function automatic addr_t next_addr(input addr_t addr);
        return (addr == addr_t'(RX_FIFO_DEPTH - 1)) ? '0 : addr + 1'b1;
    endfunction

    assign active         = rst_n && !ch_soft_reset;
    assign fifo_level     = 7'(count_q);
    assign fifo_empty     = (count_q == '0);
    assign fifo_full      = (count_q == COUNT_WIDTH'(RX_FIFO_DEPTH));
    assign fifo_full_next = (count_next == COUNT_WIDTH'(RX_FIFO_DEPTH));

    assign fifo_valid   = active && !fifo_empty;
    assign fifo_data    = mem[raddr_q];
    assign pop          = fifo_valid && fifo_pop;
    assign sample_ready = active && (!fifo_full || pop);
    assign word_commit  = sample_valid && sample_ready;

    always_comb begin
        count_next = '0;
        if (active) begin
            case ({word_commit, pop})
                2'b10:  count_next = count_q + 1'b1;
                2'b01:  count_next = count_q - 1'b1;
                default: count_next = count_q;
            endcase
        end
    end

    // При совпадении адресов арбитр захватывает прежнюю голову на фронте,
    // а новое слово записывается в ту же ячейку после фронта.
    always_ff @(posedge clk) begin
        if (word_commit) begin
            mem[waddr_q] <= sample_data;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            waddr_q <= '0;
            raddr_q <= '0;
            count_q <= '0;
        end
        else begin
            count_q <= count_next;
            if (ch_soft_reset) begin
                waddr_q <= '0;
                raddr_q <= '0;
            end
            else begin
                if (word_commit) waddr_q <= next_addr(waddr_q);
                if (pop)         raddr_q <= next_addr(raddr_q);
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (SAMPLE_WIDTH > 0)
            else $error("tdl_rx_fifo requires SAMPLE_WIDTH > 0");
        assert ((RX_FIFO_DEPTH >= 8) && (RX_FIFO_DEPTH <= 64))
            else $error("tdl_rx_fifo requires 8 <= RX_FIFO_DEPTH <= 64");
    end
`endif
endmodule
`endif
