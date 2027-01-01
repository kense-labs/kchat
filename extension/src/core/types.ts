export interface NetworkConfig {
  chainId: string; // hex e.g. "0x1"
  chainIdNum: number;
  name: string;
  symbol: string;
  decimals: number;
  rpcUrls: string[];
  explorerUrl: string;
  isTestnet?: boolean;
  usdtContract?: string;
  usdcContract?: string;
}

export interface WalletAccount {
  id: string;
  name: string;
  source: 'hd' | 'privateKey' | 'kcb';
  hdIndex?: number;
  evmAddress: string; // EIP-55 checksummed 0x...
  tronAddress: string; // Base58Check T...
  btcAddress?: string; // Bech32 bc1q...
  solAddress?: string; // Base58
  createdAt: number;
}

export interface AssetBalance {
  code: 'USDT' | 'USDC' | 'TRX' | 'ETH' | 'BTC' | 'SOL';
  name: string;
  networkLabel: string;
  brandHex: string;
  glyph: string;
  decimals: number;
  balanceRaw: string; // bigint decimal string
  balanceFormatted: string;
  usdPriceMicro: number; // 1 USD = 1_000_000
  usdCents: number;
  usdFormatted: string;
}

export interface CustomToken {
  chainId: string;
  address: string;
  symbol: string;
  decimals: number;
  balanceRaw?: string;
  balanceFormatted?: string;
}

export interface ActivityRecord {
  id: string;
  hash: string;
  chainId: string;
  from: string;
  to: string;
  asset: string;
  amountFormatted: string;
  status: 'pending' | 'confirmed' | 'failed';
  createdAt: number;
  nonce?: number;
  explorerUrl?: string;
  maxFeePerGas?: string;
  maxPriorityFeePerGas?: string;
  gasLimit?: string;
  valueWei?: string;
  data?: string;
}

export type ApprovalKind =
  | 'connect'
  | 'personal_sign'
  | 'sign_typed_data'
  | 'send_tx'
  | 'switch_chain';

export interface ApprovalRequest {
  id: string;
  kind: ApprovalKind;
  origin: string;
  favicon?: string;
  title?: string;
  chainId: string;
  account: string;
  payload: Record<string, unknown>;
  createdAt: number;
}

export interface WalletSettings {
  autoLockMinutes: number;
  theme: 'light' | 'dark' | 'system';
  lang: 'zh' | 'en';
  kchatServerUrl: string;
  overrideWindowEthereum: boolean;
  tronApiKey?: string;
}

export interface PublicWalletState {
  initialized: boolean;
  unlocked: boolean;
  activeAccountId: string | null;
  accounts: WalletAccount[];
  activeChainId: string;
  networks: NetworkConfig[];
  connectedOrigins: Record<string, string[]>; // origin -> evmAddresses[]
  balances: AssetBalance[];
  customTokens: CustomToken[];
  totalUsdCents: number;
  totalUsdFormatted: string;
  balancesUpdatedAt: number;
  activities: ActivityRecord[];
  settings: WalletSettings;
  pendingApprovalCount: number;
}

export const DEFAULT_SETTINGS: WalletSettings = {
  autoLockMinutes: 15,
  theme: 'light',
  lang: 'zh',
  kchatServerUrl: 'https://212.74.39.37',
  overrideWindowEthereum: true,
};
