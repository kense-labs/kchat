import { KCHAT_COINS } from './networks';

export type PriceMapMicro = Record<'USDT' | 'USDC' | 'TRX' | 'ETH' | 'BTC' | 'SOL', number>;

const PRICE_TTL_MS = 60_000;
let cachedPrices: PriceMapMicro | null = null;
let cachedAt = 0;

export function defaultPricesMicro(): PriceMapMicro {
  return {
    USDT: KCHAT_COINS[0].defaultPriceMicro,
    USDC: KCHAT_COINS[1].defaultPriceMicro,
    TRX: KCHAT_COINS[2].defaultPriceMicro,
    ETH: KCHAT_COINS[3].defaultPriceMicro,
    BTC: KCHAT_COINS[4].defaultPriceMicro,
    SOL: KCHAT_COINS[5].defaultPriceMicro,
  };
}

export async function fetchUsdPricesMicro(force = false): Promise<PriceMapMicro> {
  const now = Date.now();
  if (!force && cachedPrices && now - cachedAt < PRICE_TTL_MS) {
    return cachedPrices;
  }
  const fallback = cachedPrices ?? defaultPricesMicro();
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const url =
      'https://api.coingecko.com/api/v3/simple/price?ids=tether,usd-coin,tron,ethereum,bitcoin,solana&vs_currencies=usd';
    const res = await fetch(url, { signal: controller.signal });
    clearTimeout(timer);
    if (!res.ok) return fallback;
    const data = (await res.json()) as Record<string, { usd?: number }>;
    const toMicro = (v: number | undefined, def: number): number =>
      typeof v === 'number' && Number.isFinite(v) && v > 0 ? Math.round(v * 1_000_000) : def;
    cachedPrices = {
      USDT: toMicro(data.tether?.usd, fallback.USDT),
      USDC: toMicro(data['usd-coin']?.usd, fallback.USDC),
      TRX: toMicro(data.tron?.usd, fallback.TRX),
      ETH: toMicro(data.ethereum?.usd, fallback.ETH),
      BTC: toMicro(data.bitcoin?.usd, fallback.BTC),
      SOL: toMicro(data.solana?.usd, fallback.SOL),
    };
    cachedAt = now;
    return cachedPrices;
  } catch {
    return fallback;
  }
}

export function formatUnits(raw: bigint, decimals: number, maxFraction = 4): string {
  if (raw <= 0n) return decimals <= 6 ? '0.00' : '0.0000';
  const base = 10n ** BigInt(decimals);
  const whole = raw / base;
  const frac = raw % base;
  const fracFull = frac.toString().padStart(decimals, '0');
  const shown = Math.min(maxFraction, decimals);
  let fracStr = fracFull.slice(0, shown);
  const minShown = decimals <= 6 ? 2 : 4;
  while (fracStr.length > minShown && fracStr.endsWith('0')) {
    fracStr = fracStr.slice(0, -1);
  }
  return `${whole.toString()}.${fracStr}`;
}

export function parseUnits(amountStr: string, decimals: number): bigint {
  const clean = amountStr.trim().replace(/,/g, '');
  if (!/^\d+(\.\d+)?$/.test(clean)) throw new Error('Invalid amount format');
  const [whole, frac = ''] = clean.split('.');
  if (frac.length > decimals) {
    throw new Error(`Amount exceeds ${decimals} decimal places`);
  }
  const padded = frac.padEnd(decimals, '0');
  return BigInt(whole) * 10n ** BigInt(decimals) + BigInt(padded || '0');
}

export function computeUsdCents(raw: bigint, decimals: number, usdPriceMicro: number): number {
  if (raw <= 0n || usdPriceMicro <= 0) return 0;
  // cents = raw * usdPriceMicro * 100 / (10^decimals * 1_000_000) = raw * usdPriceMicro / (10^decimals * 10_000)
  const denom = 10n ** BigInt(decimals) * 10_000n;
  const cents = (raw * BigInt(usdPriceMicro)) / denom;
  return Number(cents > BigInt(Number.MAX_SAFE_INTEGER) ? BigInt(Number.MAX_SAFE_INTEGER) : cents);
}

export function formatUsdCents(cents: number): string {
  const safe = Math.max(0, Math.floor(cents));
  const whole = Math.floor(safe / 100);
  const frac = (safe % 100).toString().padStart(2, '0');
  return `$${whole.toLocaleString('en-US')}.${frac}`;
}
