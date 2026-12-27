namespace gallery;
import std;
import kgpui;
import kgpui.desktop;
import src.domain.thumbnail;
import src.domain.media_queue;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.interfaces.theme;
import src.interfaces.media_io;

struct Entry {
    id: u8[..128] = "",
    ref: u8[..128] = "",
    asset: kgpui::Asset = kgpui::Asset { 0,0,0,0 },
    used: i64 = 0,
    retry: i64 = 0,
    png_start: i64 = 0,
    png_len: i64 = 0,
}

root struct Gallery {
    entries: Entry[>..] = [],
    png_blob: u8[>..] = [],
    owner: u8[..128] = "",
    serial: i64 = 0,
    frame: i64 = 0,
    retry_at: i64 = 0,
}

// Smooth 1px anti-aliased rounded-corner alpha in half-pixel coordinates.
fn corner_alpha_aa(dx: i64, dy: i64, radius: i64) -> u8 {
    if dx <= 0 || dy <= 0 || radius <= 0 { return 255; }
    let r2 = 2.0 * (radius as f32);
    let dist = sqrt((dx * dx + dy * dy) as f32);
    if dist <= r2 - 1.0 { return 255; }
    if dist >= r2 + 1.0 { return 0; }
    let cov = ((r2 + 1.0 - dist) * 127.5 + 0.5) as! i64;
    if cov <= 0 { return 0; }
    if cov >= 255 { return 255; }
    return cov as! u8;
}

// Flatten alpha so neither initials nor the loading label bleed through.
// Preserve smooth anti-aliased corner radius matching the underlying chat tile.
fn mask(bytes: u8[:], w: i64, h: i64, avatar: bool) {
    let longest = if w > h { w } else { h };
    let short = if w < h { w } else { h };
    let requested = if avatar { w/6 } else { (longest*6+123)/247 };
    let radius = if requested*2 > short { short/2 } else { requested };
    for y in h {
        let dy = radius*2-1-2*(if y < h/2 { y } else { h-1-y });
        for x in w {
            let dx = radius*2-1-2*(if x < w/2 { x } else { w-1-x });
            let i = 4*(y*w+x);
            let a: i64 = bytes[i+3];
            if a < 255 {
                for c in 3 { bytes[i+c] = ((bytes[i+c]*a+47*(255-a))/255) as! u8; }
            }
            bytes[i+3] = corner_alpha_aa(dx, dy, radius);
        }
    }
}

// Suppress the fallback colored monogram tile (or inner group mosaic tiles) once a real portrait
// texture is loaded, preventing 1px colored border/corner bleed or mosaic peek-through.
fn suppress_avatar_backdrop(scene: kgpui::Scene&, box: kgpui::Rect) {
    for k in scene.commands.len {
        let cr = scene.commands[k].rect;
        if cr.w <= 0.0 || cr.h <= 0.0 { continue; }
        if cr.x < box.x - 1.0 || cr.y < box.y - 1.0 ||
           cr.x + cr.w > box.x + box.w + 1.0 || cr.y + cr.h > box.y + box.h + 1.0 { continue; }
        match scene.commands[k].paint {
            Fill _ => { scene.commands[k].opacity = 0.0; },
            Text _ => { scene.commands[k].opacity = 0.0; },
            _ => {},
        }
    }
}

fn begin(g: Gallery&, st: chat_state::KChatState&, images: desktop::Images&) {
    g.frame += 1;
    g.retry_at = 0;
    if !st.session.active || g.owner[..] != st.session.user_id[..] {
        for e in g.entries { if e.asset.key > 0 { let _ = desktop::unload_asset(images,e.asset.key); } }
        g.entries.clear();
        g.png_blob.clear();
        g.owner = st.session.user_id;
        st.media_requests.clear();
        st.media_bytes.clear();
    }
    if st.media_requests.len == 0 { return; }
    let now = ws_client::mono_ms();
    // Keep a burst of thumbnails from monopolizing a frame. Additional
    // completions request another paint without rebuilding text/layout.
    for attempt in 2 {
        let i = media_queue::next_ready(st.media_requests[..],now);
        if i < 0 { break; }
        let req = st.media_requests[i];
        if i >= 0 && i < media_queue::WINDOW {
            let start = media_queue::offset(i);
            if req.size > 0 && start + req.size <= st.media_bytes.len {
                install(g, images, req, st.media_bytes[start..start + req.size]);
            } else {
                var empty: u8[>..] = [];
                install(g, images, req, empty[..]);
            }
            st.media_requests[i] = media_queue::Request { .. };
        }
    }
}

fn install(g: Gallery&, images: desktop::Images&, req: const media_queue::Request&, bytes: u8[:]) {
    var slot = g.entries.len;
    if slot >= 64 {
        slot = 0;
        for i in g.entries.len { if g.entries[i].used < g.entries[slot].used { slot = i; } }
        if g.entries[slot].asset.key > 0 { let _ = desktop::unload_asset(images,g.entries[slot].asset.key); }
    } else { g.entries.push(Entry { .. }); }
    var e = Entry { id: req.id, ref: req.ref, .. };
    let w,h = thumbnail::dimensions(bytes);
    let portrait = e.ref.len > 0;
    if w > 0 && (!portrait || (w == h && w <= 144)) {
        if portrait {
            var tmp_png: u8[>..] = [];
            if media_io::encode_png_fast(bytes[4..], w, h, tmp_png) && tmp_png.len > 8 && tmp_png.len <= 131072 {
                if g.png_blob.len + tmp_png.len > 1048576 {
                    g.png_blob.clear();
                    for k in g.entries.len {
                        g.entries[k].png_start = 0;
                        g.entries[k].png_len = 0;
                    }
                }
                e.png_start = g.png_blob.len;
                e.png_len = tmp_png.len;
                g.png_blob.append(tmp_png[..]);
            }
        }
        mask(bytes[4..],w,h,portrait);
        let asset = kgpui::Asset { 820000+slot,req.version,w,h };
        if desktop::upload_asset(images,asset,bytes[4..]) { e.asset = asset; }
    }
    e.retry = ws_client::mono_ms()+30000;
    e.used = g.frame;
    g.entries[slot] = e;
}

fn draw(g: Gallery&, st: chat_state::KChatState&, ws: ws_client::WsClient&, scene: kgpui::Scene&,
        box: kgpui::Rect, clip: kgpui::Rect, id: const u8[:], ref: const u8[:], portrait: bool, crop: bool = false) {
    if id.len == 0 || (portrait && (!starts_with(ref,"portrait:") || ref.len != 41)) ||
       box.y >= clip.y+clip.h || box.y+box.h <= clip.y || box.x >= clip.x+clip.w || box.x+box.w <= clip.x { return; }
    var visible: i64 = 0;
    for i in g.entries.len {
        if g.entries[i].used == g.frame { visible += 1; }
        if g.entries[i].id[..] != id || g.entries[i].ref[..] != ref { continue; }
        g.entries[i].used = g.frame;
        if g.entries[i].asset.key > 0 {
            if portrait { suppress_avatar_backdrop(scene, box); }
            let dst = if !portrait && box.w > 4 && box.h > 4 {
                kgpui::Rect { box.x + 1, box.y + 1, box.w - 2, box.h - 2 }
            } else { box };
            let _ = scene.image_asset(clip,dst,g.entries[i].asset,if crop { kgpui::Fit.Cover } else { kgpui::Fit.Fill });
            return;
        }
        if ws_client::mono_ms() < g.entries[i].retry {
            if g.retry_at == 0 || g.entries[i].retry < g.retry_at { g.retry_at = g.entries[i].retry; }
            return;
        }
        g.entries[i].id.clear();
        g.entries[i].used = 0;
        break;
    }
    if visible >= 64 || !ws.connected || media_queue::available(st.media_requests[..],id,ref) < 0 { return; }
    g.serial += 1;
    let tag = str("media:",g.serial);
    if ws_client::query(ws,tag,if portrait { "qry_portrait" } else { "qry_thumbnail" },id,ref) {
        assert(media_queue::register(st.media_requests,id,ref,tag,g.serial,ws_client::mono_ms()));
    }
}

fn avatar_png(g: const Gallery&, id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if id.len == 0 { return false; }
    for e in g.entries {
        if e.id[..] == id && e.ref.len > 0 && e.png_len > 8 &&
           e.png_start >= 0 && e.png_start + e.png_len <= g.png_blob.len {
            out.append(g.png_blob[e.png_start..e.png_start + e.png_len]);
            return true;
        }
    }
    return false;
}

// Pure-K 128x128 PNG monogram avatar matching KChat's in-app avatar palette & typography.
// Used for native OS Communication Notifications when a contact has no uploaded portrait photo.
fn render_monogram_png(faces: const kgpui::TrueTypeFace[:], seed: const u8[:], initial: const u8[:], out_png: u8[>..]&) -> bool {
    out_png.clear();
    let side: i64 = 128;
    let bg = theme::avatar_color(if seed.len > 0 { seed } else { "K" });
    var rgba: u8[>..] = [];
    rgba.resize(side * side * 4, 255);
    var p: i64 = 0;
    while p < side * side * 4 {
        rgba[p] = bg.r;
        rgba[p + 1] = bg.g;
        rgba[p + 2] = bg.b;
        rgba[p + 3] = 255;
        p += 4;
    }
    if faces.len > 0 && initial.len > 0 {
        let font_sz: f32 = if initial.len <= 1 { 62.0 } else { 52.0 };
        var lay = kgpui::LabelLayout { .. };
        if kgpui::layout_label(lay, faces, initial, font_sz) && lay.glyphs.len > 0 {
            let ox = (side - lay.width) * 0.5;
            let oy = side * 0.5 + (lay.ascent + lay.descent) * 0.5;
            var mask = kgpui::StrokeMask { .. };
            if mask.reset(side, side) {
                for g in lay.glyphs {
                    if g.face >= 0 && g.face < faces.len {
                        var path = kgpui::SvgPath { .. };
                        if kgpui::glyph_path(faces[g.face], g.id, kgpui::Point { ox + g.x, oy + g.y }, font_sz, path) {
                            let _ = mask.fill_svg(path);
                        }
                    }
                }
                var k: i64 = 0;
                while k < side * side * 4 && k + 3 < mask.rgba.len {
                    let a: i64 = mask.rgba[k + 3];
                    if a > 0 {
                        let inv = 255 - a;
                        rgba[k] = ((bg.r * inv + 255 * a) / 255) as! u8;
                        rgba[k + 1] = ((bg.g * inv + 255 * a) / 255) as! u8;
                        rgba[k + 2] = ((bg.b * inv + 255 * a) / 255) as! u8;
                    }
                    k += 4;
                }
            }
        }
    }
    return media_io::encode_png_fast(rgba[..], side, side, out_png);
}

fn group_portrait(g: Gallery&, st: chat_state::KChatState&, ws: ws_client::WsClient&, scene: kgpui::Scene&,
                  box: kgpui::Rect, clip: kgpui::Rect, gid: const u8[:]) -> bool {
    if box.y >= clip.y+clip.h || box.y+box.h <= clip.y { return false; }
    let gi = chat_state::group_index(st, gid);
    if gi < 0 || !starts_with(st.groups[gi].group_portrait[..], "portrait:") { return false; }
    draw(g, st, ws, scene, box, clip, gid, st.groups[gi].group_portrait[..], true);
    return true;
}

fn portrait(g: Gallery&, st: chat_state::KChatState&, ws: ws_client::WsClient&, scene: kgpui::Scene&,
            box: kgpui::Rect, clip: kgpui::Rect, uid: const u8[:]) {
    if box.y >= clip.y+clip.h || box.y+box.h <= clip.y { return; }
    if uid == st.session.user_id[..] {
        draw(g,st,ws,scene,box,clip,uid,st.session.avatar[..],true);
        return;
    }
    let i = chat_state::friend_index(st,uid);
    if i >= 0 && st.friends[i].avatar.len > 0 { draw(g,st,ws,scene,box,clip,uid,st.friends[i].avatar[..],true); return; }
    for u in st.group_members {
        if uid == u.user_id[..] && u.avatar.len > 0 { draw(g,st,ws,scene,box,clip,uid,u.avatar[..],true); return; }
    }
    for u in st.blocked_users {
        if uid == u.user_id[..] && u.avatar.len > 0 { draw(g,st,ws,scene,box,clip,uid,u.avatar[..],true); return; }
    }
    for grp in st.groups {
        for f in grp.faces {
            if uid == f.uid[..] && f.photo.len > 0 { draw(g,st,ws,scene,box,clip,uid,f.photo[..],true); return; }
        }
    }
}

fn paint_people(g: Gallery&, st: chat_state::KChatState&, ws: ws_client::WsClient&, scene: kgpui::Scene&,
                tree: const kgpui::Tree&, viewport: kgpui::Rect, popup: kgpui::Rect, modal_only: bool = false) {
    if !st.session.active { return; }
    var list = viewport;
    var chat = viewport;
    var pane = viewport;
    var options = viewport;
    for n in tree.nodes {
        if n.id == 212 || n.id == 315+st.contacts_tab { list = n.bounds; }
        if !modal_only && n.id == 230 { chat = n.bounds; }
        if modal_only && n.id == 27905 { chat = n.bounds; }
        if n.id == 260 || n.id == 321 || n.id == 500 { pane = n.bounds; }
        if n.id == 27010+st.modal { options = n.bounds; }
    }
    if !modal_only && st.nav == chat_state::NAV_CHATS && pane.x > chat.x && pane.x < chat.x+chat.w { chat.w = pane.x-chat.x; }
    for n in tree.nodes {
        let r = n.bounds;
        let id = n.id;
        if !modal_only && id == 29602 && st.profile_pop_open && st.profile_pop_uid.len > 0 {
            if st.profile_pop_avatar.len > 0 {
                draw(g, st, ws, scene, r, popup, st.profile_pop_uid[..], st.profile_pop_avatar[..], true);
            } else {
                portrait(g, st, ws, scene, r, popup, st.profile_pop_uid[..]);
            }
            continue;
        }
        if !modal_only && id >= 72001 && id < 74000 && (id-72001)%4 == 0 && (id-72001)/4 < st.group_members.len {
            portrait(g,st,ws,scene,r,popup,st.group_members[(id-72001)/4].user_id[..]);
            continue;
        }
        if !modal_only && popup.w > 0 && r.x < popup.x+popup.w && r.x+r.w > popup.x && r.y < popup.y+popup.h && r.y+r.h > popup.y { continue; }
        if id >= 5000000000 && id < 5070000000 {
            let area = (id-5000000000)/10000000;
            if (area == 4) != modal_only { continue; }
            let index = (id%10000000)/10;
            let j = id%10;
            if index >= st.groups.len || j >= st.groups[index].faces.len { continue; }
            if starts_with(st.groups[index].group_portrait[..], "portrait:") { continue; }
            let clip = if area == 4 { options } else if area == 3 { pane } else if area == 2 || area == 5 { viewport } else { list };
            if r.y >= clip.y+clip.h || r.y+r.h <= clip.y { continue; }
            let face = st.groups[index].faces[j];
            if face.uid[..] == st.session.user_id[..] {
                draw(g,st,ws,scene,r,clip,face.uid[..],st.session.avatar[..],true);
            } else {
                let friend = chat_state::friend_index(st,face.uid[..]);
                draw(g,st,ws,scene,r,clip,face.uid[..],if friend >= 0 { st.friends[friend].avatar[..] } else { face.photo[..] },true);
            }
            continue;
        }
        if modal_only {
            if st.modal == chat_state::MODAL_NONE && st.finding && st.nav == chat_state::NAV_CHATS {
                if id >= 6300000000 && id-6300000000 < st.messages.len+st.search_hits.len {
                    if r.y >= chat.y+chat.h || r.y+r.h <= chat.y { continue; }
                    let i = id-6300000000;
                    let m = if i < st.messages.len { st.messages[i] } else { st.search_hits[i-st.messages.len] };
                    if !m.is_recalled && m.photo_w > 0 && m.photo_h > 0 {
                        draw(g,st,ws,scene,r,chat,m.msg_id[..],"",false,true);
                    }
                } else if id >= 6400000006 && (id-6400000006)%16 == 0 {
                    let i = (id-6400000006)/16;
                    if i < st.messages.len {
                        portrait(g,st,ws,scene,r,chat,if st.messages[i].is_send { st.session.user_id[..] } else { st.messages[i].sender_id[..] });
                    } else if i-st.messages.len < st.search_hits.len {
                        portrait(g,st,ws,scene,r,chat,st.search_hits[i-st.messages.len].sender_id[..]);
                    }
                }
                continue;
            }
            if st.modal == chat_state::MODAL_READ_DETAIL {
                if id >= 28521 && id < 28570 && (id - 28521) % 3 == 0 {
                    let i = (id - 28521) / 3;
                    if i < st.read_users.len { portrait(g, st, ws, scene, r, viewport, st.read_users[i].user_id[..]); }
                } else if id >= 28571 && id < 28620 && (id - 28571) % 3 == 0 {
                    let i = (id - 28571) / 3;
                    if i < st.unread_users.len { portrait(g, st, ws, scene, r, viewport, st.unread_users[i].user_id[..]); }
                }
                continue;
            }
            if st.modal == chat_state::MODAL_FAVORITES {
                if id >= 28711 && (id - 28711) % 16 == 0 {
                    let i = (id - 28711) / 16;
                    if i < st.favorites.len && st.favorites[i].msg.sender_id.len > 0 {
                        portrait(g, st, ws, scene, r, viewport, st.favorites[i].msg.sender_id[..]);
                    }
                }
                continue;
            }
            if st.modal == chat_state::MODAL_MERGED {
                if id >= 28825 && (id - 28825) % 6 == 0 {
                    let i = (id - 28825) / 6;
                    if i < st.merged_msgs.len && st.merged_msgs[i].sender_id.len > 0 {
                        portrait(g, st, ws, scene, r, viewport, st.merged_msgs[i].sender_id[..]);
                    }
                }
                continue;
            }
            if st.modal == chat_state::MODAL_REACT_DETAIL {
                if id >= 28911 && (id - 28911) % 5 == 0 {
                    let target_row = (id - 28911) / 5;
                    var row_k: i64 = 0;
                    for ri in st.reactions.len {
                        if st.reactions[ri].msg_id[..] != st.react_detail_mid[..] { continue; }
                        if row_k == target_row {
                            portrait(g, st, ws, scene, r, viewport, st.reactions[ri].user_id[..]);
                            break;
                        }
                        row_k += 1;
                    }
                }
                continue;
            }
            if id < 30000001 || (id-30000001)%4 != 0 { continue; }
            let i = (id-30000001)/4;
            if st.modal == chat_state::MODAL_MEMBERS && i < st.group_members.len {
                portrait(g,st,ws,scene,r,options,st.group_members[i].user_id[..]);
            } else if st.modal == chat_state::MODAL_FORWARD && i < st.recipients.len {
                if st.recipients[i].channel_type == 1 { portrait(g,st,ws,scene,r,options,st.recipients[i].target_id[..]); }
                else if st.recipients[i].channel_type == 2 { let _ = group_portrait(g,st,ws,scene,r,options,st.recipients[i].target_id[..]); }
            } else if id < 1000000000 && i < st.friends.len {
                portrait(g,st,ws,scene,r,options,st.friends[i].user_id[..]);
            }
        } else if id == 101 || id == 5011 {
            portrait(g,st,ws,scene,r,if id == 101 { viewport } else { pane },st.session.user_id[..]);
        } else if st.nav == chat_state::NAV_SETTINGS && id >= 52421 && id < 52821 && (id - 52421) % 4 == 0 {
            let bi = (id - 52421) / 4;
            if bi < st.blocked_users.len { portrait(g, st, ws, scene, r, pane, st.blocked_users[bi].user_id[..]); }
        } else if id == 1141 {
            if st.notify_sender_id.len > 0 {
                portrait(g, st, ws, scene, r, viewport, st.notify_sender_id[..]);
            } else if st.notify_channel == 2 && st.notify_target.len > 0 {
                let _ = group_portrait(g, st, ws, scene, r, viewport, st.notify_target[..]);
            } else if st.notify_target.len > 0 {
                portrait(g, st, ws, scene, r, viewport, st.notify_target[..]);
            }
        } else if st.nav == chat_state::NAV_CHATS {
            if id >= 4300000009 && id < 4400000000 && (id-4300000009)%8 == 0 {
                let i = (id-4300000009)/8;
                if i < st.lookup_hits.len {
                    if st.lookup_hits[i].channel_type == 1 { portrait(g,st,ws,scene,r,list,st.lookup_hits[i].conv_target[..]); }
                    else if st.lookup_hits[i].channel_type == 2 { let _ = group_portrait(g,st,ws,scene,r,list,st.lookup_hits[i].conv_target[..]); }
                }
            } else if id >= 4100000009 && id < 4200000000 && (id-4100000009)%8 == 0 {
                let i = (id-4100000009)/8;
                if i < st.friends.len { portrait(g,st,ws,scene,r,list,st.friends[i].user_id[..]); }
            } else if id >= 1000000001 && (id-1000000001)%10 == 0 {
                let i = (id-1000000001)/10;
                if i < st.conversations.len {
                    if st.conversations[i].channel_type == 1 { portrait(g,st,ws,scene,r,list,st.conversations[i].target_id[..]); }
                    else if st.conversations[i].channel_type == 2 { let _ = group_portrait(g,st,ws,scene,r,list,st.conversations[i].target_id[..]); }
                }
            } else if id >= 100006 && (id-100006)%16 == 0 && (id-100006)/16 < st.messages.len {
                let i = (id-100006)/16;
                portrait(g,st,ws,scene,r,chat,if st.messages[i].is_send { st.session.user_id[..] } else { st.messages[i].sender_id[..] });
            } else if id == 2602 {
                if st.active_ch_type == 1 { portrait(g,st,ws,scene,r,pane,st.active_target[..]); }
                else if st.active_ch_type == 2 { let _ = group_portrait(g,st,ws,scene,r,pane,st.active_target[..]); }
            } else if id >= 70001 && (id-70001)%3 == 0 && (id-70001)/3 < st.group_members.len {
                portrait(g,st,ws,scene,r,pane,st.group_members[(id-70001)/3].user_id[..]);
            }
        } else if st.nav == chat_state::NAV_CONTACTS {
            if id == 323 && st.contacts_tab == chat_state::TAB_FRIENDS {
                portrait(g,st,ws,scene,r,viewport,st.directory_id[..]);
            } else if id == 323 && st.contacts_tab == chat_state::TAB_GROUPS {
                let _ = group_portrait(g,st,ws,scene,r,viewport,st.directory_id[..]);
            } else if id >= 2000000001 && (id-2000000001)%4 == 0 && st.contacts_tab == chat_state::TAB_GROUPS {
                let i = (id-2000000001)/4;
                if i < st.groups.len { let _ = group_portrait(g,st,ws,scene,r,list,st.groups[i].group_id[..]); }
            } else if id >= 4400000001 && (id-4400000001)%4 == 0 && st.contacts_tab == chat_state::TAB_GROUPS {
                let i = (id-4400000001)/4;
                if i < st.friends.len { portrait(g,st,ws,scene,r,list,st.friends[i].user_id[..]); }
            } else if id >= 2000000001 && (id-2000000001)%4 == 0 && st.contacts_tab == chat_state::TAB_FRIENDS {
                let i = (id-2000000001)/4;
                if i < st.friends.len { portrait(g,st,ws,scene,r,list,st.friends[i].user_id[..]); }
            } else if id >= 3000000001 && (id-3000000001)%8 == 0 {
                let i = (id-3000000001)/8;
                if st.contacts_tab == chat_state::TAB_REQUESTS && i < st.requests.len {
                    draw(g,st,ws,scene,r,pane,st.requests[i].user_id[..],st.requests[i].avatar[..],true);
                } else if i < st.search_results.len {
                    draw(g,st,ws,scene,r,pane,st.search_results[i].user_id[..],st.search_results[i].avatar[..],true);
                }
            }
        }
    }
}
