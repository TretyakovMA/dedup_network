`ifndef AXIS_TRANSACTION
`define AXIS_TRANSACTION
class axis_transaction extends uvm_sequence_item;
    `uvm_object_utils(axis_transaction)

    function new(string name = "axis_transaction");
        super.new(name);
    endfunction

    bit[31:0] data;
    bit[7:0]  tid;

    function void do_copy(uvm_object rhs);
        axis_transaction copied;
        if(!$cast(copied, rhs))
            `uvm_fatal(get_name(), "Failed to cast rhs to axis_transaction")
        super.do_copy(rhs);

        this.data = copied.data;
        this.tid  = copied.tid;
    endfunction

    function axis_transaction clone_me();
        axis_transaction clone;
        uvm_object       tmp;
        
        tmp = this.clone();
        $cast(clone, tmp);
        return clone;
    endfunction

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        axis_transaction other;
        bit same;

        if (rhs == null || !$cast(other, rhs))
            return 0;

        same = super.do_compare(rhs, comparer);
        same &= comparer.compare_field_int("data", data, other.data, $bits(data));
        same &= comparer.compare_field_int("tid", tid, other.tid, $bits(tid));
        return same;
    endfunction

    function string convert2string();
        return $sformatf("axis_data = %h, tid = %h", data, tid);
    endfunction: convert2string
endclass
`endif
