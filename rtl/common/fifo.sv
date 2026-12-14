`ifndef FIFO
`define FIFO
// Синхронная очередь с комбинационным чтением головного слова (FWFT).
module fifo #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 16
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             clear,
    input  logic             w_en,
    input  logic [WIDTH-1:0] w_data,
    input  logic             r_en,
    output logic [WIDTH-1:0] r_data,
    output logic             full,
    output logic             empty
);
    localparam int ADDR_WIDTH  = $clog2(DEPTH);
    localparam int COUNT_WIDTH = $clog2(DEPTH + 1);

    typedef logic [ADDR_WIDTH-1:0] addr_t;
    addr_t waddr, raddr;
    logic [COUNT_WIDTH-1:0] count;
    logic [WIDTH-1:0] mem [DEPTH];
    logic push, pop;

    function automatic addr_t next_addr(input addr_t addr);
        return (addr == addr_t'(DEPTH - 1)) ? '0 : addr + 1'b1;
    endfunction

    assign empty  = (count == '0);
    assign full   = (count == COUNT_WIDTH'(DEPTH));
    assign r_data = mem[raddr];

    // Состояние до фронта определяет обе операции. При full разрешено только чтение.
    assign push = rst_n && !clear && w_en && !full;
    assign pop  = rst_n && !clear && r_en && !empty;

    // Очистка инвалидирует слова через count, не затрагивая память.
    always_ff @(posedge clk) begin
        if (push) mem[waddr] <= w_data;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            waddr <= '0;
            raddr <= '0;
            count <= '0;
        end else if (clear) begin
            waddr <= '0;
            raddr <= '0;
            count <= '0;
        end else begin
            if (push) waddr <= next_addr(waddr);
            if (pop)  raddr <= next_addr(raddr);
            case ({push, pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert (WIDTH > 0)
            else $error("fifo requires WIDTH > 0");
        assert (DEPTH >= 2)
            else $error("fifo requires DEPTH >= 2");
    end
`endif
endmodule
`endif
