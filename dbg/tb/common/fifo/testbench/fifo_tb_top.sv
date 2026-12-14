module fifo_test #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 16
) (
    input  logic clk,
    output bit   done
);
    timeunit 1ns;
    timeprecision 1ps;

    typedef logic [WIDTH-1:0] data_t;
    logic rst_n = 0, clear = 0, w_en = 0, r_en = 0;
    logic full, empty;
    data_t w_data = '0, r_data;

    fifo #(.WIDTH(WIDTH), .DEPTH(DEPTH)) dut (
        .clk, .rst_n, .clear, .w_en, .w_data, .r_en, .r_data, .full, .empty
    );

    data_t expected[$];
    data_t saved_mem[DEPTH];
    int writes, reads;
    int accepted, consumed, discarded;

    task automatic check_state();
        if (empty !== (expected.size() == 0) || full !== (expected.size() == DEPTH) ||
            dut.count !== expected.size())
            $fatal(1, "%m at %t size=%0d count=%0d empty=%b full=%b",
                   $time, expected.size(), dut.count, empty, full);
        if (dut.waddr !== writes % DEPTH || dut.raddr !== reads % DEPTH)
            $fatal(1, "%m at %t addr w/r=%0d/%0d expected %0d/%0d",
                   $time, dut.waddr, dut.raddr, writes % DEPTH, reads % DEPTH);
        if (expected.size() != 0 && r_data !== expected[0])
            $fatal(1, "%m at %t FWFT head=%h expected=%h", $time, r_data, expected[0]);
    endtask

    task automatic discard_words();
        discarded += expected.size();
        expected.delete();
        writes = 0;
        reads = 0;
    endtask

    task automatic check_memory();
        foreach (saved_mem[i])
            if (dut.mem[i] !== saved_mem[i])
                $fatal(1, "%m at %t reset changed mem[%0d]", $time, i);
    endtask

    task automatic reset_fifo();
        @(negedge clk);
        saved_mem = dut.mem;
        rst_n = 0;
        clear = 0;
        w_en = 1;
        r_en = 1;
        w_data = ~saved_mem[0];
        discard_words();
        #1ns;
        check_state(); // аппаратный сброс действует до фронта clk
        check_memory();
        repeat (2) @(posedge clk);
        #1ns;
        check_state();
        check_memory();
        rst_n = 1;
    endtask

    task automatic cycle(input bit wr, input bit rd, input bit flush = 0);
        bit push, pop;
        @(negedge clk);
        w_en = wr;
        r_en = rd;
        clear = flush;
        w_data = data_t'($urandom);
        if (flush) begin
            saved_mem = dut.mem;
            w_data = ~saved_mem[writes % DEPTH];
        end
        @(posedge clk);
        // Потребитель видит прежнее головное слово вплоть до фронта, в том числе при clear.
        check_state();
        push = !flush && wr && (expected.size() < DEPTH);
        pop  = !flush && rd && (expected.size() > 0);
        if (flush) begin
            discard_words();
        end else begin
            if (pop) begin
                void'(expected.pop_front());
                reads++;
                consumed++;
            end
            if (push) begin
                expected.push_back(w_data);
                writes++;
                accepted++;
            end
        end
        #1ns;
        check_state();
        if (flush) check_memory();
    endtask

    initial begin
        reset_fifo();
        cycle(0, 1); // пусто, чтение заблокировано
        cycle(1, 1); // пусто, только запись
        cycle(0, 0);
        repeat (DEPTH - 1) cycle(1, 0);
        repeat (3) cycle(1, 0); // полная очередь не перезаписывается
        cycle(1, 1); // полно, только чтение
        repeat (3 * DEPTH) cycle(1, 1); // оба адреса проходят границу несколько раз
        repeat (DEPTH) cycle(0, 1);

        cycle(1, 1, 1); // очистка пустой очереди
        cycle(1, 0);
        cycle(1, 1);
        cycle(1, 1, 1); // частично заполнена, оба адреса смещены
        cycle(1, 0, 1); // удержание clear
        repeat (DEPTH) cycle(1, 0);
        cycle(1, 1, 1); // полная очередь
        cycle(1, 0);
        cycle(0, 1);
        repeat (DEPTH) cycle(1, 0);
        reset_fifo();

        repeat (1500)
            cycle($urandom_range(1), $urandom_range(1), $urandom_range(99) == 0);
        while (expected.size() != 0) cycle(0, 1);
        cycle(0, 0);
        if (accepted != consumed + discarded)
            $fatal(1, "%m writes=%0d reads=%0d discarded=%0d", accepted, consumed, discarded);
        done = 1;
    end
endmodule

module fifo_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    bit clk;
    always #5ns clk = ~clk;
    wire [64:8] tx_done;
    wire [3:0] other_done;
    bit test_passed;

    for (genvar d = 8; d <= 64; d++) begin : gen_tx
        fifo_test #(.WIDTH(13), .DEPTH(d)) tx (.clk, .done(tx_done[d]));
    end

    fifo_test #(.WIDTH(1), .DEPTH(2))  test_min      (.clk, .done(other_done[0]));
    fifo_test #(.WIDTH(32), .DEPTH(3)) test_odd      (.clk, .done(other_done[1]));
    fifo_test #(.WIDTH(8), .DEPTH(65)) test_large    (.clk, .done(other_done[2]));
    fifo_test                          test_defaults (.clk, .done(other_done[3]));

    initial begin
        wait (&tx_done && &other_done);
        test_passed = 1;
        $display("PASS fifo: WIDTH=13 DEPTH=8..64, plus 1x2, 32x3, 8x65 and 32x16");
        $finish;
    end

    initial begin
        #100us;
        $fatal(1, "FIFO timeout: tx_done=%h other_done=%b", tx_done, other_done);
    end
endmodule
