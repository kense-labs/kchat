namespace interceptor;

fn valid_rule(name_size: i64, keyword_size: i64, block_all: bool) -> bool
    ensures named: !result || (name_size >= 1 && name_size <= 128)
    ensures explicit: !result || (block_all && keyword_size == 0) ||
                     (!block_all && keyword_size >= 1 && keyword_size <= 128)
    ensures all: !block_all || keyword_size != 0 || name_size < 1 || name_size > 128 || result
    ensures keyword: block_all || keyword_size < 1 || keyword_size > 128 || name_size < 1 || name_size > 128 || result
{
    if name_size < 1 || name_size > 128 { return false; }
    return if block_all { keyword_size == 0 } else { keyword_size >= 1 && keyword_size <= 128 };
}
