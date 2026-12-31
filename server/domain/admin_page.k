// Cursors contain the last emitted ID. New inserts cannot shift later pages.
namespace admin_page;

struct Page {
    size: i64 = 100,
    before_id: i64 = 9223372036854775807,
    pending: bool = true,
    more: bool = false,
}

fn accepts(size: i64, before_id: i64) -> bool
    ensures bounded: !result || (size > 0 && size <= 200 && before_id > 0)
    ensures valid: size <= 0 || size > 200 || before_id <= 0 || result
{
    return size > 0 && size <= 200 && before_id > 0;
}

fn fetch_count(size: i64) -> i64
    requires valid: size > 0 && size <= 200
    ensures lookahead: result == size + 1
    ensures bounded: result >= 2 && result <= 201
{
    return size + 1;
}
