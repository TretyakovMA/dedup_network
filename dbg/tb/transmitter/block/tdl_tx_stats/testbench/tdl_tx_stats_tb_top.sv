module tdl_tx_stats_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;

    localparam frame_t FRAME_KINDS[4] = '{FRAME_RAW, FRAME_KEY, FRAME_SYNC, FRAME_REFRESH_SYNC};
    localparam time CLK_PERIOD = 20ns;
    localparam logic [31:0] COUNT_MAX = 32'hffff_ffff;

    logic clk = 1'b0;
    logic rst_n = 1'b1;
    logic clr_counters_cmd, axis_accept, frame_done, bf_filtered_event, fifo_full;
    logic aging_done, spi_addr_err_event;
    frame_t frame_done_type;
    logic [31:0] cnt_total_words, cnt_key_frames, cnt_raw_frames, cnt_sync_frames;
    logic [31:0] cnt_refresh_frames, cnt_bf_filtered;
    logic fifo_full_event, aging_event, spi_addr_err;

    // Эталон хранит полные суммы и ограничивает их при сравнении с RTL.
    longint unsigned model_total, model_frames[1 << $bits(frame_t)], model_bf;
    bit previous_full;
    int checked_cycles = 0;
    bit test_passed = 1'b0;

    tdl_tx_stats dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .clr_counters_cmd  (clr_counters_cmd),
        .axis_accept       (axis_accept),
        .frame_done        (frame_done),
        .frame_done_type   (frame_done_type),
        .bf_filtered_event (bf_filtered_event),
        .fifo_full         (fifo_full),
        .aging_done        (aging_done),
        .spi_addr_err_event(spi_addr_err_event),
        .cnt_total_words   (cnt_total_words),
        .cnt_key_frames    (cnt_key_frames),
        .cnt_raw_frames    (cnt_raw_frames),
        .cnt_sync_frames   (cnt_sync_frames),
        .cnt_refresh_frames(cnt_refresh_frames),
        .cnt_bf_filtered   (cnt_bf_filtered),
        .fifo_full_event   (fifo_full_event),
        .aging_event       (aging_event),
        .spi_addr_err      (spi_addr_err)
    );

    always #(CLK_PERIOD / 2) clk = ~clk;

    function automatic logic [31:0] bounded_count(input longint unsigned value);
        return value > 64'(COUNT_MAX) ? COUNT_MAX : value[31:0];
    endfunction

    task automatic check_outputs(input string phase);
        logic [31:0] expected_total, expected_key, expected_raw, expected_sync, expected_refresh, expected_bf;
        bit expected_full, expected_aging, expected_spi_error;

        expected_total = bounded_count(model_total);
        // Проверяем числовые коды из спецификации независимо от enum в RTL.
        expected_raw     = bounded_count(model_frames[3'b010]);
        expected_key     = bounded_count(model_frames[3'b110]);
        expected_sync    = bounded_count(model_frames[3'b001]);
        expected_refresh = bounded_count(model_frames[3'b000]);
        expected_bf    = bounded_count(model_bf);
        if ({cnt_total_words, cnt_key_frames, cnt_raw_frames, cnt_sync_frames, cnt_refresh_frames, cnt_bf_filtered}
            !== {expected_total, expected_key, expected_raw, expected_sync, expected_refresh, expected_bf}) begin
            $fatal(1, "%s at %t: total/KEY/RAW/SYNC/REFRESH/BF=%h/%h/%h/%h/%h/%h expected=%h/%h/%h/%h/%h/%h",
                   phase, $time, cnt_total_words, cnt_key_frames, cnt_raw_frames,
                   cnt_sync_frames, cnt_refresh_frames, cnt_bf_filtered, expected_total, expected_key,
                   expected_raw, expected_sync, expected_refresh, expected_bf);
        end

        expected_full      = rst_n && fifo_full && !previous_full;
        expected_aging     = rst_n && aging_done;
        expected_spi_error = rst_n && spi_addr_err_event;
        if ({fifo_full_event, aging_event, spi_addr_err}
            !== {expected_full, expected_aging, expected_spi_error}) begin
            $fatal(1, "%s at %t: full/aging/SPI=%b/%b/%b expected=%b/%b/%b",
                   phase, $time, fifo_full_event, aging_event, spi_addr_err,
                   expected_full, expected_aging, expected_spi_error);
        end
    endtask

    task automatic clear_model();
        model_total = 0;
        foreach (model_frames[i]) model_frames[i] = 0;
        model_bf = 0;
    endtask

    task automatic reset_dut();
        @(negedge clk);
        rst_n = 1'b0;
        clr_counters_cmd = 1'b0;
        {axis_accept, frame_done, bf_filtered_event, fifo_full, aging_done, spi_addr_err_event} = '1;
        frame_done_type = FRAME_KEY;
        clear_model();
        previous_full = 0;
        #1ns;
        check_outputs("asynchronous reset with active inputs");
        @(posedge clk);
        #1ns;
        check_outputs("reset held through clock edge");
        @(negedge clk);
        {axis_accept, frame_done, bf_filtered_event, fifo_full, aging_done, spi_addr_err_event} = '0;
        rst_n = 1'b1;
        #1ns;
        check_outputs("reset released");
    endtask

    task automatic step(
        input string phase,
        input bit accepted = 0,
        input bit completed = 0,
        input frame_t frame_type = FRAME_RAW,
        input bit bf_rejected = 0,
        input bit full = 0,
        input bit aged = 0,
        input bit spi_error = 0,
        input bit clear = 0
    );
        @(negedge clk);
        axis_accept        = accepted;
        frame_done         = completed;
        frame_done_type    = frame_type;
        bf_filtered_event  = bf_rejected;
        fifo_full          = full;
        aging_done         = aged;
        spi_addr_err_event = spi_error;
        clr_counters_cmd   = clear;
        #1ns;
        check_outputs({phase, " before posedge"});

        @(posedge clk);
        if (clear) begin
            clear_model();
        end else begin
            model_total += accepted;
            if (completed) model_frames[frame_type]++;
            model_bf += bf_rejected;
        end
        previous_full = full;
        checked_cycles++;
        #1ns;
        check_outputs(phase);
    endtask

    task automatic test_events();
        reset_dut();
        step("AXIS word accepted", 1);
        step("BF decision while serializer is stalled", 0, 0, FRAME_SYNC, 1);
        repeat (3) step("serializer still stalled", 0, 0, FRAME_KEY);
        step("Bypass RAW and simultaneous AXIS acceptance", 1, 1, FRAME_RAW);
        step("SYNC completion and aging", 1, 1, FRAME_SYNC, 0, 0, 1);
        step("KEY, FIFO full and SPI error", 0, 1, FRAME_KEY, 0, 1, 0, 1);
        step("FIFO remains full", 0, 0, FRAME_RAW, 0, 1);
        step("FIFO drains");
        step("FIFO refills, REFRESH_SYNC and BF commit", 1, 1, FRAME_REFRESH_SYNC, 1, 1);
        step("clear during continuous full", .full(1), .clear(1));
        step("no repeated FIFO event after clear", .full(1));
        step("FIFO drains again");
        step("all IRQ sources on clear", 1, 1, FRAME_KEY, 1, 1, 1, 1, 1);
        step("immediate next interval", 1, 1, FRAME_SYNC, 1, 1);
        reset_dut();
        step("first full event after reset", 0, 0, FRAME_RAW, 0, 1);
        step("idle");
    endtask

    task automatic test_saturation();
        reset_dut();
        force dut.cnt_total_words = COUNT_MAX - 32'd1;
        force dut.cnt_key_frames  = COUNT_MAX - 32'd1;
        force dut.cnt_raw_frames  = COUNT_MAX - 32'd1;
        force dut.cnt_sync_frames = COUNT_MAX - 32'd1;
        force dut.cnt_refresh_frames = COUNT_MAX - 32'd1;
        force dut.cnt_bf_filtered = COUNT_MAX - 32'd1;
        model_total = 64'(COUNT_MAX) - 1;
        foreach (model_frames[i]) model_frames[i] = 64'(COUNT_MAX) - 1;
        model_bf = 64'(COUNT_MAX) - 1;
        #1ns;
        release dut.cnt_total_words;
        release dut.cnt_key_frames;
        release dut.cnt_raw_frames;
        release dut.cnt_sync_frames;
        release dut.cnt_refresh_frames;
        release dut.cnt_bf_filtered;

        repeat (3) begin
            step("saturating TOTAL/KEY/BF", 1, 1, FRAME_KEY, 1);
            step("saturating RAW", 0, 1, FRAME_RAW);
            step("saturating SYNC", 0, 1, FRAME_SYNC);
            step("saturating REFRESH_SYNC", 0, 1, FRAME_REFRESH_SYNC);
        end
        step("clear all saturated counters", 1, 1, FRAME_REFRESH_SYNC, 1, .clear(1));
        step("resume after saturation", 1, 1, FRAME_REFRESH_SYNC, 1);
    endtask

    task automatic test_refresh_sequence();
        reset_dut();
        step("first measurement", 1, 1, FRAME_SYNC);
        repeat (7) step("KEY before P=8", 1, 1, FRAME_KEY);
        step("refresh accepted, still transmitting", 1, 0, FRAME_REFRESH_SYNC);
        if (cnt_refresh_frames !== 0) $fatal(1, "REFRESH_SYNC counted before frame_done");
        step("eighth hit completed", 0, 1, FRAME_REFRESH_SYNC);
        if (cnt_total_words !== 9 || cnt_sync_frames !== 1 || cnt_key_frames !== 7 ||
            cnt_refresh_frames !== 1 || cnt_raw_frames !== 0 || cnt_bf_filtered !== 0)
            $fatal(1, "Wrong frame totals for nine identical samples");
        step("next SYNC completes separately", 0, 1, FRAME_SYNC);
        $display("PASS P=8 sequence and independent SYNC/REFRESH_SYNC accounting");
    endtask

    initial begin
        test_events();
        test_refresh_sequence();
        test_saturation();

        reset_dut();
        for (int v = 0; v < 512; v++)
            step("all inputs", v[0], v[1], FRAME_KINDS[v[3:2]], v[4], v[5], v[6], v[7], v[8]);
        $display("PASS all 512 event/type/clear combinations");
        repeat (1000) begin
            step("random events", 1'($urandom), 1'($urandom), FRAME_KINDS[$urandom_range(3)],
                 1'($urandom), 1'($urandom), 1'($urandom), 1'($urandom), $urandom_range(31) == 0);
        end

        test_passed = 1'b1;
        $display("PASS tdl_tx_stats (%0d checked cycles)", checked_cycles);
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1, "tdl_tx_stats simulation timeout");
    end
endmodule
