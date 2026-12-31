namespace push_registration;

struct Registration {
    available: bool = false,
    enabled: bool = false,
    bound: bool = false,
    needs_delete: bool = false,
    owner: u8[..64] = "",
    registration_id: u8[..24] = "",
    status: u8[..32] = "",
    token: u8[..4096] = "",
    pending: u8[..4096] = "",
    session: i64 = 0,
    request: i64 = 0,
    deadline_ms: i64 = 0,
    poll_ms: i64 = 0,
    delay_ms: i64 = 0,
}

fn registration_byte(c: u8) -> bool
    ensures alphanumeric: result == ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'))
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

fn valid_registration_id(id: const u8[:]) -> bool
    ensures valid_bytes: result == (id.len == 24 && forall(j in 0..id.len)
        ((id[j] >= '0' && id[j] <= '9') || (id[j] >= 'A' && id[j] <= 'Z') ||
         (id[j] >= 'a' && id[j] <= 'z')))
{
    if id.len != 24 { return false; }
    for i in id.len
        invariant id.len == 24
        invariant forall(j in 0..i)
            ((id[j] >= '0' && id[j] <= '9') || (id[j] >= 'A' && id[j] <= 'Z') ||
             (id[j] >= 'a' && id[j] <= 'z'))
    {
        if !registration_byte(id[i]) { return false; }
    }
    return true;
}

// The host can revoke consent or rotate its token while a POST is in flight.
fn may_publish(persisted: bool, valid_id: bool, consent: bool, owner_matches: bool,
               ready: bool, token_matches: bool) -> bool
    ensures persisted_id: !result || (persisted && valid_id)
    ensures current_owner: !result || (consent && owner_matches)
    ensures current_token: !result || (ready && token_matches)
    ensures publishable: !persisted || !valid_id || !consent || !owner_matches || !ready || !token_matches || result
{
    return persisted && valid_id && consent && owner_matches && ready && token_matches;
}

fn may_bind(active: bool, consent: bool, ready: bool, muted: bool, token_bytes: i64) -> bool
    ensures opted_in: !result || (active && consent && ready && !muted)
    ensures complete: !result || (token_bytes > 0 && token_bytes <= 4096)
    ensures eligible: !active || !consent || !ready || muted || token_bytes <= 0 || token_bytes > 4096 || result
{
    return active && consent && ready && !muted && token_bytes > 0 && token_bytes <= 4096;
}

fn current_reply(active: bool, session: i64, reply_session: i64, pending: i64, received: i64) -> bool
    ensures current: !result || (active && session == reply_session && pending > 0 && pending == received)
    ensures matching: !active || session != reply_session || pending <= 0 || pending != received || result
{
    return active && session == reply_session && pending > 0 && pending == received;
}
