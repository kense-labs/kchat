import { always } from "@antithesishq/bombadil";
import { extract } from "@antithesishq/bombadil/browser";
export * from "@antithesishq/bombadil/browser/defaults";

const bodyText = extract((state) => (state.document.body?.innerText ?? "").slice(0, 8000));
const titleText = extract((state) => state.document.title ?? "");
const loginShells = extract((state) => state.document.querySelectorAll(".login-shell").length);
const loginTabs = extract((state) => state.document.querySelectorAll(".login-tab").length);
const loginTablists = extract((state) => state.document.querySelectorAll('[role="tablist"]').length);
const selectedLoginTabs = extract((state) => state.document.querySelectorAll('.login-tab[aria-selected="true"]').length);
const settingsTabs = extract((state) => state.document.querySelectorAll('.settings-nav-list [role="tab"]').length);
const selectedSettingsTabs = extract((state) => state.document.querySelectorAll('.settings-nav-list [role="tab"][aria-selected="true"]').length);
const settingsTablist = extract((state) => state.document.querySelectorAll('.settings-nav-list[role="tablist"][aria-orientation="vertical"]').length);
const duplicateIds = extract((state) => {
  const seen = new Set<string>();
  let duplicates = 0;
  state.document.querySelectorAll('[id]').forEach((element) => {
    const id = element.getAttribute('id');
    if (!id) return;
    if (seen.has(id)) duplicates += 1;
    seen.add(id);
  });
  return duplicates;
});
const manifestHref = extract((state) => state.document.querySelector('link[rel="manifest"]')?.getAttribute("href") ?? "");
const noScriptText = extract((state) => state.document.querySelector("noscript")?.textContent ?? "");
const horizontalOverflow = extract((state) => Math.max(
  state.document.documentElement?.scrollWidth ?? 0,
  state.document.body?.scrollWidth ?? 0,
) - state.window.innerWidth);
const unlabeledSymbolButtons = extract((state) => {
  let count = 0;
  state.document.querySelectorAll("button").forEach((button) => {
    const text = (button.textContent ?? "").replace(/\s+/g, "").trim();
    const label = (button.getAttribute("aria-label") ?? "").trim();
    if (/^[×+👁]$/.test(text) && (!label || /^[×+👁]$/.test(label))) count += 1;
  });
  return count;
});
const buttonsWithoutType = extract((state) => {
  let count = 0;
  state.document.querySelectorAll("button").forEach((button) => {
    if (!button.getAttribute("type")) count += 1;
  });
  return count;
});
const unlabeledEmojiButtons = extract((state) => {
  let count = 0;
  state.document.querySelectorAll('button[data-insert-emoji], button[data-ctx-react], button[data-react-emoji]').forEach((button) => {
    if (!(button.getAttribute('aria-label') ?? '').trim()) count += 1;
  });
  return count;
});

export const webHasKChatTitle = always(() => /KChat/i.test(titleText.current));
export const webRendersContent = always(() => bodyText.current.trim().length > 0);
export const webShowsLoginShell = always(() => loginShells.current === 1);
export const webHasLoginModes = always(() => loginTabs.current === 2);
export const webHasLoginTabSemantics = always(() => loginTablists.current === 1 && selectedLoginTabs.current === 1);
export const webHasSettingsTabSemantics = always(() => settingsTabs.current === 0 || (settingsTablist.current === 1 && settingsTabs.current === 9 && selectedSettingsTabs.current === 1));
export const webHasUniqueDomIds = always(() => duplicateIds.current === 0);
export const webHasPwaManifest = always(() => /\/web\/manifest\.json\?v=/.test(manifestHref.current));
export const webHasNoScriptFallback = always(() => /JavaScript/.test(noScriptText.current));
export const webHasNoHorizontalOverflow = always(() => horizontalOverflow.current <= 1);
export const webLabelsSymbolButtons = always(() => unlabeledSymbolButtons.current === 0);
export const webLabelsEmojiActions = always(() => unlabeledEmojiButtons.current === 0);
export const webUsesExplicitButtonTypes = always(() => buttonsWithoutType.current === 0);
