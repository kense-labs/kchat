export interface DecodedCalldata {
  kind: 'native' | 'erc20_transfer' | 'erc20_approve' | 'erc20_transferFrom' | 'contract_call';
  label: string;
  targetAddress?: string;
  amountRaw?: string;
  isUnlimitedApproval?: boolean;
  selector?: string;
}

const UNLIMITED_THRESHOLD = (1n << 255n);

function extractAddress(word64: string): string {
  return '0x' + word64.slice(24, 64);
}

export function decodeCalldata(dataHex?: string): DecodedCalldata {
  const clean = (dataHex || '').trim().replace(/^0x/i, '').toLowerCase();
  if (!clean) {
    return { kind: 'native', label: '原生代币转账' };
  }
  const selector = '0x' + clean.slice(0, 8);

  if (selector === '0xa9059cbb' && clean.length >= 8 + 128) {
    const to = extractAddress(clean.slice(8, 72));
    const amount = BigInt('0x' + clean.slice(72, 136));
    return {
      kind: 'erc20_transfer',
      label: 'ERC-20 代币转账 (transfer)',
      targetAddress: to,
      amountRaw: amount.toString(),
      selector,
    };
  }

  if (selector === '0x095ea7b3' && clean.length >= 8 + 128) {
    const spender = extractAddress(clean.slice(8, 72));
    const amount = BigInt('0x' + clean.slice(72, 136));
    const isUnlimited = amount >= UNLIMITED_THRESHOLD;
    return {
      kind: 'erc20_approve',
      label: isUnlimited ? '高危：ERC-20 无限额度授权 (approve)' : 'ERC-20 代币授权 (approve)',
      targetAddress: spender,
      amountRaw: isUnlimited ? 'UNLIMITED' : amount.toString(),
      isUnlimitedApproval: isUnlimited,
      selector,
    };
  }

  if (selector === '0x23b872dd' && clean.length >= 8 + 192) {
    const to = extractAddress(clean.slice(72, 136));
    const amount = BigInt('0x' + clean.slice(136, 200));
    return {
      kind: 'erc20_transferFrom',
      label: 'ERC-20 授权划转 (transferFrom)',
      targetAddress: to,
      amountRaw: amount.toString(),
      selector,
    };
  }

  return {
    kind: 'contract_call',
    label: `智能合约交互 (${selector})`,
    selector,
  };
}
