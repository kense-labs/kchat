// Only the decoding worker (or a single CLI request) owns the model.
namespace dictation;

import std;
import os;
import ffi;
import kasr;

const WEIGHT_BYTES: i64 = 49852403;
const MAX_WAV_BYTES: i64 = 1985580; // 60 seconds plus RIFF metadata

extern ptr fn read_asset(fp: u64, name: u64, size: i32, dst: u64, cap: i32) -> i32;
extern ptr fn decode_wav(fp: u64, src: u64, src_len: i32, dst: u64, dst_len: i32) -> i32;

fn valid_size(size_bytes: i64) -> bool
    ensures bounded: result == (size_bytes > 44 && size_bytes <= MAX_WAV_BYTES)
{
    return size_bytes > 44 && size_bytes <= MAX_WAV_BYTES;
}

fn model_path(out: u8[>..]&) -> bool {
    out.clear();
    var base: u8[>..] = [];
    if !resource_dir(base) { return false; }
    for suffix in ["kasr/zh.tzf", "../share/kchat/kasr/zh.tzf"] {
        let path = str(base[..], suffix);
        if stat_kind(path[..], false) == 1 && stat_size(path[..], false) == WEIGHT_BYTES {
            out.append(path[..]);
            return true;
        }
    }
    return false;
}

fn installed() -> bool {
    var path: u8[>..] = [];
    return model_path(path);
}

fn ensure_loaded(network: model::Model&, asset_reader: u64) -> bool {
    if kasr::ready(network) { return true; }
    var bytes: u8[>..] = [];
    if asset_reader != 0 {
        let name = "zh.tzf";
        bytes.resize(WEIGHT_BYTES, 0);
        if read_asset(asset_reader, ffi::slice_ptr(name), name.len as! i32, ffi::slice_ptr(bytes[..]),
                      WEIGHT_BYTES as! i32) != WEIGHT_BYTES { return false; }
    } else {
        var path: u8[>..] = [];
        if !model_path(path) || !read_file(path[..], bytes) { return false; }
    }
    // KASR checks the full SHA-256 before decoding a single weight.
    return kasr::load_weights(network, bytes[..]);
}

fn transcribe(network: model::Model&, wav: const u8[:], asset_reader: u64,
              text: u8[>..]&, err: u8[>..]&) -> bool {
    text.clear();
    err.clear();
    if !valid_size(wav.len) {
        err.append("Expected up to 60 seconds of 16 kHz mono WAV");
        return false;
    }
    if !ensure_loaded(network, asset_reader) {
        err.append("KASR resources unavailable");
        return false;
    }
    if !kasr::transcribe_wav(network, wav, text) {
        err.append("Expected 16 kHz PCM16 mono WAV");
        return false;
    }
    if trim(text[..]).len == 0 {
        err.append("No speech detected");
        return false;
    }
    return true;
}

fn read_wav(path: const u8[:], wav: u8[>..]&) -> bool {
    wav.clear();
    return stat_kind(path, false) == 1 && valid_size(stat_size(path, false)) &&
           read_file(path, wav) && valid_size(wav.len);
}

fn transcribe_file(path: const u8[:], text: u8[>..]&, err: u8[>..]&) -> bool {
    var network = model::Model{};
    var wav: u8[>..] = [];
    let _ = read_wav(path, wav);
    return transcribe(network, wav[..], 0, text, err);
}

fn decode_recording(src: const u8[:], decoder: u64, wav: u8[>..]&) -> bool {
    if decoder == 0 || src.len == 0 || src.len > 508 { return false; }
    let dst = str(src, ".wav");
    if decode_wav(decoder, ffi::slice_ptr(src), src.len as! i32,
                  ffi::slice_ptr(dst[..]), dst.len as! i32) != 1 { return false; }
    defer { let _ = os::delete_file(dst[..]); }
    return read_wav(dst[..], wav);
}
