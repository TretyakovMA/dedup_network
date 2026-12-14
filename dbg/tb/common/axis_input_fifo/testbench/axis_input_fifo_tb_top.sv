module axis_input_fifo_test #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 16
) (
    input  logic clk,
    output bit done
);
    timeunit 1ns;
    timeprecision 1ps;

    typedef logic [WIDTH-1:0] data_t;

    logic rst_n = 0, clear = 0;
    logic tvalid = 0, tready, r_en = 0, empty, full;
    data_t tdata = '0, r_data;

    data_t expected_words[$];
    data_t next_data = data_t'(32'h1357_9bdf);
    bit stalled;
    data_t stalled_data;

    int accepted_words, popped_words, reset_words, cleared_words;
    int empty_push_pop = 0, full_push_pop = 0, interior_push_pop = 0;
    int stall_cycles = 0, longest_stall = 0, current_stall = 0, resumed_writes = 0;

    axis_input_fifo #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH)
    ) dut (
        .clk   (clk),
        .rst_n (rst_n),
        .clear (clear),
        .tdata (tdata),
        .tvalid(tvalid),
        .tready(tready),
        .r_en  (r_en),
        .r_data(r_data),
        .empty (empty),
        .full  (full)
    );

    task automatic check_outputs(input string phase);
        bit expected_empty, expected_full, expected_ready;
        expected_empty = expected_words.size() == 0;
        expected_full  = expected_words.size() == DEPTH;
        expected_ready = !expected_full && !clear;

        if ({empty, full, tready} !== {expected_empty, expected_full, expected_ready})
            $fatal(1, "%m %s at %t: count=%0d clear=%b empty/full/tready=%b%b%b expected=%b%b%b",
                   phase, $time, expected_words.size(), clear, empty, full, tready,
                   expected_empty, expected_full, expected_ready);

        if (!expected_empty && r_data !== expected_words[0])
            $fatal(1, "%m %s at %t: FWFT head=%h expected=%h",
                   phase, $time, r_data, expected_words[0]);

        // Check the handshake even when clear would mask an erroneous write request.
        if (dut.fifo_inst.w_en !== (tvalid && !clear) ||
            dut.fifo_inst.push !== (rst_n && tvalid && tready) ||
            dut.fifo_inst.pop !== (rst_n && !clear && r_en && !expected_empty))
            $fatal(1, "%m %s at %t: w_en=%b push=%b pop=%b rst_n=%b clear=%b",
                   phase, $time, dut.fifo_inst.w_en, dut.fifo_inst.push, dut.fifo_inst.pop, rst_n, clear);
    endtask

    task automatic reset_fifo();
        @(negedge clk);
        rst_n  = 0;
        clear  = 0;
        tvalid = 1;
        tdata  = '1;
        r_en   = 1;

        reset_words += expected_words.size();
        expected_words.delete();
        stalled = 0;
        current_stall = 0;
        #1ns;
        check_outputs("asynchronous reset");
        repeat (2) @(posedge clk);
        #1ns;
        check_outputs("reset held");
        @(negedge clk);
        tvalid = 0;
        r_en = 0;
        rst_n = 1;
    endtask

    task automatic step(input bit offer_word, input bit request_pop, input bit flush = 0);
        bit push, pop;

        @(negedge clk);
        if (!stalled) begin
            tvalid = offer_word;
            if (offer_word) begin
                tdata = next_data;
                next_data += data_t'(32'h9e37_79b9);
            end
        end
        r_en = request_pop;
        clear = flush;

        @(posedge clk);
        check_outputs("before edge");
        if (stalled && (tvalid !== 1'b1 || tdata !== stalled_data))
            $fatal(1, "DEPTH=%0d at %t: source changed tvalid/tdata during stall", DEPTH, $time);

        push = !flush && tvalid && expected_words.size() < DEPTH;
        pop  = !flush && request_pop && expected_words.size() > 0;
        if (flush) begin
            cleared_words += expected_words.size();
            expected_words.delete();
        end else if (tvalid && r_en) begin
            if (empty)
                empty_push_pop++;
            else if (full)
                full_push_pop++;
            else
                interior_push_pop++;
        end

        if (pop) begin
            void'(expected_words.pop_front());
            popped_words++;
        end
        if (push) begin
            expected_words.push_back(tdata);
            accepted_words++;
            if (stalled)
                resumed_writes++;
        end

        stalled = tvalid && !tready;
        if (stalled) begin
            stalled_data = tdata;
            stall_cycles++;
            current_stall++;
            if (current_stall > longest_stall)
                longest_stall = current_stall;
        end else begin
            current_stall = 0;
        end

        #1ns;
        check_outputs("after edge");
    endtask

    task automatic drain();
        while (expected_words.size() != 0 || stalled)
            step(0, 1);
        step(0, 1);
    endtask

    initial begin
        reset_fifo();
        step(0, 1);
        step(1, 1); // Empty accepts the write and exposes its head after the edge.
        step(0, 1);

        repeat (DEPTH) step(1, 0);
        repeat (5) step(1, 0);
        step(1, 1); // Full accepts only the pop. Keep the same input pending.
        step(0, 1); // The pending word is now accepted with another pop.
        repeat (3 * DEPTH) step(1, 1); // Wrap both pointers with concurrent push/pop.
        drain();

        // TX stops both interfaces before clearing the remaining words.
        repeat (DEPTH - 1) step(1, 0);
        repeat (3) step(0, 0);
        step(0, 0, 1);
        step(0, 1);

        // Stress the adapter separately with an offer held across clear.
        step(1, 1, 1); // Empty
        step(0, 0, 1); // Clear held
        step(0, 1);    // Accept the pending word once
        step(1, 1);    // Move both pointers before clearing a partial queue
        step(1, 1, 1);
        drain();
        repeat (DEPTH) step(1, 0);
        step(1, 0);    // Backpressure before clear
        step(1, 1, 1); // Full
        drain();
        if (cleared_words != 2 * DEPTH)
            $fatal(1, "%m discarded %0d words on clear, expected %0d", cleared_words, 2 * DEPTH);

        repeat (DEPTH) step(1, 0);
        step(1, 0);
        reset_fifo(); // Discard a full FIFO and the source's unaccepted word.
        step(0, 1);
        step(1, 0);
        step(0, 1);

        repeat (1000)
            step($urandom_range(3) != 0, $urandom_range(1), $urandom_range(99) == 0);
        drain();

        if (empty_push_pop == 0 || full_push_pop == 0 || interior_push_pop == 0 ||
            longest_stall < 5 || resumed_writes == 0 || reset_words != DEPTH)
            $fatal(1, "DEPTH=%0d: missing boundary, backpressure or reset coverage", DEPTH);
        if (accepted_words != popped_words + reset_words + cleared_words)
            $fatal(1, "%m accepted=%0d popped=%0d reset=%0d clear=%0d",
                   accepted_words, popped_words, reset_words, cleared_words);

        $display("PASS WIDTH=%0d DEPTH=%0d: accepted=%0d popped=%0d reset=%0d clear=%0d stalled=%0d",
                 WIDTH, DEPTH, accepted_words, popped_words, reset_words, cleared_words, stall_cycles);
        done = 1;
    end
endmodule

module axis_input_fifo_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    bit clk;
    always #10ns clk = ~clk;
    wire [64:8] tx_done;
    wire [6:0] other_done;
    bit test_passed = 0;

    for (genvar d = 8; d <= 64; d++) begin : gen_tx
        axis_input_fifo_test #(.WIDTH(13), .DEPTH(d)) tx (.clk, .done(tx_done[d]));
    end

    axis_input_fifo_test #(.DEPTH(8))  test_8  (.clk, .done(other_done[0]));
    axis_input_fifo_test               test_16 (.clk, .done(other_done[1]));
    axis_input_fifo_test #(.DEPTH(32)) test_32 (.clk, .done(other_done[2]));
    axis_input_fifo_test #(.DEPTH(64)) test_64 (.clk, .done(other_done[3]));
    axis_input_fifo_test #(.WIDTH(1), .DEPTH(2))  test_min   (.clk, .done(other_done[4]));
    axis_input_fifo_test #(.DEPTH(3))             test_odd   (.clk, .done(other_done[5]));
    axis_input_fifo_test #(.WIDTH(8), .DEPTH(65)) test_large (.clk, .done(other_done[6]));

    initial begin
        wait (&tx_done && &other_done);
        test_passed = 1;
        $display("PASS axis_input_fifo: WIDTH=13 DEPTH=8..64, WIDTH=32 DEPTH=3/8/16/32/64, 1x2 and 8x65");
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1, "axis_input_fifo timeout: tx_done=%h other_done=%b", tx_done, other_done);
    end
endmodule
