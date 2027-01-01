// KChat Desktop Interfaces Layer: WeChat-Style Crypto Red Packet & Transfer UI.
// Clean, restrained cards and modals matching KChat's WeChat-inspired visual language.

namespace pay_ui;

import std;
import kgpui;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.application.chat_state;
import src.interfaces.theme;
import src.interfaces.motion;

// Action IDs (disjoint from ui.k ranges)
const ACT_OPEN_SEND_RP:     i64 = 38101;
const ACT_OPEN_SEND_TX:     i64 = 38102;
const ACT_OPEN_WALLET:      i64 = 38103;
const ACT_WALLET_BACK:      i64 = 38104;
const ACT_WALLET_REFRESH:   i64 = 38105;
const ACT_WALLET_COPY_ADDR: i64 = 38106;
const NODE_WALLET_REFRESH_ICON: i64 = 38608;
const ACT_PAY_ASSET_BASE:   i64 = 38110; // +0..2 (USDT, USDC, ETH)
const ACT_PAY_KIND_LUCKY:   i64 = 38115;
const ACT_PAY_KIND_EQUAL:   i64 = 38116;
const ACT_PAY_SUBMIT_RP:    i64 = 38120;
const ACT_PAY_SUBMIT_TX:    i64 = 38121;
const ACT_PAY_CLAIM_RP:     i64 = 38122;
const ACT_PAY_ACCEPT_TX:    i64 = 38123;
const ACT_PAY_DECLINE_TX:   i64 = 38124;
const ACT_OPEN_PAY_CARD:    i64 = 5900000000; // + message index

// Field IDs (used with ui.k ACT_FIELD_BASE + FLD_*)
const FLD_PAY_AMOUNT: i32 = 32;
const FLD_PAY_COUNT:  i32 = 33;
const FLD_PAY_MEMO:   i32 = 34;
const FLD_PAY_PASS:   i32 = 35;

fn dp(v: f32, dpi: f32) -> f32 { return v * dpi; }

fn tr(zh: bool, en: const u8[:], cn: const u8[:]) -> const u8[:] {
    return if zh { cn } else { en };
}

// WeChat-style warm amber-orange bubble card for kchat:transfer
fn transfer_card(parent_el: kgpui::Elements&, parent_id: i64, m: const chat_state::ChatMessage&,
                 idx: i64, base: i64, limit: f32, zh: bool, p: const theme::Palette&, dpi: f32) {
    var amt_txt: u8[>..] = [];
    var sym: u8[>..] = [];
    var memo: u8[>..] = [];
    let _ = json_codec::body_str(m.raw_content[..], "amount_text", amt_txt);
    let _ = json_codec::body_str(m.raw_content[..], "asset", sym);
    let _ = json_codec::body_str(m.raw_content[..], "memo", memo);
    let status = json_codec::body_i64(m.raw_content[..], "status", 0) as! i32;
    let settled = status != crypto_pay::TX_PENDING;

    let card_w: f32 = if limit < 242.0 { limit } else { 242.0 };
    let bg_col = if settled {
        if p.dark { theme::hex(0x4a3420) } else { theme::hex(0xfad9b4) }
    } else {
        theme::hex(0xfa9d3b)
    };
    let hv_col = if settled {
        if p.dark { theme::hex(0x553c25) } else { theme::hex(0xf7cfa2) }
    } else {
        theme::hex(0xf2902b)
    };
    let foot_bg = if p.dark { theme::hex(0x23252c) } else { theme::hex(0xffffff) };
    let status_lbl = if status == crypto_pay::TX_ACCEPTED { tr(zh, "Received", "已收款") }
        else if status == crypto_pay::TX_DECLINED { tr(zh, "Returned", "已退回") }
        else if status == crypto_pay::TX_EXPIRED { tr(zh, "Expired", "已过期") }
        else if memo.len > 0 { memo[..] }
        else if m.is_send { tr(zh, "Pending receipt", "待对方收款") }
        else { tr(zh, "Tap to receive", "请收款") };

    let _ = parent_el.container(parent_id, kgpui::div(base + 1).w(dp(card_w, dpi)).column(0)
        .rounded(dp(8, dpi)).overflow_hidden().bg(kgpui::rgba(bg_col)).hover(kgpui::rgba(hv_col))
        .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_OPEN_PAY_CARD + idx), "TransferCard") { c, cp =>
        let _ = c.container(cp, kgpui::div(37100000 + idx).row(dp(10, dpi)).items_center()
            .w_full().h(dp(60, dpi)).px(dp(12, dpi)), "TxBody") { b, bp =>
            // Circular transfer emblem
            let _ = b.child(bp, kgpui::div(37110000 + idx).w(dp(36, dpi)).h(dp(36, dpi)).flex_none().rounded_full()
                .bg(kgpui::rgba(theme::hex(0xffffff), if settled { 0.16 } else { 0.24 }))
                .outline(kgpui::rgba(theme::hex(0xffffff), 0.55), dp(1.5, dpi))
                .foreground(theme::hex(0xffffff), dp(15, dpi)).font_weight(700), "⇄");
            let _ = b.container(bp, kgpui::div(37120000 + idx).column(dp(2, dpi)).justify_center().flex_1().h_full(), "TxCopy") { tx, txp =>
                let headline = str(if amt_txt.len > 0 { amt_txt[..] } else { "0.00" }, " ", if sym.len > 0 { sym[..] } else { "USDT" });
                let _ = tx.child(txp, kgpui::div(37130000 + idx).w_full().h(dp(20, dpi)).text_left().truncate()
                    .foreground(theme::hex(0xffffff), dp(14.5, dpi)).font_weight(700).font_mono(), headline[..]);
                let _ = tx.child(txp, kgpui::div(37140000 + idx).w_full().h(dp(16, dpi)).text_left().truncate()
                    .foreground(theme::hex(0xffffff), dp(11.5, dpi)).opacity(0.90), status_lbl);
            };
        };
        let _ = c.child(cp, kgpui::div(37150000 + idx).w_full().h(dp(24, dpi)).px(dp(12, dpi))
            .bg(kgpui::rgba(foot_bg)).text_left().truncate()
            .foreground(p.muted, dp(11, dpi)),
            str(tr(zh, "KChat Transfer", "KChat 加密转账"), " · ", if sym.len > 0 { sym[..] } else { "USDT" }));
    };
}

// WeChat-style warm red-orange bubble card for kchat:red_packet
fn red_packet_card(parent_el: kgpui::Elements&, parent_id: i64, m: const chat_state::ChatMessage&,
                   idx: i64, base: i64, limit: f32, zh: bool, p: const theme::Palette&, dpi: f32) {
    var sym: u8[>..] = [];
    var greet: u8[>..] = [];
    let _ = json_codec::body_str(m.raw_content[..], "asset", sym);
    let _ = json_codec::body_str(m.raw_content[..], "greeting", greet);
    let status = json_codec::body_i64(m.raw_content[..], "status", 0) as! i32;
    let kind = json_codec::body_i64(m.raw_content[..], "kind", 0) as! i32;
    let done = status != crypto_pay::RP_OPEN;

    let card_w: f32 = if limit < 242.0 { limit } else { 242.0 };
    let bg_col = if done {
        if p.dark { theme::hex(0x4a2f26) } else { theme::hex(0xfad3b2) }
    } else {
        theme::hex(0xfa9d3b)
    };
    let hv_col = if done {
        if p.dark { theme::hex(0x55362b) } else { theme::hex(0xf7c79d) }
    } else {
        theme::hex(0xf2902b)
    };
    let foot_bg = if p.dark { theme::hex(0x23252c) } else { theme::hex(0xffffff) };
    let sub = if status == crypto_pay::RP_CLAIMED_OUT { tr(zh, "All claimed", "已被领完") }
        else if status == crypto_pay::RP_EXPIRED { tr(zh, "Expired", "已过期") }
        else if kind == crypto_pay::RP_LUCKY { tr(zh, "Lucky Draw · Tap to open", "拼手气红包 · 点击领取") }
        else { tr(zh, "Tap to open", "领取红包") };

    let _ = parent_el.container(parent_id, kgpui::div(base + 1).w(dp(card_w, dpi)).column(0)
        .rounded(dp(8, dpi)).overflow_hidden().bg(kgpui::rgba(bg_col)).hover(kgpui::rgba(hv_col))
        .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_OPEN_PAY_CARD + idx), "RedPacketCard") { c, cp =>
        let _ = c.container(cp, kgpui::div(37200000 + idx).row(dp(10, dpi)).items_center()
            .w_full().h(dp(60, dpi)).px(dp(12, dpi)), "RpBody") { b, bp =>
            // Classic red envelope badge with gold coin mark
            let _ = b.child(bp, kgpui::div(37210000 + idx).w(dp(34, dpi)).h(dp(40, dpi)).flex_none().rounded(dp(5, dpi))
                .bg(kgpui::rgba(if done { theme::hex(0xc96b59) } else { theme::hex(0xd94b38) }))
                .outline(kgpui::rgba(theme::hex(0xfce09c), 0.70), dp(1, dpi))
                .foreground(theme::hex(0xfce09c), dp(14, dpi)).font_weight(700), "¥");
            let _ = b.container(bp, kgpui::div(37220000 + idx).column(dp(2, dpi)).justify_center().flex_1().h_full(), "RpCopy") { tx, txp =>
                let title = if greet.len > 0 { greet[..] } else { tr(zh, "Best wishes!", "恭喜发财，大吉大利") };
                let _ = tx.child(txp, kgpui::div(37230000 + idx).w_full().h(dp(20, dpi)).text_left().truncate()
                    .foreground(theme::hex(0xffffff), dp(14, dpi)).font_weight(600), title);
                let _ = tx.child(txp, kgpui::div(37240000 + idx).w_full().h(dp(16, dpi)).text_left().truncate()
                    .foreground(theme::hex(0xffffff), dp(11.5, dpi)).opacity(0.90), sub);
            };
        };
        let _ = c.child(cp, kgpui::div(37250000 + idx).w_full().h(dp(24, dpi)).px(dp(12, dpi))
            .bg(kgpui::rgba(foot_bg)).text_left().truncate()
            .foreground(p.muted, dp(11, dpi)),
            str(tr(zh, "KChat Red Packet", "KChat 加密红包"), " · ", if sym.len > 0 { sym[..] } else { "USDT" }));
    };
}

fn asset_pills(ui: kgpui::Elements&, parent: i64, selected: i32, p: const theme::Palette&, dpi: f32) {
    let _ = ui.container(parent, kgpui::div(38201).column(dp(6, dpi)).w_full(), "AssetPills") { col, cp =>
        for r in 2 {
            let _ = col.container(cp, kgpui::div(38280 + r).row(dp(6, dpi)).items_center().w_full().h(dp(32, dpi)), "AssetRow") { row, rp =>
                for c in 3 {
                    let slot = r * 3 + c;
                    let aid = crypto_pay::display_asset(slot);
                    let a = aid as i64;
                    let active = selected == aid;
                    let bg = if active { p.primary } else { p.chip };
                    let fg = if active { p.on_primary } else { p.ink };
                    let _ = row.container(rp, kgpui::div(38260 + a).flex_1().h(dp(32, dpi)).row(dp(6, dpi))
                        .items_center().justify_center().rounded(dp(8, dpi))
                        .bg(kgpui::rgba(bg)).hover(kgpui::rgba(if active { p.primary_hover } else { p.hover }))
                        .on_click(ACT_PAY_ASSET_BASE + a), "AssetPill") { pill, pp =>
                        let _ = pill.child(pp, kgpui::div(38291 + a).w(dp(18, dpi)).h(dp(18, dpi)).flex_none().rounded_full()
                            .bg(kgpui::rgba(theme::hex(crypto_pay::asset_brand_hex(aid))))
                            .foreground(theme::hex(0xffffff), dp(10.5, dpi)).font_weight(700), crypto_pay::asset_glyph(aid));
                        let _ = pill.child(pp, kgpui::div(38300 + a).h(dp(18, dpi)).flex_none()
                            .foreground(fg, dp(12.5, dpi)).font_weight(if active { 600 } else { 500 }), crypto_pay::asset_code(aid));
                    };
                }
            };
        }
    };
}

fn input_box(ui: kgpui::Elements&, parent: i64, id: i64, field: i32, active_field: i32,
             val: const u8[:], placeholder: const u8[:], masked: bool,
             p: const theme::Palette&, dpi: f32) {
    let focused = active_field == field;
    var shown: u8[>..] = [];
    if val.len > 0 {
        if masked { for _ in val.len { shown.append("•"); } }
        else { shown.append(val); }
    } else {
        shown.append(placeholder);
    }
    let _ = ui.child(parent, kgpui::div(id).w_full().h(dp(36, dpi)).px(dp(11, dpi)).rounded(dp(8, dpi))
        .bg(kgpui::rgba(p.canvas))
        .outline(kgpui::rgba(if focused { p.primary } else { p.line_strong }), dp(if focused { 1.5 } else { 1.0 }, dpi))
        .text_left().truncate().foreground(if val.len > 0 { p.strong } else { p.faint }, dp(13, dpi))
        .on_click(8000 + field), shown[..]);
}

fn ledger_kind_label(zh: bool, kind: const u8[:]) -> const u8[:] {
    if kind == "red_packet_create" || kind == "rp_send" { return tr(zh, "Red Packet Sent", "发出加密红包"); }
    if kind == "red_packet_claim" || kind == "rp_claim" { return tr(zh, "Red Packet Claimed", "领取加密红包"); }
    if kind == "red_packet_refund" || kind == "rp_refund" { return tr(zh, "Red Packet Refunded", "红包过期退回"); }
    if kind == "transfer_create" || kind == "tx_send" { return tr(zh, "Transfer Sent", "发起加密转账"); }
    if kind == "transfer_accept" || kind == "tx_recv" { return tr(zh, "Transfer Received", "收到加密转账"); }
    if kind == "transfer_decline" || kind == "tx_decline" { return tr(zh, "Transfer Returned", "转账已退回"); }
    if kind == "transfer_refund" || kind == "tx_refund" { return tr(zh, "Transfer Expired", "转账过期退回"); }
    if kind == "faucet" || kind == "deposit" { return tr(zh, "Deposit / Credit", "充值入账"); }
    return kind;
}

fn short_addr_pill(addr: const u8[:], out: u8[>..]&) {
    out.clear();
    if addr.len <= 14 { out.append(addr); return; }
    out.append(addr[..6]);
    out.append("…");
    out.append(addr[addr.len - 4..]);
}

// Dedicated full-page WeChat-style Crypto Wallet view (all 6 supported coins + balances + activity)
fn render_wallet_page(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                      p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let _ = ui.container(parent, kgpui::div(38600).column(0).items_center().flex_1().w_full().h_full()
        .bg(kgpui::rgba(p.canvas)).track_scroll().overflow_hidden(), "WalletPage") { sc, scp =>
        let _ = sc.container(scp, kgpui::div(38601).column(dp(18, dpi)).w_full().max_w(dp(820, dpi))
            .px(dp(32, dpi)).py(dp(26, dpi)).flex_none(), "WalletInner") { inner, ip =>
            // Top Header: Title + Wallet Address Copy + Refresh
            let _ = inner.container(ip, kgpui::div(38602).row(dp(12, dpi)).items_center().w_full().h(dp(44, dpi)), "WalletHeader") { hd, hdp =>
                let _ = hd.container(hdp, kgpui::div(38603).column(dp(2, dpi)).flex_1().items_start(), "WalletTitleCol") { tc, tcp =>
                    let _ = tc.child(tcp, kgpui::div(38604).h(dp(26, dpi)).text_left()
                        .foreground(p.strong, dp(20, dpi)).font_weight(700), tr(zh, "Wallet", "我的钱包"));
                    let _ = tc.child(tcp, kgpui::div(38605).h(dp(16, dpi)).text_left()
                        .foreground(p.muted, dp(12, dpi)), tr(zh, "Multi-chain balances & recent activity", "多链数字资产余额与收支明细"));
                };
                if st.session.wallet_address.len > 0 {
                    var short_a: u8[>..] = [];
                    short_addr_pill(st.session.wallet_address[..], short_a);
                    let _ = hd.child(hdp, kgpui::div(38606).h(dp(30, dpi)).px(dp(12, dpi)).flex_none().rounded_full()
                        .bg(kgpui::rgba(p.card)).hover(kgpui::rgba(p.hover))
                        .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                        .foreground(p.ink, dp(11.5, dpi)).font_mono()
                        .on_click(ACT_WALLET_COPY_ADDR),
                        str(short_a[..], tr(zh, " · Copy", " · 复制地址")));
                }
                let busy = st.pay_wallet_dirty || st.pay_wallet_loading || st.pay_wallet_spinning;
                let _ = hd.container(hdp, kgpui::div(38607).row(dp(6, dpi)).items_center().justify_center()
                    .h(dp(30, dpi)).px(dp(12, dpi)).flex_none().rounded(dp(8, dpi))
                    .bg(kgpui::rgba(if busy { p.chip } else { p.card }))
                    .hover(kgpui::rgba(if busy { p.chip } else { p.hover }))
                    .outline(kgpui::rgba(if busy { p.line } else { p.line_strong }), dp(1, dpi))
                    .on_click(ACT_WALLET_REFRESH), "WalletRefreshBtn") { rb, rbp =>
                    let _ = rb.child(rbp, kgpui::div(NODE_WALLET_REFRESH_ICON).w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "");
                    let _ = rb.child(rbp, kgpui::div(38609).h(dp(18, dpi)).flex_none()
                        .foreground(if busy { p.muted } else { p.strong }, dp(12.5, dpi)).font_weight(500),
                        if busy { tr(zh, "Refreshing…", "刷新中…") } else { tr(zh, "Refresh", "刷新余额") });
                };
            };

            // Portfolio Total Estimated USD Value Banner
            var tot_usd_str: u8[>..] = [];
            crypto_pay::format_usd_cents(st.pay_total_usd_cents, tot_usd_str);
            let _ = inner.container(ip, kgpui::div(38590).row(dp(12, dpi)).items_center().justify_between()
                .w_full().padding(dp(18, dpi), dp(14, dpi)).rounded(dp(12, dpi))
                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "WalletTotalCard") { tc2, tc2p =>
                let _ = tc2.container(tc2p, kgpui::div(38591).column(dp(3, dpi)).items_start().flex_1(), "TotalLeft") { tl, tlp =>
                    let _ = tl.child(tlp, kgpui::div(38592).h(dp(16, dpi)).text_left()
                        .foreground(p.muted, dp(12, dpi)).font_weight(500),
                        tr(zh, "Estimated Total Balance (USD)", "总资产估值（USD）"));
                    let _ = tl.child(tlp, kgpui::div(38593).h(dp(32, dpi)).text_left().truncate()
                        .foreground(p.strong, dp(26, dpi)).font_weight(700).font_mono(),
                        tot_usd_str[..]);
                };
                let _ = tc2.child(tc2p, kgpui::div(38594).h(dp(22, dpi)).px(dp(9, dpi)).flex_none().rounded_full()
                    .bg(kgpui::rgba(p.chip)).foreground(p.muted, dp(11, dpi)),
                    tr(zh, "Live market cache", "实时行情折算"));
            };

            // 6-Asset Multi-Chain Balance Grid (2 rows × 3 cards: USDT, USDC, TRX / ETH, BTC, SOL)
            let _ = inner.container(ip, kgpui::div(38610).column(dp(12, dpi)).w_full(), "WalletAssetGrid") { grid, gp =>
                for r in 2 {
                    let _ = grid.container(gp, kgpui::div(38611 + r).row(dp(12, dpi)).w_full().h(dp(116, dpi)), "WalletAssetRow") { row, rp =>
                        for c in 3 {
                            let slot = r * 3 + c;
                            let aid = crypto_pay::display_asset(slot);
                            let a = aid as i64;
                            var av: u8[>..] = [];
                            crypto_pay::format_minor(st.pay_avail[a], aid, av);
                            var usd_val: u8[>..] = [];
                            crypto_pay::format_usd_cents(st.pay_usd_cents[a], usd_val);
                            var spot_p: u8[>..] = [];
                            crypto_pay::format_usd_price(st.pay_usd_price_micro[a], spot_p);
                            let has_locked = st.pay_locked[a] > 0;
                            var lk: u8[>..] = [];
                            if has_locked { crypto_pay::format_minor(st.pay_locked[a], aid, lk); }
                            let _ = row.container(rp, kgpui::div(38620 + a).flex_1().h_full().column(dp(6, dpi))
                                .justify_between().padding(dp(15, dpi), dp(14, dpi)).rounded(dp(12, dpi))
                                .bg(kgpui::rgba(p.card)).hover(kgpui::rgba(p.hover))
                                .outline(kgpui::rgba(p.line), dp(1, dpi)), "WalletCoinCard") { card, cp =>
                                // Coin logo + code + network tag
                                let _ = card.container(cp, kgpui::div(38630 + a).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)), "CoinHead") { ch, chp =>
                                    let _ = ch.child(chp, kgpui::div(38640 + a).w(dp(26, dpi)).h(dp(26, dpi)).flex_none().rounded_full()
                                        .bg(kgpui::rgba(theme::hex(crypto_pay::asset_brand_hex(aid))))
                                        .foreground(theme::hex(0xffffff), dp(13, dpi)).font_weight(700),
                                        crypto_pay::asset_glyph(aid));
                                    let _ = ch.child(chp, kgpui::div(38650 + a).flex_1().h(dp(20, dpi)).text_left()
                                        .foreground(p.strong, dp(14.5, dpi)).font_weight(600),
                                        crypto_pay::asset_code(aid));
                                    let _ = ch.child(chp, kgpui::div(38660 + a).h(dp(18, dpi)).px(dp(6, dpi)).flex_none().rounded(dp(4, dpi))
                                        .bg(kgpui::rgba(p.chip)).foreground(p.muted, dp(10, dpi)).font_weight(500),
                                        crypto_pay::asset_network(aid));
                                };
                                // Available balance (tabular monospace)
                                let _ = card.child(cp, kgpui::div(38670 + a).w_full().h(dp(28, dpi)).text_left().truncate()
                                    .foreground(p.strong, dp(21, dpi)).font_weight(700).font_mono(), av[..]);
                                // USD valuation + spot price / locked footer
                                let _ = card.container(cp, kgpui::div(38680 + a).row(dp(6, dpi)).items_center().justify_between().w_full().h(dp(18, dpi)), "CoinFoot") { cf, cfp =>
                                    let _ = cf.child(cfp, kgpui::div(38560 + a).h(dp(16, dpi)).text_left().truncate()
                                        .foreground(p.muted, dp(12, dpi)).font_mono(),
                                        str("≈ ", usd_val[..]));
                                    let right_txt: u8[>..] = if has_locked {
                                        str(tr(zh, "Locked ", "冻结 "), lk[..])
                                    } else {
                                        str("@", spot_p[..])
                                    };
                                    let _ = cf.child(cfp, kgpui::div(38570 + a).h(dp(16, dpi)).text_right().truncate()
                                        .foreground(if has_locked { theme::hex(0xfa9d3b) } else { p.faint }, dp(10.5, dpi)).font_mono(),
                                        right_txt[..]);
                                };
                            };
                        }
                    };
                }
            };

            // Recent Activity Card
            let _ = inner.container(ip, kgpui::div(38700).column(dp(10, dpi)).w_full()
                .padding(dp(18, dpi), dp(16, dpi)).rounded(dp(12, dpi))
                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "WalletLedgerCard") { lc, lcp =>
                let _ = lc.container(lcp, kgpui::div(38701).row(dp(8, dpi)).items_center().w_full().h(dp(22, dpi)), "LedgerHead") { lh, lhp =>
                    let _ = lh.child(lhp, kgpui::div(38702).flex_1().h(dp(20, dpi)).text_left()
                        .foreground(p.strong, dp(14.5, dpi)).font_weight(600), tr(zh, "Recent Activity", "最近账单明细"));
                    let _ = lh.child(lhp, kgpui::div(38703).h(dp(18, dpi)).text_right()
                        .foreground(p.faint, dp(11.5, dpi)),
                        str(st.pay_ledger.len, tr(zh, " records", " 笔记录")));
                };
                let _ = lc.child(lcp, kgpui::div(38704).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                if st.pay_ledger.len == 0 {
                    let _ = lc.child(lcp, kgpui::div(38705).w_full().h(dp(64, dpi))
                        .foreground(p.faint, dp(13, dpi)),
                        tr(zh, "No transactions yet · Send a red packet or transfer in any chat", "暂无收支记录 · 可在任意聊天窗口发起加密红包或转账"));
                } else {
                    for li in st.pay_ledger.len {
                        let e = st.pay_ledger[li];
                        var dtxt: u8[>..] = [];
                        crypto_pay::format_minor(e.delta_minor, e.asset, dtxt);
                        var btxt: u8[>..] = [];
                        crypto_pay::format_minor(e.balance_after, e.asset, btxt);
                        let pos = e.delta_minor > 0;
                        let sym = crypto_pay::asset_code(e.asset);
                        let _ = lc.container(lcp, kgpui::div(38710 + li).row(dp(10, dpi)).items_center()
                            .w_full().h(dp(44, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi))
                            .hover(kgpui::rgba(p.hover)), "WalletLedgerRow") { lr, lrp =>
                            let _ = lr.child(lrp, kgpui::div(38760 + li).w(dp(24, dpi)).h(dp(24, dpi)).flex_none().rounded_full()
                                .bg(kgpui::rgba(theme::hex(crypto_pay::asset_brand_hex(e.asset))))
                                .foreground(theme::hex(0xffffff), dp(11.5, dpi)).font_weight(700),
                                crypto_pay::asset_glyph(e.asset));
                            let _ = lr.container(lrp, kgpui::div(38810 + li).column(dp(2, dpi)).flex_1().items_start(), "LedgerMeta") { lm, lmp =>
                                let _ = lm.child(lmp, kgpui::div(38860 + li).w_full().h(dp(18, dpi)).text_left().truncate()
                                    .foreground(p.strong, dp(13, dpi)).font_weight(500), ledger_kind_label(zh, e.kind[..]));
                                let _ = lm.child(lmp, kgpui::div(38910 + li).w_full().h(dp(15, dpi)).text_left().truncate()
                                    .foreground(p.faint, dp(11, dpi)).font_mono(),
                                    str(tr(zh, "Balance after: ", "变动后余额："), btxt[..], " ", sym));
                            };
                            let _ = lr.child(lrp, kgpui::div(38960 + li).flex_none().h(dp(20, dpi)).text_right()
                                .foreground(if pos { theme::hex(0x07c160) } else { p.strong }, dp(14, dpi)).font_weight(600).font_mono(),
                                str(if pos { "+" } else { "" }, dtxt[..], " ", sym));
                        };
                    }
                }
            };
        };
    };
}

// Render all crypto payment modals (Send RP, Open RP, Send Transfer, Transfer Detail, Wallet Summary)
fn render_modals(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                 active_field: i32, act_close: i64, p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let m = st.modal;
    if m < chat_state::MODAL_SEND_RED_PACKET || m > chat_state::MODAL_WALLET_SUMMARY { return; }

    let ma = motion::sample_modal_open(m);
    let scrim_bg = kgpui::rgba(theme::hex(0x000000), (if p.dark { 0.56 } else { 0.42 }) * ma);
    let _ = ui.container(parent, kgpui::div(38200).absolute().left(0).top(0).w_full().h_full().items_center().justify_center()
        .bg(scrim_bg).occlude().on_click(act_close), "PayModalScrim") { ov, ovp =>

        if m == chat_state::MODAL_SEND_RED_PACKET || m == chat_state::MODAL_SEND_TRANSFER {
            let is_rp = m == chat_state::MODAL_SEND_RED_PACKET;
            let is_grp = is_rp && st.active_ch_type == 2;
            var bal_txt: u8[>..] = [];
            crypto_pay::format_minor(st.pay_avail[st.pay_asset], st.pay_asset, bal_txt);
            let sym = crypto_pay::asset_code(st.pay_asset);
            let typed_minor, typed_ok = crypto_pay::parse_amount_minor(st.pay_amount_in[..], st.pay_asset);
            let over_balance = typed_ok && typed_minor > 0 && typed_minor > st.pay_avail[st.pay_asset];

            let sh_ink = if p.dark { theme::hex(0x000000) } else { theme::hex(0x0f172a) };
            let sh_amb = kgpui::BoxShadow { offset: kgpui::Point { 0.0, dp(14.0, dpi) }, blur_radius: dp(18.0, dpi), spread_radius: dp(-4.0, dpi), ink: sh_ink, opacity: if p.dark { 0.50 } else { 0.16 }, inset: false };
            let sh_con = kgpui::BoxShadow { offset: kgpui::Point { 0.0, dp(3.0, dpi) }, blur_radius: dp(4.5, dpi), spread_radius: dp(-1.0, dpi), ink: sh_ink, opacity: if p.dark { 0.28 } else { 0.07 }, inset: false };
            let _ = ov.container(ovp, kgpui::div(38210).w(dp(380, dpi)).column(dp(11, dpi))
                .padding(dp(20, dpi), dp(18, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(p.card))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                .shadow(sh_amb, sh_con)
                .opacity(ma).occlude(), "SendPayCard") { card, cp =>
                // Header: Title + Wallet Balance Pill + Close
                let _ = card.container(cp, kgpui::div(38211).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)), "PayHead") { h, hp =>
                    let title = if is_rp { tr(zh, "Send Red Packet", "发加密红包") } else { tr(zh, "Crypto Transfer", "发起加密转账") };
                    let _ = h.child(hp, kgpui::div(38212).flex_1().h(dp(22, dpi)).text_left()
                        .foreground(p.strong, dp(15.5, dpi)).font_weight(600), title);
                    let _ = h.child(hp, kgpui::div(38213).h(dp(24, dpi)).px(dp(9, dpi)).flex_none().rounded_full()
                        .bg(kgpui::rgba(p.chip)).hover(kgpui::rgba(p.hover))
                        .foreground(p.primary, dp(11.5, dpi)).font_weight(500)
                        .on_click(ACT_OPEN_WALLET), str(tr(zh, "Balance ", "余额 "), bal_txt[..], " ", sym));
                    let _ = h.child(hp, kgpui::div(38214).w(dp(24, dpi)).h(dp(24, dpi)).flex_none().rounded(dp(6, dpi))
                        .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(15, dpi))
                        .on_click(act_close), "×");
                };

                // Recipient / Group line
                let _ = card.child(cp, kgpui::div(38215).w_full().h(dp(18, dpi)).text_left().truncate()
                    .foreground(p.muted, dp(12, dpi)),
                    str(tr(zh, "To: ", "发送给："), st.active_title[..]));

                // In 1v1 chats, allow switching between Red Packet and Transfer inside the unified modal
                if st.active_ch_type == 1 {
                    let _ = card.container(cp, kgpui::div(38206).row(dp(6, dpi)).w_full().h(dp(30, dpi)), "PayModeRow") { mr, mrp =>
                        let _ = mr.child(mrp, kgpui::div(38207).flex_1().h(dp(30, dpi)).rounded(dp(7, dpi))
                            .bg(kgpui::rgba(if is_rp { theme::hex(0xd94b38) } else { p.chip }))
                            .hover(kgpui::rgba(if is_rp { theme::hex(0xc43e2d) } else { p.hover }))
                            .foreground(if is_rp { theme::hex(0xffffff) } else { p.ink }, dp(12.5, dpi)).font_weight(600)
                            .on_click(ACT_OPEN_SEND_RP), tr(zh, "Red Packet", "发红包"));
                        let _ = mr.child(mrp, kgpui::div(38208).flex_1().h(dp(30, dpi)).rounded(dp(7, dpi))
                            .bg(kgpui::rgba(if !is_rp { theme::hex(0xfa9d3b) } else { p.chip }))
                            .hover(kgpui::rgba(if !is_rp { theme::hex(0xea8c2a) } else { p.hover }))
                            .foreground(if !is_rp { theme::hex(0xffffff) } else { p.ink }, dp(12.5, dpi)).font_weight(600)
                            .on_click(ACT_OPEN_SEND_TX), tr(zh, "Transfer", "发转账"));
                    };
                }

                // Asset selector pills
                asset_pills(card, cp, st.pay_asset, p, dpi);

                // Group red packet kind toggle (Lucky vs Equal)
                if is_grp {
                    let _ = card.container(cp, kgpui::div(38216).row(dp(6, dpi)).w_full().h(dp(28, dpi)), "KindRow") { kr, krp =>
                        let lk = st.pay_kind != crypto_pay::RP_EQUAL;
                        let _ = kr.child(krp, kgpui::div(38217).flex_1().h(dp(28, dpi)).rounded(dp(7, dpi))
                            .bg(kgpui::rgba(if lk { theme::hex(0xd94b38) } else { p.chip }))
                            .foreground(if lk { theme::hex(0xffffff) } else { p.ink }, dp(12, dpi)).font_weight(600)
                            .on_click(ACT_PAY_KIND_LUCKY), tr(zh, "Lucky Draw", "拼手气红包"));
                        let _ = kr.child(krp, kgpui::div(38218).flex_1().h(dp(28, dpi)).rounded(dp(7, dpi))
                            .bg(kgpui::rgba(if !lk { theme::hex(0xd94b38) } else { p.chip }))
                            .foreground(if !lk { theme::hex(0xffffff) } else { p.ink }, dp(12, dpi)).font_weight(600)
                            .on_click(ACT_PAY_KIND_EQUAL), tr(zh, "Equal Split", "普通等额红包"));
                    };
                    let _ = card.child(cp, kgpui::div(38219).w_full().h(dp(16, dpi)).text_left()
                        .foreground(p.muted, dp(11.5, dpi)), tr(zh, "Number of packets (1-100)", "红包个数（1~100）"));
                    input_box(card, cp, 38220, FLD_PAY_COUNT, active_field, st.pay_count_in[..], "3", false, p, dpi);
                }

                // Amount input
                let _ = card.child(cp, kgpui::div(38221).w_full().h(dp(16, dpi)).text_left()
                    .foreground(p.muted, dp(11.5, dpi)),
                    str(if is_rp && is_grp { tr(zh, "Total amount (", "总金额（") } else { tr(zh, "Amount (", "金额（") }, sym, " · ", crypto_pay::asset_network(st.pay_asset), tr(zh, ")", "）")));
                input_box(card, cp, 38222, FLD_PAY_AMOUNT, active_field, st.pay_amount_in[..],
                          crypto_pay::asset_placeholder(st.pay_asset), false, p, dpi);

                // Greeting / Memo input
                let _ = card.child(cp, kgpui::div(38223).w_full().h(dp(16, dpi)).text_left()
                    .foreground(p.muted, dp(11.5, dpi)),
                    if is_rp { tr(zh, "Greeting", "祝福语") } else { tr(zh, "Memo (optional)", "转账说明（选填）") });
                input_box(card, cp, 38224, FLD_PAY_MEMO, active_field, st.pay_memo_in[..],
                          if is_rp { tr(zh, "Best wishes!", "恭喜发财，大吉大利") } else { tr(zh, "Add a note…", "添加转账备注…") }, false, p, dpi);

                // Live mode EIP-191 device wallet password confirmation
                if !st.demo && st.session.wallet_address.len > 0 {
                    let _ = card.child(cp, kgpui::div(38225).w_full().h(dp(16, dpi)).text_left()
                        .foreground(p.muted, dp(11.5, dpi)), tr(zh, "Wallet password (EIP-191 sign)", "钱包密码（EIP-191 签名确认）"));
                    input_box(card, cp, 38226, FLD_PAY_PASS, active_field, st.pay_pass_in[..],
                              tr(zh, "Enter device wallet password", "输入本机钱包密码确认签名"), true, p, dpi);
                }

                if st.pay_err.len > 0 {
                    let _ = card.child(cp, kgpui::div(38227).w_full().min_h(dp(18, dpi)).text_left().whitespace_normal()
                        .foreground(p.danger, dp(12, dpi)), st.pay_err[..]);
                } else if over_balance {
                    let _ = card.child(cp, kgpui::div(38227).w_full().min_h(dp(18, dpi)).text_left().whitespace_normal()
                        .foreground(p.danger, dp(12, dpi)),
                        str(tr(zh, "Insufficient balance (available ", "余额不足（当前可用 "), bal_txt[..], " ", sym, tr(zh, ")", "）")));
                }

                // Submit CTA (WeChat crimson for Red Packet, golden-amber for Transfer)
                let cta_bg = if is_rp { theme::hex(0xd94b38) } else { theme::hex(0xfa9d3b) };
                let cta_hv = if is_rp { theme::hex(0xc43e2d) } else { theme::hex(0xea8c2a) };
                let cta_lbl = if is_rp { tr(zh, "Put Crypto in Red Packet", "塞钱进红包") } else { tr(zh, "Confirm Transfer", "确认转账") };
                let _ = card.child(cp, kgpui::div(38228).w_full().h(dp(38, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(cta_bg)).hover(kgpui::rgba(cta_hv))
                    .foreground(theme::hex(0xffffff), dp(14, dpi)).font_weight(600)
                    .on_click(if is_rp { ACT_PAY_SUBMIT_RP } else { ACT_PAY_SUBMIT_TX }), cta_lbl);
            };
        } else if m == chat_state::MODAL_OPEN_RED_PACKET {
            let pkt = st.pay_active_pkt;
            let sym = crypto_pay::asset_code(pkt.asset);
            let show_cover = pkt.status == crypto_pay::RP_OPEN && pkt.my_claimed_minor == 0 &&
                             (pkt.channel_type == 2 || pkt.target_id[..] == st.session.user_id[..]);
            if show_cover {
                // Classic WeChat vertical crimson cover with gold "開" button
                let _ = ov.container(ovp, kgpui::div(38240).w(dp(300, dpi)).h(dp(400, dpi)).column(dp(14, dpi))
                    .items_center().padding(dp(24, dpi), dp(24, dpi)).rounded(dp(16, dpi))
                    .bg(kgpui::rgba(theme::hex(0xd94b38))).outline(kgpui::rgba(theme::hex(0xfce09c), 0.45), dp(1, dpi))
                    .occlude(), "RpCover") { cv, cvp =>
                    let _ = cv.container(cvp, kgpui::div(38241).row(0).justify_end().w_full().h(dp(24, dpi)), "RpCloseRow") { r, rp =>
                        let _ = r.child(rp, kgpui::div(38242).w(dp(24, dpi)).h(dp(24, dpi)).rounded_full()
                            .hover(kgpui::rgba(theme::hex(0x000000), 0.16)).foreground(theme::hex(0xfce09c), dp(15, dpi))
                            .on_click(act_close), "×");
                    };
                    let _ = cv.child(cvp, kgpui::div(38243).w_full().h(dp(22, dpi))
                        .foreground(theme::hex(0xfce09c), dp(14, dpi)).font_weight(600),
                        str(pkt.sender_name[..], tr(zh, "'s Red Packet", " 的红包")));
                    let _ = cv.child(cvp, kgpui::div(38244).w_full().min_h(dp(44, dpi)).whitespace_normal()
                        .foreground(theme::hex(0xfff5dc), dp(18, dpi)).font_weight(700),
                        if pkt.greeting.len > 0 { pkt.greeting[..] } else { tr(zh, "Best wishes!", "恭喜发财，大吉大利") });
                    let _ = cv.child(cvp, kgpui::div(38245).flex_1().w_full(), "");
                    let _ = cv.child(cvp, kgpui::div(38246).w(dp(84, dpi)).h(dp(84, dpi)).flex_none().rounded_full()
                        .bg(kgpui::rgba(theme::hex(0xebcd8d))).hover(kgpui::rgba(theme::hex(0xf5dc9e)))
                        .outline(kgpui::rgba(theme::hex(0xfff2cc)), dp(2, dpi))
                        .foreground(theme::hex(0x3a260a), dp(30, dpi)).font_weight(700)
                        .on_click(ACT_PAY_CLAIM_RP), "開");
                    let _ = cv.child(cvp, kgpui::div(38247).w_full().h(dp(18, dpi))
                        .foreground(theme::hex(0xfce09c), dp(11.5, dpi)).opacity(0.85),
                        str("KChat · ", sym));
                };
            } else {
                // Claimed / Detail leaderboard view
                var tot_txt: u8[>..] = [];
                var my_txt: u8[>..] = [];
                crypto_pay::format_minor(pkt.total_minor, pkt.asset, tot_txt);
                if pkt.my_claimed_minor > 0 { crypto_pay::format_minor(pkt.my_claimed_minor, pkt.asset, my_txt); }
                let _ = ov.container(ovp, kgpui::div(38250).w(dp(380, dpi)).column(dp(12, dpi))
                    .padding(dp(20, dpi), dp(18, dpi)).rounded(dp(14, dpi)).bg(kgpui::rgba(p.card))
                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).occlude(), "RpDetail") { dt, dtp =>
                    let _ = dt.container(dtp, kgpui::div(38251).row(dp(8, dpi)).items_center().w_full().h(dp(24, dpi)), "RpDetHead") { h, hp =>
                        let _ = h.child(hp, kgpui::div(38252).flex_1().h(dp(22, dpi)).text_left()
                            .foreground(p.strong, dp(15, dpi)).font_weight(600),
                            str(pkt.sender_name[..], tr(zh, "'s Red Packet", " 的加密红包")));
                        let _ = h.child(hp, kgpui::div(38253).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                            .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(15, dpi)).on_click(act_close), "×");
                    };
                    if pkt.my_claimed_minor > 0 {
                        let _ = dt.child(dtp, kgpui::div(38254).w_full().h(dp(36, dpi))
                            .foreground(theme::hex(0xd94b38), dp(26, dpi)).font_weight(700).font_mono(),
                            str(my_txt[..], " ", sym));
                        let _ = dt.child(dtp, kgpui::div(38255).w_full().h(dp(18, dpi))
                            .foreground(p.muted, dp(12, dpi)), tr(zh, "Credited to your KChat wallet", "已存入 KChat 钱包余额"));
                    } else {
                        let st_msg = if pkt.status == crypto_pay::RP_CLAIMED_OUT { tr(zh, "All packets have been claimed.", "手慢了，红包已领完") }
                            else if pkt.status == crypto_pay::RP_EXPIRED { tr(zh, "This red packet has expired.", "该红包已过期，余款已退回") }
                            else { tr(zh, "Waiting to be claimed", "等待领取") };
                        let _ = dt.child(dtp, kgpui::div(38256).w_full().h(dp(26, dpi))
                            .foreground(p.muted, dp(13.5, dpi)).font_weight(500), st_msg);
                    }
                    let _ = dt.child(dtp, kgpui::div(38257).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                    let _ = dt.child(dtp, kgpui::div(38258).w_full().h(dp(18, dpi)).text_left()
                        .foreground(p.muted, dp(11.5, dpi)),
                        str(tr(zh, "Claimed ", "已领取 "), pkt.claimed_count, "/", pkt.total_count,
                            tr(zh, " · Total ", " 个 · 共 "), tot_txt[..], " ", sym));
                    let _ = dt.container(dtp, kgpui::div(38259).column(dp(6, dpi)).w_full().max_h(dp(200, dpi))
                        .track_scroll().overflow_hidden(), "ClaimList") { cl, clp =>
                        for ci in st.pay_active_claims.len {
                            let c = st.pay_active_claims[ci];
                            var ctxt: u8[>..] = [];
                            crypto_pay::format_minor(c.amount_minor, pkt.asset, ctxt);
                            let _ = cl.container(clp, kgpui::div(38260 + ci).row(dp(8, dpi)).items_center()
                                .w_full().h(dp(34, dpi)).px(dp(8, dpi)).rounded(dp(7, dpi))
                                .bg(kgpui::rgba(p.chip, 0.5)), "ClaimRow") { cr, crp =>
                                let _ = cr.child(crp, kgpui::div(38270 + ci).flex_1().h(dp(20, dpi)).text_left().truncate()
                                    .foreground(p.strong, dp(13, dpi)).font_weight(500), c.claimer_name[..]);
                                if c.is_best_luck {
                                    let _ = cr.child(crp, kgpui::div(38280 + ci).h(dp(20, dpi)).px(dp(6, dpi)).flex_none().rounded_full()
                                        .bg(kgpui::rgba(theme::hex(0xf59e0b), 0.18))
                                        .foreground(theme::hex(0xd97706), dp(10.5, dpi)).font_weight(600),
                                        tr(zh, "Best Luck", "手气最佳"));
                                }
                                let _ = cr.child(crp, kgpui::div(38290 + ci).flex_none().h(dp(20, dpi))
                                    .foreground(p.strong, dp(13, dpi)).font_weight(600).font_mono(),
                                    str(ctxt[..], " ", sym));
                            };
                        }
                    };
                };
            }
        } else if m == chat_state::MODAL_TRANSFER_DETAIL {
            let tx = st.pay_active_tx;
            let sym = crypto_pay::asset_code(tx.asset);
            var atxt: u8[>..] = [];
            crypto_pay::format_minor(tx.amount_minor, tx.asset, atxt);
            let is_recipient = tx.recipient_id[..] == st.session.user_id[..] || st.demo;
            let can_settle = tx.status == crypto_pay::TX_PENDING && is_recipient;
            let status_txt = if tx.status == crypto_pay::TX_ACCEPTED { tr(zh, "Transfer Received", "已收款") }
                else if tx.status == crypto_pay::TX_DECLINED { tr(zh, "Transfer Returned", "已退回") }
                else if tx.status == crypto_pay::TX_EXPIRED { tr(zh, "Transfer Expired", "已过期自动退回") }
                else { tr(zh, "Pending Confirmation", "待确认收款") };

            let _ = ov.container(ovp, kgpui::div(38310).w(dp(360, dpi)).column(dp(12, dpi))
                .items_center().padding(dp(22, dpi), dp(20, dpi)).rounded(dp(14, dpi)).bg(kgpui::rgba(p.card))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).occlude(), "TxDetailCard") { dt, dtp =>
                let _ = dt.container(dtp, kgpui::div(38311).row(0).justify_end().w_full().h(dp(22, dpi)), "TxCloseRow") { r, rp =>
                    let _ = r.child(rp, kgpui::div(38312).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                        .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(15, dpi)).on_click(act_close), "×");
                };
                let badge_col = if tx.status == crypto_pay::TX_ACCEPTED { theme::hex(0x07c160) }
                    else if tx.status == crypto_pay::TX_PENDING { theme::hex(0xfa9d3b) }
                    else { p.muted };
                let _ = dt.child(dtp, kgpui::div(38313).w(dp(48, dpi)).h(dp(48, dpi)).rounded_full()
                    .bg(kgpui::rgba(badge_col)).foreground(theme::hex(0xffffff), dp(22, dpi)).font_weight(700),
                    if tx.status == crypto_pay::TX_ACCEPTED { "✓" } else { "⇄" });
                let _ = dt.child(dtp, kgpui::div(38314).w_full().h(dp(20, dpi))
                    .foreground(p.strong, dp(14, dpi)).font_weight(600), status_txt);
                let _ = dt.child(dtp, kgpui::div(38315).w_full().h(dp(34, dpi))
                    .foreground(p.strong, dp(26, dpi)).font_weight(700).font_mono(), str(atxt[..], " ", sym));
                if tx.memo.len > 0 {
                    let _ = dt.child(dtp, kgpui::div(38316).w_full().h(dp(18, dpi)).truncate()
                        .foreground(p.muted, dp(12, dpi)), tx.memo[..]);
                }
                if st.pay_err.len > 0 {
                    let _ = dt.child(dtp, kgpui::div(38317).w_full().h(dp(18, dpi))
                        .foreground(p.danger, dp(12, dpi)), st.pay_err[..]);
                }
                if can_settle {
                    let _ = dt.child(dtp, kgpui::div(38318).w_full().h(dp(38, dpi)).rounded(dp(8, dpi))
                        .bg(kgpui::rgba(theme::hex(0xfa9d3b))).hover(kgpui::rgba(theme::hex(0xea8c2a)))
                        .foreground(theme::hex(0xffffff), dp(14, dpi)).font_weight(600)
                        .on_click(ACT_PAY_ACCEPT_TX), tr(zh, "Confirm Receipt", "确认收款"));
                    let _ = dt.child(dtp, kgpui::div(38319).w_full().h(dp(32, dpi)).rounded(dp(8, dpi))
                        .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(12.5, dpi))
                        .on_click(ACT_PAY_DECLINE_TX), tr(zh, "Return Transfer", "立即退回"));
                }
            };
        } else if m == chat_state::MODAL_WALLET_SUMMARY {
            let _ = ov.container(ovp, kgpui::div(38340).w(dp(400, dpi)).column(dp(12, dpi))
                .padding(dp(20, dpi), dp(18, dpi)).rounded(dp(14, dpi)).bg(kgpui::rgba(p.card))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).occlude(), "WalletCard") { wc, wcp =>
                let _ = wc.container(wcp, kgpui::div(38341).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)), "WHead") { h, hp =>
                    if st.pay_return_modal != chat_state::MODAL_NONE {
                        let _ = h.child(hp, kgpui::div(38342).h(dp(24, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(6, dpi))
                            .hover(kgpui::rgba(p.hover)).foreground(p.primary, dp(12.5, dpi))
                            .on_click(ACT_WALLET_BACK), tr(zh, "← Back", "← 返回"));
                    }
                    let _ = h.child(hp, kgpui::div(38343).flex_1().h(dp(22, dpi)).text_left()
                        .foreground(p.strong, dp(15, dpi)).font_weight(600), tr(zh, "Crypto Wallet", "加密钱包余额"));
                    let _ = h.child(hp, kgpui::div(38344).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                        .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(15, dpi)).on_click(act_close), "×");
                };
                if st.session.wallet_address.len > 0 {
                    let _ = wc.child(wcp, kgpui::div(38345).w_full().h(dp(18, dpi)).text_left().truncate()
                        .foreground(p.muted, dp(11, dpi)).font_mono(), st.session.wallet_address[..]);
                }
                let _ = wc.container(wcp, kgpui::div(38346).column(dp(6, dpi)).w_full(), "BalGrid") { bg, bgp =>
                    for r in 2 {
                        let _ = bg.container(bgp, kgpui::div(38347 + r).row(dp(8, dpi)).w_full().h(dp(58, dpi)), "BalCards") { br, brp =>
                            for c in 3 {
                                let slot = r * 3 + c;
                                let aid = crypto_pay::display_asset(slot);
                                let a = aid as i64;
                                var av: u8[>..] = [];
                                crypto_pay::format_minor(st.pay_avail[a], aid, av);
                                let _ = br.container(brp, kgpui::div(38350 + a).flex_1().h_full().column(dp(4, dpi))
                                    .justify_center().px(dp(9, dpi)).rounded(dp(9, dpi)).bg(kgpui::rgba(p.chip)), "BalTile") { bt, btp =>
                                    let _ = bt.container(btp, kgpui::div(38356 + a).row(dp(5, dpi)).items_center().w_full().h(dp(18, dpi)), "BalCoin") { bc, bcp =>
                                        let _ = bc.child(bcp, kgpui::div(38500 + a).w(dp(16, dpi)).h(dp(16, dpi)).flex_none().rounded_full()
                                            .bg(kgpui::rgba(theme::hex(crypto_pay::asset_brand_hex(aid))))
                                            .foreground(theme::hex(0xffffff), dp(9.5, dpi)).font_weight(700), crypto_pay::asset_glyph(aid));
                                        let _ = bc.child(bcp, kgpui::div(38510 + a).flex_1().h(dp(16, dpi)).text_left()
                                            .foreground(p.muted, dp(11, dpi)).font_weight(600), crypto_pay::asset_code(aid));
                                    };
                                    let _ = bt.child(btp, kgpui::div(38520 + a).w_full().h(dp(18, dpi)).text_left().truncate()
                                        .foreground(p.strong, dp(13.5, dpi)).font_weight(700).font_mono(), av[..]);
                                };
                            }
                        };
                    }
                };
                let _ = wc.child(wcp, kgpui::div(38365).w_full().h(dp(18, dpi)).text_left()
                    .foreground(p.muted, dp(11.5, dpi)), tr(zh, "Recent Activity", "最近账单"));
                let _ = wc.container(wcp, kgpui::div(38366).column(dp(5, dpi)).w_full().max_h(dp(180, dpi))
                    .track_scroll().overflow_hidden(), "LedgerList") { ll, llp =>
                    if st.pay_ledger.len == 0 {
                        let _ = ll.child(llp, kgpui::div(38367).w_full().h(dp(32, dpi))
                            .foreground(p.faint, dp(12, dpi)), tr(zh, "No transactions yet", "暂无交易记录"));
                    }
                    for li in st.pay_ledger.len {
                        let e = st.pay_ledger[li];
                        var dtxt: u8[>..] = [];
                        crypto_pay::format_minor(e.delta_minor, e.asset, dtxt);
                        let pos = e.delta_minor > 0;
                        let _ = ll.container(llp, kgpui::div(38370 + li).row(dp(8, dpi)).items_center()
                            .w_full().h(dp(30, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi))
                            .bg(kgpui::rgba(p.chip, 0.45)), "LedgerRow") { lr, lrp =>
                            let _ = lr.child(lrp, kgpui::div(38420 + li).flex_1().h(dp(18, dpi)).text_left().truncate()
                                .foreground(p.ink, dp(12, dpi)), e.kind[..]);
                            let _ = lr.child(lrp, kgpui::div(38470 + li).flex_none().h(dp(18, dpi))
                                .foreground(if pos { theme::hex(0x07c160) } else { p.strong }, dp(12, dpi)).font_weight(600).font_mono(),
                                str(if pos { "+" } else { "" }, dtxt[..], " ", crypto_pay::asset_code(e.asset)));
                        };
                    }
                };
            };
        }
    };
}
