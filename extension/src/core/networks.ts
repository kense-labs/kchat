import type { NetworkConfig } from './types';

export const MULTICALL3_ADDRESS = '0xcA11bde05977b3631167028862bE2a173976CA11';
export const TRON_USDT_CONTRACT = 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t';

export const DEFAULT_NETWORKS: NetworkConfig[] = [
  {
    chainId: '0x1',
    chainIdNum: 1,
    name: 'Ethereum Mainnet',
    symbol: 'ETH',
    decimals: 18,
    rpcUrls: ['https://ethereum-rpc.publicnode.com', 'https://rpc.ankr.com/eth', 'https://eth.llamarpc.com'],
    explorerUrl: 'https://etherscan.io',
    usdtContract: '0xdAC17F958D2ee523a2206206994597C13D831ec7',
    usdcContract: '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
  },
  {
    chainId: '0x2105',
    chainIdNum: 8453,
    name: 'Base',
    symbol: 'ETH',
    decimals: 18,
    rpcUrls: ['https://mainnet.base.org', 'https://base-rpc.publicnode.com'],
    explorerUrl: 'https://basescan.org',
    usdcContract: '0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913',
  },
  {
    chainId: '0xa4b1',
    chainIdNum: 42161,
    name: 'Arbitrum One',
    symbol: 'ETH',
    decimals: 18,
    rpcUrls: ['https://arb1.arbitrum.io/rpc', 'https://arbitrum-one-rpc.publicnode.com'],
    explorerUrl: 'https://arbiscan.io',
    usdtContract: '0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9',
    usdcContract: '0xaf88d065e77c8cC2239327C5EDb3A432268e5831',
  },
  {
    chainId: '0x89',
    chainIdNum: 137,
    name: 'Polygon',
    symbol: 'POL',
    decimals: 18,
    rpcUrls: ['https://polygon-bor-rpc.publicnode.com', 'https://polygon-rpc.com'],
    explorerUrl: 'https://polygonscan.com',
    usdtContract: '0xc2132D05D31c914a87C6611C10748AEb04B58e8F',
    usdcContract: '0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359',
  },
  {
    chainId: '0xaa36a7',
    chainIdNum: 11155111,
    name: 'Sepolia Testnet',
    symbol: 'ETH',
    decimals: 18,
    rpcUrls: ['https://ethereum-sepolia-rpc.publicnode.com', 'https://rpc.sepolia.org'],
    explorerUrl: 'https://sepolia.etherscan.io',
    isTestnet: true,
  },
];

export interface CoinMeta {
  code: 'USDT' | 'USDC' | 'TRX' | 'ETH' | 'BTC' | 'SOL';
  name: string;
  networkLabel: string;
  brandHex: string;
  glyph: string;
  decimals: number;
  defaultPriceMicro: number; // fallback USD * 1_000_000
}

export const KCHAT_COINS: CoinMeta[] = [
  {
    code: 'USDT',
    name: 'Tether USD',
    networkLabel: 'TRC-20 / ERC-20',
    brandHex: '#26A17B',
    glyph: '₮',
    decimals: 6,
    defaultPriceMicro: 1_000_000,
  },
  {
    code: 'USDC',
    name: 'USD Coin',
    networkLabel: 'ERC-20 / Base',
    brandHex: '#2775CA',
    glyph: '$',
    decimals: 6,
    defaultPriceMicro: 1_000_000,
  },
  {
    code: 'TRX',
    name: 'TRON',
    networkLabel: 'TRON',
    brandHex: '#EF0027',
    glyph: '◈',
    decimals: 6,
    defaultPriceMicro: 250_000,
  },
  {
    code: 'ETH',
    name: 'Ethereum',
    networkLabel: 'Ethereum',
    brandHex: '#627EEA',
    glyph: '◆',
    decimals: 18,
    defaultPriceMicro: 3_000_000_000,
  },
  {
    code: 'BTC',
    name: 'Bitcoin',
    networkLabel: 'Bitcoin',
    brandHex: '#F7931A',
    glyph: '₿',
    decimals: 8,
    defaultPriceMicro: 90_000_000_000,
  },
  {
    code: 'SOL',
    name: 'Solana',
    networkLabel: 'Solana',
    brandHex: '#9945FF',
    glyph: '◎',
    decimals: 9,
    defaultPriceMicro: 180_000_000,
  },
];

export function findNetwork(networks: NetworkConfig[], chainId: string): NetworkConfig {
  const lower = chainId.toLowerCase();
  return networks.find((n) => n.chainId.toLowerCase() === lower) ?? networks[0] ?? DEFAULT_NETWORKS[0];
}
