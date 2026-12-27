// KChat Domain Layer (ZERO I/O): First-Principles nab138/iloader & Apple Sideload Compliance.
// Models and formally proves the hard Apple Developer Portal, isideload, Free/Paid Apple ID quota,
// entitlement safety, and IPA archive invariants that determine whether an iOS IPA sideloads cleanly
// via nab138/iloader, SideStore, AltStore, and LiveContainer.
// All pure arithmetic & policy contracts are proved by K's builtin SMT solver (`k verify --solver builtin`).

namespace ios_iloader;

import std;

const DEFAULT_IOS_BUNDLE_ID: const u8[:] = "com.kenselabs.kchat";
const DEFAULT_DISPLAY_NAME:  const u8[:] = "KChat";
const DEFAULT_MIN_IOS_MAJOR: i32         = 16;
const FREE_MAX_ACTIVE_APPS:  i32         = 3;
const FREE_MAX_APP_IDS_7D:   i32         = 10;
const PAID_MAX_ACTIVE_APPS:  i32         = 100;
const PAID_MAX_APP_IDS_7D:   i32         = 1000;
const FREE_SIGN_TTL_HOURS:   i32         = 168;  // 7 days
const PAID_SIGN_TTL_HOURS:   i32         = 8760; // 365 days

// --- Formally Verified Pure Domain Contracts (Native K Builtin SMT) ---

// Apple Developer Portal CFBundleIdentifier character whitelist: strictly [A-Za-z0-9.-].
// Underscore '_' (95) triggers Apple Developer Portal Error 35 during iloader/isideload App ID registration.
fn is_valid_apple_bundle_char(c: i32) -> bool
    ensures exact: result == (
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) ||
        c == 46 || c == 45
    )
    ensures no_underscore: !result || c != 95
    ensures no_xml_meta: !result || (c != 60 && c != 62 && c != 38 && c != 34 && c != 39)
{
    return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) ||
           c == 46 || c == 45;
}

// Apple App ID display name character whitelist (printable ASCII without XML/plist/control injection).
fn is_valid_iloader_name_char(c: i32) -> bool
    ensures no_ctrl: !result || (c >= 32 && c <= 126)
    ensures no_xml_meta: !result || (c != 60 && c != 62 && c != 38 && c != 34 && c != 39)
{
    if c < 32 || c > 126 { return false; }
    if c == 60 || c == 62 || c == 38 || c == 34 || c == 39 { return false; }
    return true;
}

// App IDs consumed on Apple Developer Portal = 1 main bundle + number of PlugIns/*.appex extensions.
// KChat Pure-K has 0 extensions, consuming the theoretical minimum of 1 App ID.
fn iloader_required_app_ids(extensions_cnt: i32) -> i32
    requires valid_ext: extensions_cnt >= 0 && extensions_cnt <= 32
    ensures exact: result == 1 + extensions_cnt
    ensures single_for_zero_ext: extensions_cnt != 0 || result == 1
{
    return 1 + extensions_cnt;
}

// Free Apple ID sideload admissibility: max 3 active signed apps, max 10 App IDs per rolling 7 days.
// Re-signing / refreshing an existing app does not consume a new slot or App ID.
fn iloader_free_account_fits(active_apps: i32, app_ids_7d: i32, extensions_cnt: i32, is_refresh: bool) -> bool
    requires valid_active: active_apps >= 0 && active_apps <= 200
    requires valid_ids: app_ids_7d >= 0 && app_ids_7d <= 2000
    requires valid_ext: extensions_cnt >= 0 && extensions_cnt <= 16
    ensures refresh_always_fits: !is_refresh || result
    ensures respects_3_active_cap: !(!is_refresh && active_apps >= 3) || !result
    ensures respects_10_appid_cap: !(!is_refresh && (app_ids_7d + 1 + extensions_cnt > 10)) || !result
{
    if is_refresh { return true; }
    return active_apps < FREE_MAX_ACTIVE_APPS && (app_ids_7d + 1 + extensions_cnt <= FREE_MAX_APP_IDS_7D);
}

// Paid Apple Developer account admissibility: max 100 active apps, 1000 App IDs.
fn iloader_paid_account_fits(active_apps: i32, app_ids_7d: i32, extensions_cnt: i32, is_refresh: bool) -> bool
    requires valid_active: active_apps >= 0 && active_apps <= 200
    requires valid_ids: app_ids_7d >= 0 && app_ids_7d <= 2000
    requires valid_ext: extensions_cnt >= 0 && extensions_cnt <= 16
    ensures refresh_always_fits: !is_refresh || result
    ensures respects_100_active_cap: !(!is_refresh && active_apps >= 100) || !result
    ensures respects_1000_appid_cap: !(!is_refresh && (app_ids_7d + 1 + extensions_cnt > 1000)) || !result
{
    if is_refresh { return true; }
    return active_apps < PAID_MAX_ACTIVE_APPS && (app_ids_7d + 1 + extensions_cnt <= PAID_MAX_APP_IDS_7D);
}

// Remaining whole days on a sideloaded iOS certificate signature (7 days Free, 365 days Paid).
fn iloader_signature_days_left(elapsed_hours: i32, is_paid: bool) -> i32
    requires valid_elapsed: elapsed_hours >= 0 && elapsed_hours <= 100000
    ensures non_neg: result >= 0
    ensures free_bounded: is_paid || result <= 7
    ensures paid_bounded: !is_paid || result <= 365
{
    let ttl: i32 = if is_paid { PAID_SIGN_TTL_HOURS } else { FREE_SIGN_TTL_HOURS };
    if elapsed_hours >= ttl { return 0; }
    return (ttl - elapsed_hours) / 24;
}

// Triggers proactive refresh warning within 24 hours of signature expiry.
fn iloader_needs_refresh(elapsed_hours: i32, is_paid: bool) -> bool
    requires valid_elapsed: elapsed_hours >= 0 && elapsed_hours <= 100000
    ensures expired_triggers: !(elapsed_hours >= (if is_paid { 8760 } else { 168 })) || result
    ensures free_within_24h: !( !is_paid && elapsed_hours >= 144 ) || result
{
    let ttl: i32 = if is_paid { PAID_SIGN_TTL_HOURS } else { FREE_SIGN_TTL_HOURS };
    return elapsed_hours + 24 >= ttl;
}

// Supported iOS deployment target bounds (iOS 14..30; KChat targets iOS 16.0+).
fn iloader_is_supported_min_ios(major: i32) -> bool
    ensures exact: result == (major >= 14 && major <= 30)
    ensures ios16_supported: major != 16 || result
{
    return major >= 14 && major <= 30;
}

// Fail-closed master compliance gate for an iloader/SideStore/LiveContainer distributable IPA.
fn iloader_ipa_compliance_ok(valid_bundle_id: bool, is_arm64_ios: bool, has_plugins: bool,
                             has_embedded_prov: bool, has_restricted_ent: bool,
                             has_third_party_dylib: bool, has_macos_junk: bool) -> bool
    ensures rejects_bad_bundle: valid_bundle_id || !result
    ensures rejects_sim_binary: is_arm64_ios || !result
    ensures rejects_plugins: !has_plugins || !result
    ensures rejects_embedded_prov: !has_embedded_prov || !result
    ensures rejects_restricted_ent: !has_restricted_ent || !result
    ensures rejects_third_party_dylib: !has_third_party_dylib || !result
    ensures rejects_macos_junk: !has_macos_junk || !result
{
    return valid_bundle_id && is_arm64_ios && !has_plugins && !has_embedded_prov &&
           !has_restricted_ent && !has_third_party_dylib && !has_macos_junk;
}

// --- Pure String Validators (Fail-Closed Runtime & Test Checks) ---

fn validate_ios_bundle_id(s: const u8[:]) -> bool {
    if s.len < 3 || s.len > 128 { return false; }
    let c0: i32 = s[0];
    if !((c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122)) { return false; }
    var dots: i32 = 0;
    var prev_dot = false;
    for i in s.len {
        let ch: i32 = s[i];
        if !is_valid_apple_bundle_char(ch) { return false; }
        if ch == 46 {
            if prev_dot || i + 1 == s.len { return false; }
            dots += 1;
            prev_dot = true;
        } else {
            if prev_dot && !((ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)) {
                return false;
            }
            prev_dot = false;
        }
    }
    return dots >= 1 && s[s.len - 1] != '-';
}

fn validate_iloader_display_name(s: const u8[:]) -> bool {
    if s.len < 1 || s.len > 64 { return false; }
    if s[0] == ' ' || s[s.len - 1] == ' ' { return false; }
    for i in s.len {
        if !is_valid_iloader_name_char(s[i]) { return false; }
    }
    return true;
}

// Entitlements that Free Apple IDs cannot provision (cause AMFI 0xe8008016 / Portal errors under iloader).
fn is_restricted_free_entitlement(key: const u8[:]) -> bool {
    if key == "aps-environment" { return true; }
    if key == "com.apple.developer.associated-domains" { return true; }
    if starts_with(key, "com.apple.developer.icloud-") { return true; }
    if key == "com.apple.developer.ubiquity-kvstore-identifier" { return true; }
    if key == "com.apple.security.application-groups" { return true; }
    if starts_with(key, "com.apple.developer.networking.") { return true; }
    if key == "com.apple.developer.in-app-payments" { return true; }
    if key == "com.apple.developer.siri" || key == "com.apple.developer.healthkit" || key == "com.apple.developer.homekit" {
        return true;
    }
    return false;
}

// Every Mach-O LC_LOAD_DYLIB entry must point strictly to Apple system frameworks or /usr/lib/.
fn is_allowed_ios_system_lib(path: const u8[:]) -> bool {
    if path.len < 10 { return false; }
    if find(path, "..") >= 0 { return false; }
    return starts_with(path, "/System/Library/Frameworks/") || starts_with(path, "/usr/lib/");
}

// Every ZIP entry in an iloader-ready IPA must stay under Payload/ with zero traversal, junk, PlugIns, or stale provisioning.
fn is_clean_iloader_ipa_entry(entry: const u8[:]) -> bool {
    if entry.len == 0 || entry.len > 512 { return false; }
    if !starts_with(entry, "Payload/") { return false; }
    if find(entry, "..") >= 0 || find(entry, "\\") >= 0 { return false; }
    if find(entry, "/._") >= 0 || ends_with(entry, "/.DS_Store") || starts_with(entry, "__MACOSX/") { return false; }
    if find(entry, "/PlugIns/") >= 0 { return false; }
    if ends_with(entry, "/embedded.mobileprovision") { return false; }
    for i in entry.len {
        let c: i32 = entry[i];
        if c < 32 || c == 127 { return false; }
    }
    return true;
}
