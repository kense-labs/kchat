// KChat — 100% Pure-K Native Desktop IM Client
// Powered by `kgpui` (`kense-labs/kgpui`), `k-gfx`, `k-ui`, and K stdlib (`http.client`, `net`, `json`).

import std;
import os;
import kgpui;
import kgpui.desktop;
import gfx;
import ui;
import src.interfaces.theme;
import src.interfaces.brand;
import src.application.chat_state;
import src.infrastructure.ws_client;
import src.interfaces.ui;

fn parse_flag_smoke() -> bool {
    let a = args();
    for i in 1..a.len {
        if a[i] == "--smoke" || a[i] == "smoke" { return true; }
    }
    return false;
}

fn parse_flag_demo() -> bool {
    let a = args();
    for i in 1..a.len {
        if a[i] == "--demo" { return true; }
    }
    return false;
}

fn try_load_font_file(paths: const (const u8[:])[:], buf: u8[>..]&) -> bool {
    for p in paths {
        buf.clear();
        if read_file(p, buf) && buf.len > 0 {
            return true;
        }
    }
    return false;
}

fn main() {
    let smoke = parse_flag_smoke();
    let demo = parse_flag_demo();

    var host = desktop::Host { .. };
    assert(host.open("KChat", 1120, 740, smoke));
    var images = desktop::Images { .. };
    defer host.close(images);

    // Rasterize & upload the official Kense OS KenseMark in both ink and inverse tints.
    var kense_logo_light_rgba: u8[>..] = [];
    var kense_logo_dark_rgba: u8[>..] = [];
    let kense_logo_light = kgpui::Asset { brand::ASSET_KENSE_LOGO_LIGHT, 1, 128, 128 };
    let kense_logo_dark = kgpui::Asset { brand::ASSET_KENSE_LOGO_DARK, 1, 128, 128 };
    let has_kense_logo_light = brand::rasterize_kense_mark(128, kgpui::Color { 255, 255, 255 }, kense_logo_light_rgba) &&
                               desktop::upload_asset(images, kense_logo_light, kense_logo_light_rgba[..]);
    let has_kense_logo_dark = brand::rasterize_kense_mark(128, kgpui::Color { 23, 23, 23 }, kense_logo_dark_rgba) &&
                              desktop::upload_asset(images, kense_logo_dark, kense_logo_dark_rgba[..]);
    let has_kense_logo = has_kense_logo_light && has_kense_logo_dark;

    // System UI sans (SF / Helvetica Neue) plus CJK fallback. FiraCode remains a last-resort
    // embedded face so the client still boots if host fonts are unavailable.
    var ui_bytes: u8[>..] = [];
    var cjk_bytes: u8[>..] = [];
    var faces: kgpui::TrueTypeFace[>..] = [];
    let ui_paths = [
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/HelveticaNeue.ttc",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    ];
    if try_load_font_file(ui_paths[..], ui_bytes) {
        let uf, uok = kgpui::truetype(ui_bytes[..], 0);
        if uok { faces.push(uf); }
    }
    if faces.len == 0 {
        let fira_reg, fok_reg = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
        assert(fok_reg);
        faces.push(fira_reg);
        let fira_bold, fok_bold = kgpui::truetype(embed_file("assets/fonts/FiraCode-Bold.ttf"), 0);
        assert(fok_bold);
        faces.push(fira_bold);
    }
    let cjk_paths = [
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    ];
    if try_load_font_file(cjk_paths[..], cjk_bytes) {
        let cf, cok = kgpui::truetype(cjk_bytes[..], 0);
        if cok { faces.push(cf); }
    }
    let raw_dpi = gfx::display_scale();
    var ui_dpi: f32 = if raw_dpi > 1.0 { raw_dpi } else { 1.0 };
    var dpi_env: u8[>..] = [];
    if env("KCHAT_DPI", dpi_env) && dpi_env[..] == "2" { ui_dpi = 2.0; }
    // On Retina 2x (physical viewport 2240x1480), fonts are sized directly in physical pixels (scale=1)
    // for 1:1 native glyph sharpness; on 1x displays supersample at scale=2 for crisp anti-aliasing.
    var font_scale: i64 = if ui_dpi >= 1.5 { 1 } else { 2 };
    var fonts = desktop::Fonts { faces: faces[..], revision: 1, scale: font_scale, default_size: 14.0 * ui_dpi };

    var tree = kgpui::Tree { .. };
    var elements = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    var semantics = kgpui::Semantics { .. };

    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    defer ws_client::disconnect(wsc);

    var active_field: i32 = kchat_ui::FLD_ACCOUNT;
    if demo {
        chat_state::seed_demo_state(st);
        active_field = kchat_ui::FLD_COMPOSER;
    }

    let dim0 = gfx::screen_size();
    var last_w: f32 = dim0.x;
    var last_h: f32 = dim0.y;
    host.viewport = kgpui::Rect { 0, 0, last_w, last_h };
    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale));

    // Shortcuts: Cmd/Ctrl+K (action 212) -> Command Palette, F5 (action 214) -> Refresh
    let bindings = [
        kgpui::Binding { 1, gfx::scancode("K"), 4, kchat_ui::ACT_OPEN_CMD },
        kgpui::Binding { 1, gfx::scancode("F5"), 0, kchat_ui::ACT_REFRESH },
    ];

    var smoke_frame: i64 = 0;
    while host.begin_frame(tree, bindings) {
        if !smoke && gfx::key_pressed("Escape") {
            if st.modal != chat_state::MODAL_NONE {
                st.modal = chat_state::MODAL_NONE;
                st.err_modal.clear();
                host.dirty = true;
            } else if st.has_reply {
                st.has_reply = false;
                st.reply_msg_id.clear();
                st.reply_preview.clear();
                host.dirty = true;
            }
        }

        var changed = false;
        let cur_dim = gfx::screen_size();
        let cur_raw_dpi = gfx::display_scale();
        let cur_dpi: f32 = if cur_raw_dpi > 1.0 { cur_raw_dpi } else { 1.0 };
        if cur_dim.x != last_w || cur_dim.y != last_h || (!smoke && cur_dpi != ui_dpi) {
            last_w = cur_dim.x;
            last_h = cur_dim.y;
            if !smoke && cur_dpi != ui_dpi {
                ui_dpi = cur_dpi;
                font_scale = if ui_dpi >= 1.5 { 1 } else { 2 };
                fonts = desktop::Fonts { faces: faces[..], revision: fonts.revision + 1, scale: font_scale, default_size: 14.0 * ui_dpi };
            }
            changed = true;
        }
        if !smoke && !st.session.active && gfx::key_pressed("Tab") {
            active_field = kchat_ui::next_auth_field(st, active_field);
            changed = true;
        }

        // 1) Non-blocking WebSocket event pump
        if chat_state::pump_ws(st, wsc, 0) {
            changed = true;
        }

        // 2) Route text input, backspace, and Return submission to active input field
        let evs = gfx::events();
        for ev in evs {
            if ev.kind == gfx::EVENT_TEXT {
                var tb: u8[>..] = [];
                // Decode codepoint into UTF-8
                let cp = ev.codepoint;
                if cp >= 32 && cp < 0x80 {
                    tb.push(cp as! u8);
                } else if cp >= 0x80 && cp < 0x800 {
                    tb.push((0xc0 | (cp >> 6)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x800 && cp < 0x10000 {
                    tb.push((0xe0 | (cp >> 12)) as! u8);
                    tb.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x10000 && cp <= 0x10ffff {
                    tb.push((0xf0 | (cp >> 18)) as! u8);
                    tb.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
                    tb.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                }
                if tb.len > 0 && kchat_ui::handle_text_input(st, active_field, tb[..]) {
                    changed = true;
                }
            }
        }
        if gfx::key_pressed("Backspace") {
            if kchat_ui::handle_backspace(st, active_field) { changed = true; }
        }
        if gfx::key_pressed("Return") {
            if !st.session.active {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SUBMIT) { changed = true; }
            } else if st.modal == chat_state::MODAL_CREATE_GRP {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP) { changed = true; }
            } else if st.modal == chat_state::MODAL_CREATE_TAG {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_TAG) { changed = true; }
            } else if st.modal == chat_state::MODAL_CMD_PALETTE {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CMD_EXEC) { changed = true; }
            } else if active_field == kchat_ui::FLD_COMPOSER {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG) { changed = true; }
            } else if active_field == kchat_ui::FLD_USER_SEARCH {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEARCH_USERS) { changed = true; }
            } else if active_field == kchat_ui::FLD_NICK {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PROFILE) { changed = true; }
            } else if active_field == kchat_ui::FLD_NEW_PASS {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PASS) { changed = true; }
            } else if active_field == kchat_ui::FLD_FEEDBACK {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_FEEDBACK) { changed = true; }
            } else if active_field == kchat_ui::FLD_ANNOUNCE {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_ANNOUNCE) { changed = true; }
            }
        }

        // 3) Dispatch UI click & shortcut actions
        if host.actions.len > 0 {
            for raw_act in host.actions {
                let resolved = elements.element_action(tree, raw_act);
                let act = if resolved > 0 { resolved } else { raw_act };
                if kchat_ui::handle_action(st, wsc, active_field, act) {
                    changed = true;
                }
            }
            // Clear generic button focus so Space/Return while typing never re-triggers clicked buttons
            host.state.focus = 0;
        }

        // 4) Pointer transitions, caret blink, then rebuild when dirty
        if !smoke {
            let now_ms = (gfx::time() * 1000.0) as! i64;
            if kchat_ui::tick_motion(host.state.hover, host.state.capture, now_ms, st.reduced_motion, true) {
                changed = true;
            }
        }
        if changed {
            host.viewport = kgpui::Rect { 0, 0, last_w, last_h };
            assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale));
            host.dirty = true;
        }
        if host.dirty {
            assert(elements.paint_elements(tree, host.state, scene));
            if has_kense_logo {
                let target_logo_id: i64 = if !st.session.active { 7 } else { 101 };
                let logo_asset = if st.dark { kense_logo_light } else { kense_logo_dark };
                for n in tree.nodes {
                    if n.id == target_logo_id && n.bounds.w > 8 && n.bounds.h > 8 {
                        let inset = 2.0 * ui_dpi;
                        let inner = kgpui::Rect {
                            n.bounds.x + inset,
                            n.bounds.y + inset,
                            n.bounds.w - inset * 2.0,
                            n.bounds.h - inset * 2.0,
                        };
                        let _ = scene.image_asset(host.viewport, inner, logo_asset, kgpui::Fit.Contain);
                        break;
                    }
                }
            }
            assert(elements.describe_elements(tree, host.state, semantics));
        }

        assert(host.finish_frame(scene, images, 0, fonts));

        // 5) Offscreen GPU smoke verification (Auth -> Demo Chats -> Contacts -> Workspace -> Settings -> Dark mode)
        if smoke {
            let pixels = gfx::read_pixels(gfx::screen());
            let expected_len = (last_w as i64) * (last_h as i64) * 4;
            assert(pixels.len == expected_len);
            var dump_env: u8[>..] = [];
            if env("KCHAT_DUMP_FRAMES", dump_env) && dump_env[..] == "1" {
                let fpath = str("/tmp/kchat_frame_", smoke_frame, ".rgba");
                let _ = write_file(fpath[..], pixels[..]);
            }
            if smoke_frame == 0 {
                // Verify Auth screen rendered clean Zeron light canvas (#F5F5F5)
                assert(pixels[0] == 245 && pixels[1] == 245 && pixels[2] == 245);
                // If kact backend is running, verify live server health & org resolution from the client
                var srv_env: u8[>..] = [];
                let _ = env("KCHAT_REQUIRE_LIVE", srv_env);
                if srv_env[..] == "1" {
                    assert(chat_state::check_server_health(st));
                }
                chat_state::seed_demo_state(st);
                st.nav = chat_state::NAV_CHATS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, kchat_ui::FLD_COMPOSER, ui_dpi, faces[..], fonts.default_size, fonts.scale));
                host.dirty = true;
            } else if smoke_frame == 1 {
                st.nav = chat_state::NAV_CONTACTS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale));
                host.dirty = true;
            } else if smoke_frame == 2 {
                st.nav = chat_state::NAV_WORKSPACE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale));
                host.dirty = true;
            } else if smoke_frame == 3 {
                st.nav = chat_state::NAV_SETTINGS;
                st.dark = true;
                st.accent = theme::ACCENT_BLUE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale));
                host.dirty = true;
            } else if smoke_frame == 4 {
                // Verify dark theme switched the Zeron canvas pixel (6, 6) to #1b1b1b
                let off = 4 * (6 * (last_w as i64) + 6);
                assert(pixels[off] < 40 && pixels[off + 1] < 40 && pixels[off + 2] < 40);
                break;
            }
            smoke_frame += 1;
        }
    }

    if smoke {
        assert(smoke_frame == 4);
        print("kchat pure-K GPU smoke passed (", gfx::driver(), ", 5 rendered views + RGBA readback)\n");
    }
}
