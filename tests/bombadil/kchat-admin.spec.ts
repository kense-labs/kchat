import { always } from "@antithesishq/bombadil";
import { extract } from "@antithesishq/bombadil/browser";
export * from "@antithesishq/bombadil/browser/defaults";

const bodyText = extract((state) => (state.document.body?.innerText ?? "").slice(0, 8000));
const titleText = extract((state) => state.document.title ?? "");

// Contract: KChat Admin Console never exposes removed MetaMask or Bot/Horizon strings.
export const adminNoRemovedFeatures = always(() => {
  const t = bodyText.current;
  return !/MetaMask|机器人|Horizon/i.test(t);
});

// Contract: Page always renders a non-empty KChat title.
export const adminHasKChatTitle = always(() => /KChat/i.test(titleText.current));
