module tdl_tx_frame_buffer_test #(
    parameter int DICT_SIZE = 256
) (
    output bit done
);
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    localparam time CLK_PERIOD = 20ns;
    localparam logic [7:0] LAST_KEY = 8'(DICT_SIZE - 1);

    // Дескриптор {тип, ключ, измерение} сравнивается как единое слово.
    typedef struct packed {
        frame_t      kind;
        logic [7:0]  key;
        logic [12:0] sample;
    } descriptor_t;

    localparam frame_t FRAME_KINDS[4] = '{FRAME_RAW, FRAME_KEY, FRAME_SYNC, FRAME_REFRESH_SYNC};
    localparam descriptor_t EMPTY_DESC = '{FRAME_RAW, 8'h00, 13'h0000};

    localparam descriptor_t SYNC_DESC = '{FRAME_SYNC, 8'h00, 13'h10c8};
    localparam descriptor_t KEY_DESC  = '{FRAME_KEY, 8'h00, 13'h0000};
    localparam descriptor_t REF_DESC  = '{FRAME_REFRESH_SYNC, 8'h00, 13'h10c8};
    localparam descriptor_t LAST_DESC = '{FRAME_REFRESH_SYNC, LAST_KEY, 13'h1fff};

    bit clk, rst_n;
    bit soft_req, force_req, sdr_clk, sink_ready;
    bit local_clear, local_cancel;
    logic drain_en, cancel_tx, datapath_clear, reset_done;
    logic s_desc_valid, s_desc_ready, m_desc_valid;
    descriptor_t src, dst;
    descriptor_t expected_queue[$];
    int pushes, pops, discarded, replacements;
    bit pushed, popped;

    // Локальные воздействия проверяют входы по отдельности. В сценариях
    // FORCE готовность сериализатора снимается по cancel_tx на фронте команды.
    wire clear = local_clear || datapath_clear;
    wire cancel = local_cancel || cancel_tx;
    wire m_desc_ready = sink_ready && !cancel_tx;
    always #(CLK_PERIOD / 2) clk = !clk;

    tdl_tx_reset_ctrl reset_ctrl (
        .clk(clk), .rst_n(rst_n), .soft_req(soft_req), .force_req(force_req),
        .controller_busy(1'b0), .policy_busy(1'b0), .sdr_desc_valid(m_desc_valid),
        .serializer_busy(sdr_clk), .sdr_clk(sdr_clk), .i2c_busy(1'b0), .mem_init_done(1'b1),
        .block_new(), .drain_en(drain_en), .force_accept(), .cancel_tx(cancel_tx),
        .datapath_clear(datapath_clear), .reset_done(reset_done)
    );

    tdl_tx_frame_buffer #(.DICT_SIZE(DICT_SIZE)) dut (
        .clk(clk), .rst_n(rst_n), .cancel_tx(cancel), .clear(clear),
        .s_desc_valid(s_desc_valid), .s_desc_ready(s_desc_ready),
        .s_desc_type(src.kind), .s_desc_key(src.key), .s_desc_data(src.sample),
        .m_desc_valid(m_desc_valid), .m_desc_ready(m_desc_ready),
        .m_desc_type(dst.kind), .m_desc_key(dst.key), .m_desc_data(dst.sample)
    );

    task automatic check_outputs();
        bit full;
        full = expected_queue.size() == 1;
        if (m_desc_valid !== (rst_n && !clear && full) ||
            s_desc_ready !== (rst_n && !clear && !cancel && (!full || m_desc_ready)))
            $fatal(1, "N=%0d t=%t full=%b cancel=%b clear=%b ready/valid=%b/%b",
                   DICT_SIZE, $time, full, cancel, clear, s_desc_ready, m_desc_valid);
        if (full) begin
            descriptor_t expected;
            expected = expected_queue[0];
            if (dst !== expected)
                $fatal(1, "N=%0d descriptor %h expected %h", DICT_SIZE, dst, expected);
        end
        if (expected_queue.size() > 1 || pushes - pops - discarded != expected_queue.size())
            $fatal(1, "N=%0d descriptor accounting mismatch", DICT_SIZE);
    endtask

    task automatic discard_pending();
        discarded += expected_queue.size();
        expected_queue.delete();
    endtask

    task automatic reset_buffer();
        @(negedge clk);
        rst_n = 0;
        {soft_req, force_req, local_clear, local_cancel, sdr_clk} = '0;
        s_desc_valid = 1;
        src = LAST_DESC;
        sink_ready = 1;
        discard_pending();
        #1ns;
        check_outputs();
        if (dst !== EMPTY_DESC) $fatal(1, "Asynchronous reset did not clear payload");
        @(posedge clk);
        #1ns;
        check_outputs();
        s_desc_valid = 0;
        rst_n = 1;
        #1ns;
        check_outputs();
    endtask

    task automatic step(
        input bit valid,
        input descriptor_t offered,
        input bit ready,
        input bit clear_in = 0,
        input bit cancel_in = 0,
        input bit soft_cmd = 0,
        input bit force_cmd = 0,
        input bit high_phase = 0
    );
        bit clearing;
        @(negedge clk);
        s_desc_valid = valid;
        src = offered;
        sink_ready = ready;
        local_clear = clear_in;
        local_cancel = cancel_in;
        soft_req = soft_cmd;
        force_req = force_cmd;
        sdr_clk = high_phase;
        #1ns;
        check_outputs();

        @(posedge clk);
        clearing = clear;
        pushed = s_desc_valid && s_desc_ready;
        popped = m_desc_valid && m_desc_ready;
        if (force_cmd && (pushed || popped))
            $fatal(1, "Descriptor transferred on FORCE");
        if (clearing) begin
            discard_pending();
        end else begin
            // Сначала выдаётся старый дескриптор, затем сохраняется новый.
            if (popped) begin
                void'(expected_queue.pop_front());
                pops++;
            end
            if (pushed) begin
                expected_queue.push_back(offered);
                pushes++;
            end
            if (pushed && popped) replacements++;
        end
        #1ns;
        check_outputs();
        if (clearing && dst !== EMPTY_DESC) $fatal(1, "Synchronous clear did not restore empty descriptor");
    endtask

    task automatic test_handshakes();
        // Каждая комбинация занятости, valid, ready, cancel_tx и clear.
        for (int v = 0; v < 32; v++) begin
            step(0, '0, 0, .clear_in(1));
            if (v[4]) step(1, LAST_DESC, 0);
            step(v[3], SYNC_DESC, v[2], v[1], v[0]);
        end
        step(0, '0, 0, .clear_in(1));
        step(1, '{FRAME_RAW, 8'hff, 13'h1fff}, 1);
        if (!pushed || popped) $fatal(1, "Unexpected fall-through");
        repeat (8) step(1, LAST_DESC, 0);
        step(1, LAST_DESC, 1);
        if (!pushed || !popped || dst !== LAST_DESC) $fatal(1, "Replacement failed");
        reset_buffer();
    endtask

    task automatic test_drain();
        int start_pushes, start_pops;
        start_pushes = pushes;
        start_pops = pops;
        // Пример P=8. В очереди остаётся седьмой KEY, REFRESH_SYNC ждёт.
        step(1, SYNC_DESC, 0);
        step(0, '0, 1);
        step(1, KEY_DESC, 0);
        repeat (6) step(1, KEY_DESC, 1);
        repeat (4) step(1, REF_DESC, 0);
        step(1, REF_DESC, 1, .soft_cmd(1));
        if (!drain_en || !pushed || !popped || dst !== REF_DESC)
            $fatal(1, "DRAIN blocked the final replacement");
        step(0, '0, 1);
        if (pushes - start_pushes != 9 || pops - start_pops != 9)
            $fatal(1, "Lost descriptor in the P=8 sequence");
        step(0, '0, 0);
        if (!datapath_clear) $fatal(1, "DRAIN did not finish after the final pop");
        step(0, '0, 0);
        if (!reset_done) $fatal(1, "Missing WAIT_INIT completion");
        step(0, '0, 0);
    endtask

    task automatic test_force();
        // Готовый SYNC не должен вызвать commit даже при свободном буфере.
        step(1, SYNC_DESC, 1, .force_cmd(1));
        if (!datapath_clear) $fatal(1, "Expected RESET after FORCE at low SDR");
        step(0, '0, 0);
        step(0, '0, 0);

        step(1, KEY_DESC, 0);
        step(1, REF_DESC, 0, .soft_cmd(1), .high_phase(1));
        step(1, REF_DESC, 1, .force_cmd(1), .high_phase(1));
        repeat (4) begin
            step(0, '0, 1, .high_phase(1));
            if (!m_desc_valid || dst !== KEY_DESC || s_desc_ready)
                $fatal(1, "FORCE lost the buffered KEY before SDR fell");
        end
        // Спад формируется после фронта clk. На следующем фронте принимается clear.
        sdr_clk = 0;
        #1ns;
        check_outputs();
        if (datapath_clear !== 1 || m_desc_valid || s_desc_ready)
            $fatal(1, "Incorrect handshake during datapath_clear");
        step(0, '0, 1);
        if (!reset_done) $fatal(1, "FORCE did not reach WAIT_INIT");
        step(0, '0, 1);
        if (m_desc_valid || !s_desc_ready || dst !== EMPTY_DESC)
            $fatal(1, "Buffer did not recover after FORCE");
    endtask

    task automatic random_traffic(input int descriptor_count);
        descriptor_t offer;
        bit pending;
        int sent;
        while (sent < descriptor_count) begin
            if (!pending && $urandom_range(3) != 0) begin
                offer = '{FRAME_KINDS[$urandom_range(3)],
                          8'($urandom_range(DICT_SIZE-1)), 13'($urandom)};
                pending = 1;
            end
            step(pending, offer, 1'($urandom));
            if (pushed) begin
                sent++;
                pending = 0;
            end
        end
        step(0, '0, 1);
        step(0, '0, 1);
    endtask

    initial begin
        if (dut.SAMPLE_WIDTH != 13 || dut.KEY_WIDTH != 8)
            $fatal(1, "Incorrect descriptor field widths");
        reset_buffer();
        test_handshakes();
        test_drain();
        test_force();
        random_traffic(1000);
        if (expected_queue.size() || pushes != pops + discarded)
            $fatal(1, "N=%0d reference queue did not drain", DICT_SIZE);
        $display("PASS DICT_SIZE=%0d pushes=%0d pops=%0d discarded=%0d replacements=%0d",
                 DICT_SIZE, pushes, pops, discarded, replacements);
        done = 1;
    end
endmodule

module tdl_tx_frame_buffer_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    wire [2:0] done;
    bit test_passed;
    tdl_tx_frame_buffer_test #(.DICT_SIZE(2))   test_min   (.done(done[0]));
    tdl_tx_frame_buffer_test #(.DICT_SIZE(5))   test_small (.done(done[1]));
    tdl_tx_frame_buffer_test #(.DICT_SIZE(256)) test_max   (.done(done[2]));

    initial begin
        wait (&done);
        test_passed = 1;
        $display("All frame buffer tests passed.");
        $finish;
    end

    initial begin
        #200us;
        $fatal(1, "Frame buffer timeout, done=%b", done);
    end
endmodule
