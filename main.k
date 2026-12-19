// KChat — 100% Pure-K Native Desktop IM Client
// Powered by `kgpui` (`kense-labs/kgpui`), `k-gfx`, `k-ui`, and K stdlib (`http.client`, `net`, `json`).

import std;
import os;
import kgpui;
import kgpui.desktop;
import gfx;
import ui;
import src.interfaces.theme;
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

    // Load system Latin + CJK TrueType/TTC fonts so Chinese & English render crisply via kgpui glyph atlas.
    var latin_bytes: u8[>..] = [];
    var cjk_bytes: u8[>..] = [];
    var faces: kgpui::TrueTypeFace[>..] = [];
    let latin_paths = [
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ];
    let cjk_paths = [
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    ];
    if try_load_font_file(latin_paths[..], latin_bytes) {
        let lf, lok = kgpui::truetype(latin_bytes[..], 0);
        if lok { faces.push(lf); }
    }
    if try_load_font_file(cjk_paths[..], cjk_bytes) {
        let cf, cok = kgpui::truetype(cjk_bytes[..], 0);
        if cok { faces.push(cf); }
    }
    let fonts = desktop::Fonts { faces: faces[..], revision: 1, scale: 2, default_size: 14 };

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
    host.viewport = kgpui::Rect { 0, 0, dim0.x, dim0.y };
    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field));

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
                host.dirty = true;
            }
        }

        var changed = false;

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
            } else if active_field == kchat_ui::FLD_COMPOSER {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG) { changed = true; }
            } else if active_field == kchat_ui::FLD_USER_SEARCH {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEARCH_USERS) { changed = true; }
            }
        }

        // 3) Dispatch UI click & shortcut actions
        for raw_act in host.actions {
            let resolved = elements.element_action(tree, raw_act);
            let act = if resolved > 0 { resolved } else { raw_act };
            if kchat_ui::handle_action(st, wsc, active_field, act) {
                changed = true;
            }
        }

        // 4) Rebuild layout & paint when dirty
        if changed {
            let dim0 = gfx::screen_size();
    host.viewport = kgpui::Rect { 0, 0, dim0.x, dim0.y };
    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field));
            host.dirty = true;
        }
        if host.dirty {
            assert(elements.paint_elements(tree, host.state, scene));
            assert(elements.describe_elements(tree, host.state, semantics));
        }

        assert(host.finish_frame(scene, images, 0, fonts));

        // 5) Offscreen GPU smoke verification (Auth -> Demo Chats -> Contacts -> Workspace -> Settings -> Dark mode)
        if smoke {
            let pixels = gfx::read_pixels(gfx::screen());
            assert(pixels.len == 1120 * 740 * 4);
            var dump_env: u8[>..] = [];
            if env("KCHAT_DUMP_FRAMES", dump_env) && dump_env[..] == "1" {
                let fpath = str("/tmp/kchat_frame_", smoke_frame, ".rgba");
                let _ = write_file(fpath[..], pixels[..]);
            }
            if smoke_frame == 0 {
                // Verify Auth screen rendered non-empty light canvas
                assert(pixels[0] == 250 && pixels[1] == 250 && pixels[2] == 250);
                // If kact backend is running, verify live server health & org resolution from the client
                var srv_env: u8[>..] = [];
                let _ = env("KCHAT_REQUIRE_LIVE", srv_env);
                if srv_env[..] == "1" {
                    assert(chat_state::check_server_health(st));
                }
                chat_state::seed_demo_state(st);
                st.nav = chat_state::NAV_CHATS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, kchat_ui::FLD_COMPOSER));
                host.dirty = true;
            } else if smoke_frame == 1 {
                st.nav = chat_state::NAV_CONTACTS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field));
                host.dirty = true;
            } else if smoke_frame == 2 {
                st.nav = chat_state::NAV_WORKSPACE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field));
                host.dirty = true;
            } else if smoke_frame == 3 {
                st.nav = chat_state::NAV_SETTINGS;
                st.dark = true;
                st.accent = theme::ACCENT_BLUE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field));
                host.dirty = true;
            } else if smoke_frame == 4 {
                // Verify dark theme switched sidebar interior pixel (6, 6) to dark surface (0x111114)
                let off = 4 * (6 * 1120 + 6);
                assert(pixels[off] < 32 && pixels[off + 1] < 32 && pixels[off + 2] < 32);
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
