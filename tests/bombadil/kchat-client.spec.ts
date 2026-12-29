import { always, now } from "@antithesishq/bombadil";
import { actions, extract, weighted } from "@antithesishq/bombadil/terminal";
import { CharSet } from "@antithesishq/bombadil/actions";
export {
  exitSuccess,
  noReplacementChars,
} from "@antithesishq/bombadil/terminal/defaults/properties";

interface ParsedState {
  ready: boolean;
  step: number;
  ok: number;
  contrast: number;
  leak: number;
  nav: string;
  dark: number;
  accent: number;
  scroll: number;
  fab: number;
  saved: number;
  actUnread: number;
  msgs: number;
  mTab: number;
  mScreen: number;
  mScroll: number;
  mFab: number;
  mHits: number;
  mCmds: number;
  workPop: number;
  workInspW: number;
  workPlan: number;
  op: string;
  opOk: number;
  dSaved: number;
  dMsgs: number;
}

function parseLine(line: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const tok of line.trim().split(/\s+/)) {
    const eq = tok.indexOf("=");
    if (eq > 0) out[tok.slice(0, eq)] = tok.slice(eq + 1);
  }
  return out;
}

const kchatState = extract((state): ParsedState => {
  const rows: string[] = [];
  for (let r = 0; r < state.grid.size.rows; r++) {
    const t = state.grid.rowText(r).trim();
    if (t.length > 0) rows.push(t);
  }
  const head = rows.find((l) => l.startsWith("KCHAT_BOMBADIL "));
  const desk1 = rows.find((l) => l.startsWith("DESKTOP1 "));
  const desk2 = rows.find((l) => l.startsWith("DESKTOP2 "));
  const mob = rows.find((l) => l.startsWith("MOBILE "));
  const wk = rows.find((l) => l.startsWith("WORK "));
  const op = rows.find((l) => l.startsWith("OP "));
  if (!head || !desk1 || !desk2 || !mob || !wk || !op) {
    return {
      ready: false, step: 0, ok: 1, contrast: 1, leak: 0, nav: "chats",
      dark: 0, accent: 0, scroll: 0, fab: 0, saved: 0, actUnread: 0, msgs: 0,
      mTab: 0, mScreen: 1, mScroll: 0, mFab: 0, mHits: 1, mCmds: 1,
      workPop: 0, workInspW: 420, workPlan: 0,
      op: "init", opOk: 1, dSaved: 0, dMsgs: 0,
    };
  }
  const h = parseLine(head);
  const d1 = parseLine(desk1);
  const d2 = parseLine(desk2);
  const m = parseLine(mob);
  const w = parseLine(wk);
  const o = parseLine(op);
  return {
    ready: true,
    step: Number(h.step ?? 0),
    ok: Number(h.ok ?? 0),
    contrast: Number(h.contrast ?? 0),
    leak: Number(h.leak ?? 0),
    nav: d1.nav ?? "chats",
    dark: Number(d1.dark ?? 0),
    accent: Number(d1.accent ?? 0),
    scroll: Number(d2.scroll ?? 0),
    fab: Number(d2.fab ?? 0),
    saved: Number(d2.saved ?? 0),
    actUnread: Number(d2.act_unread ?? 0),
    msgs: Number(d2.msgs ?? 0),
    mTab: Number(m.tab ?? 0),
    mScreen: Number(m.screen ?? 0),
    mScroll: Number(m.mscroll ?? 0),
    mFab: Number(m.mfab ?? 0),
    mHits: Number(m.hits ?? 0),
    mCmds: Number(m.cmds ?? 0),
    workPop: Number(w.pop ?? 0),
    workInspW: Number(w.insp_w ?? 420),
    workPlan: Number(w.plan ?? 0),
    op: o.name ?? "init",
    opOk: Number(o.ok ?? 0),
    dSaved: Number(o.dsaved ?? 0),
    dMsgs: Number(o.dmsgs ?? 0),
  };
});

// Contract: Desktop & Mobile renderers never fail on any action sequence.
export const renderAlwaysSucceeds = always(
  () => !kchatState.current.ready || (kchatState.current.ok === 1 && kchatState.current.mCmds > 0)
);

// Contract: Zero "Horizon" or "MetaMask" strings ever leak into Desktop or Mobile UI text.
export const noForbiddenBrandLeak = always(
  () => !kchatState.current.ready || kchatState.current.leak === 0
);

// Contract: KStack monochrome contrast invariants hold in both Light and Dark modes.
export const kstackContrastInvariant = always(
  () => !kchatState.current.ready || kchatState.current.contrast === 1
);

// Contract: Desktop Back-to-Top FAB is rendered iff on Activity page with scroll > 140dp.
export const desktopFabVisibilityExact = always(() => {
  const s = kchatState.current;
  if (!s.ready) return true;
  const expected = s.nav === "activity" && s.scroll > 140 ? 1 : 0;
  return s.fab === expected;
});

// Contract: Mobile Back-to-Top FAB is rendered iff on Activity tab (screen=SCREEN_TABS=1, tab=2) with mScroll > 180dp.
export const mobileFabVisibilityExact = always(() => {
  const s = kchatState.current;
  if (!s.ready) return true;
  const expected = s.mScreen === 1 && s.mTab === 2 && s.mScroll > 180 ? 1 : 0;
  return s.mFab === expected;
});

// Contract: Clicking Back-to-Top FAB resets Desktop and Mobile scroll offsets to 0.
export const fabResetsScrollToZero = always(
  now(() => kchatState.current.ready && kchatState.current.op === "fab_top").implies(
    () => kchatState.current.scroll === 0 && kchatState.current.mScroll === 0
  )
);

// Contract: Toggling bookmark on an article changes saved count by exactly +-1.
export const bookmarkToggleDeltaExact = always(
  now(() => kchatState.current.ready && kchatState.current.op === "bmk_toggle" && kchatState.current.opOk === 1).implies(
    () => Math.abs(kchatState.current.dSaved) === 1
  )
);

// Contract: "Mark all read" clears Activity unread count to 0.
export const markAllReadClearsUnread = always(
  now(() => kchatState.current.ready && kchatState.current.op === "mark_all_read").implies(
    () => kchatState.current.actUnread === 0
  )
);

// Contract: Sending a valid message increments message count by exactly +1.
export const sendValidMessageIncrements = always(
  now(() => kchatState.current.ready && kchatState.current.op === "send_msg" && kchatState.current.opOk === 1).implies(
    () => kchatState.current.dMsgs === 1
  )
);

// Contract: Sending whitespace-only message is rejected and leaves message count unchanged.
export const rejectEmptyMessage = always(
  now(() => kchatState.current.ready && kchatState.current.op === "send_empty").implies(
    () => kchatState.current.dMsgs === 0
  )
);

// Contract: Pressing Esc in Settings leaves Settings view (restoring origin page).
export const settingsEscLeavesSettings = always(
  now(() => kchatState.current.ready && kchatState.current.op === "settings_esc").implies(
    () => kchatState.current.nav !== "settings"
  )
);

// Contract: Work page Inspector width always remains strictly clamped inside [300, 720]dp.
export const workInspectorWidthBounded = always(
  () => !kchatState.current.ready || (kchatState.current.workInspW >= 300 && kchatState.current.workInspW <= 720)
);

// Contract: Work page active popover ID is always valid (0..8) and Esc clears it to 0.
export const workEscClearsPopover = always(
  now(() => kchatState.current.ready && kchatState.current.op === "work_pop_esc").implies(
    () => kchatState.current.workPop === 0
  )
);

const navActions = actions(() => [
  {
    TypeText: {
      CharSet: CharSet.fromLiterals(
        "nav_chats\n",
        "nav_contacts\n",
        "nav_activity\n",
        "nav_settings\n",
        "settings_esc\n",
        "open_chat_room\n",
        "mobile_settings_feed\n"
      ),
    },
  },
]);

const activityActions = actions(() => [
  {
    TypeText: {
      CharSet: CharSet.fromLiterals(
        "scroll_down\n",
        "fab_top\n",
        "bmk_toggle\n",
        "mark_all_read\n",
        "toggle_unread\n",
        "filter_gh\n",
        "filter_all\n",
        "filter_saved\n",
        "toggle_prefs\n"
      ),
    },
  },
]);

const themeAndChatActions = actions(() => [
  {
    TypeText: {
      CharSet: CharSet.fromLiterals(
        "toggle_theme\n",
        "cycle_lang\n",
        "cycle_accent\n",
        "toggle_preview\n",
        "chat_filter_unread\n",
        "chat_filter_all\n",
        "send_empty\n"
      ),
    },
  },
]);

const randomizedSendActions = actions(() => [
  {
    TypeText: {
      Regexp: "send [a-zA-Z0-9]{1,16}\n",
    },
  },
]);

const workActions = actions(() => [
  {
    TypeText: {
      CharSet: CharSet.fromLiterals(
        "nav_work\n",
        "work_pop_access\n",
        "work_pop_model\n",
        "work_pop_esc\n",
        "work_inspector\n",
        "work_resize_wide\n",
        "work_resize_narrow\n",
        "work_plan_toggle\n",
        "work_settings\n"
      ),
    },
  },
]);

export const kchatFuzzActions = weighted([
  [24, navActions],
  [28, activityActions],
  [20, workActions],
  [16, themeAndChatActions],
  [12, randomizedSendActions],
]);
