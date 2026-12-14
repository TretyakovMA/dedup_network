module tdl_tx_controller_test #(
    parameter int DICT_SIZE = 5
) (output bit done);
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    localparam int IW = $clog2(DICT_SIZE);
    typedef logic [IW-1:0] index_t;
    typedef logic [12:0] sample_t;
    localparam int IDLE = 0, LOOKUP_REQ = 1, LOOKUP_WAIT = 2,
                   POLICY_REQ = 3, POLICY_WAIT = 4, OUTPUT_DESC = 5;

    bit clk;
    always #5ns clk = ~clk;
    logic rst_n, clear, cancel_tx, take_en, bypass_en, backend_ready;
    logic [31:0] policy_cfg, policy_req_cfg, policy_word;
    logic refresh_en, refresh_en_q, refresh_due, counter_due;
    logic [1:0] refresh_period, refresh_period_q;
    logic busy, fifo_empty, fifo_rd_en;
    logic [2:0] state_code;
    sample_t fifo_rdata, lookup_word, desc_data, dict_wr_data;
    logic lookup_req_valid, lookup_req_ready, lookup_rsp_valid, lookup_rsp_ready, lookup_hit;
    logic policy_req_valid, policy_req_ready, policy_rsp_valid, policy_rsp_ready;
    logic policy_hit, policy_admit, policy_bf_filtered, policy_commit;
    index_t lookup_key, policy_hit_key, policy_key, commit_key, dict_wr_key;
    logic desc_valid, desc_ready, dict_wr_en, word_committed, bf_filtered_event;
    frame_t desc_type;
    logic [7:0] desc_key;

    tdl_tx_controller #(.DICT_SIZE(DICT_SIZE)) dut (.*);
    tdl_tx_refresh #(.DICT_SIZE(DICT_SIZE)) refresh (
        .clk, .rst_n, .clear,
        .refresh_en(refresh_en_q), .refresh_period(refresh_period_q),
        .hit(policy_hit), .hit_key(policy_hit_key), .refresh_due(counter_due),
        .commit(word_committed), .commit_type(desc_type), .commit_key
    );

    // Меняем решение отдельно от счётчика, чтобы проверить момент его фиксации.
    bit invert_due;
    assign refresh_due = counter_due ^ invert_due;

    int unsigned counts[DICT_SIZE];
    int unsigned frames[1 << $bits(frame_t)];
    int unsigned cycles, taken, discarded, writes, policy_updates, filtered;

    function automatic int period(input logic [1:0] code);
        case (code)
            0: return 16;
            1: return 8;
            2: return 32;
            3: return 64;
        endcase
    endfunction

    task automatic check(input logic ok, input string msg);
        if (ok !== 1'b1)
            $fatal(1, "N=%0d cycle=%0d state=%0d: %s", DICT_SIZE, cycles, state_code, msg);
    endtask

    // Стимулы меняются между фронтами. Проверяем обмен до фронта, регистры после NBA.
    task automatic tick(input int stage, input bit pop = 0, input bit push = 0,
                        input bit update_policy = 0, input bit write_dict = 0,
                        input bit bf = 0, input bit invalid = 0);
        bit active;
        #1ns;
        active = rst_n && !cancel_tx && !clear;
        check(state_code == stage && busy == (stage != IDLE), "state or busy");
        check(fifo_rd_en == pop, "FIFO pop");
        check(lookup_req_valid == (active && stage == LOOKUP_REQ), "lookup request");
        check(lookup_rsp_ready == (active && stage == LOOKUP_WAIT), "lookup response");
        check(policy_req_valid == (active && stage == POLICY_REQ), "policy request");
        check(policy_rsp_ready == (active && stage == POLICY_WAIT), "policy response");
        check(desc_valid == (active && stage == OUTPUT_DESC && !invalid), "descriptor valid");
        check(word_committed == push && push == (desc_valid && desc_ready), "commit");
        check(policy_commit == update_policy && bf_filtered_event == bf, "policy/BF event");
        check(dict_wr_en == write_dict, "dictionary write");
        if (write_dict)
            check(dict_wr_key == commit_key && dict_wr_data == desc_data, "dictionary payload");
        if (stage < POLICY_REQ)
            check(!policy_hit, "stale hit before lookup");
        taken += fifo_rd_en;
        writes += dict_wr_en;
        policy_updates += policy_commit;
        filtered += bf_filtered_event;
        if (word_committed) frames[desc_type]++;
        @(posedge clk);
        #1ns;
        cycles++;
    endtask

    task automatic check_cleared();
        check(!busy && state_code == IDLE && !policy_hit && !desc_valid, "reset state");
        check({lookup_word, policy_word, policy_req_cfg, policy_hit_key, refresh_en_q,
               refresh_period_q, desc_key, commit_key, desc_data, dict_wr_data} == '0 &&
              desc_type == FRAME_RAW, "reset payload");
        foreach (counts[k]) counts[k] = 0;
    endtask

    task automatic idle_inputs();
        clear = 0;
        cancel_tx = 0;
        take_en = 0;
        bypass_en = 0;
        policy_cfg = 0;
        backend_ready = 0;
        refresh_en = 0;
        refresh_period = 0;
        invert_due = 0;
        fifo_empty = 1;
        fifo_rdata = 0;
        lookup_req_ready = 0;
        lookup_rsp_valid = 0;
        lookup_hit = 0;
        lookup_key = 0;
        policy_req_ready = 0;
        policy_rsp_valid = 0;
        policy_admit = 0;
        policy_key = 0;
        policy_bf_filtered = 0;
        desc_ready = 0;
    endtask

    task automatic check_snapshot(input sample_t data, input logic [31:0] cfg,
                                  input bit enabled, input logic [1:0] code);
        check(lookup_word == data && policy_word == {19'b0, data}, "word or zero extension");
        check(policy_req_cfg == cfg, "policy snapshot");
        check(refresh_en_q == enabled && refresh_period_q == code, "refresh snapshot");
    endtask

    task automatic run_word(input sample_t data, input bit bypass, input bit hit,
                            input index_t found, input bit admit, input index_t victim,
                            input bit bf, input bit enabled, input logic [1:0] code,
                            input int stalls = 0);
        frame_t expected;
        index_t key;
        logic [31:0] cfg;
        bit due;
        cfg = $urandom;
        due = !bypass && hit && enabled && (counts[found] + 1 >= period(code));
        expected = FRAME_RAW;
        key = '0;
        if (!bypass && hit) begin
            expected = due ? FRAME_REFRESH_SYNC : FRAME_KEY;
            key = found;
        end else if (!bypass && admit) begin
            expected = FRAME_SYNC;
            key = victim;
        end

        fifo_empty = 0;
        fifo_rdata = data;
        take_en = 1;
        bypass_en = bypass;
        backend_ready = !bypass;
        policy_cfg = cfg;
        refresh_en = enabled;
        refresh_period = code;
        tick(IDLE, 1);
        // Следующее слово уже доступно. Снятие take_en не мешает завершению захваченного.
        fifo_rdata = ~data;
        take_en = $urandom_range(1);
        bypass_en = !bypass;
        backend_ready = 1;
        policy_cfg = ~cfg;
        refresh_en = !enabled;
        refresh_period = ~code;
        check_snapshot(data, cfg, enabled, code);
        check(!policy_hit, "hit leaked across word_take");

        if (!bypass) begin
            repeat ($urandom_range(3)) begin
                tick(LOOKUP_REQ);
                check_snapshot(data, cfg, enabled, code);
            end
            lookup_req_ready = 1;
            tick(LOOKUP_REQ);
            lookup_req_ready = 0;
            repeat ($urandom_range(3)) tick(LOOKUP_WAIT);
            lookup_rsp_valid = 1;
            lookup_hit = hit;
            lookup_key = found;
            tick(LOOKUP_WAIT);
            lookup_rsp_valid = 0;
            lookup_hit = !hit;
            lookup_key = ~found;
            invert_due = 1;
            repeat ($urandom_range(3)) begin
                tick(POLICY_REQ);
                check_snapshot(data, cfg, enabled, code);
            end
            check(policy_hit == hit && (!hit || policy_hit_key == found), "policy hit/key");
            policy_req_ready = 1;
            tick(POLICY_REQ);
            policy_req_ready = 0;
            repeat ($urandom_range(3)) tick(POLICY_WAIT);
            check(counter_due == due, "counter threshold");
            invert_due = 0;
            policy_rsp_valid = 1;
            policy_admit = admit;
            policy_key = victim;
            policy_bf_filtered = bf;
            tick(POLICY_WAIT);
            policy_rsp_valid = 0;
            policy_admit = !admit;
            policy_key = ~victim;
            policy_bf_filtered = !bf;
            invert_due = 1;
        end

        for (int i = 0; i <= stalls; i++) begin
            bit accept;
            accept = (i == stalls);
            desc_ready = accept;
            check_snapshot(data, cfg, enabled, code);
            check(policy_hit == (!bypass && hit), "hit not held until commit");
            check(desc_type == expected && desc_key == 8'(key) && commit_key == key &&
                  desc_data == data, $sformatf("descriptor expected %s key=%0d got %s key=%0d",
                                               expected.name(), key, desc_type.name(), desc_key));
            if (hit && !bypass)
                check(counter_due == due, "counter changed before commit");
            tick(OUTPUT_DESC, 0, accept, accept && !bypass,
                 accept && expected == FRAME_SYNC, accept && !bypass && bf);
        end
        case (expected)
            FRAME_SYNC, FRAME_REFRESH_SYNC: counts[key] = 0;
            FRAME_KEY: if (enabled) counts[key]++;
            default: ;
        endcase
        check(!busy && !word_committed && !desc_valid, "repeated commit");
        idle_inputs();
    endtask

    // На каждом этапе следующая передача была бы принята без отмены или clear.
    task automatic prepare_stage(input int stage, input bit hit, input index_t found,
                                 input bit admit, input index_t victim);
        take_en = 1;
        fifo_empty = 0;
        fifo_rdata = 13'h10c8;
        policy_cfg = 32'h1234_8010;
        backend_ready = 1;
        refresh_en = 1;
        refresh_period = 1;
        lookup_hit = hit;
        lookup_key = found;
        policy_key = victim;
        policy_admit = admit;
        policy_bf_filtered = !hit && !admit;
        if (stage > IDLE) tick(IDLE, 1);
        lookup_req_ready = 1;
        if (stage > LOOKUP_REQ) tick(LOOKUP_REQ);
        lookup_rsp_valid = 1;
        if (stage > LOOKUP_WAIT) tick(LOOKUP_WAIT);
        policy_req_ready = 1;
        if (stage > POLICY_REQ) tick(POLICY_REQ);
        policy_rsp_valid = 1;
        if (stage > POLICY_WAIT) tick(POLICY_WAIT);
        desc_ready = 1;
    endtask

    task automatic interrupt_word(input int stage, input bit force_cancel,
                                  input bit hit = 0, input bit admit = 1);
        prepare_stage(stage, hit, 0, admit, 1);
        if (stage != IDLE) discarded++;
        if (force_cancel) begin
            cancel_tx = 1;
            repeat (3) tick(stage);
        end
        clear = 1;
        tick(stage);
        check_cleared();
        idle_inputs();
        fifo_empty = 0;
        backend_ready = 1;
        repeat (2) tick(IDLE); // WAIT_INIT, take_en=0
        idle_inputs();
    endtask

    task automatic drain_word();
        prepare_stage(LOOKUP_REQ, 0, 0, 1, 1);
        take_en = 0;
        tick(LOOKUP_REQ);
        tick(LOOKUP_WAIT);
        tick(POLICY_REQ);
        tick(POLICY_WAIT);
        check(desc_type == FRAME_SYNC && commit_key == 1 && desc_data == 13'h10c8,
              "DRAIN lost captured word");
        tick(OUTPUT_DESC, 0, 1, 1, 1);
        counts[1] = 0;
        repeat (2) tick(IDLE); // FIFO остаётся непустым после commit
        idle_inputs();
    endtask

`ifdef SYNTHESIS
    // При включённой диагностике эти нарушения контракта вызывают $error в RTL.
    task automatic invalid_index(input bit hit, input index_t bad);
        if (hit) begin
            prepare_stage(LOOKUP_WAIT, 1, bad, 0, 0);
            tick(LOOKUP_WAIT);
        end else begin
            prepare_stage(OUTPUT_DESC, 0, 0, 1, bad);
        end
        discarded++;
        check(desc_type != FRAME_RAW && !policy_hit, "invalid index fallback");
        repeat (4) tick(OUTPUT_DESC, 0, 0, 0, 0, 0, 1);
        clear = 1;
        tick(OUTPUT_DESC);
        check_cleared();
        idle_inputs();
    endtask
`endif

    initial begin
        index_t last;
        last = index_t'(DICT_SIZE-1);
        idle_inputs();
        rst_n = 0;
        tick(IDLE);
        check_cleared();
        rst_n = 1;
        take_en = 1;
        backend_ready = 1;
        tick(IDLE); // empty
        fifo_empty = 0;
        backend_ready = 0;
        tick(IDLE);
        backend_ready = 1;
        take_en = 0;
        tick(IDLE);

        run_word(13'h1fff, 1, 0, 0, 0, 0, 0, 1, 0, 4); // Bypass
        run_word(13'h0000, 0, 0, 0, 0, 0, 1, 1, 0, 3); // BF
        run_word(13'h0123, 0, 0, 0, 0, 0, 0, 1, 0, 2); // admission reject
        check(taken == 3 && frames[FRAME_RAW] == 3 && policy_updates == 2 &&
              writes == 0 && filtered == 1, "RAW accounting");

        for (int code = 0; code < 4; code++) begin
            run_word(13'h10c8, 0, 0, 0, 1, last, 0, 1, code, 3);
            repeat (period(code) - 1)
                run_word(13'h10c8, 0, 1, last, 0, 0, 0, 1, code);
            // Отключение сохраняет счётчик. Ответ политики не заменяет ключ попадания.
            run_word(13'h10c8, 0, 1, last, 1, 0, 0, 0, code, 1);
            run_word(13'h10c8, 0, 1, last, 1, 0, 0, 1, code, 9);
            check(frames[FRAME_REFRESH_SYNC] == code+1 && writes == code+1,
                  "period boundary or extra dictionary write");
        end
        run_word(13'h10c8, 1, 0, 0, 0, 0, 0, 1, 1, 2);
        repeat (10) run_word(13'h10c8, 0, 1, last, 1, 0, 0, 1, 3);
        run_word(13'h10c8, 0, 1, last, 0, 0, 0, 1, 1, 3); // 64 -> 8
        check(frames[FRAME_REFRESH_SYNC] == 5, "lowered period");

        drain_word();
        for (int stage = IDLE; stage <= OUTPUT_DESC; stage++) begin
            interrupt_word(stage, 0);
            interrupt_word(stage, 1);
        end
        interrupt_word(OUTPUT_DESC, 1, 0, 0); // отмена BF RAW
        run_word(13'h10c8, 0, 0, last, 1, 0, 0, 1, 1);
        repeat (7) run_word(13'h10c8, 0, 1, 0, 0, last, 0, 1, 1);
        prepare_stage(OUTPUT_DESC, 1, 0, 0, last);
        check(desc_type == FRAME_REFRESH_SYNC, "expected refresh before FORCE");
        cancel_tx = 1;
        repeat (3) begin
            tick(OUTPUT_DESC);
            check(counter_due, "cancelled refresh modified counter");
        end
        discarded++;
        clear = 1;
        tick(OUTPUT_DESC);
        check_cleared();
        idle_inputs();

        prepare_stage(OUTPUT_DESC, 0, 0, 1, last);
        discarded++;
        rst_n = 0;
        #1ns;
        check_cleared(); // асинхронно, до следующего фронта
        tick(IDLE);
        idle_inputs();
        rst_n = 1;

`ifdef SYNTHESIS
        for (int bad = DICT_SIZE; bad < (1 << IW); bad++) begin
            invalid_index(1, index_t'(bad));
            invalid_index(0, index_t'(bad));
        end
`endif

        repeat (400) begin
            bit bypass, hit, admit, bf;
            bypass = ($urandom_range(7) == 0);
            hit = !bypass && $urandom_range(1);
            admit = $urandom_range(1);
            bf = !bypass && !hit && !admit && $urandom_range(1);
            run_word($urandom, bypass, hit, $urandom_range(DICT_SIZE-1), admit,
                     $urandom_range(DICT_SIZE-1), bf, $urandom_range(1),
                     $urandom_range(3), $urandom_range(6));
        end
        tick(IDLE);
        check(taken == frames.sum() + discarded && writes == frames[FRAME_SYNC],
              "unaccounted pop/commit or dictionary write");
        $display("PASS DICT_SIZE=%0d cycles=%0d RAW=%0d KEY=%0d SYNC=%0d REFRESH_SYNC=%0d discarded=%0d",
                 DICT_SIZE, cycles, frames[FRAME_RAW], frames[FRAME_KEY],
                 frames[FRAME_SYNC], frames[FRAME_REFRESH_SYNC], discarded);
        done = 1;
    end
endmodule

module tdl_tx_controller_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    wire [3:0] done;
    bit test_passed;
    tdl_tx_controller_test #(.DICT_SIZE(2))   test_min   (.done(done[0]));
    tdl_tx_controller_test #(.DICT_SIZE(5))   test_small (.done(done[1]));
    tdl_tx_controller_test #(.DICT_SIZE(255)) test_odd   (.done(done[2]));
    tdl_tx_controller_test #(.DICT_SIZE(256)) test_max   (.done(done[3]));

    initial begin
        wait (&done);
        test_passed = 1;
        $display("All TX controller tests passed.");
        $finish;
    end

    initial begin
        #200us;
        $fatal(1, "TX controller timeout, done=%b", done);
    end
endmodule
