module tdl_tx_sensor_axis_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    localparam time CLK_PERIOD = 20ns;
    localparam logic [31:0] WORD_SLOT_0 = 32'h0000_00c8;
    localparam logic [31:0] WORD_SLOT_1 = 32'h0000_08c8;
    localparam logic [31:0] WORD_SLOT_2 = 32'h0000_17ff;
    localparam logic [31:0] WORD_SLOT_3 = 32'h0000_1e48;

    logic clk = 1'b0, rst_n = 1'b0;
    logic sample_valid, sample_ready;
    logic [1:0] sample_slot;
    logic [15:0] sample_raw;
    logic [31:0] m_axis_tdata;
    logic m_axis_tvalid, m_axis_tready, m_axis_tlast;
    logic fifo_pop, fifo_full, fifo_empty;
    logic [31:0] fifo_head;
    int captured_samples, fifo_writes, fifo_reads;
    bit test_passed = 1'b0;

    always #(CLK_PERIOD / 2) clk = ~clk;

    tdl_tx_sensor_axis dut (.*);

    axis_input_fifo #(
        .WIDTH (32),
        .DEPTH (2)
    ) input_fifo (
        .clk    (clk),
        .rst_n  (rst_n),
        .tdata  (m_axis_tdata),
        .tvalid (m_axis_tvalid),
        .tready (m_axis_tready),
        .r_en   (fifo_pop),
        .r_data (fifo_head),
        .empty  (fifo_empty),
        .full   (fifo_full)
    );

    task automatic check(input logic condition, input string message);
        if (condition !== 1'b1)
            $fatal(1, "%0t: %s", $time, message);
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            captured_samples <= 0;
            fifo_writes      <= 0;
            fifo_reads       <= 0;
        end else begin
            check(!m_axis_tlast, "telemetry stream asserted TLAST");
            check(sample_ready == !m_axis_tvalid, "sample_ready does not reflect register occupancy");
            if (sample_valid && sample_ready)
                captured_samples <= captured_samples + 1;
            if (m_axis_tvalid && m_axis_tready)
                fifo_writes <= fifo_writes + 1;
            if (fifo_pop && !fifo_empty)
                fifo_reads <= fifo_reads + 1;
        end
    end

    task automatic tick();
        @(posedge clk);
        #1ns;
    endtask

    task automatic reset_dut();
        @(negedge clk);
        rst_n = 1'b0;
        {sample_valid, sample_slot, sample_raw, fifo_pop} = '0;
        #1ns;
        check(!sample_ready && !m_axis_tvalid && !m_axis_tlast && m_axis_tdata == 0 && fifo_empty,
              "asynchronous reset left a sample or FIFO word active");
        tick();
        @(negedge clk);
        rst_n = 1'b1;
        #1ns;
        check(sample_ready && m_axis_tready && !m_axis_tvalid, "path was not ready after reset");
    endtask

    task automatic drive_sample(input logic [1:0] slot, input logic [15:0] raw);
        @(negedge clk);
        sample_valid = 1'b1;
        sample_slot = slot;
        sample_raw = raw;
    endtask

    task automatic expect_word(input logic [31:0] expected);
        check(m_axis_tvalid && !sample_ready && m_axis_tdata == expected,
              $sformatf("expected output word %08h, got %08h (valid=%b)",
                        expected, m_axis_tdata, m_axis_tvalid));
    endtask

    task automatic submit_sample(input logic [1:0] slot, input logic [15:0] raw,
                                 input logic [31:0] expected);
        drive_sample(slot, raw);
        @(posedge clk);
        check(sample_ready && !m_axis_tvalid, "sample was not accepted into a free register");
        #1ns;
        expect_word(expected);
        @(negedge clk);
        sample_valid = 1'b0;
    endtask

    task automatic expect_head(input logic [31:0] expected);
        check(!fifo_empty && fifo_head == expected,
              $sformatf("expected FIFO head %08h, got %08h (empty=%b)", expected, fifo_head, fifo_empty));
    endtask

    task automatic pop_word(input logic [31:0] expected);
        @(negedge clk);
        fifo_pop = 1'b1;
        @(posedge clk);
        expect_head(expected);
        @(negedge clk);
        fifo_pop = 1'b0;
    endtask

    task automatic test_vector(input logic [1:0] slot, input logic [15:0] raw,
                               input logic [31:0] expected);
        int prior_writes;
        prior_writes = fifo_writes;
        submit_sample(slot, raw, expected);
        check(m_axis_tready && fifo_empty && fifo_writes == prior_writes,
              "registered sample bypassed the output register");
        tick();
        check(fifo_writes == prior_writes + 1 && sample_ready && !m_axis_tvalid,
              "registered word did not transfer on the next ready edge");
        pop_word(expected);
        check(fifo_empty, "one sample produced multiple FIFO entries");
    endtask

    task automatic fill_fifo();
        submit_sample(2'd0, 16'h1900, WORD_SLOT_0);
        submit_sample(2'd1, 16'h191f, WORD_SLOT_1);
        tick();
        check(fifo_full && !m_axis_tready && sample_ready && fifo_writes == 2,
              "FIFO did not fill with the first two samples");
    endtask

    task automatic test_full_fifo();
        reset_dut();
        fill_fifo();

        submit_sample(2'd2, 16'hffe0, WORD_SLOT_2);
        check(!m_axis_tready && captured_samples == 3 && fifo_writes == 2,
              "full FIFO prevented capture in the free output register");
        drive_sample(2'd3, 16'hc91f);
        repeat (5) begin
            tick();
            expect_word(WORD_SLOT_2);
            check(fifo_full && captured_samples == 3 && fifo_writes == 2,
                  "full FIFO let a waiting sample overwrite the register");
        end

        @(negedge clk);
        fifo_pop = 1'b1;
        @(posedge clk);
        expect_head(WORD_SLOT_0);
        check(!m_axis_tready && !sample_ready, "full FIFO accepted a write on the first pop");
        #1ns;
        expect_word(WORD_SLOT_2);
        check(m_axis_tready && fifo_writes == 2, "pop did not free FIFO space for the next edge");

        @(negedge clk);
        fifo_pop = 1'b0;
        @(posedge clk);
        expect_word(WORD_SLOT_2);
        check(m_axis_tready && sample_valid, "pending word or following sample disappeared");
        #1ns;
        check(captured_samples == 3 && fifo_writes == 3 && sample_ready && !m_axis_tvalid,
              "register was refilled on the same edge as the FIFO write");

        tick();
        expect_word(WORD_SLOT_3);
        check(captured_samples == 4 && fifo_writes == 3 && fifo_full,
              "waiting sample did not enter the register on the next edge");
        @(negedge clk);
        sample_valid = 1'b0;
        pop_word(WORD_SLOT_1);
        pop_word(WORD_SLOT_2);
        pop_word(WORD_SLOT_3);
        repeat (3) tick();
        check(fifo_empty && sample_ready && captured_samples == 4 && fifo_writes == 4 && fifo_reads == 4,
              "samples were lost, duplicated, or delivered out of order");
        $display("PASS full FIFO, stable word under backpressure and ordered delivery");
    endtask

    task automatic test_reset_with_pending_word();
        reset_dut();
        fill_fifo();
        submit_sample(2'd2, 16'hffe0, WORD_SLOT_2);
        reset_dut();
        repeat (3) tick();
        check(fifo_empty && !m_axis_tvalid && captured_samples == 0 && fifo_writes == 0,
              "a word pending before reset was transferred after reset");
        test_vector(2'd3, 16'h7d00, 32'h0000_1be8);
        $display("PASS reset during backpressure and restart with a fresh sample");
    endtask

    initial begin
        reset_dut();
        test_vector(2'd0, 16'h0000, 32'h0000_0000);
        test_vector(2'd0, 16'h1900, WORD_SLOT_0);
        test_vector(2'd1, 16'h191f, WORD_SLOT_1);
        test_vector(2'd2, 16'hffe0, WORD_SLOT_2);
        test_vector(2'd3, 16'hc91f, WORD_SLOT_3);
        $display("PASS format for all slots, signed temperatures and ignored low bits");

        test_full_fifo();
        test_reset_with_pending_word();
        test_passed = 1'b1;
        $display("PASS: tdl_tx_sensor_axis");
        $finish;
    end

    initial begin
        #100us;
        $fatal(1, "tdl_tx_sensor_axis testbench timed out");
    end
endmodule
