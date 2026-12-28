import { always } from "@antithesishq/bombadil";
import { extract } from "@antithesishq/bombadil/browser";
export * from "@antithesishq/bombadil/browser/defaults";

const bodyText = extract((state) => (state.document.body?.innerText ?? "").slice(0, 8000));

// Contract: KChat Wallet Console never references MetaMask or Horizon.
export const walletNoMetaMask = always(() => {
  const t = bodyText.current;
  return !/MetaMask|Horizon/i.test(t);
});

// Contract: KChat Wallet Console always keeps non-empty visible content.
export const walletRendersContent = always(() => bodyText.current.trim().length > 0);
