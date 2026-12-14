`timescale 1ns/1ps

module tdl_tab_hash_tb_top;
    import tx_hash_ref_pkg::ref_hash;

    logic clk;
    logic rst_n;
    logic clear;
    logic in_valid;
    logic in_ready;
    logic [12:0] data_in;
    logic out_valid;
    logic out_ready;
    logic [11:0] h_bf1;
    logic [11:0] h_bf2;
    logic [7:0] h_cms1;
    logic [7:0] h_cms2;

    tdl_tab_hash dut (.*);

    // One exhaustive sweep. At least 16 samples per bin on average.
    localparam int SAMPLE_COUNT = 1 << 13;
    localparam int MAX_BINS = 512;
    localparam int PAIR_COUNT = 6;
    localparam real SIGMA_LIMIT = 8.0;

    int unsigned histogram[4][MAX_BINS];
    int unsigned pair_histogram[PAIR_COUNT][MAX_BINS];
    int unsigned bit_ones[4][12];
    int unsigned observed_samples;
    int quality_failures = 0;
    bit test_passed = 1'b0;
    logic [31:0] traffic_seed = 32'h1357_9BDF;

    function automatic logic [31:0] next_random(input logic [31:0] state);
        logic [31:0] value;
        value = state ^ (state << 13);
        value = value ^ (value >> 17);
        return value ^ (value << 5);
    endfunction

    function automatic string hash_name(input int index);
        case (index)
            0: return "BF1";
            1: return "BF2";
            2: return "CMS1";
            3: return "CMS2";
            default: $fatal(1, "Invalid hash index");
        endcase
    endfunction

    task automatic clear_statistics;
        foreach (histogram[h, b]) histogram[h][b] = 0;
        foreach (pair_histogram[p, b]) pair_histogram[p][b] = 0;
        foreach (bit_ones[h, b]) bit_ones[h][b] = 0;
        observed_samples = 0;
    endtask

    // Called on the accepting edge, before the DUT registers its next result.
    task automatic record_output;
        int unsigned values[4];
        int pair_index;
        int bin_index;
        if ($isunknown({h_bf1, h_bf2, h_cms1, h_cms2}))
            $fatal(1, "Unknown hash at output handshake");
        values[0] = int'(h_bf1);
        values[1] = int'(h_bf2);
        values[2] = int'(h_cms1);
        values[3] = int'(h_cms2);
        foreach (values[h]) begin
            histogram[h][values[h] & (MAX_BINS-1)]++;
            for (int bit_index = 0; bit_index < (h < 2 ? 12 : 8); bit_index++)
                bit_ones[h][bit_index] += (values[h] >> bit_index) & 1;
        end
        pair_index = 0;
        for (int first = 0; first < 4; first++) begin
            for (int second = first + 1; second < 4; second++) begin
                // 16 x 16 joint bins for each pair of hashes.
                bin_index = ((values[first] & 15) << 4) | (values[second] & 15);
                pair_histogram[pair_index][bin_index]++;
                pair_index++;
            end
        end
        observed_samples++;
    endtask

    task automatic check_histogram(
        input string label,
        input int unsigned counts[MAX_BINS],
        input int bin_count,
        input int sample_count
    );
        real expected_count;
        real chi_square;
        real chi_limit;
        real delta;
        real max_deviation;
        real bin_limit;
        int unsigned total;
        int unsigned min_count;
        int unsigned max_count;
        int empty_bins;
        expected_count = real'(sample_count) / real'(bin_count);
        chi_limit = real'(bin_count - 1) + SIGMA_LIMIT * $sqrt(2.0 * (bin_count - 1));
        bin_limit = SIGMA_LIMIT * $sqrt(expected_count * (1.0 - 1.0 / bin_count));
        chi_square = 0.0;
        max_deviation = 0.0;
        total = 0;
        min_count = sample_count;
        max_count = 0;
        empty_bins = 0;
        for (int bin_index = 0; bin_index < bin_count; bin_index++) begin
            total += counts[bin_index];
            if (counts[bin_index] < min_count) min_count = counts[bin_index];
            if (counts[bin_index] > max_count) max_count = counts[bin_index];
            if (counts[bin_index] == 0) empty_bins++;
            delta = real'(counts[bin_index]) - expected_count;
            chi_square += delta * delta / expected_count;
            if (delta < 0.0) delta = -delta;
            if (delta > max_deviation) max_deviation = delta;
        end
        if (total != sample_count)
            $fatal(1, "%s histogram total=%0d expected=%0d", label, total, sample_count);
        $display("QUALITY %s N=%0d bins=%0d mean=%0.2f min=%0d max=%0d empty=%0d chi2=%0.2f limit=%0.2f max_delta=%0.2f limit=%0.2f",
                 label, sample_count, bin_count, expected_count, min_count, max_count,
                 empty_bins, chi_square, chi_limit, max_deviation, bin_limit);
        if (chi_square > chi_limit || max_deviation > bin_limit) begin
            quality_failures++;
            $display("QUALITY_FAIL %s nonuniform histogram", label);
        end
    endtask

    task automatic check_statistics(input string dataset_name, input int sample_count);
        real bit_limit;
        real delta;
        real max_bit_deviation;
        int pair_index;
        if (observed_samples != sample_count)
            $fatal(1, "%s received=%0d expected=%0d", dataset_name, observed_samples, sample_count);
        bit_limit = SIGMA_LIMIT * $sqrt(real'(sample_count) * 0.25);
        for (int h = 0; h < 4; h++) begin
            check_histogram({dataset_name, "/", hash_name(h), h < 2 ? "_low9" : "_full"}, histogram[h],
                            h < 2 ? MAX_BINS : 256, sample_count);
            max_bit_deviation = 0.0;
            for (int b = 0; b < (h < 2 ? 12 : 8); b++) begin
                delta = real'(bit_ones[h][b]) - real'(sample_count) / 2.0;
                if (delta < 0.0) delta = -delta;
                if (delta > max_bit_deviation) max_bit_deviation = delta;
                if (delta > bit_limit) begin
                    quality_failures++;
                    $display("QUALITY_FAIL %s/%s bit=%0d ones=%0d limit=%0.2f",
                             dataset_name, hash_name(h), b, bit_ones[h][b], bit_limit);
                end
            end
            $display("QUALITY_BITS %s/%s max_delta=%0.2f limit=%0.2f",
                     dataset_name, hash_name(h), max_bit_deviation, bit_limit);
        end
        pair_index = 0;
        for (int first = 0; first < 4; first++) begin
            for (int second = first + 1; second < 4; second++) begin
                check_histogram({dataset_name, "/", hash_name(first), "_", hash_name(second), "_low4"},
                                pair_histogram[pair_index], 256, sample_count);
                pair_index++;
            end
        end
    endtask

    initial begin
        #500000;
        $fatal(1, "tdl_tab_hash test timed out");
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    typedef logic [39:0] hashes_t;
    bit expected_valid, accepted;
    hashes_t expected_hashes;
    logic [12:0] expected_sample;

    function automatic hashes_t reference_hashes(input logic [12:0] sample);
        return {ref_hash(sample, 0), ref_hash(sample, 1),
                8'(ref_hash(sample, 2)), 8'(ref_hash(sample, 3))};
    endfunction

    task automatic check_hashes(input hashes_t expected);
        if ({h_bf1, h_bf2, h_cms1, h_cms2} !== expected)
            $fatal(1, "At %t sample=%h hashes=%h expected=%h", $time, expected_sample,
                   {h_bf1, h_bf2, h_cms1, h_cms2}, expected);
    endtask

    // Check both sides of the edge: handshakes are masked immediately, storage clears on clk.
    task automatic cycle(input bit send, input logic [12:0] word, input bit ready,
                         input bit flush = 0, input bit reset = 0, input bit collect = 0);
        bit active, can_accept;
        @(negedge clk);
        rst_n     = !reset;
        clear     = flush;
        in_valid  = send;
        data_in   = word;
        out_ready = ready;
        active = !reset && !flush;
        can_accept = active && (!expected_valid || ready);
        #1;
        if ({in_ready, out_valid} !== {can_accept, active && expected_valid})
            $fatal(1, "At %t word=%h reset=%b clear=%b ready/valid=%b expected=%b",
                   $time, word, reset, flush, {in_ready, out_valid}, {can_accept, active && expected_valid});
        accepted = send && can_accept;
        if (expected_valid)
            check_hashes(expected_hashes);

        @(posedge clk);
        if (collect && out_valid && out_ready)
            record_output();
        if (!active) begin
            expected_valid = 0;
            expected_hashes = '0;
        end else begin
            if (ready)
                expected_valid = 0;
            if (accepted) begin
                expected_valid = 1;
                expected_sample = word;
                expected_hashes = reference_hashes(word);
            end
        end
        #1;
        if (out_valid !== expected_valid)
            $fatal(1, "At %t word=%h out_valid=%b expected=%b", $time, word, out_valid, expected_valid);
        if (expected_valid || !active)
            check_hashes(expected_hashes);
    endtask

    task automatic test_handshake();
        // Clear an occupied register by hardware reset before the pending transfer.
        cycle(1, 13'h1234, 0);
        check_hashes(40'h2D4_660_66_0D);
        cycle(0, '1, 0);
        cycle(1, '1, 1, 0, 1);
        cycle(0, '0, 1);

        // T0..T4 from the specification: two stalls, replacement, then drain.
        cycle(1, 13'h10C8, 1);
        check_hashes(40'h2B6_DE3_E4_64);
        repeat (2) cycle(1, '0, 0);
        cycle(1, '0, 1);
        check_hashes(40'hDE8_36E_A0_AF);
        cycle(0, '0, 1);

        // Cancel at T1 with the consumer stalled, then at T3 with both parties ready.
        cycle(1, 13'h10C8, 1);
        cycle(1, '0, 0, 1);
        cycle(0, '0, 0);
        cycle(1, 13'h10C8, 1);
        repeat (2) cycle(1, '0, 0);
        cycle(1, '0, 1, 1);
        cycle(0, '0, 1);

        // An empty register must also reject input during clear or overlapping resets.
        cycle(1, '1, 1, 1);
        cycle(1, '1, 1, 1, 1);
        cycle(1, 13'h1FFF, 0);
        check_hashes(40'h6F8_823_AB_23);
        cycle(0, '0, 1);
    endtask

    initial begin
        rst_n = 1'b0;
        clear = 1'b0;
        in_valid = 1'b0;
        data_in = '0;
        out_ready = 1'b0;

        repeat (2) @(posedge clk);
        #1;
        if ({out_valid, in_ready} !== 2'b00)
            $fatal(1, "Reset did not block both channels");
        check_hashes('0);
        if (tdl_tab_hash_pkg::TABLE_VERSION != 2 || tdl_tab_hash_pkg::TABLE_SEED !== 32'h5444_4C06)
            $fatal(1, "Unexpected TinyLFU hash table version or seed");
        test_handshake();

        // Compare each registered result against the former four-byte hash.
        clear_statistics();
        for (int sample = 0; sample < SAMPLE_COUNT; sample++)
            cycle(1, 13'(sample), 1, 0, 0, 1);
        cycle(0, '0, 1, 0, 0, 1);
        check_statistics("all_samples", SAMPLE_COUNT);
        $display("PASS: all 8192 samples x 4 hashes match zero-extended 32-bit v2");

        // Random stalls and bubbles. Hold the input stable until accepted.
        void'($value$plusargs("HASH_SEED=%h", traffic_seed));
        if (traffic_seed == 0)
            $fatal(1, "HASH_SEED must be nonzero for xorshift32");
        $display("HASH_TRAFFIC seed=%08h", traffic_seed);
        repeat (4096) begin
            logic [12:0] sample;
            bit send;
            traffic_seed = next_random(traffic_seed);
            sample = traffic_seed[12:0];
            send = traffic_seed[13];
            do begin
                traffic_seed = next_random(traffic_seed);
                cycle(send, sample, traffic_seed[0]);
            end while (send && !accepted);
        end
        cycle(0, '0, 1);
        if (quality_failures != 0)
            $fatal(1, "HASH QUALITY FAILED: %0d checks", quality_failures);
        test_passed = 1'b1;
        $display("PASS: tdl_tab_hash reset, clear, backpressure, golden vectors and hash quality");
        $finish;
    end
endmodule
