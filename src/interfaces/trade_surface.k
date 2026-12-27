// KChat Interfaces Layer — Zero-Copy Offscreen KTrade GPU Surface Controller
// Renders KTrade's Metal/Vulkan/D3D12 chart to an offscreen `gfx::render_target` and binds it
// into `kgpui::desktop::Images` via `bind_external_asset` (zero pixel copy, exact Z-order).
namespace trade_surface;

import std;
import math;
import gfx;
import kgpui;
import kgpui.desktop;
import ktrade_core;
import ktrade_render;
import kense_plugin_protocol;
import src.application.chat_state;
import src.application.trade_analysis;

const TRADE_ASSET_KEY:      i64 = 990101;
const TRADE_CANVAS_NODE_ID: i64 = 18800;

fn asset_for(host: const kt_render::EmbeddedChartHost&) -> kgpui::Asset {
    return kgpui::Asset { TRADE_ASSET_KEY, host.rt_version as! i64, host.rt_w, host.rt_h };
}

fn sync_and_render(
    host: kt_render::EmbeddedChartHost&,
    renderer: kt_gpu::KtGpuRenderer&,
    canvas: kt_gpu::KtCanvas&,
    arena: kt_model::IndicatorArena&,
    drawings: kt_draw::DrawingStore&,
    st: chat_state::KChatState&,
    images: desktop::Images&,
    bounds: kgpui::Rect,
    dpi: f32,
) -> bool {
    if bounds.w < 64.0 || bounds.h < 64.0 { return false; }
    st.trade_rect_x = bounds.x;
    st.trade_rect_y = bounds.y;
    st.trade_rect_w = bounds.w;
    st.trade_rect_h = bounds.h;

    if !renderer.initialized {
        if !kt_render::embedded_init(host, renderer, dpi) { return false; }
        st.trade_dirty = true;
    }
    kt_render::embedded_set_theme(host, st.dark);

    if st.trade_dirty || host.display_bars.len == 0 {
        var rec = kplugin::TradeRecipe { .. };
        chat_state::build_active_trade_recipe(st, rec);
        var empty: kt_model::OHLCV[>..] = [];
        kt_render::embedded_apply_recipe(host, arena, rec, empty[..], "DEMO FIXTURE");
        st.trade_dirty = false;
        trade_analysis::update_hud_metrics(host.display_bars[..],host.cfg.decimals,host.source_badge[..],st);
    }

    if st.trade_pine_run_req {
        st.trade_pine_run_req = false;
        let diag = kt_render::embedded_run_pine(host, arena, trade_analysis::DEFAULT_PINE_STRAT);
        trade_analysis::summarize(st,diag,host.last_backtest);
    }

    let logical_w = bounds.w / max(1.0, dpi);
    let logical_h = bounds.h / max(1.0, dpi);
    let rendered = kt_render::embedded_render_if_dirty(host, renderer, canvas, arena, drawings, logical_w, logical_h, dpi);
    if host.rt.id != 0 && (rendered || st.trade_asset_ver != host.rt_version) {
        let a = asset_for(host);
        if desktop::bind_external_asset(images, a, host.rt) {
            st.trade_asset_ver = host.rt_version;
            st.trade_asset_w = host.rt_w;
            st.trade_asset_h = host.rt_h;
        }
    }
    return host.rt.id != 0;
}
