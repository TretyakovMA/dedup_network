`ifndef RX_SDR_TRAFFIC_SEQ
`define RX_SDR_TRAFFIC_SEQ
class rx_sdr_traffic_seq extends rx_base_seq;
    `uvm_object_utils(rx_sdr_traffic_seq)

    int num_transactions    = 100;
    int key_probability_pct = 80;

    function new(string name = "rx_sdr_traffic_seq");
        super.new(name);
    endfunction

    task body();
        bit [7:0] valid_keys[$];
        int unsigned key_count = 0;

        repeat (num_transactions) begin
            sdr_transaction tr = sdr_transaction::type_id::create("tr");
            bit send_key = valid_keys.size() != 0 && ($urandom_range(99) < key_probability_pct);

            start_item(tr);
            if (!tr.randomize(frame_type, key, slot, temperature) with {
                solve frame_type before key;
                if (local::send_key) {
                    frame_type == FRAME_KEY;
                    slot == 0;
                    temperature == 0;
                } 
                else {
                    frame_type inside {FRAME_RAW, FRAME_SYNC, FRAME_REFRESH_SYNC};
                    if (frame_type == FRAME_RAW) key == 0;
                }
            })
                `uvm_fatal(get_name(), "Failed to randomize SDR transaction")

            if (tr.frame_type == FRAME_KEY) begin
                key_count++;
                tr.key = valid_keys[$urandom_range(valid_keys.size() - 1)];
            end
            tr.pack_with_crc();
            finish_item(tr);

            if (tr.frame_type inside {FRAME_SYNC, FRAME_REFRESH_SYNC} && !(tr.key inside {valid_keys}))
                valid_keys.push_back(tr.key);
        end

        `uvm_info(get_name(), $sformatf("SDR channel %0d sent %0d frames, KEY=%0d",
                                      num_channel, num_transactions, key_count), UVM_LOW)
    endtask: body
endclass
`endif
