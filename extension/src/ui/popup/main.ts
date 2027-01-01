import type { PublicWalletState, WalletAccount } from '../../core/types';
import { renderQrSvg } from '../qr';

type Tab = 'assets' | 'activity' | 'settings';
type SubView = 'main' | 'send' | 'receive';
type OnboardMode = 'create' | 'import_phrase' | 'import_key' | 'import_kcb';
type ReceiveChain = 'evm' | 'tron' | 'btc' | 'sol';

let state: PublicWalletState | null = null;
let tab: Tab = 'assets';
let subView: SubView = 'main';
let onboardMode: OnboardMode = 'create';
let receiveChain: ReceiveChain = 'evm';
let selectedSendAsset = 'ETH';
let draftMnemonic = '';
let loading = false;
let refreshing = false;
let errorMsg = '';
let infoMsg = '';
let toastMsg = '';
let toastTimer: number | null = null;
let revealedMnemonic = '';

const root = document.getElementById('root')!;

const tr = (zh: string, en: string) => (state?.settings.lang === 'en' ? en : zh);

async function rpc<T = unknown>(type: string, payload?: Record<string, unknown>): Promise<T> {
  const res = (await chrome.runtime.sendMessage({ type, payload })) as { ok: boolean; data?: T; error?: string };
  if (!res?.ok) throw new Error(res?.error || 'Request failed');
  return res.data as T;
}

function showToast(msg: string): void {
  toastMsg = msg;
  if (toastTimer) clearTimeout(toastTimer);
  render();
  toastTimer = window.setTimeout(() => {
    toastMsg = '';
    render();
  }, 1800);
}

function shortAddr(addr: string): string {
  if (!addr || addr.length < 12) return addr;
  return `${addr.slice(0, 6)}...${addr.slice(-4)}`;
}

function activeAccount(): WalletAccount | null {
  if (!state?.accounts.length) return null;
  return state.accounts.find((a) => a.id === state!.activeAccountId) ?? state.accounts[0];
}

function applyTheme(): void {
  const theme = state?.settings.theme ?? 'light';
  const dark = theme === 'dark' || (theme === 'system' && window.matchMedia('(prefers-color-scheme: dark)').matches);
  document.documentElement.setAttribute('data-theme', dark ? 'dark' : 'light');
}

function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
}

const REFRESH_SVG =
  '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><polyline points="21 3 21 9 15 9"/></svg>';
const LOCK_SVG =
  '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>';

function renderOnboarding(): string {
  const words = draftMnemonic ? draftMnemonic.split(' ') : [];
  return `
    <div class="topbar">
      <div class="brand"><span class="brand-dot">K</span>KChat Wallet</div>
      <span class="badge">MV3 Self-Custody</span>
    </div>
    <div class="content">
      <div class="card">
        <div class="seg-tabs">
          <button class="seg-tab ${onboardMode === 'create' ? 'active' : ''}" data-mode="create">${tr('创建钱包', 'Create')}</button>
          <button class="seg-tab ${onboardMode === 'import_phrase' ? 'active' : ''}" data-mode="import_phrase">${tr('助记词', 'Phrase')}</button>
          <button class="seg-tab ${onboardMode === 'import_key' ? 'active' : ''}" data-mode="import_key">${tr('私钥', 'Key')}</button>
          <button class="seg-tab ${onboardMode === 'import_kcb' ? 'active' : ''}" data-mode="import_kcb">.kcb</button>
        </div>

        ${errorMsg ? `<div class="error-box" style="margin-bottom:10px">${esc(errorMsg)}</div>` : ''}

        ${
          onboardMode === 'create'
            ? `
          <div class="muted" style="margin-bottom:6px">${tr('请离线抄写以下 12 词助记词，丢失后无法找回：', 'Write down this 12-word recovery phrase offline:')}</div>
          <div class="mnemonic-grid">
            ${words.map((w, i) => `<div class="mnemonic-word"><span>${i + 1}</span>${esc(w)}</div>`).join('')}
          </div>
          <div class="field">
            <label>${tr('设置本地加密密码（至少 8 位）', 'Wallet password (8+ chars)')}</label>
            <input id="pw1" class="input" type="password" placeholder="${tr('输入钱包密码', 'Enter password')}" />
          </div>
          <div class="field">
            <label>${tr('确认密码', 'Confirm password')}</label>
            <input id="pw2" class="input" type="password" placeholder="${tr('再次输入钱包密码', 'Confirm password')}" />
          </div>
          <button id="btn-create" class="btn btn-primary btn-full" ${loading ? 'disabled' : ''}>
            ${loading ? tr('正在加密创建...', 'Encrypting...') : tr('创建 KChat 钱包', 'Create KChat Wallet')}
          </button>`
            : ''
        }

        ${
          onboardMode === 'import_phrase'
            ? `
          <div class="field">
            <label>${tr('输入 12 或 24 词 BIP-39 助记词', 'Enter 12 or 24 word BIP-39 phrase')}</label>
            <textarea id="in-phrase" class="textarea" placeholder="word1 word2 ..."></textarea>
          </div>
          <div class="field">
            <label>${tr('设置钱包密码（至少 8 位）', 'Wallet password (8+ chars)')}</label>
            <input id="pw1" class="input" type="password" placeholder="${tr('输入钱包密码', 'Enter password')}" />
          </div>
          <button id="btn-import-phrase" class="btn btn-primary btn-full" ${loading ? 'disabled' : ''}>
            ${loading ? tr('导入中...', 'Importing...') : tr('导入助记词', 'Import Phrase')}
          </button>`
            : ''
        }

        ${
          onboardMode === 'import_key'
            ? `
          <div class="field">
            <label>${tr('输入 64 位十六进制私钥', 'Enter 64-char hex private key')}</label>
            <textarea id="in-key" class="textarea" placeholder="0x..."></textarea>
          </div>
          <div class="field">
            <label>${tr('设置钱包密码（至少 8 位）', 'Wallet password (8+ chars)')}</label>
            <input id="pw1" class="input" type="password" placeholder="${tr('输入钱包密码', 'Enter password')}" />
          </div>
          <button id="btn-import-key" class="btn btn-primary btn-full" ${loading ? 'disabled' : ''}>
            ${loading ? tr('导入中...', 'Importing...') : tr('导入私钥', 'Import Private Key')}
          </button>`
            : ''
        }

        ${
          onboardMode === 'import_kcb'
            ? `
          <div class="muted" style="margin-bottom:10px">${tr('支持直接导入 KChat 桌面端 / Android 导出的 148 字节 .kcb 加密备份，共享同一身份与资产地址。', 'Import 148-byte .kcb backup from KChat Desktop / Android.')}</div>
          <div class="field">
            <label>${tr('选择 .kcb 备份文件', 'Select .kcb backup file')}</label>
            <input id="in-kcb-file" class="input" type="file" accept=".kcb,application/octet-stream" />
          </div>
          <div class="field">
            <label>${tr('.kcb 备份密码', '.kcb backup password')}</label>
            <input id="in-kcb-pw" class="input" type="password" placeholder="${tr('输入 KChat 备份密码', 'Backup password')}" />
          </div>
          <div class="field">
            <label>${tr('插件本地密码（留空则同备份密码，至少 8 位）', 'Extension password (optional, 8+ chars)')}</label>
            <input id="pw1" class="input" type="password" placeholder="${tr('可选，至少 8 位', 'Optional, 8+ chars')}" />
          </div>
          <button id="btn-import-kcb" class="btn btn-primary btn-full" ${loading ? 'disabled' : ''}>
            ${loading ? tr('解密导入中...', 'Decrypting...') : tr('导入 KChat .kcb 备份', 'Import KChat .kcb Backup')}
          </button>`
            : ''
        }
      </div>
    </div>`;
}

function renderUnlock(): string {
  const acct = activeAccount();
  return `
    <div class="topbar">
      <div class="brand"><span class="brand-dot">K</span>KChat Wallet</div>
      <span class="muted">${tr('已锁定', 'Locked')}</span>
    </div>
    <div class="content" style="justify-content:center">
      <div class="card" style="text-align:center">
        <div class="brand-dot" style="width:48px;height:48px;font-size:22px;border-radius:14px;margin:0 auto 12px">K</div>
        <div style="font-size:16px;font-weight:700;margin-bottom:4px">${tr('欢迎回到 KChat Wallet', 'Welcome back')}</div>
        ${acct ? `<div class="muted" style="margin-bottom:14px">${esc(acct.name)} · ${shortAddr(acct.evmAddress)}</div>` : ''}
        ${errorMsg ? `<div class="error-box" style="margin-bottom:10px;text-align:left">${esc(errorMsg)}</div>` : ''}
        <div class="field" style="text-align:left">
          <input id="unlock-pw" class="input" type="password" placeholder="${tr('输入钱包密码解锁', 'Enter password to unlock')}" autofocus />
        </div>
        <button id="btn-unlock" class="btn btn-primary btn-full" ${loading ? 'disabled' : ''}>
          ${loading ? tr('验证中...', 'Unlocking...') : tr('解锁钱包', 'Unlock')}
        </button>
      </div>
    </div>`;
}

function renderAssetsMain(): string {
  const st = state!;
  const acct = activeAccount()!;
  return `
    <div class="card hero-card">
      <div class="acct-row">
        <select id="sel-account" class="pill-select">
          ${st.accounts.map((a) => `<option value="${esc(a.id)}" ${a.id === acct.id ? 'selected' : ''}>${esc(a.name)}</option>`).join('')}
        </select>
        <button id="btn-copy-evm" class="addr-chip" title="${tr('复制 EVM 地址', 'Copy EVM address')}">${shortAddr(acct.evmAddress)} · ${tr('复制', 'Copy')}</button>
      </div>
      <div class="total-usd">${esc(st.totalUsdFormatted)}</div>
      <div class="action-row">
        <button id="btn-go-send" class="btn btn-gold">${tr('转账', 'Send')}</button>
        <button id="btn-go-receive" class="btn btn-primary">${tr('收款', 'Receive')}</button>
        <button id="btn-add-acct" class="btn btn-secondary">+ ${tr('账户', 'Acct')}</button>
      </div>
    </div>

    <div class="section-header">
      <span>${tr('多链资产', 'Assets')} (${st.balances.length + st.customTokens.length})</span>
      <button id="btn-refresh" class="icon-btn ${refreshing ? 'spinning' : ''}" title="${tr('刷新余额与行情', 'Refresh balances & prices')}">
        ${REFRESH_SVG}
      </button>
    </div>

    <div class="coin-list">
      ${st.balances
        .map(
          (b) => `
        <div class="coin-row">
          <div class="coin-left">
            <div class="coin-badge" style="background:${esc(b.brandHex)}">${esc(b.glyph)}</div>
            <div>
              <div class="coin-name">${esc(b.code)}</div>
              <div class="coin-net">${esc(b.networkLabel)}</div>
            </div>
          </div>
          <div class="coin-right">
            <div class="coin-bal">${esc(b.balanceFormatted)}</div>
            <div class="coin-usd">${esc(b.usdFormatted)}</div>
          </div>
        </div>`,
        )
        .join('')}
      ${st.customTokens
        .map(
          (t) => `
        <div class="coin-row">
          <div class="coin-left">
            <div class="coin-badge" style="background:#4b5563">${esc(t.symbol.slice(0, 1))}</div>
            <div>
              <div class="coin-name">${esc(t.symbol)}</div>
              <div class="coin-net">ERC-20 · ${shortAddr(t.address)}</div>
            </div>
          </div>
          <div class="coin-right">
            <div class="coin-bal">${esc(t.balanceFormatted ?? '0.0000')}</div>
            <button class="btn btn-secondary" style="padding:2px 6px;font-size:10px;margin-top:2px" data-rm-token="${esc(t.address)}">${tr('移除', 'Remove')}</button>
          </div>
        </div>`,
        )
        .join('')}
    </div>`;
}

function renderSendView(): string {
  const st = state!;
  const isTron = selectedSendAsset === 'TRX' || selectedSendAsset === 'USDT_TRC20';
  return `
    <div class="card">
      <div class="row-between" style="margin-bottom:12px">
        <div style="font-weight:700;font-size:15px">${tr('发起转账', 'Send Asset')}</div>
        <button id="btn-back" class="btn btn-secondary" style="padding:4px 10px;font-size:12px">${tr('返回', 'Back')}</button>
      </div>
      ${errorMsg ? `<div class="error-box" style="margin-bottom:10px">${esc(errorMsg)}</div>` : ''}
      ${infoMsg ? `<div class="info-box" style="margin-bottom:10px">${esc(infoMsg)}</div>` : ''}
      <div class="field">
        <label>${tr('币种与网络', 'Asset & Network')}</label>
        <select id="send-asset" class="select">
          <option value="ETH" ${selectedSendAsset === 'ETH' ? 'selected' : ''}>ETH (EVM Native)</option>
          <option value="USDT" ${selectedSendAsset === 'USDT' ? 'selected' : ''}>USDT (ERC-20)</option>
          <option value="USDC" ${selectedSendAsset === 'USDC' ? 'selected' : ''}>USDC (ERC-20)</option>
          <option value="USDT_TRC20" ${selectedSendAsset === 'USDT_TRC20' ? 'selected' : ''}>USDT (TRC-20 / TRON)</option>
          <option value="TRX" ${selectedSendAsset === 'TRX' ? 'selected' : ''}>TRX (TRON Native)</option>
          ${st.customTokens
            .map(
              (t) =>
                `<option value="${esc(t.address)}" ${selectedSendAsset === t.address ? 'selected' : ''}>${esc(t.symbol)} (Custom ERC-20)</option>`,
            )
            .join('')}
        </select>
      </div>
      <div class="field">
        <label>${isTron ? tr('收款地址 (T...)', 'Recipient (T...)') : tr('收款地址 (0x...)', 'Recipient (0x...)')}</label>
        <input id="send-to" class="input" placeholder="${isTron ? 'T...' : '0x...'}" />
      </div>
      <div class="field">
        <label>${tr('金额', 'Amount')}</label>
        <input id="send-amt" class="input" type="text" inputmode="decimal" placeholder="0.01" />
      </div>
      ${
        !isTron
          ? `<div class="field">
        <label>${tr('Gas 优先级', 'Gas Priority')}</label>
        <select id="send-gas" class="select">
          <option value="slow">${tr('经济 (Slow)', 'Slow')}</option>
          <option value="normal" selected>${tr('标准 (Normal)', 'Normal')}</option>
          <option value="fast">${tr('极速 (Fast)', 'Fast')}</option>
        </select>
      </div>`
          : `<div class="muted" style="margin-bottom:10px">${tr('TRON 链交易由本地 secp256k1 签名并直连 TronGrid 广播。', 'Signed locally with secp256k1 and broadcast via TronGrid.')}</div>`
      }
      <button id="btn-send-submit" class="btn btn-gold btn-full" ${loading ? 'disabled' : ''}>
        ${loading ? tr('签名并广播中...', 'Broadcasting...') : tr('确认签名并发送', 'Sign & Send')}
      </button>
    </div>`;
}

function renderReceiveView(): string {
  const acct = activeAccount()!;
  const chainMap: Record<ReceiveChain, { label: string; addr: string }> = {
    evm: { label: 'EVM (ETH / USDT / USDC / Base / Arbitrum)', addr: acct.evmAddress },
    tron: { label: 'TRON (TRX / USDT TRC-20)', addr: acct.tronAddress },
    btc: { label: 'Bitcoin (Bech32)', addr: acct.btcAddress || '' },
    sol: { label: 'Solana', addr: acct.solAddress || '' },
  };
  const current = chainMap[receiveChain].addr ? chainMap[receiveChain] : chainMap.evm;
  const qrSvg = current.addr ? renderQrSvg(current.addr, 156) : '';

  return `
    <div class="card">
      <div class="row-between" style="margin-bottom:10px">
        <div style="font-weight:700;font-size:15px">${tr('收款二维码', 'Receive')}</div>
        <button id="btn-back" class="btn btn-secondary" style="padding:4px 10px;font-size:12px">${tr('返回', 'Back')}</button>
      </div>
      <div class="seg-tabs">
        <button class="seg-tab ${receiveChain === 'evm' ? 'active' : ''}" data-rchain="evm">EVM</button>
        <button class="seg-tab ${receiveChain === 'tron' ? 'active' : ''}" data-rchain="tron">TRON</button>
        ${acct.btcAddress ? `<button class="seg-tab ${receiveChain === 'btc' ? 'active' : ''}" data-rchain="btc">BTC</button>` : ''}
        ${acct.solAddress ? `<button class="seg-tab ${receiveChain === 'sol' ? 'active' : ''}" data-rchain="sol">SOL</button>` : ''}
      </div>
      <div class="qr-wrap">
        <div style="padding:8px;background:#fff;border-radius:12px;border:1px solid var(--border)">${qrSvg}</div>
        <div class="muted" style="text-align:center">${esc(current.label)}</div>
        <div class="mono-box" style="width:100%;text-align:center">${esc(current.addr)}</div>
        <button class="btn btn-primary btn-full" data-copy="${esc(current.addr)}">${tr('复制收款地址', 'Copy Address')}</button>
      </div>
    </div>`;
}

function renderActivityTab(): string {
  const acts = state!.activities;
  if (!acts.length) {
    return `<div class="card" style="text-align:center;padding:32px 14px"><div class="muted">${tr('暂无链上交易记录', 'No transactions yet')}</div></div>`;
  }
  return `
    <div class="coin-list">
      ${acts
        .map(
          (a) => `
        <div class="coin-row" style="flex-direction:column;align-items:stretch;gap:6px">
          <div class="row-between">
            <div>
              <div class="coin-name">${tr('发送', 'Send')} ${esc(a.amountFormatted)} ${esc(a.asset)}</div>
              <div class="coin-net">To ${shortAddr(a.to)} · ${new Date(a.createdAt).toLocaleString()}</div>
            </div>
            <div class="coin-right">
              <span class="badge">${esc(a.status)}</span>
              <div class="coin-net" style="margin-top:3px">
                ${
                  a.explorerUrl
                    ? `<a href="${esc(a.explorerUrl)}" target="_blank" rel="noreferrer" style="color:var(--accent);text-decoration:none">${shortAddr(a.hash)} ↗</a>`
                    : shortAddr(a.hash)
                }
              </div>
            </div>
          </div>
          ${
            a.status === 'pending' && a.chainId.startsWith('0x')
              ? `<div class="gap-8">
                  <button class="btn btn-secondary" style="flex:1;padding:5px;font-size:11px" data-speedup="${esc(a.id)}">${tr('加速 (+25% Gas)', 'Speed Up')}</button>
                  <button class="btn btn-danger" style="flex:1;padding:5px;font-size:11px" data-cancel-tx="${esc(a.id)}">${tr('取消交易', 'Cancel')}</button>
                </div>`
              : ''
          }
        </div>`,
        )
        .join('')}
    </div>`;
}

function renderSettingsTab(): string {
  const st = state!;
  const acct = activeAccount()!;
  const origins = Object.keys(st.connectedOrigins);
  return `
    <div class="card">
      <div style="font-weight:700;margin-bottom:10px">${tr('外观、语言与安全', 'Appearance & Security')}</div>
      <div class="field">
        <label>${tr('主题模式', 'Theme')}</label>
        <select id="set-theme" class="select">
          <option value="light" ${st.settings.theme === 'light' ? 'selected' : ''}>浅色 (WeChat Light)</option>
          <option value="dark" ${st.settings.theme === 'dark' ? 'selected' : ''}>深色 (Dark)</option>
          <option value="system" ${st.settings.theme === 'system' ? 'selected' : ''}>跟随系统</option>
        </select>
      </div>
      <div class="field">
        <label>${tr('界面语言', 'Language')}</label>
        <select id="set-lang" class="select">
          <option value="zh" ${st.settings.lang === 'zh' ? 'selected' : ''}>简体中文</option>
          <option value="en" ${st.settings.lang === 'en' ? 'selected' : ''}>English</option>
        </select>
      </div>
      <div class="field">
        <label>${tr('自动锁定时间（分钟）', 'Auto-lock (minutes)')}</label>
        <input id="set-autolock" class="input" type="number" min="1" max="1440" value="${st.settings.autoLockMinutes}" />
      </div>
      <div class="field">
        <label>${tr('当前账户名称', 'Active Account Name')}</label>
        <div class="gap-8">
          <input id="rename-acct" class="input" value="${esc(acct.name)}" />
          <button id="btn-rename-acct" class="btn btn-secondary">${tr('保存', 'Save')}</button>
        </div>
      </div>
      <div class="field">
        <label>TRON Grid API Key (${tr('可选，防公共节点限流', 'optional')})</label>
        <input id="set-tron-key" class="input" type="password" value="${esc(st.settings.tronApiKey || '')}" placeholder="TRON-PRO-API-KEY" />
      </div>
    </div>

    <div class="card">
      <div style="font-weight:700;margin-bottom:8px">${tr('导入自定义 ERC-20 代币', 'Import Custom ERC-20 Token')}</div>
      <div class="field">
        <input id="in-token-addr" class="input" placeholder="0x... (${tr('当前链合约地址', 'Contract address')})" />
      </div>
      <button id="btn-add-token" class="btn btn-secondary btn-full">${tr('读取合约并添加', 'Add Token')}</button>
    </div>

    <div class="card">
      <div style="font-weight:700;margin-bottom:8px">${tr('添加自定义 EVM 网络', 'Add Custom EVM Network')}</div>
      <div class="field"><input id="net-name" class="input" placeholder="${tr('网络名称，如 BNB Smart Chain', 'Network name')}" /></div>
      <div class="field"><input id="net-rpc" class="input" placeholder="https://..." /></div>
      <div class="field"><input id="net-sym" class="input" placeholder="${tr('代币符号，如 BNB', 'Symbol (e.g. BNB)')}" /></div>
      <button id="btn-add-net" class="btn btn-secondary btn-full">${tr('校验并添加网络', 'Verify & Add Network')}</button>
    </div>

    <div class="card">
      <div style="font-weight:700;margin-bottom:8px">${tr('KChat 备份互通 (.kcb)', 'KChat .kcb Backup Interop')}</div>
      <div class="field">
        <input id="export-kcb-pw" class="input" type="password" placeholder="${tr('设置导出备份密码（至少 6 位）', 'Backup password (6+ chars)')}" />
      </div>
      <button id="btn-export-kcb" class="btn btn-primary btn-full">${tr('导出 .kcb 备份文件', 'Export .kcb File')}</button>
    </div>

    <div class="card">
      <div style="font-weight:700;margin-bottom:8px">${tr('导出助记词', 'Reveal Recovery Phrase')}</div>
      <div class="field">
        <input id="reveal-pw" class="input" type="password" placeholder="${tr('输入钱包密码验证', 'Wallet password')}" />
      </div>
      <button id="btn-reveal" class="btn btn-secondary btn-full">${tr('查看助记词', 'Reveal Phrase')}</button>
      ${revealedMnemonic ? `<div class="mono-box" style="margin-top:8px">${esc(revealedMnemonic)}</div>` : ''}
    </div>

    <div class="card">
      <div style="font-weight:700;margin-bottom:8px">${tr('已连接站点', 'Connected Sites')} (${origins.length})</div>
      ${
        origins.length === 0
          ? `<div class="muted">${tr('暂无已授权 dApp', 'No connected dApps')}</div>`
          : origins
              .map(
                (o) => `
          <div class="row-between" style="padding:6px 0;border-bottom:1px solid var(--border)">
            <span style="font-size:12px;overflow:hidden;text-overflow:ellipsis">${esc(o)}</span>
            <button class="btn btn-danger" style="padding:4px 8px;font-size:11px" data-disconnect="${esc(o)}">${tr('断开', 'Revoke')}</button>
          </div>`,
              )
              .join('')
      }
    </div>

    <div class="card">
      <button id="btn-reset-wallet" class="btn btn-danger btn-full">${tr('清除本地金库并重置钱包', 'Reset Wallet (Erase Local Vault)')}</button>
    </div>`;
}

function render(): void {
  applyTheme();
  if (!state) {
    root.innerHTML = '<div class="content" style="justify-content:center;align-items:center"><div class="muted">加载中...</div></div>';
    return;
  }

  let html = '';
  if (!state.initialized) {
    html = renderOnboarding();
  } else if (!state.unlocked) {
    html = renderUnlock();
  } else {
    html = `
      <div class="topbar">
        <div class="brand"><span class="brand-dot">K</span>KChat</div>
        <select id="sel-network" class="pill-select">
          ${state.networks.map((n) => `<option value="${esc(n.chainId)}" ${n.chainId === state!.activeChainId ? 'selected' : ''}>${esc(n.name)}</option>`).join('')}
        </select>
        <button id="btn-lock" class="icon-btn" title="${tr('锁定钱包', 'Lock')}">${LOCK_SVG}</button>
      </div>
      <div class="content">
        ${
          tab === 'assets'
            ? subView === 'send'
              ? renderSendView()
              : subView === 'receive'
                ? renderReceiveView()
                : renderAssetsMain()
            : tab === 'activity'
              ? renderActivityTab()
              : renderSettingsTab()
        }
      </div>
      <div class="tabs">
        <button class="tab-btn ${tab === 'assets' ? 'active' : ''}" data-tab="assets">${tr('资产', 'Assets')}</button>
        <button class="tab-btn ${tab === 'activity' ? 'active' : ''}" data-tab="activity">${tr('记录', 'Activity')}</button>
        <button class="tab-btn ${tab === 'settings' ? 'active' : ''}" data-tab="settings">${tr('设置', 'Settings')}</button>
      </div>`;
  }

  if (toastMsg) {
    html += `<div class="toast">${esc(toastMsg)}</div>`;
  }
  root.innerHTML = html;
  bindEvents();
}

function bindEvents(): void {
  root.querySelectorAll<HTMLButtonElement>('[data-mode]').forEach((btn) => {
    btn.onclick = () => {
      onboardMode = btn.dataset.mode as OnboardMode;
      errorMsg = '';
      render();
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-rchain]').forEach((btn) => {
    btn.onclick = () => {
      receiveChain = btn.dataset.rchain as ReceiveChain;
      render();
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-tab]').forEach((btn) => {
    btn.onclick = () => {
      tab = btn.dataset.tab as Tab;
      subView = 'main';
      errorMsg = '';
      infoMsg = '';
      revealedMnemonic = '';
      render();
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-copy]').forEach((btn) => {
    btn.onclick = async () => {
      await navigator.clipboard.writeText(btn.dataset.copy || '');
      showToast(tr('已复制地址', 'Address copied'));
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-disconnect]').forEach((btn) => {
    btn.onclick = async () => {
      state = await rpc<PublicWalletState>('wallet_disconnectOrigin', { origin: btn.dataset.disconnect });
      showToast(tr('已断开连接', 'Disconnected'));
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-rm-token]').forEach((btn) => {
    btn.onclick = async () => {
      state = await rpc<PublicWalletState>('wallet_removeCustomToken', { address: btn.dataset.rmToken });
      showToast(tr('已移除代币', 'Token removed'));
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-speedup]').forEach((btn) => {
    btn.onclick = async () => {
      try {
        const res = await rpc<{ hash: string; state: PublicWalletState }>('wallet_speedUpTx', { id: btn.dataset.speedup });
        state = res.state;
        showToast(tr('已提交加速交易', 'Speed-up submitted'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  });

  root.querySelectorAll<HTMLButtonElement>('[data-cancel-tx]').forEach((btn) => {
    btn.onclick = async () => {
      try {
        const res = await rpc<{ hash: string; state: PublicWalletState }>('wallet_cancelTx', { id: btn.dataset.cancelTx });
        state = res.state;
        showToast(tr('已提交取消交易', 'Cancel tx submitted'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  });

  const btnCreate = document.getElementById('btn-create');
  if (btnCreate) {
    btnCreate.onclick = async () => {
      const pw1 = (document.getElementById('pw1') as HTMLInputElement).value;
      const pw2 = (document.getElementById('pw2') as HTMLInputElement).value;
      if (pw1 !== pw2) {
        errorMsg = tr('两次输入的密码不一致', 'Passwords do not match');
        render();
        return;
      }
      loading = true;
      errorMsg = '';
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_createHd', { mnemonic: draftMnemonic, password: pw1 });
        draftMnemonic = '';
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
  }

  const btnImportPhrase = document.getElementById('btn-import-phrase');
  if (btnImportPhrase) {
    btnImportPhrase.onclick = async () => {
      const phrase = (document.getElementById('in-phrase') as HTMLTextAreaElement).value;
      const pw1 = (document.getElementById('pw1') as HTMLInputElement).value;
      loading = true;
      errorMsg = '';
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_createHd', { mnemonic: phrase, password: pw1 });
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
  }

  const btnImportKey = document.getElementById('btn-import-key');
  if (btnImportKey) {
    btnImportKey.onclick = async () => {
      const privateKey = (document.getElementById('in-key') as HTMLTextAreaElement).value;
      const pw1 = (document.getElementById('pw1') as HTMLInputElement).value;
      loading = true;
      errorMsg = '';
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_importPrivateKey', { privateKey, password: pw1 });
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
  }

  const btnImportKcb = document.getElementById('btn-import-kcb');
  if (btnImportKcb) {
    btnImportKcb.onclick = async () => {
      const fileInput = document.getElementById('in-kcb-file') as HTMLInputElement;
      const kcbPw = (document.getElementById('in-kcb-pw') as HTMLInputElement).value;
      const pw1 = (document.getElementById('pw1') as HTMLInputElement).value;
      const file = fileInput.files?.[0];
      if (!file) {
        errorMsg = tr('请先选择 .kcb 文件', 'Select a .kcb file');
        render();
        return;
      }
      loading = true;
      errorMsg = '';
      render();
      try {
        const bytes = Array.from(new Uint8Array(await file.arrayBuffer()));
        state = await rpc<PublicWalletState>('wallet_importKcb', {
          bytes,
          kcbPassword: kcbPw,
          walletPassword: pw1 || kcbPw,
        });
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
  }

  const btnUnlock = document.getElementById('btn-unlock');
  const unlockInput = document.getElementById('unlock-pw') as HTMLInputElement | null;
  if (btnUnlock && unlockInput) {
    const doUnlock = async () => {
      loading = true;
      errorMsg = '';
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_unlock', { password: unlockInput.value });
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
    btnUnlock.onclick = doUnlock;
    unlockInput.onkeydown = (ev) => {
      if (ev.key === 'Enter') doUnlock();
    };
  }

  const btnLock = document.getElementById('btn-lock');
  if (btnLock) {
    btnLock.onclick = async () => {
      state = await rpc<PublicWalletState>('wallet_lock');
      render();
    };
  }

  const selNetwork = document.getElementById('sel-network') as HTMLSelectElement | null;
  if (selNetwork) {
    selNetwork.onchange = async () => {
      refreshing = true;
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_selectNetwork', { chainId: selNetwork.value });
      } finally {
        refreshing = false;
        render();
      }
    };
  }

  const selAcct = document.getElementById('sel-account') as HTMLSelectElement | null;
  if (selAcct) {
    selAcct.onchange = async () => {
      refreshing = true;
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_selectAccount', { accountId: selAcct.value });
      } finally {
        refreshing = false;
        render();
      }
    };
  }

  const btnCopyEvm = document.getElementById('btn-copy-evm');
  if (btnCopyEvm) {
    btnCopyEvm.onclick = async () => {
      const acct = activeAccount();
      if (acct) {
        await navigator.clipboard.writeText(acct.evmAddress);
        showToast(tr('已复制 EVM 地址', 'EVM address copied'));
      }
    };
  }

  const btnRefresh = document.getElementById('btn-refresh');
  if (btnRefresh) {
    btnRefresh.onclick = async () => {
      refreshing = true;
      render();
      try {
        state = await rpc<PublicWalletState>('wallet_refreshBalances');
        showToast(tr('余额与行情已更新', 'Balances updated'));
      } finally {
        refreshing = false;
        render();
      }
    };
  }

  const btnGoSend = document.getElementById('btn-go-send');
  if (btnGoSend) {
    btnGoSend.onclick = () => {
      subView = 'send';
      errorMsg = '';
      infoMsg = '';
      render();
    };
  }

  const btnGoReceive = document.getElementById('btn-go-receive');
  if (btnGoReceive) {
    btnGoReceive.onclick = () => {
      subView = 'receive';
      render();
    };
  }

  const btnAddAcct = document.getElementById('btn-add-acct');
  if (btnAddAcct) {
    btnAddAcct.onclick = async () => {
      try {
        state = await rpc<PublicWalletState>('wallet_addHdAccount');
        showToast(tr('已派生新账户', 'Derived new account'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnBack = document.getElementById('btn-back');
  if (btnBack) {
    btnBack.onclick = () => {
      subView = 'main';
      errorMsg = '';
      infoMsg = '';
      render();
    };
  }

  const selSendAsset = document.getElementById('send-asset') as HTMLSelectElement | null;
  if (selSendAsset) {
    selSendAsset.onchange = () => {
      selectedSendAsset = selSendAsset.value;
      render();
    };
  }

  const btnSendSubmit = document.getElementById('btn-send-submit');
  if (btnSendSubmit) {
    btnSendSubmit.onclick = async () => {
      const asset = (document.getElementById('send-asset') as HTMLSelectElement).value;
      const to = (document.getElementById('send-to') as HTMLInputElement).value;
      const amount = (document.getElementById('send-amt') as HTMLInputElement).value;
      const gasEl = document.getElementById('send-gas') as HTMLSelectElement | null;
      loading = true;
      errorMsg = '';
      infoMsg = '';
      render();
      try {
        const res = await rpc<{ hash: string; state: PublicWalletState }>('wallet_sendAsset', {
          asset,
          to,
          amount,
          gasTier: gasEl?.value || 'normal',
        });
        state = res.state;
        infoMsg = `${tr('已广播交易', 'Broadcast')}: ${shortAddr(res.hash)}`;
      } catch (e) {
        errorMsg = (e as Error).message;
      } finally {
        loading = false;
        render();
      }
    };
  }

  const setTheme = document.getElementById('set-theme') as HTMLSelectElement | null;
  if (setTheme) {
    setTheme.onchange = async () => {
      state = await rpc<PublicWalletState>('wallet_updateSettings', { theme: setTheme.value });
      render();
    };
  }

  const setLang = document.getElementById('set-lang') as HTMLSelectElement | null;
  if (setLang) {
    setLang.onchange = async () => {
      state = await rpc<PublicWalletState>('wallet_updateSettings', { lang: setLang.value });
      render();
    };
  }

  const setAutoLock = document.getElementById('set-autolock') as HTMLInputElement | null;
  if (setAutoLock) {
    setAutoLock.onchange = async () => {
      const mins = Math.max(1, parseInt(setAutoLock.value, 10) || 15);
      state = await rpc<PublicWalletState>('wallet_updateSettings', { autoLockMinutes: mins });
      showToast(tr(`已设置 ${mins} 分钟自动锁定`, `Auto-lock set to ${mins}m`));
    };
  }

  const setTronKey = document.getElementById('set-tron-key') as HTMLInputElement | null;
  if (setTronKey) {
    setTronKey.onchange = async () => {
      state = await rpc<PublicWalletState>('wallet_updateSettings', { tronApiKey: setTronKey.value.trim() });
      showToast(tr('已保存 TRON API Key', 'Saved TRON API Key'));
    };
  }

  const btnRename = document.getElementById('btn-rename-acct');
  if (btnRename) {
    btnRename.onclick = async () => {
      const acct = activeAccount();
      const name = (document.getElementById('rename-acct') as HTMLInputElement).value;
      if (!acct) return;
      try {
        state = await rpc<PublicWalletState>('wallet_renameAccount', { accountId: acct.id, name });
        showToast(tr('账户名称已更新', 'Account renamed'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnAddToken = document.getElementById('btn-add-token');
  if (btnAddToken) {
    btnAddToken.onclick = async () => {
      const address = (document.getElementById('in-token-addr') as HTMLInputElement).value;
      try {
        state = await rpc<PublicWalletState>('wallet_addCustomToken', { address });
        showToast(tr('代币已导入', 'Token imported'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnAddNet = document.getElementById('btn-add-net');
  if (btnAddNet) {
    btnAddNet.onclick = async () => {
      const name = (document.getElementById('net-name') as HTMLInputElement).value;
      const rpcUrl = (document.getElementById('net-rpc') as HTMLInputElement).value;
      const symbol = (document.getElementById('net-sym') as HTMLInputElement).value || 'ETH';
      try {
        state = await rpc<PublicWalletState>('wallet_addCustomNetwork', { name, rpcUrl, symbol });
        showToast(tr('已添加并切换到新网络', 'Custom network added'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnExportKcb = document.getElementById('btn-export-kcb');
  if (btnExportKcb) {
    btnExportKcb.onclick = async () => {
      const password = (document.getElementById('export-kcb-pw') as HTMLInputElement).value;
      try {
        const res = await rpc<{ bytes: number[]; filename: string }>('wallet_exportKcb', { password });
        const blob = new Blob([new Uint8Array(res.bytes)], { type: 'application/octet-stream' });
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = res.filename;
        a.click();
        URL.revokeObjectURL(url);
        showToast(tr('已导出 .kcb 备份', '.kcb backup exported'));
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnReveal = document.getElementById('btn-reveal');
  if (btnReveal) {
    btnReveal.onclick = async () => {
      const password = (document.getElementById('reveal-pw') as HTMLInputElement).value;
      try {
        const res = await rpc<{ mnemonic: string }>('wallet_revealMnemonic', { password });
        revealedMnemonic = res.mnemonic;
        render();
      } catch (e) {
        showToast((e as Error).message);
      }
    };
  }

  const btnReset = document.getElementById('btn-reset-wallet');
  if (btnReset) {
    btnReset.onclick = async () => {
      if (!window.confirm(tr('确认清除本地加密金库？请确保已备份助记词或 .kcb 文件！', 'Erase local vault? Ensure your phrase or .kcb is backed up!'))) {
        return;
      }
      state = await rpc<PublicWalletState>('wallet_resetWallet');
      const gen = await rpc<{ mnemonic: string }>('wallet_generateMnemonic');
      draftMnemonic = gen.mnemonic;
      tab = 'assets';
      subView = 'main';
      render();
    };
  }
}

async function init(): Promise<void> {
  state = await rpc<PublicWalletState>('wallet_getState');
  if (!state.initialized) {
    const gen = await rpc<{ mnemonic: string }>('wallet_generateMnemonic');
    draftMnemonic = gen.mnemonic;
  }
  render();
  if (state.initialized && state.unlocked && Date.now() - state.balancesUpdatedAt > 20_000) {
    refreshing = true;
    render();
    try {
      state = await rpc<PublicWalletState>('wallet_refreshBalances');
    } finally {
      refreshing = false;
      render();
    }
  }
}

init();
