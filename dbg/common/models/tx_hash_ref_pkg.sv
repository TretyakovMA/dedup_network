// Независимый эталон TinyLFU v2 для модульных стендов и UVM.
// Сохраняет прежнюю четырёхбайтовую формулу и не читает таблицы DUT.
package tx_hash_ref_pkg;
    function automatic logic [11:0] ref_hash(input logic [12:0] sample, input int hash_index);
        logic [31:0] word, value;
        logic [11:0] result;
        word = {19'b0, sample};
        result = '0;
        for (int b = 0; b < 4; b++) begin
            value = 32'h5444_4C06
                  ^ ((hash_index + 1) * 32'h9E37_79B9)
                  ^ ((b + 1) * 32'h85EB_CA6B)
                  ^ ((int'(word[8*b +: 8]) + 1) * 32'hC2B2_AE35);
            value = (value ^ (value >> 16)) * 32'h85EB_CA6B;
            value = (value ^ (value >> 13)) * 32'hC2B2_AE35;
            value = value ^ (value >> 16);
            result ^= value[11:0];
        end
        return result;
    endfunction
endpackage
