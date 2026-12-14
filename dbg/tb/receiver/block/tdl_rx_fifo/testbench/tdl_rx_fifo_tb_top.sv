module tdl_rx_fifo_test #(
    parameter int DEPTH = 16,
    parameter int WIDTH = 13
) (
    input  logic clk,
    output bit   done
);
    timeunit 1ns;
    timeprecision 1ps;

    typedef logic [WIDTH-1:0] sample_t;
    logic rst_n = 1'b1;
    logic ch_soft_reset = 1'b0;
    logic sample_valid = 1'b0;
    sample_t sample_data = '0;
    logic sample_ready;
    logic word_commit;
    logic fifo_valid;
    sample_t fifo_data;
    logic fifo_pop = 1'b0;
    logic [6:0] fifo_level;
    logic fifo_empty;
    logic fifo_full;
    logic fifo_full_next;

    sample_t expected[$];

    tdl_rx_fifo #(.RX_FIFO_DEPTH(DEPTH), .SAMPLE_WIDTH(WIDTH)) dut (
        .clk, .rst_n, .ch_soft_reset,
        .sample_valid, .sample_data, .sample_ready, .word_commit,
        .fifo_valid, .fifo_data, .fifo_pop,
        .fifo_level, .fifo_empty, .fifo_full, .fifo_full_next
    );

    task automatic check_state(input bit active);
        int level;

        level = expected.size();
        if (fifo_level !== 7'(level) || fifo_empty !== (level == 0) ||
            fifo_full !== (level == DEPTH) || fifo_valid !== (active && level != 0))
            $fatal(1, "%m at %t: level=%0d empty=%b full=%b valid=%b, expected level=%0d active=%b",
                   $time, fifo_level, fifo_empty, fifo_full, fifo_valid, level, active);
        if (active && level != 0 && fifo_data !== expected[0])
            $fatal(1, "%m at %t: FIFO head=%h expected=%h", $time, fifo_data, expected[0]);
    endtask

    task automatic check_transfer(input bit ready, input bit commit, input bit full_next);
        if ({sample_ready, word_commit, fifo_full_next} !== {ready, commit, full_next})
            $fatal(1, "%m at %t: ready/commit/full_next=%b%b%b, expected %b%b%b",
                   $time, sample_ready, word_commit, fifo_full_next, ready, commit, full_next);
    endtask

    task automatic cycle(
        input bit wr,
        input bit rd,
        input bit flush = 1'b0,
        input sample_t data = sample_t'($urandom())
    );
        int old_level, new_level;
        bit ready, push, pop;

        @(negedge clk);
        sample_valid  = wr;
        fifo_pop      = rd;
        ch_soft_reset = flush;
        sample_data   = data;

        old_level = expected.size();
        pop       = !flush && rd && (old_level != 0);
        ready     = !flush && ((old_level < DEPTH) || pop);
        push      = wr && ready;
        new_level = flush ? 0 : old_level + int'(push) - int'(pop);

        @(posedge clk);
        // Арбитр считывает прежнюю голову, в том числе при замене слова в полном FIFO.
        check_state(!flush);
        check_transfer(ready, push, new_level == DEPTH);
        if (flush) begin
            expected.delete();
        end
        else begin
            if (pop)  void'(expected.pop_front());
            if (push) expected.push_back(data);
        end
        #1ns;
        check_state(!flush);
    endtask

    task automatic hard_reset;
        @(negedge clk);
        sample_valid  = 1'b1;
        fifo_pop      = 1'b1;
        ch_soft_reset = 1'b0;
        #1ns;
        rst_n = 1'b0;
        expected.delete();
        #1ns;
        check_state(1'b0);
        check_transfer(1'b0, 1'b0, 1'b0);
        @(posedge clk);
        #1ns;
        check_state(1'b0);
        check_transfer(1'b0, 1'b0, 1'b0);
        @(negedge clk);
        sample_valid = 1'b0;
        fifo_pop = 1'b0;
        rst_n = 1'b1;
    endtask

    initial begin
        hard_reset();
        cycle(0, 1); // Запрос к пустой очереди.
        cycle(1, 1); // Пустая очередь принимает слово без сквозной выдачи.
        cycle(1, 1); // Замена единственного слова.
        repeat (DEPTH - 1) cycle(1, 0);
        cycle(1, 0, 0, '1);
        cycle(1, 0, 0, '1);
        cycle(1, 1, 0, '1); // Ожидающее слово принимается на фронте извлечения.
        repeat (3 * DEPTH) cycle(1, 1);
        repeat (DEPTH) cycle(0, 1);

        cycle(1, 1, 1);
        cycle(1, 0);
        cycle(1, 1);
        cycle(1, 1, 1); // Очистка после смещения обоих указателей.
        cycle(1, 0, 1);
        repeat (DEPTH) cycle(1, 0);
        cycle(1, 1, 1); // Приоритет сброса над обменом на полном FIFO.
        repeat (DEPTH) cycle(1, 0);
        hard_reset();

        repeat (1200) begin
            cycle($urandom_range(1) != 0, $urandom_range(1) != 0, $urandom_range(63) == 0);
        end
        while (expected.size() != 0) cycle(0, 1);
        cycle(0, 0);
        done = 1'b1;
    end
endmodule

module tdl_rx_fifo_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    bit clk;
    always #10ns clk = ~clk;
    wire [64:8] done;
    wire legacy_done;

    for (genvar d = 8; d <= 64; d++) begin : gen_depth
        tdl_rx_fifo_test #(.DEPTH(d)) depth_test (.clk, .done(done[d]));
    end
    tdl_rx_fifo_test #(.DEPTH(16), .WIDTH(32)) legacy_test (.clk, .done(legacy_done));

    initial begin
        wait ((&done) && legacy_done);
        $display("All RX FIFO tests passed (RX_FIFO_DEPTH=8..64, plus legacy 32-bit words).");
        $finish;
    end

    initial begin
        #100us;
        $fatal(1, "RX FIFO test timed out: done=%h legacy_done=%b", done, legacy_done);
    end
endmodule
