`ifndef TDL_TAB_HASH_PKG
`define TDL_TAB_HASH_PKG
// Общие таблицы TinyLFU и функции детерминированной генерации.
package tdl_tab_hash_pkg;
    localparam logic [31:0] TABLE_SEED = 32'h5444_4C06;
    localparam integer TABLE_VERSION = 2;

    typedef logic [11:0] bf_lo_t  [0:255];
    typedef logic [11:0] bf_hi_t  [0:31];
    typedef logic [7:0]  cms_lo_t [0:255];
    typedef logic [7:0]  cms_hi_t [0:31];

    function automatic logic [31:0] mix32(input logic [31:0] value);
        logic [31:0] mixed;
        begin
            mixed = value;
            mixed = mixed ^ (mixed >> 16);
            mixed = mixed * 32'h85EB_CA6B;
            mixed = mixed ^ (mixed >> 13);
            mixed = mixed * 32'hC2B2_AE35;
            mixed = mixed ^ (mixed >> 16);
            mix32 = mixed;
        end
    endfunction

    // Исходная формула версии 2. Все функции пакета вычисляются при elaboration.
    function automatic logic [31:0] table_entry(input int hash_index, byte_index, entry);
        return mix32(TABLE_SEED
            ^ ((hash_index + 1) * 32'h9E37_79B9)
            ^ ((byte_index + 1) * 32'h85EB_CA6B)
            ^ ((entry + 1) * 32'hC2B2_AE35));
    endfunction

    // Для всех измерений старшие байты прежнего слова были нулевыми.
    // Их постоянный вклад включён в каждую запись таблицы старших пяти бит.
    function automatic logic [31:0] folded_entry(input int hash_index, entry);
        return table_entry(hash_index, 1, entry)
             ^ table_entry(hash_index, 2, 0)
             ^ table_entry(hash_index, 3, 0);
    endfunction

    function automatic bf_lo_t make_bf_lo(input int h);
        for (int i = 0; i < 256; i++)
            make_bf_lo[i] = 12'(table_entry(h, 0, i));
    endfunction

    function automatic bf_hi_t make_bf_hi(input int h);
        for (int i = 0; i < 32; i++)
            make_bf_hi[i] = 12'(folded_entry(h, i));
    endfunction

    function automatic cms_lo_t make_cms_lo(input int h);
        for (int i = 0; i < 256; i++)
            make_cms_lo[i] = 8'(table_entry(h, 0, i));
    endfunction

    function automatic cms_hi_t make_cms_hi(input int h);
        for (int i = 0; i < 32; i++)
            make_cms_hi[i] = 8'(folded_entry(h, i));
    endfunction

    localparam bf_lo_t BF1_LO = make_bf_lo(0);
    localparam bf_hi_t BF1_HI = make_bf_hi(0);
    localparam bf_lo_t BF2_LO = make_bf_lo(1);
    localparam bf_hi_t BF2_HI = make_bf_hi(1);
    localparam cms_lo_t CMS1_LO = make_cms_lo(2);
    localparam cms_hi_t CMS1_HI = make_cms_hi(2);
    localparam cms_lo_t CMS2_LO = make_cms_lo(3);
    localparam cms_hi_t CMS2_HI = make_cms_hi(3);
endpackage
`endif
