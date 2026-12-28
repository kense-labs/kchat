namespace mobile_trade;
import std;
import json;
import ktrade_core;
import kense_plugin_protocol;
import src.domain.message;
import src.domain.chat_links;
import src.application.chat_state;
import src.infrastructure.ws_client;
import src.application.trade_analysis;

const SYMBOLS: const u8[:][4] = ["BTCUSDT","ETHUSDT","SOLUSDT","ETH-PERP"];
const FRAMES: const u8[:][4] = ["15m","1h","4h","1D"];

fn link(st: const chat_state::KChatState&, out: u8[>..]&) {
    var rec = kplugin::TradeRecipe { .. };
    chat_state::build_active_trade_recipe(st,rec);
    kplugin::encode_trade_deeplink(rec,out);
}

struct Chart {
    bars: kt_model::OHLCV[..240] = [],
    ema: f64[..240] = [],
    rsi: f64[..240] = [],
    macd: f64[..240] = [],
    signal: f64[..240] = [],
    volume: f64[..24] = [],
    first: i64 = 192,
    count: i64 = 48,
    decimals: i32 = 2,
    owner: u8[..128] = "",
    target: u8[..128] = "",
    channel: i32 = 0,
}

fn reset_account(c: Chart&, st: chat_state::KChatState&) {
    c = Chart { .. };
    st.trade_symbol = "BTCUSDT";
    st.trade_tf = "1h";
    st.trade_source = "DEMO FIXTURE";
    st.trade_ind_ema = true;
    st.trade_ind_rsi = true;
    st.trade_ind_macd = false;
    st.trade_ind_vpvr = false;
    st.trade_dirty = true;
    st.trade_last_price.clear();
    st.trade_last_rsi.clear();
    st.trade_last_trend = "NEUTRAL";
    st.trade_backtest_sum.clear();
    st.trade_deeplink.clear();
    st.trade_drawer_open = false;
    st.trade_share_req = false;
    st.trade_pine_run_req = false;
}

fn window_start(requested: i64, count: i64) -> i64
    requires zoom: count == 24 || count == 48 || count == 96
    ensures visible: result >= 0 && result+count <= 240
    ensures left: requested >= 0 || result == 0
    ensures right: requested <= 240-count || result == 240-count
    ensures inside: requested < 0 || requested > 240-count || result == requested
{
    if requested < 0 { return 0; }
    if requested > 240-count { return 240-count; }
    return requested;
}

fn shareable(active: bool, same: bool, ready: bool, online: bool, demo: bool, muted: bool) -> bool
    ensures exact: result == (active && same && ready && (online || demo) && !muted)
{
    return active && same && ready && (online || demo) && !muted;
}

fn can_share(chart: const Chart&, st: const chat_state::KChatState&, online: bool) -> bool {
    return shareable(st.session.active && st.has_active_conv && chart.owner.len > 0 && chart.target.len > 0,
        chart.owner[..] == st.session.user_id[..] && chart.target[..] == st.active_target[..] && chart.channel == st.active_ch_type,
        chart.bars.len == 240 && !st.trade_dirty,online,st.demo,chat_state::current_speech_limit(st,ws_client::now_ms()) != 0);
}

// A message supplies data only. Never open a sender-provided action URL or run a supplied script.
fn decode(raw: const u8[:], card: kplugin::PluginCardEnvelope&) -> bool {
    if !kplugin::decode_card_envelope(raw,card) || card.plugin_id[..] != "kense.ktrade" ||
       (card.card_type[..] != "trade.chart" && card.card_type[..] != "trade.ta" && card.card_type[..] != "trade.quote") { return false; }
    // The generic codec allows an absent recipe and falls back to BTC. Require an explicit valid pair.
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, _ = json::parse(raw,nodes,decoded);
    let recipe = json::member(root,"recipe");
    let sym, ok = json::as_string(json::member(recipe,"symbol"));
    let tf, valid = json::as_string(json::member(recipe,"tf"));
    var norm: u8[..32] = "";
    return ok && valid && kplugin::normalize_symbol(sym,norm) && norm[..] == card.recipe.symbol[..] &&
        kplugin::is_timeframe_token(tf) && kplugin::is_timeframe_token(card.recipe.timeframe[..]);
}

fn viewport(c: Chart&, first: i64, count: i64) {
    if c.bars.len != 240 || (count != 24 && count != 48 && count != 96) { return; }
    c.first = window_start(first,count);
    c.count = count;
    var profile = kt_ind::VpvrProfile { .. };
    kt_ind::build_vpvr_profile(c.bars[..],c.first,c.first+count-1,24,0.70,profile);
    c.volume.clear();
    if profile.valid && profile.max_total > 0.0 {
        for row in profile.rows { c.volume.push((row.up+row.down)/profile.max_total); }
    }
}

fn refresh(c: Chart&, st: chat_state::KChatState&) {
    st.trade_dirty = true;
    st.trade_backtest_sum.clear();
    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars(st.trade_symbol[..],st.trade_tf[..],240,bars);
    c.bars.clear();
    if bars.len == 240 { c.bars.append(bars[..]); }
    if c.bars.len != 240 { return; }
    let info = kt_data::find_symbol_info(st.trade_symbol[..]);
    c.decimals = info.decimals;
    var close: f64[>..] = [];
    var fast: f64[>..] = [];
    var slow: f64[>..] = [];
    kt_ind::extract_close(c.bars[..],close);
    var values: f64[>..] = [];
    kt_ind::ta_ema(close[..],20,values);
    c.ema.clear(); c.ema.append(values[..]);
    kt_ind::ta_rsi(close[..],14,values);
    c.rsi.clear(); c.rsi.append(values[..]);
    kt_ind::ta_ema(close[..],12,fast);
    kt_ind::ta_ema(close[..],26,slow);
    c.macd.clear();
    for i in close.len {
        if i < 25 { c.macd.push(kt_ind::TA_NAN); }
        else { c.macd.push(fast[i]-slow[i]); }
    }
    kt_ind::ta_ema(c.macd[..],9,values);
    c.signal.clear(); c.signal.append(values[..]);
    viewport(c,240-c.count,c.count);
    trade_analysis::update_hud_metrics(c.bars[..],c.decimals,"DEMO FIXTURE",st);
    st.trade_dirty = false;
}

fn open_chart(c: Chart&, st: chat_state::KChatState&, index: i64) -> bool {
    if !st.session.active || !st.has_active_conv || index < -1 { return false; }
    if index >= 0 {
        if index >= st.messages.len { return false; }
        let m = st.messages[index];
        var card = kplugin::PluginCardEnvelope { .. };
        if !chat_state::in_current_chat(st,m) || m.is_recalled || m.msg_type[..] != message::MSG_CARD ||
           !decode(m.raw_content[..],card) || !chat_state::open_trade_from_card_json(st,m.raw_content[..],false) { return false; }
    }
    c.owner = st.session.user_id;
    c.target = st.active_target;
    c.channel = st.active_ch_type;
    refresh(c,st);
    return !st.trade_dirty;
}

fn backtest(c: const Chart&, st: chat_state::KChatState&) {
    if c.bars.len != 240 || st.trade_dirty { return; }
    var arena = kt_model::IndicatorArena { .. };
    var inst = kt_model::IndicatorInstance { overlay: true, is_script: true, .. };
    var report = kt_script::BacktestReport { .. };
    var inputs: kt_script::PineInputSpec[8] = [kt_script::PineInputSpec { .. }; 8];
    var count: i64 = 0;
    let diag = kt_script::run_pine_script_sandboxed(trade_analysis::DEFAULT_PINE_STRAT,c.bars[..],
        kt_script::PineLimits { .. },inst,arena,report,inputs,count);
    trade_analysis::summarize(st,diag,report);
}

// Only ordinary message text is actionable. Exclude dollar signs inside URLs
// without changing code-span boundaries or token positions in the original.
fn cashtags(m: const chat_state::ChatMessage&, out: kplugin::CashtagList&) -> i64 {
    out.count = 0;
    if m.is_recalled || m.msg_type[..] != message::MSG_TEXT || find(m.text[..],"$") < 0 { return 0; }
    if find(m.text[..],"http") < 0 { return kplugin::extract_cashtags(m.text[..],out); }
    var text = m.text;
    var cursor: i64 = 0;
    var start: i64 = 0;
    var end: i64 = 0;
    while chat_links::next_link(m.text[..],cursor,start,end) {
        if start < cursor || end <= start || end > text.len { return 0; }
        for i in start..end { text[i] = ' '; }
        cursor = end;
    }
    return kplugin::extract_cashtags(text[..],out);
}

fn tag_height(count: i64) -> i32
    ensures none: (count >= 1 && count <= 3) || result == 0
    ensures single_row: (count != 1 && count != 2) || result == 48
    ensures two_rows: count != 3 || result == 96
    ensures bounded: result >= 0 && result <= 96
{
    if count == 3 { return 96; }
    if count == 1 || count == 2 { return 48; }
    return 0;
}

fn valid_tag(slot: i64, count: i64, current: bool, selecting: bool) -> bool
    ensures exact: result == (current && !selecting && slot >= 0 && slot < count && count <= 3)
    ensures bounds: !result || (slot >= 0 && slot < 3)
{
    return current && !selecting && slot >= 0 && slot < count && count <= 3;
}

fn resolve_tag(st: const chat_state::KChatState&, index: i64, slot: i64, selecting: bool, symbol: u8[>..]&) -> bool {
    symbol.clear();
    if !st.session.active || !st.has_active_conv || index < 0 || index >= st.messages.len { return false; }
    let m = st.messages[index];
    var tags = kplugin::CashtagList { .. };
    let count = cashtags(m,tags);
    if !valid_tag(slot,count,chat_state::in_current_chat(st,m),selecting) { return false; }
    symbol.append(tags.symbols[slot][..]);
    return true;
}
