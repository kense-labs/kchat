// Inserted after presentation only in the isolated SDL dummy test build.
// Route real pointer pairs through the application's event and hit-test loop.
let tick = ws_client::mono_ms();
assert(tick - test_start < 60000);
if test_step != reported_step {
    reported_step = test_step;
    print("speech UI step ",test_step," phase ",st.voice_phase," elapsed ",tick - test_start," ms\n");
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
    if vcap.close_thread == 0 {
        click_smoke_control(tree,250);
        test_step += 1;
    }
} else if test_step == 14 {
    assert(st.in_composer.len == 0);
    if st.voice_phase == voice::PHASE_LISTENING && vcap.pcm.len >= 6400 {
        click_smoke_control(tree,250);
        test_step += 1;
    }
} else if test_step == 15 && st.voice_phase == voice::PHASE_IDLE {
    assert(st.in_composer[..] == "欢迎大家来体验达摩院推出的语音识别模型。");
    assert(st.modal == chat_state::MODAL_NONE && !st.finding && vcap.stream == 0);
    print("PASS voice UI slow device, three pairs of header clicks, cancellation, stale result, Mandarin draft\n");
    break;
}
