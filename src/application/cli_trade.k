namespace cli_trade;
import std;
import json;
import time;
import ktrade_core;
import kense_plugin_protocol;
import src.domain.json_codec;
import src.domain.message;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;
import src.application.cli_messages;

fn build_ta_card_and_json(sym_in: const u8[:], tf_in: const u8[:], card_type: const u8[:], wire_out: u8[>..]&, data_out: u8[>..]&) -> bool {
    var sym: u8[..32] = "BTCUSDT";
    if sym_in.len > 0 { let _ = kplugin::normalize_symbol(sym_in, sym); }
    var tf: u8[..16] = "1h";
    if tf_in.len > 0 { kplugin::normalize_timeframe(tf_in, tf); }

    var bars: kt_model::OHLCV[>..] = [];
    kt_data::generate_fixture_bars(sym[..], tf[..], 240, bars);
    if bars.len < 2 { return false; }

    let last = bars[bars.len - 1];
    let info = kt_data::find_symbol_info(sym[..]);
    var closes: f64[>..] = [];
    kt_ind::extract_close(bars[..], closes);
    var rsi: f64[>..] = [];
    var e20: f64[>..] = [];
    kt_ind::ta_rsi(closes[..], 14, rsi);
    kt_ind::ta_ema(closes[..], 20, e20);
    var rval: f64 = 50.0;
    var i = rsi.len - 1;
    while i >= 0 { if kt_ind::is_valid_val(rsi[i]) { rval = rsi[i]; break; } i -= 1; }
    var e20v = last.close;
    var j = e20.len - 1;
    while j >= 0 { if kt_ind::is_valid_val(e20[j]) { e20v = e20[j]; break; } j -= 1; }

    var ps: u8[>..] = []; kt_format::format_price(ps, last.close, info.decimals);
    var rs: u8[>..] = []; kt_format::format_fixed(rs, rval, 1);
    var es: u8[>..] = []; kt_format::format_price(es, e20v, info.decimals);
    let trend = if last.close >= e20v { "BULLISH" } else { "BEARISH" };

    var env = kplugin::PluginCardEnvelope { version: kplugin::CARD_SCHEMA_V1, generated_at_ms: ws_client::now_ms(), .. };
    kplugin::copy_trunc_str64(env.plugin_id, "kense.ktrade");
    kplugin::copy_trunc_str32(env.card_type, card_type);
    kplugin::copy_trunc_str32(env.source_badge, "DEMO FIXTURE");
    kplugin::copy_trunc_str96(env.title, str(sym[..], " ", tf[..], " · ", trend));
    kplugin::copy_trunc_str128(env.subtitle, str("Price ", ps[..], " | RSI ", rs[..], " | EMA20 ", es[..]));
    kplugin::copy_trunc_str256(env.summary, "Computed locally by KChat KTrade pure-K analytics core.");
    let tone = if last.close >= e20v { kplugin::TONE_BULL } else { kplugin::TONE_BEAR };
    let _ = kplugin::card_add_metric(env, "Price", ps[..], tone);
    let _ = kplugin::card_add_metric(env, "RSI(14)", rs[..], kplugin::TONE_NEUTRAL);
    let _ = kplugin::card_add_metric(env, "EMA20", es[..], tone);
    env.recipe.symbol = sym;
    env.recipe.timeframe = tf;
    let _ = kplugin::recipe_add_indicator(env.recipe, "ema");
    let _ = kplugin::recipe_add_indicator(env.recipe, "rsi");
    var dl: u8[>..] = []; kplugin::encode_trade_deeplink(env.recipe, dl);
    let _ = kplugin::card_add_action(env, "open_chart", "Open Chart", "open_chart", dl[..]);
    let _ = kplugin::card_add_action(env, "open_ide", "Open in KStudio", "open_kstudio", dl[..]);

    if !kplugin::encode_card_envelope(env, wire_out) { return false; }
    data_out.clear();
    data_out.append("{\"symbol\":"); json::format_string(data_out, sym[..]);
    data_out.append(",\"tf\":"); json::format_string(data_out, tf[..]);
    data_out.append(",\"price\":"); json::format_string(data_out, ps[..]);
    data_out.append(",\"rsi14\":"); json::format_string(data_out, rs[..]);
    data_out.append(",\"ema20\":"); json::format_string(data_out, es[..]);
    data_out.append(",\"trend\":"); json::format_string(data_out, trend);
    data_out.append(",\"card\":"); data_out.append(wire_out[..]);
    data_out.push('}');
    return true;
}

fn execute(op: const u8[:], input: const u8[:], saved: const preferences::SavedSession&,
           out: u8[>..]&, err: u8[>..]&) -> bool {
    var sym: u8[>..] = []; if !json_codec::body_str(input, "symbol", sym) || sym.len == 0 { sym.append("BTCUSDT"); }
    var tf: u8[>..] = []; if !json_codec::body_str(input, "tf", tf) || tf.len == 0 { tf.append("1h"); }
    var wire: u8[>..] = [];

    if op == "trade.quote" || op == "trade.ta" {
        return build_ta_card_and_json(sym[..], tf[..], if op == "trade.quote" { "trade.quote" } else { "trade.ta" }, wire, out);
    }

    if op == "trade.backtest" {
        var norm_s: u8[..32] = "BTCUSDT";
        let _ = kplugin::normalize_symbol(sym[..], norm_s);
        var norm_tf: u8[..16] = "1h";
        kplugin::normalize_timeframe(tf[..], norm_tf);
        var script: u8[>..] = [];
        if !json_codec::body_str(input, "script", script) || script.len == 0 {
            script.append("strategy(\"EMA Cross\", overlay=true)\nfast = ta.ema(close, 9)\nslow = ta.ema(close, 21)\nplot(fast, color=#22C55E)\nstrategy.entry(\"L\", strategy.long, when=ta.crossover(fast, slow))\nstrategy.close(\"L\", when=ta.crossunder(fast, slow))");
        }
        var bars: kt_model::OHLCV[>..] = [];
        kt_data::generate_fixture_bars(norm_s[..], norm_tf[..], 260, bars);
        var arena = kt_model::IndicatorArena { .. };
        var inst = kt_model::IndicatorInstance { overlay: true, is_script: true, .. };
        var rep = kt_script::BacktestReport { .. };
        var ins: kt_script::PineInputSpec[8] = [kt_script::PineInputSpec { .. }; 8];
        var inc: i64 = 0;
        let diag = kt_script::run_pine_script_sandboxed(script[..], bars[..], kt_script::PineLimits { .. }, inst, arena, rep, ins, inc);
        if !diag.ok {
            err.clear(); err.append(diag.message[..]);
            return false;
        }
        out.clear();
        out.append("{\"symbol\":"); json::format_string(out, norm_s[..]);
        out.append(",\"tf\":"); json::format_string(out, norm_tf[..]);
        out.append(",\"totalTrades\":"); format(out, rep.total_trades);
        out.append(",\"netPnlPct\":"); kt_format::format_fixed(out, rep.net_pnl_pct, 2);
        out.append(",\"winRatePct\":"); kt_format::format_fixed(out, rep.win_rate_pct, 2);
        out.push('}');
        return true;
    }

    if op == "trade.send_card" {
        var target: u8[>..] = [];
        var chan: u8[>..] = [];
        let _ = json_codec::body_str(input, "target", target);
        let _ = json_codec::body_str(input, "channel", chan);
        if target.len == 0 || (chan[..] != "private" && chan[..] != "group") {
            err.clear(); err.append("Specify target and channel ('private' or 'group')");
            return false;
        }
        var data_buf: u8[>..] = [];
        if !build_ta_card_and_json(sym[..], tf[..], "trade.chart", wire, data_buf) {
            err.clear(); err.append("Failed to construct trade card");
            return false;
        }
        let addr = if saved.ws_host.len > 0 { saved.ws_host[..] } else { saved.server_url[..] };
        var wsc = ws_client::WsClient { .. };
        defer ws_client::disconnect(wsc);
        var cerr: u8[>..] = [];
        let dev = str("kchat-cli-trade-", time::wall_ns());
        if !ws_client::connect(wsc, addr, saved.app_key[..], saved.kchat_token[..], dev, cerr) {
            err.clear(); err.append("WebSocket connect failed");
            return false;
        }
        var ack = ws_client::WsEvent { .. };
        if !cli_messages::await_event(wsc, ws_client::EV_CONNECTED, saved.user_id[..], ack, err) {
            return false;
        }
        let topic = if chan[..] == "group" { "g_msg" } else { "p_msg" };
        var cuid: u8[>..] = []; format(cuid, "kc-trade-", time::wall_ns());
        if !ws_client::publish(wsc, topic, target[..], message::MSG_CARD, wire[..], 3, cuid[..]) {
            err.clear(); err.append("WebSocket publish failed");
            return false;
        }
        if !cli_messages::await_event(wsc, ws_client::EV_PUBLISH_ACK, cuid[..], ack, err) {
            return false;
        }
        out.clear();
        out.append("{\"sent\":true,\"msgType\":\"kchat:card\",\"target\":");
        json::format_string(out, target[..]);
        out.append(",\"msgId\":");
        json::format_string(out, ack.msg_id[..]);
        out.append(",\"card\":");
        out.append(wire[..]);
        out.push('}');
        return true;
    }

    err.clear(); err.append("Unknown trade command");
    return false;
}
