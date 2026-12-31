"""Exercise KChat's own window using SDL dummy capture and a public speech fixture."""
import hashlib
import os
import plistlib
import sys
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[2]


def splice(source, anchor, replacement):
    if source.count(anchor) != 1:
        raise RuntimeError(f"Review voice UI hook {anchor}")
    return source.replace(anchor, replacement)


def exercise(project):
    for name in ("src", "server", "assets"):
        shutil.copytree(ROOT / name, project / name)
    for name in ("k.kcl", "k.lock"):
        shutil.copyfile(ROOT / name, project / name)
    sample = Path(os.environ["KASR_PUBLIC_WAV"])
    if hashlib.sha256(sample.read_bytes()).hexdigest() != "a1bd32dc78493c123f9625a66deee562aed2895f53fbc39f2cca3be7e6f4f20f":
        raise RuntimeError("Unexpected speech fixture")
    with wave.open(str(sample)) as audio:
        (project / "speech.pcm").write_bytes(audio.readframes(audio.getnframes()))
    module = project / "src/interfaces/voice_io.k"
    io = splice(module.read_text(), "export raw fn open_capture_worker(slot: u64) {", """
extern fn driver_name() -> u64 = "SDL_GetCurrentAudioDriver";
extern fn delay_open(ms: u32) = "SDL_Delay";

fn dummy_device() -> i32 {
    var name: u8[>..] = [];
    assert(ensure_audio_init() && ffi::cstr(driver_name(), name) && name[..] == "dummy");
    return 1;
}

export raw fn open_capture_worker(slot: u64) {
    delay_open(750);""")
    module.write_text(io)
    source = splice((ROOT / "main.k").read_text(), "let perm = voice_io::macos_mic_permission_status();",
                    "let perm = voice_io::dummy_device();")
    # SDL_PushEvent drives the gfx focus state, but cannot make a background
    # test window the OS keyboard owner. Only the isolated test uses that state.
    source = splice(source, "let focused = ime_window != 0 && keyboard_window() == ime_window;",
                    "let focused = gfx::focused();")
    source = splice(source, "    voice_io::finish_capture(vcap);", """
    voice_io::finish_capture(vcap);
    assert(vcap.pcm.len >= 6400);
    vcap.pcm.clear();
    assert(read_file("speech.pcm", vcap.pcm));""")
    source = splice(source, "    var voice_devices_loaded = false;", """
    var voice_devices_loaded = false;
    var test_step: i32 = 0;
    var voice_x: f32 = 0;
    var voice_y: f32 = 0;
    var reported_step: i32 = -1;
    var saved_step: i32 = -1;
    let test_start = ws_client::mono_ms();
    st.inspector_open = false;
    st.dark = true;
    st.zh = true;
    st.in_composer.clear();""")
    anchor = "        if navigation_smoke {\n            let stage = navigation_step % 4;"
    source = splice(source, anchor, Path(__file__).with_suffix(".k").read_text() + anchor)
    (project / "main.k").write_text(source)
    compiler = str(Path(shutil.which(os.environ.get("K_BIN", "k"))).resolve())
    build_script = Path("scripts/ci/build-client-offline.sh")
    (project / build_script.parent).mkdir(parents=True)
    shutil.copyfile(ROOT / build_script, project / build_script)
    subprocess.run(["bash", build_script, compiler], cwd=project, check=True, timeout=480)
    executable = project / "build/kchat"
    resources = executable.parent
    if sys.platform == "darwin":
        bundle = project / "KChat.app"
        contents = bundle / "Contents"
        resources = contents / "Resources"
        executable = contents / "MacOS/kchat"
        executable.parent.mkdir(parents=True)
        shutil.copy2(project / "build/kchat", executable)
        plist = plistlib.loads((project / "assets/Info.plist").read_bytes())
        plist["CFBundleIdentifier"] = "com.kense-labs.kchat.test.dictation"
        (contents / "Info.plist").write_bytes(plistlib.dumps(plist))
    target = resources / "kasr"
    target.mkdir(parents=True)
    shutil.copyfile(ROOT / "build/kasr/zh.tzf", target / "zh.tzf")
    if sys.platform == "darwin":
        subprocess.run(["codesign", "--force", "--sign", "-", bundle], check=True)
        subprocess.run(["codesign", "--verify", "--strict", bundle], check=True)
    env = dict(PATH=os.environ["PATH"], HOME=str(project), SDL_AUDIO_DRIVER="dummy",
               SDL_MAC_BACKGROUND_APP="1", KCHAT_SERVER_URL="http://127.0.0.1:1")
    output = Path(tempfile.mkdtemp(prefix="voice-window.", dir=ROOT / "build"))
    print(f"Voice window frames in {output}", flush=True)
    try:
        subprocess.run([executable, "--demo"], cwd=project, check=True, env=env, timeout=90)
    finally:
        for frame in project.glob("voice-*.png"):
            shutil.copyfile(frame, output / frame.name)
    for step in (0, 14, 19):
        assert (output / f"voice-{step}.png").stat().st_size > 0


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="kchat-voice-") as directory:
        exercise(Path(directory))
