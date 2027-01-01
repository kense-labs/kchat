// Content Script (ISOLATED world): injects inpage.js and relays EIP-1193 messages to MV3 SW.
const CHANNEL_REQ = 'KCHAT_WALLET_REQ';
const CHANNEL_RES = 'KCHAT_WALLET_RES';
const CHANNEL_EVT = 'KCHAT_WALLET_EVT';

function injectInpageScript(): void {
  try {
    const parent = document.head || document.documentElement;
    if (!parent) return;
    const script = document.createElement('script');
    script.src = chrome.runtime.getURL('inpage.js');
    script.async = false;
    script.onload = () => script.remove();
    parent.insertBefore(script, parent.firstChild);
  } catch {
    // Restricted pages (e.g., chrome://) cannot be injected
  }
}

let port: chrome.runtime.Port | null = null;

function ensurePort(): chrome.runtime.Port {
  if (port) return port;
  const p = chrome.runtime.connect({ name: 'kchat-dapp-bridge' });
  p.onMessage.addListener((msg: Record<string, unknown>) => {
    if (msg.channel === CHANNEL_RES || msg.channel === CHANNEL_EVT) {
      window.postMessage(msg, window.location.origin || '*');
    }
  });
  p.onDisconnect.addListener(() => {
    port = null;
  });
  port = p;
  return p;
}

window.addEventListener('message', (event: MessageEvent) => {
  if (event.source !== window || !event.data || typeof event.data !== 'object') return;
  const msg = event.data as Record<string, unknown>;
  if (msg.channel !== CHANNEL_REQ || typeof msg.id !== 'number' || typeof msg.method !== 'string') return;
  try {
    ensurePort().postMessage({
      channel: CHANNEL_REQ,
      id: msg.id,
      method: msg.method,
      params: msg.params ?? [],
      pageTitle: document.title || window.location.hostname,
      favicon: (document.querySelector('link[rel~="icon"]') as HTMLLinkElement | null)?.href || '',
    });
  } catch {
    window.postMessage(
      {
        channel: CHANNEL_RES,
        id: msg.id,
        error: { code: -32603, message: 'KChat Wallet background disconnected' },
      },
      window.location.origin || '*',
    );
  }
});

injectInpageScript();

export {};
