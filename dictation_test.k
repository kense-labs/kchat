// Exercise the production speech worker and packaged weights without any
// server, API key, user recordings, or microphone access.
import std;
import os;
import time;
import src.domain.voice;
import src.domain.translator;
import src.application.chat_state;
import src.infrastructure.dictation;
import src.infrastructure.async_net;

fn receive(worker: async_net::Worker&, serial: i64, generation: i64, expected: const u8[:]) {
    var response = async_net::VoiceResp { .. };
    let start = time::monotonic_ns();
    while !async_net::poll_voice(worker, response) {
        assert(time::monotonic_ns() - start < 60000000000);
        sleep_ms(1);
    }
    assert(response.kind == async_net::RESP_VOICE_ASR && response.serial == serial && response.auth_seq == generation);
    assert(response.ok == (expected.len > 0));
    assert(response.text[..] == expected);
    assert((response.err.len == 0) == response.ok);
    if response.ok {
        var st = chat_state::KChatState { .. };
        chat_state::seed_demo_state(st);
        st.in_composer.clear();
        st.voice_serial = serial;
        st.voice_phase = voice::PHASE_FINALIZING;
        st.voice_target = st.active_target;
        st.voice_ch_type = st.active_ch_type;
        st.voice_auto_translate = true;
        assert(chat_state::apply_voice_transcript(st, serial, response.text[..]));
        assert(!chat_state::apply_voice_transcript(st, serial, response.text[..]));
        assert(st.in_composer[..] == expected && st.draft_tr_open && st.draft_tr_target == translator::TARGET_EN);
        var key: u8[>..] = [];
        translator::format_draft_key(st.draft_tr_seq, key);
        assert(translator::parse_draft_seq(key[..]) == st.draft_tr_seq);
    }
    print("PASS KASR request ", serial, " elapsed ms ", (time::monotonic_ns() - start) / 1000000, "\n");
}

fn main() {
    var path: u8[>..] = [];
    var wav: u8[>..] = [];
    assert(env("KASR_PUBLIC_WAV", path) && dictation::read_wav(path[..], wav));
    assert(dictation::installed());
    assert(!dictation::valid_size(44) && dictation::valid_size(45));
    assert(dictation::valid_size(1985580) && !dictation::valid_size(1985581));
    let engine = voice::resolve_engine(voice::ENGINE_AUTO, true, true);
    assert(engine == voice::ENGINE_KASR);
    var worker = async_net::Worker { .. };
    assert(!async_net::request_voice_asr(worker, 1, wav[..], engine));
    async_net::start(worker);
    defer async_net::stop(worker);
    worker.auth_seq = 17;
    assert(!async_net::request_voice_asr(worker, 0, wav[..], engine));
    assert(!async_net::request_voice_asr(worker, 1, wav[..44], engine));
    assert(!async_net::request_voice_asr(worker, 1, wav[..], voice::ENGINE_AUTO));
    assert(!async_net::request_recording_asr(worker, 1, path[..], 0, 0));
    let spoken = "欢迎大家来体验达摩院推出的语音识别模型。";
    assert(async_net::request_voice_asr(worker, 1, wav[..], engine));
    // Reuse the caller's storage immediately. In-flight audio must be isolated.
    wav.clear();
    worker.auth_seq = 18;
    receive(worker, 1, 17, spoken);
    var silence: u8[>..] = [];
    silence.resize(32000, 0);
    voice::encode_wav(silence[..], voice::SAMPLE_RATE, wav);
    assert(async_net::request_voice_asr(worker, 2, wav[..], engine));
    receive(worker, 2, 18, "");
    assert(dictation::read_wav(path[..], wav));
    assert(async_net::request_voice_asr(worker, 3, wav[..], engine));
    receive(worker, 3, 18, spoken);
    print("PASS local dictation, stale generation, silence and worker reuse\n");
}
