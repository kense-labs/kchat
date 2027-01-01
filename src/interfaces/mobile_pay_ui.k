// KChat Mobile Interface Layer: WeChat-Style Crypto Red Packet & Transfer Modals.
namespace mobile_pay_ui;

import std;
import src.domain.crypto_pay;
import src.domain.message;
import src.application.chat_state;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;

fn asset_brand_col(asset: i32) -> u32 {
    return (crypto_pay::asset_brand_hex(asset) << 8) | 0xFF;
}

fn draw_field(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, ui: const mobile_theme::MobileUiState&,
              x: i32, y: i32, w: i32, field: i32, val: const u8[:], placeholder: const u8[:], masked: bool, rtl: bool) {
    let focused = ui.focused_field == field;
    mobile_kmob::rect(fb, x, y, w, 40, 8, p.bg, if focused { p.primary_fg } else { p.divider }, 1);
    var shown: u8[>..] = [];
    if val.len > 0 {
        if masked { for _ in val.len { shown.append("•"); } }
        else { shown.append(val); }
    } else {
        shown.append(placeholder);
    }
    mobile_kmob::text(fb, x + 12, y, w - 24, 40, shown[..], 14, 400,
                      if val.len > 0 { p.strong } else { p.faint },
                      mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, field, x, y, w, 40, mobile_kmob::ROLE_TEXT_INPUT, "pay_field", placeholder);
}

fn ledger_kind_label(zh: bool, kind: const u8[:]) -> const u8[:] {
    if kind == "red_packet_create" || kind == "rp_send" { return message::tr(zh, "Red Packet Sent", "发出加密红包"); }
    if kind == "red_packet_claim" || kind == "rp_claim" { return message::tr(zh, "Red Packet Claimed", "领取加密红包"); }
    if kind == "red_packet_refund" || kind == "rp_refund" { return message::tr(zh, "Red Packet Refunded", "红包过期退回"); }
    if kind == "transfer_create" || kind == "tx_send" { return message::tr(zh, "Transfer Sent", "发起加密转账"); }
    if kind == "transfer_accept" || kind == "tx_recv" { return message::tr(zh, "Transfer Received", "收到加密转账"); }
    if kind == "transfer_decline" || kind == "tx_decline" { return message::tr(zh, "Transfer Returned", "转账已退回"); }
    if kind == "transfer_refund" || kind == "tx_refund" { return message::tr(zh, "Transfer Expired", "转账过期退回"); }
    if kind == "faucet" || kind == "deposit" { return message::tr(zh, "Deposit / Credit", "充值入账"); }
    return kind;
}

fn short_wallet_addr(addr: const u8[:], out: u8[>..]&) {
    out.clear();
    if addr.len <= 14 { out.append(addr); return; }
    out.append(addr[..6]);
    out.append("…");
    out.append(addr[addr.len - 4..]);
}

// Full-screen Android/iOS WeChat-style Crypto Wallet page (all 6 coins + locked + scrollable activity)
fn render_wallet_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                        st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&,
                        as_tab: bool = false) {
    let zh = st.zh;
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let top_h: i32 = ui.safe_top + 48;
    let bot_h: i32 = if as_tab { 56 + ui.safe_bottom } else { ui.safe_bottom };
    let mgn: i32 = 16;
    let cw: i32 = ui.w - mgn * 2;

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);

    // Scrollable body
    let list_h = ui.h - top_h - bot_h;
    let total_card_h: i32 = 68;
    let addr_h: i32 = if st.session.wallet_address.len > 0 { 52 } else { 0 };
    let grid_h: i32 = 3 * 84 + 2 * 10;
    let ledger_rows: i32 = st.pay_ledger.len as! i32;
    let ledger_h: i32 = 44 + (if ledger_rows == 0 { 56 } else { ledger_rows * 56 });
    let total_h: i32 = 16 + total_card_h + 12 + addr_h + (if addr_h > 0 { 12 } else { 0 }) + grid_h + 16 + ledger_h + 24;
    ui.list_scroll_max = if total_h > list_h { total_h - list_h } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);

    let old_top = fb.hit_top;
    let old_bot = fb.hit_bottom;
    fb.hit_top = top_h;
    fb.hit_bottom = ui.h - bot_h;

    var y = top_h + 14 - ui.list_scroll_y;

    // Portfolio Total Estimated USD Value Card
    if y + total_card_h >= top_h && y <= ui.h {
        var tot_usd: u8[>..] = [];
        crypto_pay::format_usd_cents(st.pay_total_usd_cents, tot_usd);
        mobile_kmob::rect(fb, mgn, y, cw, total_card_h, 12, p.surface, p.divider, 1);
        mobile_kmob::text(fb, mgn + 14, y + 10, cw - 120, 16, message::tr(zh, "Est. Total Value (USD)", "总资产估值（USD）"), 11, 500, p.muted, al, true, rtl, true);
        mobile_kmob::text(fb, mgn + 14, y + 28, cw - 120, 30, tot_usd[..], 23, 700, p.strong, al, true, false, true);
        mobile_kmob::text(fb, mgn + cw - 110, y + 24, 96, 20, message::tr(zh, "Market cache", "实时行情折算"), 10, 500, p.faint, mobile_kmob::ALIGN_RIGHT, true, rtl, true);
    }
    y += total_card_h + 12;

    // Wallet address card with 1-tap copy
    if st.session.wallet_address.len > 0 {
        if y + 52 >= top_h && y <= ui.h {
            var saddr: u8[>..] = [];
            short_wallet_addr(st.session.wallet_address[..], saddr);
            mobile_kmob::rect(fb, mgn, y, cw, 48, 10, p.surface, p.divider, 1);
            mobile_kmob::text(fb, mgn + 14, y + 6, cw - 110, 16, message::tr(zh, "Wallet Address", "本机钱包地址"), 11, 500, p.muted, al, true, rtl, true);
            mobile_kmob::text(fb, mgn + 14, y + 23, cw - 110, 18, saddr[..], 13, 600, p.strong, al, true, false, true);
            let cp_x = if rtl { mgn + 10 } else { mgn + cw - 82 };
            mobile_kmob::rect(fb, cp_x, y + 10, 72, 28, 14, p.tonal);
            mobile_kmob::text(fb, cp_x, y + 10, 72, 28, message::tr(zh, "Copy", "复制地址"), 12, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, false, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_WALLET_COPY_ADDR, 0, mgn, y, cw, 48, mobile_kmob::ROLE_BUTTON, "wal_copy", "Copy Address");
        }
        y += 60;
    }

    // 6-Asset Multi-Chain Balance Grid (3 rows × 2 cards: USDT, USDC, TRX, ETH, BTC, SOL)
    let tw = (cw - 10) / 2;
    for r in 3 {
        let ry = y + (r as! i32) * 94;
        if ry + 84 >= top_h && ry <= ui.h {
            for c in 2 {
                let slot = r * 2 + c;
                let aid = crypto_pay::display_asset(slot);
                let a = aid as i64;
                let tx = mgn + (c as! i32) * (tw + 10);
                var av: u8[>..] = [];
                crypto_pay::format_minor(st.pay_avail[a], aid, av);
                var uval: u8[>..] = [];
                crypto_pay::format_usd_cents(st.pay_usd_cents[a], uval);
                var sp: u8[>..] = [];
                crypto_pay::format_usd_price(st.pay_usd_price_micro[a], sp);
                let has_lk = st.pay_locked[a] > 0;
                var lk: u8[>..] = [];
                if has_lk { crypto_pay::format_minor(st.pay_locked[a], aid, lk); }

                mobile_kmob::rect(fb, tx, ry, tw, 84, 12, p.surface, p.divider, 1);
                mobile_kmob::rect(fb, tx + 12, ry + 11, 22, 22, 11, asset_brand_col(aid));
                mobile_kmob::text(fb, tx + 12, ry + 11, 22, 22, crypto_pay::asset_glyph(aid), 12, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
                mobile_kmob::text(fb, tx + 40, ry + 11, tw - 96, 20, crypto_pay::asset_code(aid), 14, 700, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
                mobile_kmob::text(fb, tx + tw - 56, ry + 12, 46, 18, crypto_pay::asset_network(aid), 10, 500, p.faint, mobile_kmob::ALIGN_RIGHT, true, false, true);
                mobile_kmob::text(fb, tx + 12, ry + 37, tw - 24, 22, av[..], 17, 700, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
                let right_lbl: u8[>..] = if has_lk {
                    str(message::tr(zh, "Locked ", "冻结 "), lk[..])
                } else {
                    str("@", sp[..])
                };
                mobile_kmob::text(fb, tx + 12, ry + 61, tw / 2, 16, str("≈ ", uval[..]), 11, 500, p.muted, mobile_kmob::ALIGN_LEFT, true, false, true);
                mobile_kmob::text(fb, tx + tw / 2 + 4, ry + 61, tw / 2 - 16, 16, right_lbl[..], 10, 500,
                                  if has_lk { 0xFA9D3BFF } else { p.faint }, mobile_kmob::ALIGN_RIGHT, true, rtl, true);
            }
        }
    }
    y += grid_h + 16;

    // Recent Activity Card
    if y + ledger_h >= top_h && y <= ui.h {
        mobile_kmob::rect(fb, mgn, y, cw, ledger_h, 12, p.surface, p.divider, 1);
        mobile_kmob::text(fb, mgn + 14, y + 12, cw - 90, 20, message::tr(zh, "Recent Activity", "最近账单明细"), 14, 600, p.strong, al, true, rtl, true);
        mobile_kmob::text(fb, mgn + cw - 80, y + 13, 66, 18, str(ledger_rows, message::tr(zh, " items", " 笔")), 11, 400, p.faint, mobile_kmob::ALIGN_RIGHT, true, rtl, true);
        mobile_kmob::line(fb, mgn + 14, y + 40, mgn + cw - 14, y + 40, 6, p.divider);
    }
    var ly = y + 44;
    if ledger_rows == 0 {
        if ly + 56 >= top_h && ly <= ui.h {
            mobile_kmob::text(fb, mgn + 14, ly + 14, cw - 28, 24,
                              message::tr(zh, "No transactions yet", "暂无收支记录"),
                              13, 400, p.faint, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        }
    } else {
        for li in st.pay_ledger.len {
            if ly + 56 >= top_h && ly <= ui.h {
                let item = st.pay_ledger[li];
                var damt: u8[>..] = [];
                crypto_pay::format_minor(item.delta_minor, item.asset, damt);
                var bamt: u8[>..] = [];
                crypto_pay::format_minor(item.balance_after, item.asset, bamt);
                let pos = item.delta_minor >= 0;
                let sym = crypto_pay::asset_code(item.asset);
                mobile_kmob::rect(fb, mgn + 14, ly + 14, 26, 26, 13, asset_brand_col(item.asset));
                mobile_kmob::text(fb, mgn + 14, ly + 14, 26, 26, crypto_pay::asset_glyph(item.asset), 12, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
                mobile_kmob::text(fb, mgn + 48, ly + 8, cw - 170, 20, ledger_kind_label(zh, item.kind[..]), 13, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::text(fb, mgn + 48, ly + 29, cw - 170, 17, str(message::tr(zh, "Bal: ", "余额："), bamt[..], " ", sym), 11, 400, p.faint, mobile_kmob::ALIGN_LEFT, true, false, true);
                mobile_kmob::text(fb, mgn + cw - 122, ly + 16, 108, 22, str(if pos { "+" } else { "" }, damt[..], " ", sym), 13, 700,
                                  if pos { 0x07C160FF } else { p.strong }, mobile_kmob::ALIGN_RIGHT, true, false, true);
                if li + 1 < st.pay_ledger.len {
                    mobile_kmob::line(fb, mgn + 48, ly + 55, mgn + cw - 14, ly + 55, 6, p.divider);
                }
            }
            ly += 56;
        }
    }

    fb.hit_top = old_top;
    fb.hit_bottom = old_bot;

    // Top Navigation Bar (painted above scrolled content)
    mobile_kmob::rect(fb, 0, 0, ui.w, top_h, 0, p.surface);
    mobile_kmob::line(fb, 0, top_h - 1, ui.w, top_h - 1, 6, p.divider);
    if !as_tab {
        let back_x = if rtl { ui.w - 72 } else { 8 };
        mobile_kmob::text(fb, back_x, ui.safe_top, 64, 48, message::tr(zh, "‹ Back", "‹ 返回"), 15, 500, p.primary_fg, mobile_kmob::ALIGN_CENTER, false, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_BACK, 0, back_x, ui.safe_top, 72, 48, mobile_kmob::ROLE_BUTTON, "wal_back", "Back");
    }
    mobile_kmob::text(fb, 76, ui.safe_top, ui.w - 152, 48, message::tr(zh, "Wallet", "我的钱包"), 17, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    let ref_x = if rtl { 8 } else { ui.w - 80 };
    let busy = st.pay_wallet_dirty || st.pay_wallet_loading || st.pay_wallet_spinning;
    mobile_kmob::text(fb, ref_x, ui.safe_top, 72, 48,
                      if busy { message::tr(zh, "◌ Sync…", "◌ 刷新中") } else { message::tr(zh, "↻ Refresh", "↻ 刷新") },
                      14, 500, if busy { p.muted } else { p.primary_fg }, mobile_kmob::ALIGN_CENTER, false, rtl, true);
    if !busy {
        mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_WALLET_REFRESH, 0, ref_x, ui.safe_top, 72, 48, mobile_kmob::ROLE_BUTTON, "wal_refresh", "Refresh");
    }
}

fn render_modals(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                 st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let m = st.modal;
    if m < chat_state::MODAL_SEND_RED_PACKET || m > chat_state::MODAL_WALLET_SUMMARY { return; }
    let zh = st.zh;
    let rtl = st.rtl;

    // Translucent scrim blocking underlying taps
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, 128));
    mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, 0, 0, ui.w, ui.h, mobile_kmob::ROLE_BUTTON, "pay_scrim", "Close");

    let cw: i32 = if ui.w - 32 > 360 { 360 } else { ui.w - 32 };
    let cx: i32 = (ui.w - cw) / 2;

    if m == chat_state::MODAL_SEND_RED_PACKET || m == chat_state::MODAL_SEND_TRANSFER {
        let is_rp = m == chat_state::MODAL_SEND_RED_PACKET;
        let is_grp = is_rp && st.active_ch_type == 2;
        let show_pass = !st.demo && st.session.wallet_address.len > 0;
        let ch: i32 = 378 + (if is_grp { 96 } else { 0 }) + (if show_pass { 64 } else { 0 }) + (if st.pay_err.len > 0 { 24 } else { 0 });
        let cy: i32 = if (ui.h - ch) / 2 < ui.safe_top + 16 { ui.safe_top + 16 } else { (ui.h - ch) / 2 };

        mobile_kmob::rect(fb, cx, cy, cw, ch, 14, p.surface, p.divider, 1);
        mobile_kmob::add_hit(fb, 0, 0, cx, cy, cw, ch, mobile_kmob::ROLE_REGION, "pay_card", "");

        var bal_txt: u8[>..] = [];
        crypto_pay::format_minor(st.pay_avail[st.pay_asset], st.pay_asset, bal_txt);
        let sym = crypto_pay::asset_code(st.pay_asset);
        let title = if is_rp { message::tr(zh, "Send Red Packet", "发加密红包") } else { message::tr(zh, "Crypto Transfer", "发起加密转账") };
        mobile_kmob::text(fb, cx + 16, cy + 14, cw - 150, 24, title, 16, 600, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);

        // Balance pill -> Wallet Summary
        let bpill_w: i32 = 128;
        let bpill_x = cx + cw - bpill_w - 40;
        mobile_kmob::rect(fb, bpill_x, cy + 14, bpill_w, 24, 12, p.tonal);
        mobile_kmob::text(fb, bpill_x + 6, cy + 14, bpill_w - 12, 24, str(message::tr(zh, "Bal ", "余额 "), bal_txt[..], " ", sym), 11, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_WALLET, 0, bpill_x, cy + 10, bpill_w, 32, mobile_kmob::ROLE_BUTTON, "pay_bal", "Wallet");

        // Close button
        mobile_kmob::text(fb, cx + cw - 34, cy + 12, 24, 28, "×", 18, 500, p.muted, mobile_kmob::ALIGN_CENTER, false, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, cx + cw - 38, cy + 8, 34, 34, mobile_kmob::ROLE_BUTTON, "pay_close", "Close");

        var y = cy + 46;
        mobile_kmob::text(fb, cx + 16, y, cw - 32, 18, str(message::tr(zh, "To: ", "发送给："), st.active_title[..]), 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        y += 26;

        // 2x3 Asset pills (Row 1: USDT / USDC / TRX; Row 2: ETH / BTC / SOL)
        let pw = (cw - 32 - 12) / 3;
        for r in 2 {
            for c in 3 {
                let slot = r * 3 + c;
                let aid = crypto_pay::display_asset(slot);
                let ax = cx + 16 + (c as! i32) * (pw + 6);
                let ay = y + (r as! i32) * 38;
                let act = st.pay_asset == aid;
                mobile_kmob::rect(fb, ax, ay, pw, 32, 8, if act { p.primary_fg } else { p.tonal });
                mobile_kmob::rect(fb, ax + 10, ay + 7, 18, 18, 9, asset_brand_col(aid));
                mobile_kmob::text(fb, ax + 10, ay + 7, 18, 18, crypto_pay::asset_glyph(aid), 10, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
                mobile_kmob::text(fb, ax + 32, ay, pw - 36, 32, crypto_pay::asset_code(aid), 13, 600,
                                  if act { 0xFFFFFFFF } else { p.strong }, mobile_kmob::ALIGN_LEFT, false, false, true);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_ASSET, aid, ax, ay, pw, 32, mobile_kmob::ROLE_BUTTON, "pay_asset", crypto_pay::asset_code(aid));
            }
        }
        y += 78;

        if is_grp {
            let kw = (cw - 32 - 8) / 2;
            let lk = st.pay_kind != crypto_pay::RP_EQUAL;
            mobile_kmob::rect(fb, cx + 16, y, kw, 30, 8, if lk { 0xD94B38FF } else { p.tonal });
            mobile_kmob::text(fb, cx + 16, y, kw, 30, message::tr(zh, "Lucky Draw", "拼手气红包"), 12, 600, if lk { 0xFFFFFFFF } else { p.strong }, mobile_kmob::ALIGN_CENTER, false, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_KIND, crypto_pay::RP_LUCKY, cx + 16, y, kw, 30, mobile_kmob::ROLE_BUTTON, "pay_lucky", "Lucky");

            mobile_kmob::rect(fb, cx + 16 + kw + 8, y, kw, 30, 8, if !lk { 0xD94B38FF } else { p.tonal });
            mobile_kmob::text(fb, cx + 16 + kw + 8, y, kw, 30, message::tr(zh, "Equal Split", "普通等额红包"), 12, 600, if !lk { 0xFFFFFFFF } else { p.strong }, mobile_kmob::ALIGN_CENTER, false, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_KIND, crypto_pay::RP_EQUAL, cx + 16 + kw + 8, y, kw, 30, mobile_kmob::ROLE_BUTTON, "pay_equal", "Equal");
            y += 38;

            mobile_kmob::text(fb, cx + 16, y, cw - 32, 16, message::tr(zh, "Number of packets (1-100)", "红包个数（1~100）"), 11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
            y += 20;
            draw_field(fb, p, ui, cx + 16, y, cw - 32, mobile_theme::MFLD_PAY_COUNT, st.pay_count_in[..], "3", false, rtl);
            y += 46;
        }

        mobile_kmob::text(fb, cx + 16, y, cw - 32, 16,
                          str(if is_rp && is_grp { message::tr(zh, "Total amount (", "总金额（") } else { message::tr(zh, "Amount (", "金额（") }, sym, " · ", crypto_pay::asset_network(st.pay_asset), message::tr(zh, ")", "）")),
                          11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        y += 20;
        draw_field(fb, p, ui, cx + 16, y, cw - 32, mobile_theme::MFLD_PAY_AMOUNT, st.pay_amount_in[..],
                   crypto_pay::asset_placeholder(st.pay_asset), false, rtl);
        y += 48;

        mobile_kmob::text(fb, cx + 16, y, cw - 32, 16,
                          if is_rp { message::tr(zh, "Greeting", "祝福语") } else { message::tr(zh, "Memo (optional)", "转账说明（选填）") },
                          11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        y += 20;
        draw_field(fb, p, ui, cx + 16, y, cw - 32, mobile_theme::MFLD_PAY_MEMO, st.pay_memo_in[..],
                   if is_rp { message::tr(zh, "Best wishes!", "恭喜发财，大吉大利") } else { message::tr(zh, "Add a note…", "添加转账备注…") }, false, rtl);
        y += 48;

        if show_pass {
            mobile_kmob::text(fb, cx + 16, y, cw - 32, 16, message::tr(zh, "Wallet password (EIP-191)", "钱包密码（EIP-191 签名确认）"), 11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
            y += 20;
            draw_field(fb, p, ui, cx + 16, y, cw - 32, mobile_theme::MFLD_PAY_PASS, st.pay_pass_in[..], message::tr(zh, "Enter device wallet password", "输入本机钱包密码"), true, rtl);
            y += 48;
        }

        if st.pay_err.len > 0 {
            mobile_kmob::text(fb, cx + 16, y, cw - 32, 18, st.pay_err[..], 12, 400, 0xE53935FF, mobile_kmob::ALIGN_LEFT, true, rtl, true);
            y += 22;
        }

        let cta_bg: u32 = if is_rp { 0xD94B38FF } else { 0xFA9D3BFF };
        let cta_lbl = if is_rp { message::tr(zh, "Put Crypto in Red Packet", "塞钱进红包") } else { message::tr(zh, "Confirm Transfer", "确认转账") };
        mobile_kmob::rect(fb, cx + 16, y + 4, cw - 32, 42, 10, cta_bg);
        mobile_kmob::text(fb, cx + 16, y + 4, cw - 32, 42, cta_lbl, 15, 600, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, rtl, true);
        mobile_kmob::add_hit(fb, if is_rp { mobile_theme::ACT_PAY_SUBMIT_RP } else { mobile_theme::ACT_PAY_SUBMIT_TX }, 0, cx + 16, y + 4, cw - 32, 42, mobile_kmob::ROLE_BUTTON, "pay_submit", cta_lbl);
    } else if m == chat_state::MODAL_OPEN_RED_PACKET {
        let pkt = st.pay_active_pkt;
        let sym = crypto_pay::asset_code(pkt.asset);
        let show_cover = pkt.status == crypto_pay::RP_OPEN && pkt.my_claimed_minor == 0 &&
                         (pkt.channel_type == 2 || pkt.target_id[..] == st.session.user_id[..]);
        if show_cover {
            let rw: i32 = 296;
            let rh: i32 = 408;
            let rx = (ui.w - rw) / 2;
            let ry = (ui.h - rh) / 2;
            mobile_kmob::rect(fb, rx, ry, rw, rh, 18, 0xD94B38FF, 0xFCE09CFF, 1);
            mobile_kmob::add_hit(fb, 0, 0, rx, ry, rw, rh, mobile_kmob::ROLE_REGION, "rp_cover", "");
            mobile_kmob::text(fb, rx + rw - 38, ry + 12, 28, 28, "×", 18, 600, 0xFCE09CFF, mobile_kmob::ALIGN_CENTER, false, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, rx + rw - 42, ry + 8, 36, 36, mobile_kmob::ROLE_BUTTON, "rp_close", "Close");

            mobile_kmob::text(fb, rx + 20, ry + 56, rw - 40, 24,
                              str(pkt.sender_name[..], message::tr(zh, "'s Red Packet", " 的红包")),
                              15, 600, 0xFCE09CFF, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            let greet = if pkt.greeting.len > 0 { pkt.greeting[..] } else { message::tr(zh, "Best wishes!", "恭喜发财，大吉大利") };
            mobile_kmob::text(fb, rx + 20, ry + 94, rw - 40, 56, greet, 20, 700, 0xFFF5DCFF, mobile_kmob::ALIGN_CENTER, false, rtl, true);

            // Gold circular "開" button
            let bx = rx + (rw - 88) / 2;
            let by = ry + rh - 146;
            mobile_kmob::rect(fb, bx, by, 88, 88, 44, 0xEBCD8DFF, 0xFFF2CCFF, 2);
            mobile_kmob::text(fb, bx, by, 88, 88, "開", 32, 700, 0x3A260AFF, mobile_kmob::ALIGN_CENTER, false, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_CLAIM_RP, 0, bx, by, 88, 88, mobile_kmob::ROLE_BUTTON, "rp_open", "開");

            mobile_kmob::text(fb, rx + 20, ry + rh - 36, rw - 40, 20, str("KChat · ", sym), 12, 400, 0xFCE09CFF, mobile_kmob::ALIGN_CENTER, false, false, true);
        } else {
            var tot_txt: u8[>..] = [];
            var my_txt: u8[>..] = [];
            crypto_pay::format_minor(pkt.total_minor, pkt.asset, tot_txt);
            if pkt.my_claimed_minor > 0 { crypto_pay::format_minor(pkt.my_claimed_minor, pkt.asset, my_txt); }
            let rows: i32 = if st.pay_active_claims.len > 5 { 5 } else { st.pay_active_claims.len as! i32 };
            let ch: i32 = 216 + rows * 44;
            let cy = (ui.h - ch) / 2;
            mobile_kmob::rect(fb, cx, cy, cw, ch, 14, p.surface, p.divider, 1);
            mobile_kmob::add_hit(fb, 0, 0, cx, cy, cw, ch, mobile_kmob::ROLE_REGION, "rp_det", "");

            mobile_kmob::text(fb, cx + 16, cy + 14, cw - 52, 24,
                              str(pkt.sender_name[..], message::tr(zh, "'s Red Packet", " 的红包")),
                              15, 600, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
            mobile_kmob::text(fb, cx + cw - 36, cy + 12, 24, 28, "×", 18, 500, p.muted, mobile_kmob::ALIGN_CENTER, false, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, cx + cw - 40, cy + 8, 36, 36, mobile_kmob::ROLE_BUTTON, "rp_det_close", "Close");

            let amt_hero = if pkt.my_claimed_minor > 0 { str(my_txt[..], " ", sym) } else { str(tot_txt[..], " ", sym) };
            mobile_kmob::text(fb, cx + 16, cy + 52, cw - 32, 34, amt_hero[..], 26, 700, 0xD94B38FF, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::text(fb, cx + 16, cy + 92, cw - 32, 18,
                              str(message::tr(zh, "Claimed ", "已领取 "), pkt.claimed_count, "/", pkt.total_count,
                                  message::tr(zh, " · Total ", " 个 · 共 "), tot_txt[..], " ", sym),
                              12, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::line(fb, cx + 16, cy + 122, cx + cw - 16, cy + 122, 6, p.divider);

            var ry = cy + 132;
            for ci in rows {
                let cl = st.pay_active_claims[ci];
                var camt: u8[>..] = [];
                crypto_pay::format_minor(cl.amount_minor, pkt.asset, camt);
                let cname = if cl.claimer_name.len > 0 { cl.claimer_name[..] } else { cl.claimer_id[..] };
                mobile_kmob::text(fb, cx + 16, ry, cw - 140, 22, cname, 14, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::text(fb, cx + cw - 130, ry, 114, 22, str(camt[..], " ", sym), 14, 600, p.strong, mobile_kmob::ALIGN_RIGHT, true, false, true);
                if cl.is_best_luck {
                    mobile_kmob::text(fb, cx + cw - 130, ry + 20, 114, 16, message::tr(zh, "★ Best Luck", "★ 手气最佳"), 11, 600, 0xD9822BFF, mobile_kmob::ALIGN_RIGHT, false, rtl, true);
                }
                ry += 44;
            }
        }
    } else if m == chat_state::MODAL_TRANSFER_DETAIL {
        let tx = st.pay_active_tx;
        let sym = crypto_pay::asset_code(tx.asset);
        var amt_txt: u8[>..] = [];
        crypto_pay::format_minor(tx.amount_minor, tx.asset, amt_txt);
        let can_settle = tx.status == crypto_pay::TX_PENDING && (tx.recipient_id[..] == st.session.user_id[..] || st.demo);
        let ch: i32 = if can_settle { 296 } else { 228 };
        let cy = (ui.h - ch) / 2;
        mobile_kmob::rect(fb, cx, cy, cw, ch, 14, p.surface, p.divider, 1);
        mobile_kmob::add_hit(fb, 0, 0, cx, cy, cw, ch, mobile_kmob::ROLE_REGION, "tx_det", "");

        mobile_kmob::text(fb, cx + 16, cy + 14, cw - 52, 24, message::tr(zh, "Transfer Details", "转账详情"), 15, 600, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::text(fb, cx + cw - 36, cy + 12, 24, 28, "×", 18, 500, p.muted, mobile_kmob::ALIGN_CENTER, false, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, cx + cw - 40, cy + 8, 36, 36, mobile_kmob::ROLE_BUTTON, "tx_close", "Close");

        let st_lbl = if tx.status == crypto_pay::TX_ACCEPTED { message::tr(zh, "Received", "已收款") }
            else if tx.status == crypto_pay::TX_DECLINED { message::tr(zh, "Returned", "已退回") }
            else if tx.status == crypto_pay::TX_EXPIRED { message::tr(zh, "Expired & Refunded", "已过期退回") }
            else { message::tr(zh, "Waiting for confirmation", "待确认收款") };
        mobile_kmob::text(fb, cx + 16, cy + 56, cw - 32, 20, st_lbl, 13, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::text(fb, cx + 16, cy + 84, cw - 32, 36, str(amt_txt[..], " ", sym), 26, 700, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);
        if tx.memo.len > 0 {
            mobile_kmob::text(fb, cx + 16, cy + 126, cw - 32, 20, tx.memo[..], 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        }

        if can_settle {
            mobile_kmob::rect(fb, cx + 20, cy + 172, cw - 40, 42, 10, 0xFA9D3BFF);
            mobile_kmob::text(fb, cx + 20, cy + 172, cw - 40, 42, message::tr(zh, "Confirm Receipt", "确认收款"), 15, 600, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_ACCEPT_TX, 0, cx + 20, cy + 172, cw - 40, 42, mobile_kmob::ROLE_BUTTON, "tx_acc", "Confirm");

            mobile_kmob::rect(fb, cx + 20, cy + 224, cw - 40, 40, 10, p.tonal);
            mobile_kmob::text(fb, cx + 20, cy + 224, cw - 40, 40, message::tr(zh, "Return Now", "立即退回"), 14, 500, p.strong, mobile_kmob::ALIGN_CENTER, false, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_DECLINE_TX, 0, cx + 20, cy + 224, cw - 40, 40, mobile_kmob::ROLE_BUTTON, "tx_dec", "Return");
        }
    } else if m == chat_state::MODAL_WALLET_SUMMARY {
        let lrows: i32 = if st.pay_ledger.len > 4 { 4 } else { st.pay_ledger.len as! i32 };
        let ch: i32 = 248 + lrows * 36;
        let cy = (ui.h - ch) / 2;
        mobile_kmob::rect(fb, cx, cy, cw, ch, 14, p.surface, p.divider, 1);
        mobile_kmob::add_hit(fb, 0, 0, cx, cy, cw, ch, mobile_kmob::ROLE_REGION, "wal_card", "");

        mobile_kmob::text(fb, cx + 16, cy + 14, 56, 24, message::tr(zh, "‹ Back", "‹ 返回"), 13, 600, p.primary_fg, mobile_kmob::ALIGN_LEFT, false, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_WALLET_BACK, 0, cx + 10, cy + 8, 68, 36, mobile_kmob::ROLE_BUTTON, "wal_back", "Back");
        mobile_kmob::text(fb, cx + 72, cy + 14, cw - 112, 24, message::tr(zh, "Wallet & Ledger", "钱包余额与流水"), 15, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::text(fb, cx + cw - 36, cy + 12, 24, 28, "×", 18, 500, p.muted, mobile_kmob::ALIGN_CENTER, false, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_PAY_MODAL, 0, cx + cw - 40, cy + 8, 36, 36, mobile_kmob::ROLE_BUTTON, "wal_close", "Close");

        var y = cy + 54;
        let tw = (cw - 32 - 8) / 2;
        for r in 3 {
            for c in 2 {
                let slot = r * 2 + c;
                let aid = crypto_pay::display_asset(slot);
                let a = aid as i64;
                let tx = cx + 16 + (c as! i32) * (tw + 8);
                let ty = y + (r as! i32) * 50;
                var av: u8[>..] = [];
                crypto_pay::format_minor(st.pay_avail[a], aid, av);
                mobile_kmob::rect(fb, tx, ty, tw, 44, 8, p.bg);
                mobile_kmob::rect(fb, tx + 8, ty + 11, 20, 20, 10, asset_brand_col(aid));
                mobile_kmob::text(fb, tx + 8, ty + 11, 20, 20, crypto_pay::asset_glyph(aid), 11, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
                mobile_kmob::text(fb, tx + 34, ty + 4, tw - 40, 16, crypto_pay::asset_code(aid), 12, 700, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
                mobile_kmob::text(fb, tx + 34, ty + 21, tw - 40, 18, av[..], 12, 600, p.muted, mobile_kmob::ALIGN_LEFT, true, false, true);
            }
        }
        y += 156;

        mobile_kmob::text(fb, cx + 16, y + 4, cw - 32, 18, message::tr(zh, "Recent Activity", "最近流水"), 12, 600, p.muted, mobile_kmob::ALIGN_LEFT, false, rtl, true);
        y += 28;
        for li in lrows {
            let item = st.pay_ledger[li];
            var damt: u8[>..] = [];
            crypto_pay::format_minor(item.delta_minor, item.asset, damt);
            let sign = if item.delta_minor >= 0 { "+" } else { "" };
            mobile_kmob::text(fb, cx + 16, y, cw - 140, 28, ledger_kind_label(zh, item.kind[..]), 12, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
            mobile_kmob::text(fb, cx + cw - 130, y, 114, 28, str(sign, damt[..], " ", crypto_pay::asset_code(item.asset)), 12, 600,
                              if item.delta_minor >= 0 { 0x07C160FF } else { p.strong }, mobile_kmob::ALIGN_RIGHT, true, false, true);
            y += 36;
        }
    }
}
