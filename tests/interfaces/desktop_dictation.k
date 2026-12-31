// Inserted after presentation only in the isolated SDL dummy test build.
// Route real pointer pairs through the application's event and hit-test loop.
let tick = ws_client::mono_ms();
assert(tick - test_start < 60000);
if test_step != reported_step {
    reported_step = test_step;
    print("speech UI step ",test_step," phase ",st.voice_phase," elapsed ",tick - test_start," ms\n");
}
// Read the test application's framebuffer only. Never capture other windows.
if test_step == 0 || ((test_step == 14 || test_step == 19) && st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 6400 && saved_step != test_step) {
    saved_step = test_step;
    let frame = gfx::read_pixels(gfx::screen());
    var screenshot_png: u8[>..] = [];
    assert(media_io::encode_png_fast(frame[..],last_w as i64,last_h as i64,screenshot_png));
    assert(write_file(str("voice-",test_step,".png"),screenshot_png[..]));
}
if test_step == 0 {
    assert(demo && !st.finding && !st.inspector_open && st.voice_engine == voice::ENGINE_AUTO);
    click_smoke_control(tree,250);
    test_step += 1;
} else if test_step == 1 {
    assert(st.voice_phase == voice::PHASE_STARTING && vcap.open_thread != 0);
    click_smoke_control(tree,227);
    test_step += 1;
} else if test_step == 2 {
    assert(st.inspector_open && vcap.open_thread != 0);
    click_smoke_control(tree,224);
    test_step += 1;
} else if test_step == 3 {
    assert(st.finding && !st.inspector_open && st.voice_phase == voice::PHASE_IDLE);
    assert(vcap.open_cancelled && vcap.stream == 0);
    click_smoke_control(tree,27903);
    test_step += 1;
} else if test_step == 4 {
    assert(!st.finding && vcap.stream == 0 && vcap.pcm.len == 0);
    if vcap.open_thread == 0 && vcap.close_thread == 0 {
        click_smoke_control(tree,250);
        test_step += 1;
    }
} else if test_step == 5 {
    if st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 6400 {
        click_smoke_control(tree,227);
        test_step += 1;
    }
} else if test_step == 6 {
    assert(st.inspector_open && st.voice_phase == voice::PHASE_LISTENING);
    click_smoke_control(tree,224);
    test_step += 1;
} else if test_step == 7 {
    assert(st.finding && st.voice_phase == voice::PHASE_IDLE && vcap.stream == 0);
    click_smoke_control(tree,27903);
    test_step += 1;
} else if test_step == 8 {
    assert(!st.finding);
    if vcap.close_thread == 0 {
        click_smoke_control(tree,250);
        test_step += 1;
    }
} else if test_step == 9 {
    if st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 6400 {
        click_smoke_control(tree,250);
        test_step += 1;
    }
} else if test_step == 10 {
    assert(st.voice_phase == voice::PHASE_FINALIZING && vcap.stream == 0);
    click_smoke_control(tree,227);
    test_step += 1;
} else if test_step == 11 {
    assert(st.inspector_open && st.voice_phase == voice::PHASE_FINALIZING);
    click_smoke_control(tree,224);
    test_step += 1;
} else if test_step == 12 {
    assert(st.finding && st.voice_phase == voice::PHASE_IDLE);
    click_smoke_control(tree,27903);
    test_step += 1;
} else if test_step == 13 {
    assert(!st.finding && st.in_composer.len == 0);
    if !st.window_focused { assert(gfx::inject_focus(true)); }
    else if vcap.close_thread == 0 {
        for n in tree.nodes {
            if n.id != 244 { continue; }
            voice_x = n.bounds.x+n.bounds.w/2;
            voice_y = n.bounds.y+n.bounds.h/2;
            gfx::inject_mouse(voice_x,voice_y,gfx::MOUSE_LEFT,true);
            test_step += 1;
            break;
        }
    }
} else if test_step == 14 {
    assert(st.in_composer.len == 0);
    if st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 6400 {
        assert(st.voice_hold_mode && st.voice_note_owner.len == 0);
        gfx::inject_mouse(voice_x,voice_y,gfx::MOUSE_LEFT,false);
        test_step += 1;
    }
} else if test_step == 15 && st.voice_phase == voice::PHASE_IDLE {
    print("fixture transcription elapsed_ms=",tick-test_start," length=",st.in_composer.len," modal=",st.modal," toast=",st.toast_text[..],"\n");
    assert(st.in_composer[..] == "欢迎大家来体验达摩院推出的语音识别模型。");
    assert(st.modal == chat_state::MODAL_NONE && !st.finding && vcap.stream == 0);
    print("PASS voice UI slow device, three pairs of header clicks, cancellation, stale result, Mandarin draft\n");
    test_step += 1;
} else if (test_step == 16 || test_step == 18) && !st.window_focused {
    assert(gfx::inject_focus(true));
} else if (test_step == 16 || test_step == 18) && vcap.close_thread == 0 {
    assert(st.draft_attachments.len == 0 && !note_pressed);
    for n in tree.nodes {
        if n.id != 2468 { continue; }
        voice_x = n.bounds.x + n.bounds.w/2;
        voice_y = n.bounds.y + n.bounds.h/2;
        gfx::inject_mouse(voice_x,voice_y,gfx::MOUSE_LEFT,true);
        test_step += 1;
        break;
    }
} else if test_step == 17 || test_step == 19 {
    assert(st.voice_hold_mode && note_pressed && voice_note::current(st));
    if st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 19200 {
        let release_y = if test_step == 17 { voice_y-45*ui_dpi } else { voice_y };
        gfx::inject_mouse(voice_x,release_y,gfx::MOUSE_LEFT,false);
        test_step += 1;
    }
} else if test_step == 20 {
    assert(!note_pressed && !st.voice_hold_mode && vcap.stream == 0 && st.voice_phase == voice::PHASE_IDLE);
    assert(st.draft_attachments.len == 1 && !st.draft_attachments[0].sending && st.outbox.len == 0);
    assert(st.in_composer[..] == "欢迎大家来体验达摩院推出的语音识别模型。");
    let recorded = chat_state::draft_attachment_bytes(st,0);
    assert(recorded.len > 19200 && recorded[..4] == "RIFF" && recorded[8..12] == "WAVE");
    print("PASS voice message press, slide to cancel, release to stage WAV, no automatic send\n");
    break;
}
