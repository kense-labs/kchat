#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler="${K_BIN:-k}"
mkdir -p build
report=$(mktemp -d build/proofs.XXXXXXXX)
echo "Native proof reports in $report"
"$compiler" --version | tee "$report/version"
for entry in src/domain/push_registration.k server/domain/admin_page.k src/domain/outbox.k src/domain/retry.k src/domain/settings_sync.k src/domain/device_wallet.k \
    src/domain/crypto_pay.k server/domain/crypto_pay.k \
    src/domain/mobile_motion.k src/domain/mobile_qr.k src/domain/qr_login_payload.k server/domain/wallet_login.k server/domain/qr_login.k server_main.k main.k cli_main.k mobile_main.k \
             storage_test.k outbox_test.k plugin_test.k push_test.k observability_test.k device_wallet_test.k pay_test.k \
             e2e_live.k soak_live.k soak_test.k lan_live.k plugin_live.k push_live.k mobile_test.k mobile_alert_test.k ui_test.k update_e2e.k \
             android_ui_live.k android_live.k perf_state_test.k cli_admin_test.k cli_local_test.k dictation_test.k; do
    log="$report/$(basename "$entry").log"
    if ! "$compiler" verify --locked --offline "$entry" --no-cache --timeout 30000 --solver builtin --stats >"$log" 2>&1 ||
       ! grep -Eq '^stats: functions=[1-9][0-9]* obligations=[1-9][0-9]* solver=builtin$' "$log" ||
       ! grep -Eq '^summary: compiler_proved=[0-9]+ smt_verified=[1-9][0-9]* cached=0 counterexamples=0 vacuous=0 weak_spec=0 unknown=0 failed=0 ' "$log"; then
        tail -24 "$log" >&2
        echo "Failed or incomplete native verification for $entry, see $log" >&2
        exit 1
    fi
    echo "$entry"
    tail -2 "$log"
done

# Check the named production postconditions as well as the totals. An import
# change must not silently drop a domain from a green verification run.
check_contract() {
    local entry="$1" symbol="$2" property="$3"
    if ! awk -v symbol="$symbol" -v prop="$property" '
        /^fn / { active = ($2 == symbol) }
        active && /\[SMT-Verified \(builtin\)\]/ && index($0, "ensures " prop ":") { found=1 }
        END { exit !found }
    ' "$report/$entry.k.log"; then
        echo "Missing builtin proof of $symbol / $property in $entry.k" >&2
        exit 1
    fi
    echo "Verified $entry.k $symbol / $property"
}
check_contract main kchat_ui::conversation_height regular_height
check_contract main kchat_ui::conversation_height compact_height
check_contract mobile_main mobile_nav::is_valid_screen exact
check_contract server_main plugin_card::id_byte initial
check_contract server_main plugin_card::id_byte separator
check_contract server_main file_upload::can_resume immutable
check_contract server_main file_upload::can_read isolated
check_contract server_main file_upload::can_adopt verified_retry
check_contract server_main admin_page::fetch_count lookahead
check_contract server_main plugin_delivery::accepted confirmed
check_contract server_main plugin_delivery::current_lease unexpired
check_contract server_main plugin_delivery::channel_enabled global_gate
check_contract server_main push_delivery::can_deliver offline_only
check_contract server_main push_delivery::audience direct
check_contract server_main push_delivery::audience ordinary
check_contract server_main push_delivery::audience targeted
check_contract server_main push_delivery::audience unsupported
check_contract server_main push_delivery::next_status exhausted
check_contract server_main observability::valid_sample subset
check_contract mobile_main push_registration::may_bind opted_in
check_contract mobile_main push_registration::valid_registration_id valid_bytes
check_contract mobile_main push_registration::may_publish persisted_id
check_contract mobile_main push_registration::may_publish current_owner
check_contract mobile_main push_registration::may_publish current_token
check_contract mobile_main push_registration::current_reply current
check_contract mobile_main push_host::alert_mode suppressed
check_contract mobile_main push_host::alert_mode silent
check_contract mobile_main mobile_recovery::eligible no_override
check_contract mobile_main chat_state::use_gateway_for_hint reachable
check_contract mobile_main mobile_recovery::accepts no_stale
check_contract mobile_main mobile_recovery::should_flush immediate
check_contract mobile_main update_status::checked_status missing
check_contract main update_status::checked_status honest
check_contract mobile_main mobile_profile::accepts no_stale
check_contract mobile_main mobile_qr::side_for reject
check_contract mobile_main mobile_qr::complete layout
check_contract qr_login_payload qr_login_payload::payload_len_ok bounded
check_contract qr_login_payload qr_login_payload::payload_len_ok reject
check_contract mobile_main qr_album::acceptable_size exact
check_contract mobile_main mobile_qr_login::origin_gate reject_foreign
check_contract mobile_main mobile_qr_login::origin_gate empty_ok
check_contract mobile_main mobile_qr_login::origin_gate matched_ok
check_contract wallet_login wallet_login::secret_present empty_rejected
check_contract wallet_login wallet_login::secret_present matched_required
check_contract wallet_login wallet_login::may_claim exact
check_contract wallet_login wallet_login::may_consume exact
check_contract wallet_login wallet_login::signature_ready bounded
check_contract qr_login qr_login::may_authorize exact
check_contract qr_login qr_login::may_claim exact
check_contract qr_login qr_login::payload_size_ok bounded
check_contract qr_login qr_login::expired exact
check_contract main voice_note::quick_send exact
check_contract main voice_note::quick_send deliberate
check_contract main voice_note::may_capture mac_authorized
check_contract main voice_note::valid_pcm exact
check_contract main voice_note::dictation_due delay
check_contract main voice_note::discard_zone threshold
check_contract main voice_note::release_action cancel
check_contract main voice_note::release_action click
check_contract main voice_note::release_action finish
check_contract main voice_note::release_action hold
check_contract main voice_note::release_action opening
check_contract mobile_motion mobile_motion::lerp_i32 at_zero
check_contract mobile_motion mobile_motion::lerp_i32 at_one
check_contract main settings_sync::matches current_login
check_contract main desktop_drafts::may_open authenticated
check_contract main desktop_drafts::has_composer_draft context
check_contract main label_bounds::valid_span inside
check_contract main frame_benchmark::p95_index valid
check_contract main window_frame::ime_extent positive
check_contract main device_wallet::can_restore no_overwrite
check_contract main retry::retry_delay_ms capped
check_contract main outbox::requires_retry incomplete_ack
check_contract main outbox::ack_expired progress
check_contract main outbox::accept_ack late_delivery
check_contract main outbox::accept_ack stale_error
check_contract cli_main outbox::can_enqueue capacity
check_contract lan_live lan::acceptable complete
check_contract lan_live lan::acceptable limits
check_contract lan_live lan::acceptable inclusive
check_contract soak_live soak::complete full_run
check_contract main crypto_pay::valid_transfer positive
check_contract main crypto_pay::valid_red_packet enough_for_all
check_contract main crypto_pay::lucky_share at_least_one
check_contract main crypto_pay::lucky_share preserves_rest
check_contract main crypto_pay::can_transition_transfer only_from_pending
check_contract main crypto_pay::can_claim_packet no_double_claim
check_contract main crypto_pay::can_lock_funds non_negative_after
check_contract server_main server_pay::valid_transfer positive
check_contract server_main server_pay::lucky_share preserves_rest
check_contract soak_live soak::complete short_run
check_contract soak_live soak::complete slow_limit
check_contract soak_live soak::complete full_boundary
check_contract soak_live soak::complete short_boundary
check_contract soak_live soak::reconnect_ok bounded

check_contract main voice::resolve_engine offline
check_contract main voice::resolve_engine cloud_consent
check_contract main voice::accepts_worker_input bounded
check_contract main dictation::valid_size bounded
check_contract mobile_main kasr::valid_utterance duration
check_contract cli_main kasr::valid_utterance exact
check_contract main message::preview_space_bytes ascii
check_contract main message::preview_space_bytes unicode_break
check_contract mobile_main mobile_ui_tabs::preview_width fits_row
check_contract mobile_main mobile_ui_tabs::preview_tag_width inside
check_contract main voice_io::capture_available exclusive
check_contract main voice_io::open_result discard
check_contract main voice_io::open_result success
check_contract main updater::valid_weight_file exact_size
check_contract main updater::valid_weight_file regular
check_contract main updater::valid_weight_file accepted
check_contract main updater::can_stage_weights no_overwrite_backup
check_contract main updater::can_stage_weights allowed_targets
check_contract main voice_meter::sample_index inside
check_contract main voice_meter::sample_index newest
check_contract main kchat_ui::caption_height windows_row
check_contract main kchat_ui::background_caret_visible covered
check_contract main kchat_ui::background_caret_visible restored
check_contract main kchat_ui::compact_voice_tools narrow_recording
check_contract main kchat_ui::voice_wave_width fits
check_contract main kchat_ui::voice_wave_width lower_bound
check_contract main kchat_ui::voice_wave_width upper_bound
check_contract main chat_state::use_saved_route same_origin
check_contract mobile_main chat_state::use_saved_route preserve
check_contract main voice::may_record mic_consent
check_contract cli_main local_commands::use_kasr default_model
check_contract cli_main local_commands::use_kasr legacy_opt_in
check_contract mobile_main mobile_dictation::deliver no_overwrite
check_contract server_main kfs_store::valid_object_size accepted
check_contract main attachments::valid_size accepted
check_contract cli_main gateway_commands::valid_size file_bounds
check_contract mobile_main mobile_document::admissible exact
check_contract main settings_sync::valid_theme_mode bounds
check_contract main settings_sync::effective_dark exact
