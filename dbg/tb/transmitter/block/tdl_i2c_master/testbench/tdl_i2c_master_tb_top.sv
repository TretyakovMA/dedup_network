`timescale 1ps/1ps

module tdl_i2c_master_test #(
    parameter time HALF_CLK = 10ns,
    parameter int unsigned MIN_DIV = 64,
    parameter int unsigned STANDARD_DIV = 249,
    parameter int unsigned FAST_BUF = 65,
    parameter int unsigned STANDARD_BUF = 235
) (output bit done);
    import tdl_i2c_pkg::*;

    localparam time CLK_PERIOD = 2 * HALF_CLK;
    localparam time FAST_HALF = (MIN_DIV + 1) * CLK_PERIOD;
    localparam time STANDARD_HALF = (STANDARD_DIV + 1) * CLK_PERIOD;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic enable = 1'b0;
    logic [15:0] clk_div = 16'(STANDARD_DIV);
    logic [7:0] timeout_scl = 8'h40;

    logic cmd_valid = 1'b0;
    logic cmd_ready;
    i2c_cmd_op_t cmd_op = CMD_START;
    logic [7:0] cmd_wdata = '0;
    logic cmd_read_ack = 1'b0;
    logic rsp_valid;
    logic rsp_ready = 1'b0;
    i2c_rsp_status_t rsp_status;
    logic [7:0] rsp_rdata;

    logic scl_drive_low, sda_drive_low;
    logic target_scl_low = 1'b0;
    logic target_sda_low = 1'b0;
    logic scl_stuck_high = 1'b0;
    tri1 scl, sda;
    logic bus_free, busy, bus_recovery, bus_err_event;
    int unsigned bus_error_count = 0;
    int unsigned scl_rise_count = 0;

    assign scl = scl_drive_low  ? 1'b0 : 1'bz;
    assign scl = target_scl_low ? 1'b0 : 1'bz;
    assign sda = sda_drive_low  ? 1'b0 : 1'bz;
    assign sda = target_sda_low ? 1'b0 : 1'bz;

    tdl_i2c_master #(
        .MIN_DIV(MIN_DIV), .STANDARD_DIV(STANDARD_DIV),
        .FAST_BUF(FAST_BUF), .STANDARD_BUF(STANDARD_BUF)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .enable        (enable),
        .clk_div       (clk_div),
        .timeout_scl   (timeout_scl),
        .cmd_valid     (cmd_valid),
        .cmd_ready     (cmd_ready),
        .cmd_op        (cmd_op),
        .cmd_wdata     (cmd_wdata),
        .cmd_read_ack  (cmd_read_ack),
        .rsp_valid     (rsp_valid),
        .rsp_ready     (rsp_ready),
        .rsp_status    (rsp_status),
        .rsp_rdata     (rsp_rdata),
        .scl_i         (scl_stuck_high || scl),
        .sda_i         (sda),
        .scl_drive_low (scl_drive_low),
        .sda_drive_low (sda_drive_low),
        .bus_free      (bus_free),
        .busy          (busy),
        .bus_recovery  (bus_recovery),
        .bus_err_event (bus_err_event)
    );

    initial while (!done) #HALF_CLK clk = ~clk;
    always @(posedge scl) scl_rise_count++;
    always @(posedge clk) begin
        if (rst_n && bus_err_event)
            bus_error_count++;
    end

    task automatic check(input logic condition, input string message);
        if (condition !== 1'b1)
            $fatal(1, "%m at %0t: %s", $time, message);
    endtask

    task automatic issue(
        input i2c_cmd_op_t op,
        input logic [7:0] data = 8'h00,
        input logic ack = 1'b0,
        input i2c_rsp_status_t expected_status = RSP_OK,
        input logic [7:0] expected_data = 8'h00,
        input int response_stall = 0
    );
        @(negedge clk);
        cmd_op       = op;
        cmd_wdata    = data;
        cmd_read_ack = ack;
        cmd_valid    = 1'b1;
        do @(posedge clk); while (!cmd_ready);
        @(negedge clk);
        cmd_valid = 1'b0;

        wait (rsp_valid);
        check(rsp_status === expected_status && rsp_rdata === expected_data,
              $sformatf("op %0d: response %0d/%02h, expected %0d/%02h",
                        op, rsp_status, rsp_rdata, expected_status, expected_data));
        repeat (response_stall) begin
            @(negedge clk);
            check(rsp_valid && !cmd_ready && busy && !scl &&
                  rsp_status === expected_status && rsp_rdata === expected_data,
                  "response or bus ownership changed under response backpressure");
        end
        @(negedge clk);
        rsp_ready = 1'b1;
        @(posedge clk);
        #1;
        check(!rsp_valid, "response was not consumed exactly once");
        @(negedge clk);
        rsp_ready = 1'b0;
    endtask

    task automatic expect_start(input time half_period);
        time falling_sda;
        @(negedge sda);
        falling_sda = $time;
        check(scl, "START must lower SDA while SCL is high");
        @(negedge scl);
        check($time - falling_sda == half_period, "START hold time does not match divider");
    endtask

    task automatic expect_stop(input time minimum_setup);
        time rising_scl;
        @(posedge scl);
        rising_scl = $time;
        check(!sda, "STOP must start with SDA low");
        @(posedge sda);
        check(scl && ($time - rising_scl >= minimum_setup), "invalid STOP or short setup time");
    endtask

    // Задача начинается на спаде SCL перед старшим битом и заканчивается после ACK.
    task automatic receive_byte(input logic [7:0] expected, input logic ack,
                                input time half_period, input bit stretch_first = 0);
        time falling_scl;
        time rising_scl;
        falling_scl = $time;
        for (int bit_number = 7; bit_number >= 0; bit_number--) begin
            if (bit_number == 7 && stretch_first) begin
                target_scl_low = 1'b1;
                @(negedge scl_drive_low);
                repeat (550) begin
                    @(negedge clk);
                    check(!scl && busy && !rsp_valid, "master advanced while SCL was held low");
                end
                target_scl_low = 1'b0;
            end
            // При отпускании растянутого такта сам переход уже мог произойти.
            wait (scl === 1'b1);
            rising_scl = $time;
            #1;
            check(sda === expected[bit_number], $sformatf("write bit %0d mismatch", bit_number));
            check(rising_scl - falling_scl >= half_period, "data SCL low phase too short");
            @(negedge scl);
            check($time - rising_scl >= half_period && $time - rising_scl < half_period + 5 * CLK_PERIOD,
                  "data SCL high phase does not match the captured divider");
            falling_scl = $time;
        end
        target_sda_low = ack;
        @(posedge scl);
        #1;
        check(!sda_drive_low && sda === !ack, "master drove SDA during target ACK/NACK");
        @(negedge scl);
        target_sda_low = 1'b0;
    endtask

    task automatic send_byte(input logic [7:0] data, input logic expected_ack);
        for (int bit_number = 7; bit_number >= 0; bit_number--) begin
            target_sda_low = !data[bit_number];
            @(posedge scl);
            #1;
            check(!sda_drive_low && sda === data[bit_number], "master drove SDA during READ data");
            @(negedge scl);
        end
        target_sda_low = 1'b0;
        @(posedge scl);
        #1;
        check(sda === !expected_ack, "wrong master ACK/NACK after reading a byte");
        @(negedge scl);
    endtask

    task automatic reset_master;
        @(negedge clk);
        rst_n = 1'b0;
        #1;
        check(!scl_drive_low && !sda_drive_low && !cmd_ready && !rsp_valid &&
              !busy && !bus_recovery && !bus_free && !bus_err_event, "wrong reset outputs");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic check_sda_timeout(input i2c_cmd_op_t op);
        int unsigned previous_errors;
        previous_errors = bus_error_count;
        issue(CMD_START);
        target_sda_low = 1'b1;
        fork
            issue(op, 8'h00, 1'b0, RSP_BUS_ERR);
            begin
                wait (bus_recovery);
                repeat (2) @(posedge scl);
                @(negedge scl);
                target_sda_low = 1'b0;
                expect_stop(FAST_HALF);
            end
        join
        wait (bus_free);
        check(bus_error_count == previous_errors + 1 && !rsp_valid,
              "stuck SDA during a command did not produce exactly one bus error");
    endtask

    // Measure tBUF from the confirmed STOP, excluding input synchronization.
    task automatic check_mode_change(input int div_before, input int div_after, input int buf_cycles);
        time confirmed;
        @(negedge clk);
        clk_div = 16'(div_before);
        fork
            begin
                issue(CMD_START);
                clk_div = 16'(div_after);
                issue(CMD_STOP);
            end
            begin
                expect_start((div_before + 1) * CLK_PERIOD);
                expect_stop((div_before + 1) * CLK_PERIOD);
                @(negedge busy);
                confirmed = $time;
                wait (bus_free);
                check($time - confirmed == buf_cycles * CLK_PERIOD,
                      $sformatf("D=%0d -> %0d: expected tBUF=%0d cycles, got %0d",
                                div_before, div_after, buf_cycles, ($time - confirmed) / CLK_PERIOD));
            end
        join
    endtask

    task automatic check_timeout(input logic [15:0] divider, input logic [7:0] periods,
                                 input i2c_cmd_op_t op = CMD_WRITE);
        time half_period, released_at;
        half_period = (divider < MIN_DIV ? MIN_DIV + 1 : int'(divider) + 1) * CLK_PERIOD;
        @(negedge clk);
        clk_div = divider;
        timeout_scl = periods;
        fork
            issue(CMD_START);
            expect_start(half_period);
        join
        if (op == CMD_STOP)
            issue(CMD_WRITE, 8'h90, 0, RSP_NACK);
        fork
            issue(op, 8'h90, 1'b0, RSP_TIMEOUT);
            begin
                // Interrupt READ after four bits, or stall the first clock of WRITE/STOP.
                if (op == CMD_READ) repeat (4) @(negedge scl);
                target_scl_low = 1;
                @(negedge scl_drive_low);
                released_at = $time;
                wait (rsp_valid);
                check($time - released_at == 2 * half_period * (periods == 0 ? 1 : periods),
                      $sformatf("wrong stretch timeout for D=%0d, timeout=%0d", divider, periods));
                check(!busy && !scl_drive_low && !sda_drive_low, "timeout did not release outputs");
                target_scl_low = 0;
            end
        join
        wait (bus_free);
    endtask

    initial begin : run_tests
        int unsigned previous_errors, previous_rises;
        time stop_time, released_at;

        check({CMD_START, CMD_RESTART, CMD_WRITE, CMD_READ, CMD_STOP} === 15'b000_001_010_011_100 &&
              {RSP_OK, RSP_NACK, RSP_TIMEOUT, RSP_BUS_ERR} === 8'b00_01_10_11,
              "I2C interface encodings changed");
        reset_master();
        check($bits(dut.free_count) == $clog2(STANDARD_BUF + 1) &&
              $bits(dut.free_limit) == $bits(dut.free_count), "incorrect tBUF counter width");
        wait (bus_free);
        check(!cmd_ready, "disabled master accepted START");
        @(negedge clk);
        enable = 1'b1;
        #1;
        check(cmd_ready && !cmd_valid, "START ready depends on cmd_valid");

        // Полное чтение LM75AD. Меняем настройки после START и снимаем enable
        // посреди обмена. Текущая транзакция должна завершиться со старым делителем.
        fork
            begin
                issue(CMD_START);
                clk_div = 16'd0;
                timeout_scl = 8'd0;
                issue(CMD_WRITE, 8'h90);
                issue(CMD_WRITE, 8'h00);
                issue(CMD_RESTART);
                enable = 1'b0;
                issue(CMD_WRITE, 8'h91);
                issue(CMD_READ, 8'h00, 1'b1, RSP_OK, 8'h19, 300);
                issue(CMD_READ, 8'h00, 1'b0, RSP_OK, 8'hA5);
                issue(CMD_STOP);
            end
            begin
                expect_start(STANDARD_HALF);
                receive_byte(8'h90, 1'b1, STANDARD_HALF, 1'b1);
                receive_byte(8'h00, 1'b1, STANDARD_HALF);
                expect_start(STANDARD_HALF);
                receive_byte(8'h91, 1'b1, STANDARD_HALF);
                send_byte(8'h19, 1'b1);
                send_byte(8'hA5, 1'b0);
                expect_stop(STANDARD_HALF);
                stop_time = $time;
            end
        join
        wait (bus_free);
        check(!busy && !cmd_ready && bus_error_count == 0, "disabled master failed to finish cleanly");
        check($time - stop_time >= STANDARD_BUF * CLK_PERIOD, "divider update shortened the bus free interval");
        $display("PASS LM75AD read, stretch, configuration snapshot and response backpressure");

        // Divider zero clamps to the LM75AD minimum. A target NACK leaves STOP to the caller.
        @(negedge clk);
        enable = 1'b1;
        fork
            begin
                issue(CMD_START);
                issue(CMD_WRITE, 8'h92, 1'b0, RSP_NACK, 8'h00, 300);
                check(busy && !bus_free, "NACK released the transaction before STOP");
                issue(CMD_STOP);
            end
            begin
                expect_start(FAST_HALF);
                receive_byte(8'h92, 1'b0, FAST_HALF);
                expect_stop(FAST_HALF);
            end
        join
        wait (bus_free);
        $display("PASS target NACK and divider clamp");

        check_mode_change(STANDARD_DIV - 1, MIN_DIV, FAST_BUF);
        check_mode_change(MIN_DIV, STANDARD_DIV, STANDARD_BUF);
        check_mode_change(STANDARD_DIV, STANDARD_DIV - 1, STANDARD_BUF);
        $display("PASS %m: tBUF on both sides of the mode boundary");

        check_timeout(0, 0);
        check_timeout(0, 255);
        check_timeout(0, 1, CMD_READ);
        check_timeout(0, 1, CMD_STOP);
        check_timeout(0, 3);
        check(bus_error_count == 0, "transient SCL timeout was reported as stuck idle bus");
        $display("PASS timeout on continuous SCL stretch");

        // A target stuck on SDA can release it on a falling edge during bus clear.
        previous_errors = bus_error_count;
        @(negedge clk);
        enable = 0;
        target_sda_low = 1'b1;
        @(negedge dut.sda_high);
        repeat (8 * (MIN_DIV + 1)) begin
            @(negedge clk);
            check(!bus_recovery && !bus_err_event && !cmd_ready, "disabled idle watchdog ran");
        end
        enable = 1;
        @(posedge clk);
        released_at = $time; // First sampled cycle of the idle wait.
        repeat (10) @(negedge clk);
        timeout_scl = 8'd0;
        wait (bus_recovery);
        check($time - released_at + CLK_PERIOD == 3 * 2 * FAST_HALF,
              "idle watchdog did not retain the threshold or timed out on the wrong clock");
        check(!busy && !cmd_ready && !rsp_valid, "bus clear must not accept commands");
        enable = 0; // Disabling new transactions must not abort recovery.
        repeat (3) @(posedge scl);
        @(negedge scl);
        target_sda_low = 1'b0;
        expect_stop(FAST_HALF);
        stop_time = $time;
        wait (bus_free);
        check($time - stop_time >= FAST_BUF * CLK_PERIOD && bus_error_count == previous_errors + 1,
              "bus clear did not qualify free bus or reported multiple errors");
        check(!bus_recovery && !rsp_valid, "bus clear emitted a command response");
        enable = 1;
        $display("PASS SDA recovery with STOP");

        // An unsuccessful clear sends only nine clock pulses and leaves the outputs released.
        previous_errors = bus_error_count;
        previous_rises = scl_rise_count;
        @(negedge clk);
        target_sda_low = 1'b1;
        wait (bus_recovery);
        wait (!bus_recovery);
        repeat (400) @(negedge clk);
        check(scl_rise_count == previous_rises + 9 && bus_error_count == previous_errors + 1 &&
              !bus_free && !scl_drive_low && !sda_drive_low && !rsp_valid,
              "permanent SDA fault retried, produced an extra clock, or drove the bus");
        target_sda_low = 1'b0;
        wait (bus_free);

        previous_errors = bus_error_count;
        @(negedge clk);
        target_scl_low = 1'b1;
        wait (bus_recovery);
        wait (!bus_recovery);
        repeat (400) @(negedge clk);
        check(bus_error_count == previous_errors + 1 && !bus_free &&
              !scl_drive_low && !sda_drive_low && !rsp_valid,
              "permanent SCL fault did not wait for external release");
        target_scl_low = 1'b0;
        wait (bus_free);
        $display("PASS bounded recovery for permanent SDA and SCL faults");

        issue(CMD_START);
        target_sda_low = 1'b1;
        fork
            begin
                issue(CMD_RESTART);
                issue(CMD_STOP);
            end
            begin
                wait (!sda_drive_low);
                repeat (80) begin
                    @(negedge clk);
                    check(!scl && busy && !rsp_valid, "RESTART raised SCL before the target released SDA");
                end
                target_sda_low = 1'b0;
                expect_start(FAST_HALF);
                expect_stop(FAST_HALF);
            end
        join
        wait (bus_free);
        check_sda_timeout(CMD_RESTART);
        check_sda_timeout(CMD_STOP);
        $display("PASS repeated START setup, command SDA timeout and automatic recovery");

        // The pad fails to go low even though the master is driving SCL.
        previous_errors = bus_error_count;
        issue(CMD_START);
        scl_stuck_high = 1;
        repeat (3) @(negedge clk);
        issue(CMD_WRITE, 8'h90, 0, RSP_BUS_ERR);
        scl_stuck_high = 0;
        wait (bus_free);
        check(!busy && !rsp_valid && bus_error_count == previous_errors + 1,
              "failed low phase did not report exactly one bus error");

        issue(CMD_START);
        check(busy && scl_drive_low, "pre-reset transaction not active");
        reset_master();
        wait (bus_free);
        issue(CMD_START);
        issue(CMD_STOP);
        wait (bus_free);
        $display("PASS reset during a transaction");

        check_timeout(16'hffff, 0);
        if ($test$plusargs("LONG_TIMEOUT") && HALF_CLK == 10ns) begin
            check_timeout(16'hffff, 255);
            $display("PASS %m: 33,423,360 clocks with maximum divider and timeout");
        end
        $display("PASS maximum divider and timeout counter width");

        $display("PASS %m: MIN_DIV=%0d STANDARD_DIV=%0d FAST_BUF=%0d STANDARD_BUF=%0d",
                 MIN_DIV, STANDARD_DIV, FAST_BUF, STANDARD_BUF);
        done = 1;
    end
endmodule

module tdl_i2c_master_tb_top;
    wire [2:0] done;
    bit test_passed;

    // Independent timing vectors in clock cycles, with clock edges rounded to 1 ps.
    tdl_i2c_master_test test_50mhz (.done(done[0]));
    tdl_i2c_master_test #(
        .HALF_CLK(10417ps), .MIN_DIV(62), .STANDARD_DIV(239), .FAST_BUF(63), .STANDARD_BUF(226)
    ) test_48mhz (.done(done[1]));
    tdl_i2c_master_test #(
        .HALF_CLK(8333ps), .MIN_DIV(77), .STANDARD_DIV(299), .FAST_BUF(78), .STANDARD_BUF(282)
    ) test_60mhz (.done(done[2]));

    initial begin
        wait (&done);
        test_passed = 1;
        $display("PASS: tdl_i2c_master at 48, 50 and 60 MHz");
        $finish;
    end

    initial begin
        if ($test$plusargs("LONG_TIMEOUT")) #750ms;
        else #20ms;
        $fatal(1, "tdl_i2c_master testbench timeout, done=%b", done);
    end

endmodule
