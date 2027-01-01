// KChat Mobile Interface Layer: WeChat-Style Crypto Red Packet & Transfer Modals.
namespace mobile_pay_ui;

import std;
import src.domain.crypto_pay;
import src.domain.message;
import src.application.chat_state;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;

fn asset_brand_col(asset: i32) -> u32 {
    if asset == crypto_pay::ASSET_USDC { return 0x2775CAFF; }
    if asset == crypto_pay::ASSET_ETH  { return 0x627EEAFF; }
    return 0x26A17BFF;
}

fn asset_glyph(asset: i32) -> const u8[:] {
    if asset == crypto_pay::ASSET_USDC { return "$"; }
    if asset == crypto_pay::ASSET_ETH  { return "◆"; }
    return "₮";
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
        let ch: i32 = 340 + (if is_grp { 96 } else { 0 }) + (if show_pass { 64 } else { 0 }) + (if st.pay_err.len > 0 { 24 } else { 0 });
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

        // Asset pills (USDT / USDC / ETH) with distinct coin logos
        let pw = (cw - 32 - 12) / 3;
        for a in 3 {
            let aid = a as! i32;
            let ax = cx + 16 + aid * (pw + 6);
            let act = st.pay_asset == aid;
            mobile_kmob::rect(fb, ax, y, pw, 32, 8, if act { p.primary_fg } else { p.tonal });
            mobile_kmob::rect(fb, ax + 10, y + 7, 18, 18, 9, asset_brand_col(aid));
            mobile_kmob::text(fb, ax + 10, y + 7, 18, 18, asset_glyph(aid), 10, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
            mobile_kmob::text(fb, ax + 32, y, pw - 36, 32, crypto_pay::asset_code(aid), 13, 600,
                              if act { 0xFFFFFFFF } else { p.strong }, mobile_kmob::ALIGN_LEFT, false, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PAY_ASSET, aid, ax, y, pw, 32, mobile_kmob::ROLE_BUTTON, "pay_asset", crypto_pay::asset_code(aid));
        }
        y += 40;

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
                          str(if is_rp && is_grp { message::tr(zh, "Total amount (", "总金额（") } else { message::tr(zh, "Amount (", "金额（") }, sym, message::tr(zh, ")", "）")),
                          11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        y += 20;
        draw_field(fb, p, ui, cx + 16, y, cw - 32, mobile_theme::MFLD_PAY_AMOUNT, st.pay_amount_in[..],
                   if st.pay_asset == crypto_pay::ASSET_ETH { "0.05" } else { "10.00" }, false, rtl);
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
        for a in 3 {
            let aid = a as! i32;
            var av: u8[>..] = [];
            var lk: u8[>..] = [];
            crypto_pay::format_minor(st.pay_avail[a], aid, av);
            crypto_pay::format_minor(st.pay_locked[a], aid, lk);
            mobile_kmob::rect(fb, cx + 16, y, cw - 32, 42, 8, p.bg);
            mobile_kmob::rect(fb, cx + 26, y + 10, 22, 22, 11, asset_brand_col(aid));
            mobile_kmob::text(fb, cx + 26, y + 10, 22, 22, asset_glyph(aid), 12, 700, 0xFFFFFFFF, mobile_kmob::ALIGN_CENTER, false, false, true);
            mobile_kmob::text(fb, cx + 54, y, 56, 42, crypto_pay::asset_code(aid), 14, 700, p.strong, mobile_kmob::ALIGN_LEFT, false, false, true);
            mobile_kmob::text(fb, cx + 110, y + 4, cw - 138, 18, str(message::tr(zh, "Avail ", "可用 "), av[..]), 13, 600, p.strong, mobile_kmob::ALIGN_RIGHT, true, false, true);
            mobile_kmob::text(fb, cx + 110, y + 22, cw - 138, 16, str(message::tr(zh, "Locked ", "冻结 "), lk[..]), 11, 400, p.muted, mobile_kmob::ALIGN_RIGHT, true, false, true);
            y += 48;
        }

        mobile_kmob::text(fb, cx + 16, y + 4, cw - 32, 18, message::tr(zh, "Recent Activity", "最近流水"), 12, 600, p.muted, mobile_kmob::ALIGN_LEFT, false, rtl, true);
        y += 28;
        for li in lrows {
            let item = st.pay_ledger[li];
            var damt: u8[>..] = [];
            crypto_pay::format_minor(item.delta_minor, item.asset, damt);
            let sign = if item.delta_minor >= 0 { "+" } else { "" };
            mobile_kmob::text(fb, cx + 16, y, cw - 140, 28, item.kind[..], 12, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
            mobile_kmob::text(fb, cx + cw - 130, y, 114, 28, str(sign, damt[..], " ", crypto_pay::asset_code(item.asset)), 12, 600,
                              if item.delta_minor >= 0 { 0x07C160FF } else { p.strong }, mobile_kmob::ALIGN_RIGHT, true, false, true);
            y += 36;
        }
    }
}
