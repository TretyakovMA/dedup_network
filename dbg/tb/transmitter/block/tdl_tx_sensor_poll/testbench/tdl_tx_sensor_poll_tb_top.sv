module tdl_tx_sensor_poll_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    localparam time CLK_PERIOD = 20ns;
    localparam int STARTUP_CYCLES = 5;
    localparam int POLL_UNIT_CYCLES = 4;

    logic clk = 1'b0, rst_n = 1'b0;
    logic block_new, i2c_en, poll_en;
    logic [3:0] sensor_en;
    logic [3:0][6:0] sensor_addr;
    logic [7:0] poll_period;
    logic poll_period_write;
    logic req_valid, req_ready;
    logic [6:0] req_addr;
    logic result_valid, result_ready;
    logic [15:0] result_data;
    logic result_nack, result_timeout, result_bus_err;
    logic sample_valid, sample_ready, fifo_ready, fifo_full;
    logic [1:0] sample_slot;
    logic [15:0] sample_raw;
    logic poll_busy, poll_paused;
    logic [3:0] nack_event, timeout_event;
    int edge_count = 0;
    int request_edge, result_edge;
    bit test_passed = 1'b0;

    tdl_tx_sensor_poll #(
        .STARTUP_CYCLES   (STARTUP_CYCLES),
        .POLL_UNIT_CYCLES (POLL_UNIT_CYCLES)
    ) dut (.*);

    always #(CLK_PERIOD / 2) clk = ~clk;
    always @(posedge clk) edge_count++;

    task automatic check(input logic condition, input string message);
        if (condition !== 1'b1)
            $fatal(1, "%0t: %s", $time, message);
    endtask

    always @(posedge clk) begin
        if (rst_n && block_new) begin
            check(!req_valid && !sample_valid && !poll_paused, "block_new left a request, sample or pause");
            check(result_ready == poll_busy, "blocked poll must drain exactly the outstanding read");
        end
    end

    task automatic set_fifo_full(input bit full);
        fifo_full = full;
        fifo_ready = !full;
    endtask

    task automatic reset_dut();
        @(negedge clk);
        rst_n = 1'b0;
        block_new = 1'b0;
        i2c_en = 1'b1;
        poll_en = 1'b1;
        sensor_en = '0;
        sensor_addr = {7'h4f, 7'h4d, 7'h4b, 7'h48};
        poll_period = '0;
        poll_period_write = 1'b0;
        req_ready = 1'b1;
        {result_valid, result_data, result_nack, result_timeout, result_bus_err} = '0;
        sample_ready = 1'b1;
        set_fifo_full(0);
        #1ns;
        check({req_valid, result_ready, sample_valid, poll_busy, poll_paused,
               nack_event, timeout_event} == '0, "reset left active outputs");
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    // Called at a falling edge. The CSR presents the updated value after the write edge.
    task automatic write_poll_period(input logic [7:0] value);
        poll_period_write = 1'b1;
        @(posedge clk);
        check(!req_valid, "poll issued on the CSR write edge");
        if (sample_ready)
            check(!poll_paused, "period write was counted as a FIFO pause");
        #1ns;
        poll_period = value;
        @(negedge clk);
        poll_period_write = 1'b0;
    endtask

    task automatic expect_no_request(input int n, input string message);
        repeat (n) begin
            @(posedge clk);
            check(!req_valid, message);
            #1ns;
        end
    endtask

    task automatic expect_request(input logic [1:0] slot);
        do @(posedge clk); while (!req_valid);
        check(req_ready && !poll_busy && req_addr == sensor_addr[slot],
              $sformatf("wrong request for slot %0d, address %02h", slot, req_addr));
        #1ns;
        request_edge = edge_count;
        check(poll_busy && sample_slot == slot, "request did not latch the slot and busy flag");
    endtask

    task automatic drive_result(input logic [15:0] raw, input logic [2:0] errors);
        @(negedge clk);
        result_valid = 1'b1;
        result_data = raw;
        {result_nack, result_timeout, result_bus_err} = errors;
    endtask

    task automatic accept_result(input logic [1:0] slot, input logic [15:0] raw,
                                 input logic [2:0] errors);
        logic [3:0] slot_bit;
        slot_bit = 4'b0001 << slot;
        #1ns;
        check(result_ready && poll_busy, "pending result was not accepted");
        if (errors == '0 && !block_new)
            check(sample_valid && sample_slot == slot && sample_raw == raw, "incorrect sample");
        else
            check(!sample_valid, "a blocked or failed read produced a sample");
        check(nack_event == (errors[2] ? slot_bit : 4'd0) &&
              timeout_event == (errors[1] ? slot_bit : 4'd0), "error mask did not match the saved slot");
        @(posedge clk);
        #1ns;
        result_edge = edge_count;
        check({poll_busy, sample_valid, result_ready, nack_event, timeout_event} == '0,
              "result or event remained active after acceptance");
        @(negedge clk);
        {result_valid, result_nack, result_timeout, result_bus_err} = '0;
    endtask

    task automatic finish_read(input logic [1:0] slot, input logic [15:0] raw,
                               input logic [2:0] errors = '0);
        drive_result(raw, errors);
        accept_result(slot, raw, errors);
    endtask

    task automatic test_startup_and_enables();
        reset_dut();
        sensor_en = 4'b0001;
        expect_no_request(STARTUP_CYCLES, "request before the startup delay expired");
        expect_request(0);
        finish_read(0, 16'h1900);
        poll_en = 1'b0;

        reset_dut();
        sensor_en = 4'b1000;
        i2c_en = 1'b0;
        expect_no_request(STARTUP_CYCLES + 2, "request with I2C_EN clear");
        @(negedge clk);
        i2c_en = 1'b1;
        poll_en = 1'b0;
        expect_no_request(2, "request with POLL_EN clear");
        @(negedge clk);
        poll_en = 1'b1;
        sensor_en = '0;
        expect_no_request(2, "request with all slots disabled");
        @(negedge clk);
        sensor_en = 4'b1000;
        req_ready = 1'b0;
        expect_no_request(3, "request with reader not ready");
        check(!poll_paused && !poll_busy, "reader readiness was reported as FIFO backpressure");
        @(negedge clk);
        req_ready = 1'b1;
        expect_request(3);
        finish_read(3, 16'hffe0);
        poll_en = 1'b0;
        $display("PASS startup delay, enable bits, slot mask and reader readiness");
    endtask

    task automatic test_round_robin();
        reset_dut();
        sensor_en = 4'hf;
        for (int request_index = 0; request_index < 6; request_index++) begin
            expect_request(2'(request_index));
            expect_no_request(2, "second request while the first was active");
            finish_read(2'(request_index), 16'h1200);
        end
        sensor_en = 4'b0101;
        expect_request(2);
        finish_read(2, 16'h1200);
        expect_request(0);
        finish_read(0, 16'h1200);
        poll_en = 1'b0;
        $display("PASS round robin across slot 3 and a change to a sparse mask");
    endtask

    task automatic test_intervals();
        int first_edge, long_period_edge;
        reset_dut();
        sensor_en = 4'b0101;
        poll_period = 8'd8;
        expect_request(0);
        first_edge = request_edge;
        finish_read(0, 16'h1234);

        write_poll_period(8'd4);
        write_poll_period(8'hff);
        expect_no_request(9, "poll used an incomplete or superseded period");
        expect_request(2);
        sensor_en = 4'b0001;
        finish_read(2, 16'hff00);
        expect_request(0);
        check(request_edge - first_edge == 8 * POLL_UNIT_CYCLES,
              "pending slot interval changed with the register or expired one edge late");
        long_period_edge = request_edge;
        finish_read(0, '0, 3'b010);

        write_poll_period(8'h00);
        expect_request(0);
        check(request_edge - long_period_edge == 255 * POLL_UNIT_CYCLES,
              "maximum interval overflowed or the failed attempt did not start a cooldown");
        finish_read(0, 16'h1900);
        expect_request(0);
        check(request_edge == result_edge + 1, "period zero delayed a ready slot");
        finish_read(0, 16'h1900);
        poll_en = 1'b0;
        $display("PASS per-slot deadlines, exact edges, period changes and period limits");
    endtask

    task automatic test_fifo_backpressure();
        reset_dut();
        sensor_en = 4'b0100;
        set_fifo_full(1);
        #1ns;
        check(!poll_paused, "reported a FIFO pause during the startup delay");
        expect_no_request(STARTUP_CYCLES + 3, "request started with FIFO full");
        check(poll_paused && !poll_busy, "due slot did not report FIFO pause");

        @(negedge clk);
        set_fifo_full(0);
        expect_request(2);
        @(negedge clk);
        poll_en = 1'b0;
        set_fifo_full(1);
        #1ns;
        check(poll_busy && !poll_paused, "active read without a pending word reported FIFO pause");
        finish_read(2, 16'h1955); // Свободный упаковщик принимает результат при полном FIFO.

        sample_ready = 1'b0; // Модель упаковщика хранит только что принятое слово.
        #1ns;
        check(!poll_busy && poll_paused, "queued word at full FIFO must be visible with polling disabled");
        set_fifo_full(0);
        poll_en = 1'b1;
        expect_no_request(3, "request started while the packer still held a word");
        check(!poll_paused, "a ready FIFO should clear the pause flag");

        @(negedge clk);
        sample_ready = 1'b1;
        expect_request(2);
        finish_read(2, 16'h1955);
        poll_en = 1'b0;
        $display("PASS FIFO and packer backpressure, including a queued word after POLL_EN clears");
    endtask

    task automatic test_pause_causes();
        reset_dut();
        sensor_en = 4'b0010;
        fifo_ready = 0; // Admission closed without physical fullness.
        expect_no_request(STARTUP_CYCLES + 1, "request without FIFO readiness");
        check(!poll_paused, "FIFO not ready was mistaken for full");
        @(negedge clk);
        sample_ready = 0;
        #1ns;
        check(!poll_paused, "packer alone caused a FIFO pause");
        set_fifo_full(1);
        sample_ready = 1;
        req_ready = 0;
        #1ns;
        check(poll_paused, "reader readiness hid a due slot at full FIFO");

        write_poll_period(8'd7);
        repeat (4) begin
            @(posedge clk);
            check(!poll_paused, "paused during period recalculation");
        end
        @(negedge clk);
        write_poll_period(8'd3); // Restart partway through the old calculation.
        repeat (9) begin
            @(posedge clk);
            check(!poll_paused && !req_valid, "slot due before load and eight shifts completed");
        end
        #1ns;
        check(poll_paused, "slot still hidden after recalculation");
        @(negedge clk);
        write_poll_period(0);
        @(posedge clk);
        check(!poll_paused, "paused on the zero-period load edge");
        #1ns;
        check(poll_paused, "zero period required extra shifts");
        poll_en = 0;
        #1ns;
        check(!poll_paused, "full FIFO alone caused a pause while polling was off");
        $display("PASS FIFO fullness, reader readiness and pause timing during period writes");
    endtask

    task automatic test_blocked_start();
        int reset_edge;
        reset_dut();
        reset_edge = edge_count;
        sensor_en = 4'b0101;
        block_new = 1;
        expect_no_request(3, "started during blocked startup");
        @(negedge clk);
        block_new = 0;
        expect_request(0);
        check(request_edge == reset_edge + STARTUP_CYCLES + 1, "block_new changed startup duration");
        finish_read(0, 16'h1900);

        // All launch inputs remain ready on the command edge, including fifo_ready.
        block_new = 1;
        expect_no_request(3, "command failed to stop a due request");
        check(!poll_busy, "command started a read");
        @(negedge clk);
        block_new = 0;
        #1ns;
        check(req_valid && req_addr == sensor_addr[2], "blocked command changed the next slot");
        expect_request(2);
        finish_read(2, 16'h191f);
        $display("PASS command priority, uninterrupted startup and round-robin position");
    endtask

    task automatic test_blocked_result(input logic [2:0] errors, input bit late_response,
                                       input bit packer_free = 0);
        int start_edge;
        reset_dut();
        sensor_en = 4'b0100;
        poll_period = 6;
        expect_request(2);
        start_edge = request_edge;
        @(negedge clk);
        set_fifo_full(!packer_free);
        sample_ready = packer_free;
        if (late_response) begin
            block_new = 1;
            poll_en = 0;
            repeat (4) begin
                @(posedge clk);
                check(poll_busy && sample_slot == 2 && {nack_event, timeout_event} == '0,
                      "blocked read lost its slot or finished without a response");
            end
        end
        drive_result(16'hffe0, errors);
        if (!late_response && errors == 0 && !packer_free) begin
            // A successful response is already waiting when the command arrives.
            @(posedge clk);
            check(sample_valid && !result_ready && poll_paused, "response was not held before command");
            @(negedge clk);
        end
        block_new = 1;
        poll_en = 0;
        accept_result(2, 16'hffe0, errors);
        expect_no_request(2, "unexpected restart during reset");
        @(negedge clk);
        block_new = 0;
        set_fifo_full(0);
        sample_ready = 1;
        expect_no_request(2, "reset restarted disabled polling");
        @(negedge clk);
        poll_en = 1;
        expect_request(2);
        check(request_edge == start_edge + 6 * POLL_UNIT_CYCLES, "blocked read changed the slot deadline");
        finish_read(2, 16'h1900);
    endtask

    task automatic test_stalled_success();
        reset_dut();
        sensor_en = 4'b1000;
        expect_request(3);
        @(negedge clk);
        i2c_en = 1'b0;
        sensor_en = '0;
        sensor_addr[3] = 7'h4e;
        sample_ready = 1'b0;
        drive_result(16'hffe0, '0);
        repeat (7) begin
            @(posedge clk);
            check(poll_busy && sample_valid && !result_ready && !req_valid &&
                  sample_slot == 3 && sample_raw == 16'hffe0 && {nack_event, timeout_event} == '0,
                  "waiting sample or slot changed during backpressure and reconfiguration");
        end
        @(negedge clk);
        sample_ready = 1'b1;
        accept_result(3, 16'hffe0, '0);
        expect_no_request(3, "polling restarted after I2C_EN was cleared");
        @(negedge clk);
        i2c_en = 1'b1;
        sensor_en = 4'b1000;
        expect_request(3);
        finish_read(3, 16'h1900);
        poll_en = 1'b0;
        $display("PASS an outstanding sample retains its slot after a configuration change");
    endtask

    task automatic test_errors();
        logic [2:0] errors;
        reset_dut();
        for (int slot = 0; slot < 4; slot++) begin
            @(negedge clk);
            poll_en = 1'b1;
            sensor_en = 4'b0001 << slot;
            sample_ready = 1'b1;
            set_fifo_full(0);
            expect_request(2'(slot));

            @(negedge clk);
            poll_en = 1'b0;
            sensor_en = '0;
            sample_ready = 1'b0;
            set_fifo_full(1);
            case (slot)
                0: errors = 3'b100;
                1: errors = 3'b010;
                2: errors = 3'b001;
                3: errors = 3'b110;
            endcase
            finish_read(2'(slot), 16'hdead, errors);
        end
        $display("PASS one-cycle error masks on all slots, including simultaneous NACK and timeout");
    endtask

    task automatic test_long_pause_and_reset();
        int resumed_edge;
        reset_dut();
        sensor_en = 4'b0101;
        poll_period = 8'd3;
        expect_request(0);
        expect_no_request(25, "slow reader allowed another request");
        @(negedge clk);
        poll_en = 1'b0;
        finish_read(0, 16'h1200);
        expect_no_request(25, "disabled poll ran while the interval counted down");
        @(negedge clk);
        set_fifo_full(1);
        poll_en = 1'b1;
        expect_no_request(25, "request appeared during the long FIFO pause");
        check(poll_paused, "long pause hid slots with an expired interval");

        @(negedge clk);
        set_fifo_full(0);
        expect_request(2);
        resumed_edge = request_edge;
        finish_read(2, 16'h1200);
        expect_request(0);
        finish_read(0, 16'h1200);
        expect_request(2);
        check(request_edge - resumed_edge == 3 * POLL_UNIT_CYCLES, "long pause queued duplicate polls");

        reset_dut(); // An active request is now discarded with the reader's common reset.
        sensor_en = 4'b0101;
        expect_no_request(STARTUP_CYCLES, "reset did not restart startup delay");
        expect_request(0);
        finish_read(0, 16'h1200);
        $display("PASS expired intervals saturate during long pauses and reset restarts at slot 0");
    endtask

    initial begin
        test_startup_and_enables();
        test_round_robin();
        test_intervals();
        test_fifo_backpressure();
        test_pause_causes();
        test_blocked_start();
        // A successful result and the reset command coincide with a free data path.
        test_blocked_result(3'b000, 0, 1);
        for (int errors = 0; errors < 8; errors++) begin
            test_blocked_result(3'(errors), 0);
            test_blocked_result(3'(errors), 1);
        end
        $display("PASS blocked and late responses, all error combinations and preserved deadlines");
        test_stalled_success();
        test_errors();
        test_long_pause_and_reset();
        test_passed = 1'b1;
        $display("PASS: tdl_tx_sensor_poll");
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1, "tdl_tx_sensor_poll testbench timed out");
    end
endmodule
