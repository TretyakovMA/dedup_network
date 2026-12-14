module spi_tx_regs_wrapper_protocol_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    localparam time CLK_PERIOD = 20ns;
    localparam time SCLK_HALF = 4 * CLK_PERIOD;
    localparam logic [5:0] CTRL = 6'h00, MODE = 6'h01, CMD = 6'h05, STATUS = 6'h06,
                           INT_ENABLE = 6'h07, INT_STATUS = 6'h08,
                           CNT_REFRESH = 6'h19, I2C_POLL_PERIOD = 6'h2d;

    logic clk = 0, rst_n = 1;
    logic sclk = 0, cs_n = 1, mosi = 0, miso, spi_irq, addr_error;
    logic [7:0] live_status = 8'h01;
    logic i2c_nack = 0, i2c_timeout = 0, i2c_bus_err_event = 0;
    logic soft_req, clr_counters_cmd, force_req;
    logic block_new, drain_en, force_accept, cancel_tx, datapath_clear, reset_done;
    logic serializer_busy = 0, mem_init_done = 0;
    wire [2:0] commands = {force_req, clr_counters_cmd, soft_req};
    logic [2:1] previous_pulses;
    logic expected_status;
    int command_writes = 0, clear_edges = 0;
    logic [2:0] last_mask;
    logic [31:0] refresh_count;
    logic frame_done = 0, fifo_full = 0;
    logic fifo_full_event, spi_addr_err;
    tx_regs_pkg::tx_regs__in_t hwif_in;
    tx_regs_pkg::tx_regs__out_t hwif_out;
    int clear_pulses = 0, force_pulses = 0;
    int accesses = 0, error_pulses = 0;
    bit test_passed = 0;

    spi_tx_regs_wrapper dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .spi_sclk          (sclk),
        .spi_cs_n          (cs_n),
        .spi_mosi          (mosi),
        .spi_miso          (miso),
        .spi_irq           (spi_irq),
        .spi_addr_err_event(addr_error),
        .soft_req          (soft_req),
        .clr_counters_cmd  (clr_counters_cmd),
        .force_req         (force_req),
        .hwif_in           (hwif_in),
        .hwif_out          (hwif_out)
    );

    tdl_tx_reset_ctrl reset_ctrl (
        .clk(clk), .rst_n(rst_n), .soft_req(soft_req), .force_req(force_req),
        .controller_busy(1'b0), .policy_busy(1'b0), .sdr_desc_valid(1'b0),
        .serializer_busy(serializer_busy), .sdr_clk(1'b0), .i2c_busy(1'b0),
        .mem_init_done(mem_init_done), .block_new(block_new), .drain_en(drain_en),
        .force_accept(force_accept), .cancel_tx(cancel_tx),
        .datapath_clear(datapath_clear), .reset_done(reset_done)
    );

    tdl_tx_stats stats (
        .clk(clk), .rst_n(rst_n), .clr_counters_cmd(clr_counters_cmd),
        .axis_accept(1'b0), .frame_done(frame_done), .frame_done_type(tdl_tx_pkg::FRAME_REFRESH_SYNC),
        .bf_filtered_event(1'b0), .fifo_full(fifo_full), .aging_done(1'b0),
        .spi_addr_err_event(addr_error), .cnt_total_words(), .cnt_key_frames(),
        .cnt_raw_frames(), .cnt_sync_frames(), .cnt_refresh_frames(refresh_count),
        .cnt_bf_filtered(), .fifo_full_event(fifo_full_event), .aging_event(), .spi_addr_err(spi_addr_err)
    );

    always #(CLK_PERIOD / 2) clk = ~clk;
    // Сравниваем три выхода на самом фронте CPUIF и отдельно проверяем
    // зарегистрированные WO-поля на следующем фронте.
    always @(posedge clk) begin
        logic valid_write;
        valid_write = rst_n && dut.bus_req && dut.bus_req_is_wr && dut.bus_addr == CMD &&
                      !dut.cpuif_req_stall_wr && dut.cpuif_wr_ack && !dut.cpuif_wr_err;
        if (commands !== (valid_write ? dut.bus_wr_data[2:0] : 3'b000))
            $fatal(1, "Wrong command timing at %t: got %b, addr=%h data=%h",
                   $time, commands, dut.bus_addr, dut.bus_wr_data);
        if (rst_n && {hwif_out.CMD_REG.force_reset.value, hwif_out.CMD_REG.clr_counters_cmd.value}
                     !== previous_pulses)
            $fatal(1, "Incorrect singlepulse timing after CMD_REG write");
        previous_pulses = commands[2:1];
        expected_status = rst_n && !reset_done &&
                          (hwif_out.CMD_REG.soft_reset.value || commands[0] || force_accept);
        if (valid_write) begin
            command_writes++;
            last_mask = commands;
            if ((soft_req || force_req) && block_new !== 1'b1)
                $fatal(1, "New work not blocked on the command edge");
        end
        if (datapath_clear) clear_edges++;
        #1ns;
        if (hwif_out.CMD_REG.soft_reset.value !== expected_status)
            $fatal(1, "SOFT_RESET mismatch immediately after CPUIF edge at %t", $time);
    end

    always @(posedge clk) begin
        if (dut.bus_complete) accesses++;
        if (addr_error) error_pulses++;
        if (hwif_out.CMD_REG.clr_counters_cmd.value) clear_pulses++;
        if (hwif_out.CMD_REG.force_reset.value) force_pulses++;
    end

    always_comb begin
        hwif_in = '{default: '0};
        hwif_in.CMD_REG.soft_reset.hwset = force_accept;
        hwif_in.CMD_REG.soft_reset.hwclr = reset_done;
        hwif_in.CNT_REFRESH_FRAMES.val.next = refresh_count;
        hwif_in.STATUS_REG.in_fifo_empty.next = live_status[0];
        hwif_in.STATUS_REG.in_fifo_full.next  = live_status[1];
        hwif_in.STATUS_REG.tx_busy.next       = live_status[2];
        hwif_in.INT_STATUS_REG.fifo_overflow.hwset = fifo_full_event;
        hwif_in.INT_STATUS_REG.spi_addr_err.hwset = spi_addr_err;
        hwif_in.INT_STATUS_REG.i2c_nack.next = i2c_nack;
        hwif_in.INT_STATUS_REG.i2c_timeout.next = i2c_timeout;
        hwif_in.INT_STATUS_REG.i2c_bus_err.hwset = i2c_bus_err_event;
    end

    task automatic select_slave(input time skew);
        @(posedge clk);
        #(skew);
        cs_n = 0;
    endtask

    task automatic deselect_slave();
        cs_n = 1;
        #1ns;
        if (miso !== 1'bz) $fatal(1, "MISO is not high-impedance outside CS");
        #(SCLK_HALF - 1ns);
    endtask

    task automatic transfer_bit(input logic outgoing, output logic incoming);
        mosi = outgoing;
        #(SCLK_HALF);
        incoming = miso;
        sclk = 1;
        #(SCLK_HALF);
        sclk = 0;
    endtask

    task automatic transfer_byte(input logic [7:0] outgoing, output logic [7:0] incoming,
                                 input int bit_count = 8);
        incoming = '0;
        for (int bit_index = 7; bit_index >= 8 - bit_count; bit_index--)
            transfer_bit(outgoing[bit_index], incoming[bit_index]);
    endtask

    task automatic expect_read(input logic [5:0] address, input logic [7:0] expected, input time skew);
        logic [7:0] response;
        select_slave(skew);
        transfer_byte({1'b0, address, 1'b1}, response);
        transfer_byte('0, response);
        deselect_slave();
        if (response !== expected)
            $fatal(1, "SPI read %02h returned %02h, expected %02h", address, response, expected);
    endtask

    task automatic expect_counts(input int expected_accesses, input int expected_errors);
        if (accesses != expected_accesses || error_pulses != expected_errors)
            $fatal(1, "CSR accesses/errors=%0d/%0d, expected %0d/%0d",
                   accesses, error_pulses, expected_accesses, expected_errors);
    endtask

    task automatic write_reg(input logic [5:0] address, input logic [7:0] value);
        logic [7:0] response;
        select_slave(7ns);
        transfer_byte({1'b0, address, 1'b0}, response);
        transfer_byte(value, response);
        deselect_slave();
    endtask

    task automatic finish_reset();
        @(negedge clk);
        mem_init_done = 1;
        #1ns;
        if ({block_new, reset_done} !== 2'b11) $fatal(1, "Expected WAIT_INIT completion");
        @(negedge clk);
        mem_init_done = 0;
        if ({block_new, reset_done} !== 2'b00) $fatal(1, "Reset did not finish");
    endtask

    task automatic test_register_map();
        expect_read(MODE, 8'h10, 7ns);
        write_reg(MODE, 8'hef);
        expect_read(MODE, 8'h0f, 7ns);
        write_reg(CTRL, 8'hff);
        expect_read(CTRL, 8'h1f, 7ns);

        // Для проверки снимка меняем источник между чтениями байтов.
        force refresh_count = 32'h1234_5678;
        expect_read(CNT_REFRESH, 8'h78, 7ns);
        force refresh_count = 32'hffff_ffff;
        expect_read(CNT_REFRESH + 1, 8'h56, 7ns);
        expect_read(CNT_REFRESH + 2, 8'h34, 7ns);
        expect_read(CNT_REFRESH + 3, 8'h12, 7ns);
        release refresh_count;

        write_reg(CMD, 8'h01);
        write_reg(CMD, 8'h00);
        expect_read(CMD, 8'h01, 7ns); // W1S persists until the hardware clear.
        finish_reset();
        expect_read(CMD, 8'h00, 7ns);
        write_reg(CMD, 8'h02);
        expect_read(CMD, 8'h00, 7ns);
        write_reg(CMD, 8'h04);
        expect_read(CMD, 8'h01, 7ns);
        if (clear_pulses != 1 || force_pulses != 1)
            $fatal(1, "Wrong command pulse lengths or mapping");
    endtask

    task automatic test_commands();
        int start_writes, start_accesses, start_errors, start_clears;
        logic [7:0] response;
        finish_reset(); // FORCE from test_register_map
        live_status = 8'h01;
        start_writes = command_writes;
        start_accesses = accesses;
        start_errors = error_pulses;
        for (int bits = 0; bits < 8; bits++) begin
            select_slave(1ns);
            transfer_byte(8'h0a, response);
            transfer_byte(8'hff, response, bits);
            deselect_slave();
        end
        expect_counts(start_accesses, start_errors);
        write_reg(6'h2f, 8'h07);
        expect_read(6'h2f, 8'h00, 19ns);
        expect_counts(start_accesses + 2, start_errors + 2);
        if (command_writes != start_writes || block_new !== 0)
            $fatal(1, "Aborted or unmapped access issued a command");

        for (int mask = 0; mask < 8; mask++) begin
            start_clears = clear_edges;
            start_accesses = accesses;
            select_slave(mask[0] ? 19ns : 1ns);
            transfer_byte(8'h0a, response);
            transfer_byte(8'(mask), response);
            transfer_byte(8'hff, response); // No second action while CS remains asserted.
            deselect_slave();
            expect_counts(start_accesses + 1, start_errors + 2);
            if (command_writes != start_writes + mask + 1 || last_mask !== mask[2:0])
                $fatal(1, "Expected exactly one write with mask %03b", mask[2:0]);
            if (mask[2] || mask[0]) begin
                if (clear_edges != start_clears + 1) $fatal(1, "Wrong clear count");
                expect_read(CMD, 8'h01, 7ns);
                expect_read(STATUS, 8'h01, 7ns);
                finish_reset();
            end else if (clear_edges != start_clears || block_new !== 0)
                $fatal(1, "Unexpected reset for mask %03b", mask[2:0]);
            expect_read(CMD, 8'h00, 7ns);
        end

        write_reg(CMD, 8'hf8);
        if (last_mask !== 3'b000 || block_new !== 0) $fatal(1, "Reserved bits caused an action");
        serializer_busy = 1;
        write_reg(CMD, 8'h01);
        if (drain_en !== 1) $fatal(1, "SOFT did not enter DRAIN");
        start_clears = clear_edges;
        write_reg(CMD, 8'hff);
        if (last_mask !== 3'b111 || clear_edges != start_clears + 1 || drain_en !== 0)
            $fatal(1, "FORCE did not interrupt DRAIN");
        serializer_busy = 0;

        // Повторная команда точно на фронте выхода из WAIT_INIT.
        fork
            write_reg(CMD, 8'h07);
            begin
                @(posedge dut.bus_req);
                mem_init_done = 1;
                @(negedge clk);
                if ({commands, reset_done, force_accept, cancel_tx} !== 6'b111100)
                    $fatal(1, "Repeated FORCE accepted on reset completion");
                @(posedge clk);
                #1ns;
                mem_init_done = 0;
            end
        join
        if (clear_edges != start_clears + 1 || block_new !== 0)
            $fatal(1, "Repeated command restarted reset");
        expect_read(CMD, 8'h00, 7ns);
        $display("PASS all command masks, interrupted writes, FORCE and WAIT_INIT");
    endtask

    task automatic test_last_fall(input logic [7:0] cmd, input logic [7:0] expected_count);
        write_reg(CMD, 8'h02);
        repeat (5) begin
            @(negedge clk);
            frame_done = 1;
            @(negedge clk);
            frame_done = 0;
        end
        if (refresh_count !== 5) $fatal(1, "Expected five completed refresh frames");
        fork
            write_reg(CMD, cmd);
            begin
                // Моделируем зарегистрированный frame_done. Для 0x02 спад был на
                // предыдущем фронте, для FORCE он совпадает с принятием команды.
                @(posedge dut.bus_req);
                frame_done = !cmd[2];
                @(posedge clk);
                #1ns;
                if (refresh_count !== (cmd[1] ? 32'd0 : 32'd5) || datapath_clear !== cmd[2])
                    $fatal(1, "Incorrect command edge for CMD=%h, count=%0d", cmd, refresh_count);
                frame_done = cmd[2];
                @(posedge clk);
                #1ns;
                frame_done = 0;
                if (refresh_count !== 32'(expected_count))
                    $fatal(1, "Incorrect next edge for CMD=%h, count=%0d", cmd, refresh_count);
            end
        join
        expect_read(CNT_REFRESH, expected_count, 7ns);
        if (cmd[2]) begin
            write_reg(CMD, 8'h02); // Очистка статистики доступна и в WAIT_INIT.
            expect_read(CNT_REFRESH, 0, 7ns);
            finish_reset();
        end
    endtask

    task automatic test_stats();
        write_reg(INT_ENABLE, 8'h01);
        fifo_full = 1;
        test_last_fall(8'h04, 6);
        test_last_fall(8'h07, 1);
        test_last_fall(8'h02, 0);
        expect_read(INT_STATUS, 8'h01, 7ns);
        if (spi_irq !== 1) $fatal(1, "Counter clear lost pending IRQ");
        write_reg(INT_STATUS, 8'h01);
        write_reg(CMD, 8'h02);
        expect_read(INT_STATUS, 8'h00, 7ns);
        if (spi_irq !== 0) $fatal(1, "Repeated FIFO IRQ on counter clear");
        fifo_full = 0;
        $display("PASS SPI counter clear, final REFRESH_SYNC at FORCE and retained FIFO IRQ");
    endtask

    task automatic test_cancelled_write();
        int start_accesses;
        start_accesses = accesses;
        fork
            write_reg(CMD, 8'h07);
            begin
                @(posedge dut.bus_req);
                // У текущего CPUIF нет задержек. Проверяем условия до фронта,
                // затем отменяем подготовленную запись аппаратным сбросом.
                #2ns;
                if (commands !== 3'b111) $fatal(1, "Expected pending CMD_REG write");
                force dut.cpuif_req_stall_wr = 1'b1;
                #1ns;
                if (commands !== '0) $fatal(1, "Stalled command");
                release dut.cpuif_req_stall_wr;
                force dut.cpuif_wr_ack = 1'b0;
                #1ns;
                if (commands !== '0) $fatal(1, "Command without acknowledgement");
                release dut.cpuif_wr_ack;
                force dut.cpuif_wr_err = 1'b1;
                #1ns;
                if (commands !== '0) $fatal(1, "Command on write error");
                release dut.cpuif_wr_err;
                #1ns;
                if (commands !== 3'b111) $fatal(1, "Pending write did not recover");
                rst_n = 0;
                #1ns;
                if ({commands, block_new, spi_irq} !== '0)
                    $fatal(1, "Command active during hardware reset");
            end
        join
        if (accesses != start_accesses) $fatal(1, "Cancelled write completed");
        @(negedge clk);
        rst_n = 1;
        expect_read(STATUS, 8'h01, 1ns);
        expect_read(CMD, 8'h00, 19ns);
        $display("PASS CPUIF qualification and hardware reset before command acceptance");
    endtask

    task automatic test_i2c_irq();
        i2c_nack = 1;
        expect_read(INT_STATUS, 8'h0c, 7ns);
        if (spi_irq !== 1'b0) $fatal(1, "Masked I2C_NACK asserted SPI IRQ");
        write_reg(INT_ENABLE, 8'h08);
        if (spi_irq !== 1'b1) $fatal(1, "I2C_NACK did not assert SPI IRQ");

        i2c_nack = 0;
        i2c_timeout = 1;
        expect_read(INT_STATUS, 8'h14, 7ns);
        if (spi_irq !== 1'b0) $fatal(1, "I2C_NACK mask also enabled I2C_TIMEOUT");
        write_reg(INT_ENABLE, 8'h10);
        if (spi_irq !== 1'b1) $fatal(1, "I2C_TIMEOUT did not assert SPI IRQ");

        @(negedge clk);
        i2c_timeout = 0;
        i2c_bus_err_event = 1;
        @(negedge clk);
        i2c_bus_err_event = 0;
        expect_read(INT_STATUS, 8'h24, 7ns);
        if (spi_irq !== 1'b0) $fatal(1, "I2C_TIMEOUT mask also enabled I2C_BUS_ERR");
        write_reg(INT_ENABLE, 8'h20);
        if (spi_irq !== 1'b1) $fatal(1, "I2C_BUS_ERR did not assert SPI IRQ");
        write_reg(INT_STATUS, 8'h20);
        if (spi_irq !== 1'b0) $fatal(1, "I2C_BUS_ERR W1C did not clear SPI IRQ");
    endtask

    initial begin
        logic [7:0] response;
        #1ns;
        rst_n = 0;
        repeat (5) @(negedge clk);
        rst_n = 1;

        select_slave(1ns);
        transfer_byte(8'h7f, response, 7); // Aborted command for an unmapped read.
        deselect_slave();
        select_slave(7ns);
        transfer_byte({1'b0, I2C_POLL_PERIOD, 1'b0}, response); // Mapped write, incomplete payload.
        transfer_byte(8'hff, response, 7);
        deselect_slave();
        select_slave(19ns);
        transfer_byte(8'h7e, response); // Unmapped write, incomplete payload.
        transfer_byte(8'hff, response, 7);
        deselect_slave();
        expect_counts(0, 0);
        expect_read(I2C_POLL_PERIOD, 8'h14, 19ns);

        select_slave(7ns);
        transfer_byte({1'b0, I2C_POLL_PERIOD, 1'b0}, response);
        transfer_byte(8'ha5, response);
        transfer_byte(8'h5a, response); // Extra clocks under the same CS.
        deselect_slave();
        expect_read(I2C_POLL_PERIOD, 8'ha5, 1ns);
        expect_counts(3, 0);

        select_slave(19ns);
        transfer_byte(8'h7f, response); // The read command completes before CS rises.
        deselect_slave();
        expect_counts(4, 1);
        expect_read(INT_STATUS, 8'h04, 7ns);

        live_status = 8'h05;
        select_slave(19ns);
        transfer_byte({1'b0, STATUS, 1'b1}, response);
        transfer_bit(0, response[7]);
        live_status = 8'h02;
        for (int bit_index = 6; bit_index >= 0; bit_index--)
            transfer_bit(0, response[bit_index]);
        deselect_slave();
        if (response !== 8'h05) $fatal(1, "MISO byte changed during read: %02h", response);
        expect_read(STATUS, 8'h02, 7ns);
        expect_counts(7, 1);

        test_i2c_irq();
        test_register_map();
        test_commands();
        test_cancelled_write();
        test_stats();
        test_passed = 1;
        $display("PASS SPI protocol, register map, refresh counter, reset commands and I2C IRQ");
        $finish;
    end

    initial begin
        #500us;
        $fatal(1, "SPI protocol test timed out");
    end
endmodule
