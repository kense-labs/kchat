namespace trade_analysis;
import std;
import ktrade_core;
import kense_plugin_protocol;
import src.application.chat_state;

const DEFAULT_PINE_STRAT: const u8[:] =
    "strategy(\"EMA 9/21 Cross\", overlay=true)\nfast = ta.ema(close, 9)\nslow = ta.ema(close, 21)\nplot(fast, color=#22C55E)\nplot(slow, color=#F59E0B)\nstrategy.entry(\"L\", strategy.long, when=ta.crossover(fast, slow))\nstrategy.close(\"L\", when=ta.crossunder(fast, slow))";

fn update_hud_metrics(bars: const kt_model::OHLCV[:], decimals: i32, source: const u8[:], st: chat_state::KChatState&) {
    if bars.len < 2 { return; }
    let n = bars.len;
    let last = bars[n - 1];
    var pbuf: u8[>..] = [];
    kt_format::format_price(pbuf, last.close, decimals);
    kplugin::copy_trunc_str32(st.trade_last_price, pbuf[..]);

    var closes: f64[>..] = [];
    kt_ind::extract_close(bars[..], closes);
    var rsi: f64[>..] = [];
    var e20: f64[>..] = [];
    kt_ind::ta_rsi(closes[..], 14, rsi);
    kt_ind::ta_ema(closes[..], 20, e20);
    var rval: f64 = 50.0;
    var ri = rsi.len - 1;
    while ri >= 0 {
        if kt_ind::is_valid_val(rsi[ri]) { rval = rsi[ri]; break; }
        ri -= 1;
    }
    var rbuf: u8[>..] = [];
    kt_format::format_fixed(rbuf, rval, 1);
    kplugin::copy_trunc_str24(st.trade_last_rsi, rbuf[..]);

    var e20v = last.close;
    var ei = e20.len - 1;
    while ei >= 0 {
        if kt_ind::is_valid_val(e20[ei]) { e20v = e20[ei]; break; }
        ei -= 1;
    }
    if last.close >= e20v && rval >= 52.0 {
        kplugin::copy_trunc_str24(st.trade_last_trend, "BULLISH");
    } else if last.close < e20v && rval <= 48.0 {
        kplugin::copy_trunc_str24(st.trade_last_trend, "BEARISH");
    } else {
        kplugin::copy_trunc_str24(st.trade_last_trend, "NEUTRAL");
    }
    kplugin::copy_trunc_str32(st.trade_source, source);

    var rec = kplugin::TradeRecipe { .. };
    chat_state::build_active_trade_recipe(st, rec);
    var dl: u8[>..] = [];
    kplugin::encode_trade_deeplink(rec, dl);
    kplugin::copy_trunc_str160(st.trade_deeplink, dl[..]);
}

fn summarize(st: chat_state::KChatState&, diag: const kt_script::ScriptDiag&, report: const kt_script::BacktestReport&) {
    var sum: u8[>..] = [];
    if diag.ok {
        var pnl: u8[>..] = [];
        var wr: u8[>..] = [];
        kt_format::format_pct(pnl, report.net_pnl_pct, true);
        kt_format::format_fixed(wr, report.win_rate_pct, 1);
        format(sum, "EMA 9/21: ", pnl[..], " | Win ", wr[..], "% | ", report.total_trades, " trades");
    } else {
        format(sum, "Pine err L", diag.line_num, ": ", diag.message[..]);
    }
    kplugin::copy_trunc_str128(st.trade_backtest_sum, sum[..]);
}

fn build_share_card(st: const chat_state::KChatState&, now_ms: i64, wire_out: u8[>..]&) -> bool {
    var env = kplugin::PluginCardEnvelope {
        version: kplugin::CARD_SCHEMA_V1,
        generated_at_ms: now_ms,
        ..
    };
    kplugin::copy_trunc_str64(env.plugin_id, "kense.ktrade");
    kplugin::copy_trunc_str32(env.card_type, "trade.chart");
    kplugin::copy_trunc_str32(env.source_badge, st.trade_source[..]);

    var title: u8[>..] = [];
    format(title, st.trade_symbol[..], " ", st.trade_tf[..], " · ", st.trade_last_trend[..]);
    kplugin::copy_trunc_str96(env.title, title[..]);

    var sub: u8[>..] = [];
    format(sub, "Price ", st.trade_last_price[..], " | RSI(14) ", st.trade_last_rsi[..]);
    kplugin::copy_trunc_str128(env.subtitle, sub[..]);
    if st.trade_backtest_sum.len > 0 {
        kplugin::copy_trunc_str256(env.summary, st.trade_backtest_sum[..]);
    } else {
        kplugin::copy_trunc_str256(env.summary, "Interactive candlestick snapshot shared from KChat KTrade workspace.");
    }

    let ttone = if st.trade_last_trend[..] == "BULLISH" { kplugin::TONE_BULL }
                else if st.trade_last_trend[..] == "BEARISH" { kplugin::TONE_BEAR }
                else { kplugin::TONE_NEUTRAL };
    let _ = kplugin::card_add_metric(env, "Price", st.trade_last_price[..], ttone);
    let _ = kplugin::card_add_metric(env, "RSI(14)", st.trade_last_rsi[..], kplugin::TONE_NEUTRAL);
    let _ = kplugin::card_add_metric(env, "Trend", st.trade_last_trend[..], ttone);
    let _ = kplugin::card_add_metric(env, "Timeframe", st.trade_tf[..], kplugin::TONE_NEUTRAL);

    chat_state::build_active_trade_recipe(st, env.recipe);
    var dl: u8[>..] = [];
    kplugin::encode_trade_deeplink(env.recipe, dl);
    let _ = kplugin::card_add_action(env, "open_chart", "Open Chart", "open_chart", dl[..]);
    let _ = kplugin::card_add_action(env, "open_ide", "Open in KStudio", "open_kstudio", dl[..]);
    return kplugin::encode_card_envelope(env, wire_out);
}
