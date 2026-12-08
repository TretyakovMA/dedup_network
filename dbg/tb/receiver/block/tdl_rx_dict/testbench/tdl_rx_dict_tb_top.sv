`timescale 1ns/1ns

module tdl_rx_dict_test #(
    parameter int DICT_SIZE = 256
) (
    output logic done
);

    localparam int COUNT_WIDTH = $clog2(DICT_SIZE + 1);
    localparam logic [7:0] LAST_KEY = 8'(DICT_SIZE - 1);

    logic clk = 1'b0;
    logic rst_n = 1'b1;
    logic wr_en = 1'b0;
    logic [7:0] wr_key = '0;
    logic [31:0] wr_data = '0;
    logic rd_en = 1'b0;
    logic [7:0] rd_key = '0;
    logic rd_valid;
    logic rd_entry_valid;
    logic [31:0] rd_data;
    logic [COUNT_WIDTH-1:0] occupied_count;
    logic dict_full;

    logic [DICT_SIZE-1:0] expected_entries;
    logic [31:0] expected_words [DICT_SIZE];
    logic expected_rd_valid;
    logic expected_rd_entry_valid;
    logic [31:0] expected_rd_data;

    always #10 clk = ~clk;

    tdl_rx_dict #(.DICT_SIZE(DICT_SIZE)) dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .wr_en           (wr_en),
        .wr_key          (wr_key),
        .wr_data         (wr_data),
        .rd_en           (rd_en),
        .rd_key          (rd_key),
        .rd_valid        (rd_valid),
        .rd_entry_valid  (rd_entry_valid),
        .rd_data         (rd_data),
        .occupied_count  (occupied_count),
        .dict_full       (dict_full)
    );

    task automatic check_outputs(input string phase);
        int expected_count;

        expected_count = $countones(expected_entries);
        if (occupied_count !== COUNT_WIDTH'(expected_count) || dict_full !== (expected_count == DICT_SIZE))
            $fatal(1, "DICT_SIZE=%0d %s: occupied_count=%0d dict_full=%b, expected count=%0d",
                   DICT_SIZE, phase, occupied_count, dict_full, expected_count);
        if ({rd_valid, rd_entry_valid} !== {expected_rd_valid, expected_rd_entry_valid})
            $fatal(1, "DICT_SIZE=%0d %s: rd_valid/rd_entry_valid=%b/%b, expected %b/%b",
                   DICT_SIZE, phase, rd_valid, rd_entry_valid, expected_rd_valid, expected_rd_entry_valid);
        if (expected_rd_entry_valid && (rd_data !== expected_rd_data))
            $fatal(1, "DICT_SIZE=%0d %s: rd_data=%08h, expected %08h",
                   DICT_SIZE, phase, rd_data, expected_rd_data);
    endtask

    task automatic drive_cycle(
        input logic        do_write,
        input logic [7:0]  write_key,
        input logic [31:0] write_data,
        input logic        do_read,
        input logic [7:0]  read_key
    );
        @(negedge clk);
        wr_en   = do_write;
        wr_key  = write_key;
        wr_data = write_data;
        rd_en   = do_read;
        rd_key  = read_key;
        #1;
        check_outputs("before clk");

        @(posedge clk);
        expected_rd_valid = do_read && (int'(read_key) < DICT_SIZE);
        expected_rd_entry_valid = 1'b0;
        if (expected_rd_valid) begin
            expected_rd_entry_valid = expected_entries[read_key];
            expected_rd_data = expected_words[read_key];
        end
        if (do_write && (int'(write_key) < DICT_SIZE)) begin
            expected_entries[write_key] = 1'b1;
            expected_words[write_key]   = write_data;
        end
        #1;
        check_outputs($sformatf("after clk (wr=%b key=%02h, rd=%b key=%02h)",
                                do_write, write_key, do_read, read_key));
    endtask

    task automatic reset_dict;
        @(negedge clk);
        rst_n = 1'b0;
        expected_entries        = '0;
        expected_rd_valid       = 1'b0;
        expected_rd_entry_valid = 1'b0;
        #1;
        check_outputs("asynchronous reset");
        @(posedge clk);
        #1;
        check_outputs("clk during reset");
        @(negedge clk);
        wr_en = 1'b0;
        rd_en = 1'b0;
        rst_n = 1'b1;
    endtask

    initial begin
        done = 1'b0;
        reset_dict();

        // Пустая строка даёт ответ без валидного слова, включая чтение в такт первой записи.
        drive_cycle(1'b0, '0, '0, 1'b1, 8'h00);
        drive_cycle(1'b1, 8'h00, 32'hA1_B2_C3_D4, 1'b1, 8'h00);
        drive_cycle(1'b1, LAST_KEY, 32'hFF_00_80_01, 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b1, LAST_KEY);
        drive_cycle(1'b1, 8'h00, 32'hFE_DC_BA_98, 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b0, '0);

        for (int i = 0; i < DICT_SIZE; i++) begin
            drive_cycle(1'b1, 8'(i), 32'hA5_00_5A_00 ^ (32'(i) << 16) ^ 32'(i), 1'b0, '0);
        end

        // Ключ 08 при размере 5 совпадает со строкой 0 после сужения индекса.
        // Перебираем все недопустимые ключи, затем сверяем все строки словаря.
        for (int i = DICT_SIZE; i < 256; i++) begin
            drive_cycle(1'b1, 8'(i), 32'hDE_AD_BE_EF, 1'b1, 8'(i));
        end
        for (int i = DICT_SIZE - 1; i >= 0; i--) begin
            drive_cycle(1'b0, '0, '0, 1'b1, 8'(i));
        end

        // Сброс после заполнения очищает ответ и валидность даже при активных запросах.
        drive_cycle(1'b1, LAST_KEY, 32'h12_34_56_78, 1'b1, 8'h00);
        reset_dict();
        for (int i = 0; i < DICT_SIZE; i++) begin
            drive_cycle(1'b0, '0, '0, 1'b1, 8'(i));
        end
        drive_cycle(1'b1, LAST_KEY, 32'h89_AB_CD_EF, 1'b0, '0);
        drive_cycle(1'b0, '0, '0, 1'b1, LAST_KEY);
        drive_cycle(1'b0, '0, '0, 1'b0, '0);

        done = 1'b1;
    end
endmodule

module tdl_rx_dict_tb_top;
    logic [2:0] done;

    tdl_rx_dict_test #(.DICT_SIZE(2))   test_2   (.done(done[0]));
    tdl_rx_dict_test #(.DICT_SIZE(5))   test_5   (.done(done[1]));
    tdl_rx_dict_test #(.DICT_SIZE(256)) test_256 (.done(done[2]));

    initial begin
        wait (&done);
        $display("All RX dictionary tests passed (DICT_SIZE=2, 5, 256).");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "RX dictionary test timed out");
    end
endmodule
