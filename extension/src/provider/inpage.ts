// EIP-1193 + EIP-6963 Inpage Provider (MAIN world)
const CHANNEL_REQ = 'KCHAT_WALLET_REQ';
const CHANNEL_RES = 'KCHAT_WALLET_RES';
const CHANNEL_EVT = 'KCHAT_WALLET_EVT';

const KCHAT_ICON_SVG =
  'data:image/svg+xml;utf8,' +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128"><rect width="128" height="128" rx="28" fill="#07C160"/><path d="M40 32h16v28l26-28h20L72 64l32 32H83L56 68v28H40V32z" fill="#fff"/></svg>',
  );

type Listener = (...args: unknown[]) => void;

interface PendingCall {
  resolve: (value: unknown) => void;
  reject: (err: Error) => void;
}

class KChatEthereumProvider {
  public readonly isKChatWallet = true;
  public readonly isMetaMask = false;
  public chainId: string | null = null;
  public selectedAddress: string | null = null;

  private listeners = new Map<string, Set<Listener>>();
  private pending = new Map<number, PendingCall>();
  private nextId = 1;

  constructor() {
    window.addEventListener('message', (event: MessageEvent) => {
      if (event.source !== window || !event.data || typeof event.data !== 'object') return;
      const msg = event.data as Record<string, unknown>;
      if (msg.channel === CHANNEL_RES && typeof msg.id === 'number') {
        const entry = this.pending.get(msg.id);
        if (!entry) return;
        this.pending.delete(msg.id);
        if (msg.error) {
          const e = msg.error as { code?: number; message?: string };
          const err = new Error(e.message || 'Provider error') as Error & { code?: number };
          err.code = e.code ?? -32603;
          entry.reject(err);
        } else {
          entry.resolve(msg.result);
        }
      } else if (msg.channel === CHANNEL_EVT && typeof msg.event === 'string') {
        if (msg.event === 'chainChanged' && typeof msg.data === 'string') {
          this.chainId = msg.data;
        } else if (msg.event === 'accountsChanged' && Array.isArray(msg.data)) {
          this.selectedAddress = (msg.data[0] as string | undefined) ?? null;
        }
        this.emit(msg.event, msg.data);
      }
    });
  }

  public isConnected(): boolean {
    return true;
  }

  public request(args: { method: string; params?: unknown[] | Record<string, unknown> }): Promise<unknown> {
    if (!args || typeof args.method !== 'string') {
      return Promise.reject(Object.assign(new Error('Invalid EIP-1193 request'), { code: -32600 }));
    }
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      window.postMessage(
        {
          channel: CHANNEL_REQ,
          id,
          method: args.method,
          params: args.params ?? [],
        },
        window.location.origin || '*',
      );
    });
  }

  public on(event: string, listener: Listener): this {
    if (!this.listeners.has(event)) this.listeners.set(event, new Set());
    this.listeners.get(event)!.add(listener);
    return this;
  }

  public removeListener(event: string, listener: Listener): this {
    this.listeners.get(event)?.delete(listener);
    return this;
  }

  public off(event: string, listener: Listener): this {
    return this.removeListener(event, listener);
  }

  private emit(event: string, data: unknown): void {
    const set = this.listeners.get(event);
    if (!set) return;
    for (const fn of Array.from(set)) {
      try {
        fn(data);
      } catch {
        // isolate dApp listener errors
      }
    }
  }
}

(function bootstrapKChatProvider() {
  const win = window as unknown as Record<string, unknown>;
  if (win.kchatWallet) return;

  const provider = new KChatEthereumProvider();
  Object.defineProperty(win, 'kchatWallet', {
    value: provider,
    writable: false,
    configurable: false,
  });

  // Coexist cleanly with MetaMask/Rabby: set window.ethereum only if absent
  if (!win.ethereum) {
    try {
      Object.defineProperty(win, 'ethereum', {
        value: provider,
        writable: true,
        configurable: true,
      });
    } catch {
      win.ethereum = provider;
    }
  }

  const info = Object.freeze({
    uuid: '9d5c8c72-6c2d-4f6a-8c3b-4c6e9f1b2048',
    name: 'KChat Wallet',
    icon: KCHAT_ICON_SVG,
    rdns: 'io.kense.kchat.wallet',
  });

  const announce = () => {
    window.dispatchEvent(
      new CustomEvent('eip6963:announceProvider', {
        detail: Object.freeze({ info, provider }),
      }),
    );
  };

  window.addEventListener('eip6963:requestProvider', announce);
  announce();
})();

export {};
