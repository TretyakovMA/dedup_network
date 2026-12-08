module tdl_lm75a_reader_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_i2c_pkg::*;

    localparam time CLK_PERIOD = 20ns;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic busy;
    logic req_valid = 1'b0, req_ready;
    logic [6:0] req_addr = '0;
    logic result_valid, result_ready = 1'b0;
    logic [15:0] result_data;
    logic result_nack, result_timeout, result_bus_err;
    logic cmd_valid, cmd_ready, cmd_read_ack;
    i2c_cmd_op_t cmd_op;
    logic [7:0] cmd_wdata;
    logic rsp_valid, rsp_ready;
    i2c_rsp_status_t rsp_status;
    logic [7:0] rsp_rdata;

    logic mock_cmd_ready = 1'b0, mock_rsp_valid = 1'b0;
    i2c_rsp_status_t mock_rsp_status = RSP_OK;
    logic [7:0] mock_rsp_rdata = '0;

    logic use_i2c_master = 1'b0, master_enable = 1'b0;
    logic master_cmd_ready, master_rsp_valid, master_bus_free;
    i2c_rsp_status_t master_rsp_status;
    logic [7:0] master_rsp_rdata;
    logic scl_drive_low, sda_drive_low, target_sda_low = 1'b0;
    tri1 scl, sda;
    bit test_passed = 1'b0;

    always #(CLK_PERIOD / 2) clk = ~clk;

    assign cmd_ready  = use_i2c_master ? master_cmd_ready  : mock_cmd_ready;
    assign rsp_valid  = use_i2c_master ? master_rsp_valid  : mock_rsp_valid;
    assign rsp_status = use_i2c_master ? master_rsp_status : mock_rsp_status;
    assign rsp_rdata  = use_i2c_master ? master_rsp_rdata  : mock_rsp_rdata;

    assign scl = scl_drive_low ? 1'b0 : 1'bz;
    assign sda = sda_drive_low ? 1'b0 : 1'bz;
    assign sda = target_sda_low ? 1'b0 : 1'bz;

    tdl_lm75a_reader dut (.*);

    tdl_i2c_master i2c_master (
        .clk           (clk),
        .rst_n         (rst_n),
        .enable        (master_enable),
        .clk_div       (16'd64),
        .timeout_scl   (8'h04),
        .cmd_valid     (use_i2c_master && cmd_valid),
        .cmd_ready     (master_cmd_ready),
        .cmd_op        (cmd_op),
        .cmd_wdata     (cmd_wdata),
        .cmd_read_ack  (cmd_read_ack),
        .rsp_valid     (master_rsp_valid),
        .rsp_ready     (use_i2c_master && rsp_ready),
        .rsp_status    (master_rsp_status),
        .rsp_rdata     (master_rsp_rdata),
        .scl_i         (scl),
        .sda_i         (sda),
        .scl_drive_low (scl_drive_low),
        .sda_drive_low (sda_drive_low),
        .bus_free      (master_bus_free),
        .busy          (),
        .bus_recovery  (),
        .bus_err_event ()
    );

    task automatic check(input logic condition, input string message);
        if (condition !== 1'b1)
            $fatal(1, "%0t: %s", $time, message);
    endtask

    always @(posedge clk) begin
        if (rst_n)
            check((req_valid && req_ready) == (cmd_valid && cmd_ready && cmd_op == CMD_START),
                  "START and request were not accepted on the same edge");
    end

    task automatic reset_dut(input bit select_master = 0);
        @(negedge clk);
        rst_n           = 1'b0;
        use_i2c_master  = select_master;
        master_enable   = 1'b0;
        req_valid       = 1'b0;
        req_addr        = '0;
        result_ready    = 1'b0;
        mock_cmd_ready  = 1'b0;
        mock_rsp_valid  = 1'b0;
        target_sda_low  = 1'b0;
        #1ns;
        check(!busy && !req_ready && !cmd_valid && !rsp_ready && !result_valid &&
              {result_data, result_nack, result_timeout, result_bus_err} == '0,
              "asynchronous reset left a request, result, or error active");
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic request_read(input logic [6:0] address);
        @(negedge clk);
        req_valid = 1'b1;
        req_addr  = address;
        do @(posedge clk); while (!req_ready);
        @(negedge clk);
        req_valid = 1'b0;
        req_addr  = '0; // Адрес на внешнем входе больше не должен влиять на команды.
    endtask

    task automatic accept_mock_command(input i2c_cmd_op_t op, input logic [7:0] data,
                                       input logic ack);
        wait (cmd_valid);
        repeat (3) begin
            @(negedge clk);
            check(cmd_valid && !rsp_ready && !result_valid &&
                  {cmd_op, cmd_wdata, cmd_read_ack} === {op, data, ack},
                  "command changed while the master was stalled");
        end
        mock_cmd_ready = 1'b1;
        @(posedge clk);
        check(cmd_valid && {cmd_op, cmd_wdata, cmd_read_ack} === {op, data, ack},
              "incorrect command at handshake");
        @(negedge clk);
        mock_cmd_ready = 1'b0;
    endtask

    task automatic mock_step(input i2c_cmd_op_t op, input logic [7:0] data,
                             input logic ack, input i2c_rsp_status_t status,
                             input logic [7:0] read_data = '0);
        accept_mock_command(op, data, ack);
        repeat (3) begin
            @(negedge clk);
            check(busy && rsp_ready && !cmd_valid && !req_ready && !result_valid,
                  "reader advanced before receiving the command response");
        end
        mock_rsp_status = status;
        mock_rsp_rdata  = read_data;
        mock_rsp_valid  = 1'b1;
        @(posedge clk);
        check(rsp_ready, "reader did not accept the command response");
        @(negedge clk);
        mock_rsp_valid = 1'b0;
    endtask

    task automatic expect_result(input logic [15:0] data, input logic [2:0] errors);
        wait (result_valid);
        repeat (6) begin
            @(negedge clk);
            check(busy && result_valid && !cmd_valid && !req_ready && !rsp_ready &&
                  {result_nack, result_timeout, result_bus_err} === errors && result_data === data,
                  $sformatf("result differs under backpressure: data=%04h errors=%b%b%b",
                            result_data, result_nack, result_timeout, result_bus_err));
        end
        result_ready = 1'b1;
        @(posedge clk);
        #1ns;
        check(!result_valid && !busy, "reader did not release consumed result");
        @(negedge clk);
        result_ready = 1'b0;
    endtask

    task automatic test_mock_read(input logic [6:0] address, input logic [15:0] data,
                                  input int fault_step = -1, input i2c_rsp_status_t fault_status = RSP_OK,
                                  input i2c_rsp_status_t abort_stop_status = RSP_OK);
        i2c_rsp_status_t status;
        logic [2:0] errors;

        fork
            request_read(address);
            begin
                for (int step_index = 0; step_index < 8; step_index++) begin
                    status = step_index == fault_step ? fault_status : RSP_OK;
                    case (step_index)
                        0: mock_step(CMD_START,   '0,              0, status);
                        1: mock_step(CMD_WRITE,   {address, 1'b0}, 0, status);
                        2: mock_step(CMD_WRITE,   8'h00,           0, status);
                        3: mock_step(CMD_RESTART, '0,              0, status);
                        4: mock_step(CMD_WRITE,   {address, 1'b1}, 0, status);
                        5: mock_step(CMD_READ,    '0,              1, status, data[15:8]);
                        6: mock_step(CMD_READ,    '0,              0, status, data[7:0]);
                        7: mock_step(CMD_STOP,    '0,              0, status);
                    endcase
                    if (status != RSP_OK) begin
                        if (status == RSP_NACK)
                            mock_step(CMD_STOP, '0, 0, abort_stop_status);
                        break;
                    end
                end
            end
        join

        errors = {fault_status == RSP_NACK,
                  fault_status == RSP_TIMEOUT || abort_stop_status == RSP_TIMEOUT,
                  fault_status == RSP_BUS_ERR || abort_stop_status == RSP_BUS_ERR};
        expect_result(errors == '0 ? data : 16'd0, errors);
    endtask

    task automatic expect_start_on_bus();
        @(negedge sda);
        check(scl, "SDA fell outside the high SCL phase at START");
        @(negedge scl);
    endtask

    task automatic receive_byte_on_bus(input logic [7:0] data);
        for (int bit_number = 7; bit_number >= 0; bit_number--) begin
            @(posedge scl);
            check(sda === data[bit_number], $sformatf("unexpected bus data bit %0d", bit_number));
            @(negedge scl);
        end
        target_sda_low = 1'b1;
        @(posedge scl);
        check(!sda && !sda_drive_low, "master did not release SDA for the target ACK");
        @(negedge scl);
        target_sda_low = 1'b0;
    endtask

    task automatic send_byte_on_bus(input logic [7:0] data, input bit ack);
        for (int bit_number = 7; bit_number >= 0; bit_number--) begin
            target_sda_low = !data[bit_number];
            @(posedge scl);
            check(!sda_drive_low, "master drove SDA during a target data bit");
            @(negedge scl);
        end
        target_sda_low = 1'b0;
        @(posedge scl);
        check(sda === !ack, "wrong master ACK/NACK on the bus");
        @(negedge scl);
    endtask

    initial begin
        reset_dut();
        test_mock_read(7'h48, 16'h1905);
        test_mock_read(7'h4f, 16'hffe0);
        $display("PASS raw bytes, address snapshot, START handshake and backpressure");

        test_mock_read(7'h49, '0, 1, RSP_NACK);
        test_mock_read(7'h49, '0, 2, RSP_NACK);
        test_mock_read(7'h49, '0, 4, RSP_NACK);
        $display("PASS NACK on each write phase, followed by STOP");

        test_mock_read(7'h4a, '0, 2, RSP_NACK, RSP_TIMEOUT);
        test_mock_read(7'h4b, '0, 4, RSP_NACK, RSP_BUS_ERR);
        $display("PASS combined NACK and error on cleanup STOP");

        test_mock_read(7'h4c, 16'h1900, 6, RSP_TIMEOUT);
        test_mock_read(7'h4d, 16'hffe0, 7, RSP_BUS_ERR);
        test_mock_read(7'h4e, 16'h8000);
        $display("PASS timeout and bus error discard data, next read succeeds");

        fork
            request_read(7'h48);
            begin
                mock_step(CMD_START, '0, 0, RSP_OK);
                accept_mock_command(CMD_WRITE, 8'h90, 0);
            end
        join
        check(busy && rsp_ready, "expected an exchange waiting for a response before reset");
        reset_dut(1'b1);
        $display("PASS reset during a pending command");

        wait (master_bus_free);
        check(!req_ready, "reader became ready while the bus master was disabled");
        fork
            request_read(7'h4f);
            begin
                repeat (4) @(negedge clk);
                check(!req_ready && !busy, "reader accepted a request before the master was ready");
                master_enable = 1'b1;
                expect_start_on_bus();
                master_enable = 1'b0;
                receive_byte_on_bus(8'h9e);
                receive_byte_on_bus(8'h00);
                expect_start_on_bus();
                receive_byte_on_bus(8'h9f);
                send_byte_on_bus(8'hff, 1'b1);
                send_byte_on_bus(8'he0, 1'b0);
                @(posedge scl);
                check(!sda && !result_valid, "result appeared before STOP on the bus");
                @(posedge sda);
                check(scl, "invalid STOP on the bus");
            end
        join
        expect_result(16'hffe0, '0);
        $display("PASS wire-level read with tdl_i2c_master, including disable after START");

        test_passed = 1'b1;
        $display("PASS: tdl_lm75a_reader");
        $finish;
    end

    initial begin
        #5ms;
        $fatal(1, "tdl_lm75a_reader testbench timed out");
    end
endmodule
