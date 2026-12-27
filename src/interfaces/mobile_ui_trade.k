namespace mobile_ui_trade;
import std;
import ktrade_core;
import kense_plugin_protocol;
import src.domain.message;
import src.domain.mobile_nav;
import src.application.chat_state;
import src.application.mobile_trade;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;

fn bubble(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, ui: const mobile_theme::MobileUiState&,
          m: const chat_state::ChatMessage&, index: i32, x: i32, y: i32, w: i32, zh: bool, rtl: bool) {
    var card = kplugin::PluginCardEnvelope { .. };
    let ok = mobile_trade::decode(m.raw_content[..],card);
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb,x,y,w,112,10,p.surface,p.divider,1);
    let title = if ok { str(card.recipe.symbol[..],"  ·  ",card.recipe.timeframe[..]) }
        else { str(message::tr(zh,"Unsupported card","暂不支持此卡片")) };
    mobile_kmob::text(fb,x+12,y+6,w-24,26,title[..],16,600,p.strong,al,true,false,true);
    let detail = if ok { card.subtitle[..] } else { m.text[..] };
    mobile_kmob::text(fb,x+12,y+32,w-24,22,detail,12,400,p.muted,al,true,false,true);
    if ok {
        mobile_kmob::text(fb,x+12,y+54,w-24,20,card.source_badge[..],11,500,p.amber,al,true,false,true);
    }
    mobile_kmob::line(fb,x+12,y+78,x+w-12,y+78,7,p.divider);
    let action = if ok { message::tr(zh,"KTrade · Open chart","KTrade · 查看图表") } else { "KChat" };
    mobile_kmob::text(fb,x+12,y+79,w-24,32,action,13,500,p.link,al,true,rtl,true);
    if !ui.multi_select_mode {
        mobile_kmob::add_hit(fb,if ok { mobile_theme::ACT_OPEN_TRADE } else { mobile_theme::ACT_NONE },index,x,y,w,112,
            mobile_kmob::ROLE_BUTTON,"msg_trade",title[..],mobile_theme::ACT_MSG_ACTION_MENU);
    }
}

fn button(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, x: i32, y: i32, w: i32, label: const u8[:],
          active: bool, act: i32, arg: i32, id: const u8[:]) {
    mobile_kmob::rect(fb,x+3,y+5,w-6,36,9,if active { p.primary_bg } else { p.tonal });
    mobile_kmob::text(fb,x+3,y+5,w-6,36,label,13,if active { 600 } else { 400 },if active { p.primary_fg } else { p.strong },
        mobile_kmob::ALIGN_CENTER,true,false,true);
    mobile_kmob::add_hit(fb,act,arg,x,y,w,46,mobile_kmob::ROLE_BUTTON,id,label);
}

fn coord(v: f64, lo: f64, hi: f64, y: i32, h: i32) -> i32 {
    if hi <= lo || !kt_ind::is_valid_val(v) { return y+h/2; }
    return y+h-((clamp(v,lo,hi)-lo)/(hi-lo)*h) as! i32;
}

fn curve(fb: mobile_kmob::FrameBuilder&, c: const mobile_trade::Chart&, values: const f64[:], lo: f64, hi: f64,
         y: i32, w: i32, h: i32, color: u32) {
    var px: i32 = 0;
    var py: i32 = 0;
    var started = false;
    for i in c.count {
        let v = values[c.first+i];
        if !kt_ind::is_valid_val(v) { started = false; continue; }
        let x = 16+((2*i+1)*w/(2*c.count)) as! i32;
        let cy = coord(v,lo,hi,y,h);
        if started { mobile_kmob::line(fb,px,py,x,cy,15,color); }
        px = x; py = cy; started = true;
    }
}

fn graph(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, st: const chat_state::KChatState&,
         c: const mobile_trade::Chart&, y: i32, width: i32) {
    let w = width-32;
    let h: i32 = 176;
    var hi = c.bars[c.first].high;
    var lo = c.bars[c.first].low;
    var scale: f64 = 0.000001;
    for i in c.count {
        let k = c.first+i;
        hi = max(hi,c.bars[k].high);
        lo = min(lo,c.bars[k].low);
        if kt_ind::is_valid_val(c.macd[k]) { scale = max(scale,max(c.macd[k],-c.macd[k])); }
        if kt_ind::is_valid_val(c.signal[k]) { scale = max(scale,max(c.signal[k],-c.signal[k])); }
    }
    for i in 5 {
        let cy = y+(i as! i32)*44;
        mobile_kmob::line(fb,16,cy,width-16,cy,7,p.divider);
    }
    if st.trade_ind_vpvr && c.volume.len == 24 {
        for i in 24 {
            let len = (c.volume[i]*w*0.28) as! i32;
            mobile_kmob::rect(fb,width-16-len,y+h-((i as! i32)+1)*h/24,len,6,1,mobile_kmob::rgba(0x4285ff,75));
        }
    }
    let bw = max(1,(w/(c.count as! i32))-2);
    for i in c.count {
        let b = c.bars[c.first+i];
        let x = 16+((2*i+1)*w/(2*c.count)) as! i32;
        let color = if b.close >= b.open { p.green } else { p.danger };
        let a = coord(b.open,lo,hi,y,h);
        let z = coord(b.close,lo,hi,y,h);
        mobile_kmob::line(fb,x,coord(b.high,lo,hi,y,h),x,coord(b.low,lo,hi,y,h),10,color);
        mobile_kmob::rect(fb,x-bw/2,min(a,z),bw,max(1,max(a,z)-min(a,z)),0,color);
    }
    if st.trade_ind_ema { curve(fb,c,c.ema[..],lo,hi,y,w,h,p.amber); }
    var high: u8[>..] = []; var low: u8[>..] = [];
    kt_format::format_price(high,hi,c.decimals);
    kt_format::format_price(low,lo,c.decimals);
    mobile_kmob::text(fb,16,y-21,w,20,high[..],11,500,p.muted,mobile_kmob::ALIGN_RIGHT,true,false,true);
    mobile_kmob::text(fb,16,y+h,w,20,low[..],11,500,p.muted,mobile_kmob::ALIGN_RIGHT,true,false,true);
    let range = str(c.first+1,"–",c.first+c.count," / 240");
    mobile_kmob::text(fb,16,y+h,w/2,20,range[..],11,400,p.muted,mobile_kmob::ALIGN_LEFT,true,false,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y,w,h,"trade_chart",range[..]);
    var top = y+h+24;
    if st.trade_ind_rsi {
        mobile_kmob::text(fb,16,top,w,18,"RSI (14)",11,500,p.muted);
        mobile_kmob::line(fb,16,top+38,width-16,top+38,8,p.divider);
        curve(fb,c,c.rsi[..],0.0,100.0,top+18,w,40,p.link);
        top += 64;
    }
    if st.trade_ind_macd {
        mobile_kmob::text(fb,16,top,w,18,"MACD (12, 26, 9)",11,500,p.muted);
        mobile_kmob::line(fb,16,top+38,width-16,top+38,8,p.divider);
        curve(fb,c,c.macd[..],-scale,scale,top+18,w,40,p.link);
        curve(fb,c,c.signal[..],-scale,scale,top+18,w,40,p.amber);
    }
}

fn render(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let w = ui.w;
    mobile_kmob::rect(fb,0,0,w,ui.h,0,p.surface);
    let top = mobile_theme::draw_nav_header(fb,p,ui,"KTrade",st.rtl);
    if ui.chart.bars.len != 240 || st.trade_dirty { return; }
    let bottom = ui.h-ui.safe_bottom-64;
    let extra: i32 = (if st.trade_ind_macd { 64 } else { 0 })+(if st.trade_ind_rsi { 64 } else { 0 });
    ui.list_scroll_max = max(0,top+568+extra-bottom);
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
    var y = top+6-ui.list_scroll_y;
    let cell = (w-24)/4;
    let third = (w-24)/3;
    let saved_top = fb.hit_top; let saved_bottom = fb.hit_bottom;
    fb.hit_top = top; fb.hit_bottom = bottom;
    mobile_kmob::clip_push(fb,0,top,w,bottom-top);
    let indicators: const u8[:][4] = ["EMA 20","RSI","MACD","VPVR"];
    let selected: bool[4] = [st.trade_ind_ema,st.trade_ind_rsi,st.trade_ind_macd,st.trade_ind_vpvr];
    for i in 4 {
        let n = i as! i32;
        let x = 12+n*cell;
        let symbol = mobile_trade::SYMBOLS[i];
        let tf = mobile_trade::FRAMES[i];
        button(fb,p,x,y,cell,symbol,st.trade_symbol[..] == symbol,mobile_theme::ACT_TRADE_SYMBOL,n,"trade_symbol");
        button(fb,p,x,y+106,cell,tf,st.trade_tf[..] == tf,mobile_theme::ACT_TRADE_TIME,n,"trade_time");
        button(fb,p,x,y+152,cell,indicators[i],selected[i],mobile_theme::ACT_TRADE_INDICATOR,n,"trade_indicator");
    }
    y += 46;
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y,w-32,34,"trade_current",st.trade_symbol[..]);
    let price = str(st.trade_symbol[..],"  ",st.trade_last_price[..]);
    mobile_kmob::text(fb,16,y,w-32,34,price[..],20,700,p.strong,mobile_kmob::ALIGN_LEFT,true,false,true);
    let note = str(message::tr(zh,"Simulated","模拟数据"),"  ·  ",st.trade_tf[..],"  ·  RSI ",st.trade_last_rsi[..],"  ·  ",st.trade_last_trend[..]);
    mobile_kmob::text(fb,16,y+32,w-32,23,note[..],12,500,p.amber,mobile_kmob::ALIGN_LEFT,true,false,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y,w-32,55,"trade_metrics",note[..]);
    y += 174;
    graph(fb,p,st,ui.chart,y,w);
    y += 200+extra;
    button(fb,p,12,y,third,message::tr(zh,"Earlier","更早"),false,mobile_theme::ACT_TRADE_VIEW,0,"trade_view");
    let zoom = str(ui.chart.count,message::tr(zh," bars"," 根"));
    button(fb,p,12+third,y,third,zoom[..],true,mobile_theme::ACT_TRADE_VIEW,1,"trade_view");
    button(fb,p,12+third*2,y,third,message::tr(zh,"Later","更晚"),false,mobile_theme::ACT_TRADE_VIEW,2,"trade_view");
    y += 50;
    button(fb,p,12,y,third,message::tr(zh,"Backtest","策略回测"),false,mobile_theme::ACT_TRADE_RUN,0,"trade_run");
    button(fb,p,12+third,y,third,"KStudio",false,mobile_theme::ACT_TRADE_STUDIO,0,"trade_studio");
    button(fb,p,12+third*2,y,third,message::tr(zh,"Copy link","复制链接"),false,mobile_theme::ACT_TRADE_COPY,0,"trade_copy");
    let result_text = if st.trade_backtest_sum.len > 0 { st.trade_backtest_sum[..] } else { message::tr(zh,"EMA 9/21 · 240 simulated bars","EMA 9/21 · 240 根模拟 K 线") };
    mobile_kmob::text(fb,16,y+48,w-32,44,result_text,13,500,p.muted,mobile_kmob::ALIGN_CENTER,false,false,true);
    if y+48 < bottom && y+92 > top {
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y+48,w-32,44,"trade_result",result_text);
    }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = saved_top; fb.hit_bottom = saved_bottom;
    mobile_kmob::line(fb,0,bottom,w,bottom,7,p.divider);
    let share = message::tr(zh,"Share chart to chat","发送行情卡片到会话");
    mobile_kmob::rect(fb,16,bottom+10,w-32,44,10,p.primary_deep);
    mobile_kmob::text(fb,16,bottom+10,w-32,44,share,16,600,0xffffffff,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
    mobile_kmob::add_hit(fb,mobile_theme::ACT_TRADE_SHARE,0,16,bottom+8,w-32,48,mobile_kmob::ROLE_BUTTON,"trade_share",share);
}
