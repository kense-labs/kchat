import type { DecodedCalldata } from '../../core/calldata';
import type { ApprovalRequest } from '../../core/types';

let approvals: ApprovalRequest[] = [];
let unlocked = false;
let theme: 'light' | 'dark' | 'system' = 'light';
let errorMsg = '';
let busy = false;

const root = document.getElementById('root')!;

async function rpc<T = unknown>(type: string, payload?: Record<string, unknown>): Promise<T> {
  const res = (await chrome.runtime.sendMessage({ type, payload })) as { ok: boolean; data?: T; error?: string };
  if (!res?.ok) throw new Error(res?.error || 'Request failed');
  return res.data as T;
}

function applyTheme(): void {
  const dark = theme === 'dark' || (theme === 'system' && window.matchMedia('(prefers-color-scheme: dark)').matches);
  document.documentElement.setAttribute('data-theme', dark ? 'dark' : 'light');
}

function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
}

function titleFor(req: ApprovalRequest): string {
  switch (req.kind) {
    case 'connect':
      return '连接请求';
    case 'personal_sign':
      return '消息签名请求 (EIP-191)';
    case 'sign_typed_data':
      return '结构化数据签名 (EIP-712)';
    case 'send_tx':
      return '交易签名与广播';
    default:
      return '钱包确认';
  }
}

function renderPayload(req: ApprovalRequest): string {
  if (req.kind === 'connect') {
    return `
      <div class="info-box">该站点请求查看您的公开钱包地址，不会泄露私钥，也不会自动发起转账。</div>
      <div class="field" style="margin-top:10px">
        <label>授权账户</label>
        <div class="mono-box">${esc(req.account)}</div>
      </div>`;
  }

  if (req.kind === 'personal_sign') {
    const msg = String(req.payload.message ?? '');
    const isKchatLogin = msg.includes('KChat') || msg.includes('kchat');
    return `
      ${isKchatLogin ? '<div class="badge" style="margin-bottom:8px">KChat 身份登录挑战</div>' : ''}
      <div class="field">
        <label>待签名消息内容</label>
        <div class="mono-box">${esc(msg)}</div>
      </div>`;
  }

  if (req.kind === 'sign_typed_data') {
    let pretty = String(req.payload.typedData ?? '');
    try {
      pretty = JSON.stringify(JSON.parse(pretty), null, 2);
    } catch {
      // keep raw
    }
    return `
      <div class="field">
        <label>EIP-712 结构化数据</label>
        <div class="mono-box">${esc(pretty)}</div>
      </div>`;
  }

  if (req.kind === 'send_tx') {
    const decoded = req.payload.decoded as DecodedCalldata | undefined;
    return `
      ${
        decoded?.isUnlimitedApproval
          ? '<div class="error-box" style="margin-bottom:10px">⚠️ 高危警示：该交易请求无限额度授权 (MaxUint256)，请务必确认合约可信！</div>'
          : ''
      }
      ${decoded ? `<div class="badge" style="margin-bottom:8px">${esc(decoded.label)}</div>` : ''}
      <div class="field">
        <label>收款 / 合约地址</label>
        <div class="mono-box">${esc(String(req.payload.to ?? ''))}</div>
      </div>
      ${
        decoded?.targetAddress
          ? `<div class="field"><label>目标接收 / 授权方</label><div class="mono-box">${esc(decoded.targetAddress)}</div></div>`
          : ''
      }
      <div class="field">
        <label>发送原生金额</label>
        <div class="mono-box">${esc(String(req.payload.valueEth ?? '0'))} ${esc(String(req.payload.symbol ?? 'ETH'))}</div>
      </div>
      <div class="field">
        <label>Calldata</label>
        <div class="mono-box">${esc(String(req.payload.data ?? '0x'))}</div>
      </div>`;
  }
  return '';
}

function render(): void {
  applyTheme();
  const req = approvals[0];
  if (!req) {
    root.innerHTML = '<div class="content" style="justify-content:center;align-items:center"><div class="muted">暂无待确认请求</div></div>';
    return;
  }

  if (!unlocked) {
    root.innerHTML = `
      <div class="topbar">
        <div class="brand"><span class="brand-dot">K</span>KChat Wallet</div>
        <span class="muted">需要解锁</span>
      </div>
      <div class="content" style="justify-content:center">
        <div class="card">
          <div style="font-weight:700;margin-bottom:8px">解锁以处理来自 ${esc(req.origin)} 的请求</div>
          ${errorMsg ? `<div class="error-box" style="margin-bottom:10px">${esc(errorMsg)}</div>` : ''}
          <div class="field">
            <input id="ap-pw" class="input" type="password" placeholder="输入钱包密码" autofocus />
          </div>
          <button id="btn-ap-unlock" class="btn btn-primary btn-full" ${busy ? 'disabled' : ''}>解锁</button>
        </div>
      </div>`;
    const btn = document.getElementById('btn-ap-unlock');
    const inp = document.getElementById('ap-pw') as HTMLInputElement | null;
    if (btn && inp) {
      btn.onclick = async () => {
        busy = true;
        errorMsg = '';
        render();
        try {
          await rpc('wallet_unlock', { password: inp.value });
          unlocked = true;
        } catch (e) {
          errorMsg = (e as Error).message;
        } finally {
          busy = false;
          render();
        }
      };
    }
    return;
  }

  root.innerHTML = `
    <div class="topbar">
      <div class="brand"><span class="brand-dot">K</span>${esc(titleFor(req))}</div>
      <span class="badge">${approvals.length} 待处理</span>
    </div>
    <div class="content">
      <div class="card">
        <div class="muted" style="margin-bottom:4px">来源站点 (Origin)</div>
        <div style="font-weight:700;font-size:14px;word-break:break-all;margin-bottom:12px">${esc(req.origin)}</div>
        ${renderPayload(req)}
      </div>
    </div>
    <div class="topbar" style="border-top:1px solid var(--border);border-bottom:none">
      <button id="btn-reject" class="btn btn-secondary" style="flex:1" ${busy ? 'disabled' : ''}>拒绝</button>
      <button id="btn-approve" class="btn btn-primary" style="flex:1" ${busy ? 'disabled' : ''}>确认</button>
    </div>`;

  const resolve = async (approved: boolean) => {
    busy = true;
    render();
    try {
      await rpc('wallet_resolveApproval', { id: req.id, approved });
      await load();
    } finally {
      busy = false;
      render();
    }
  };
  document.getElementById('btn-reject')!.onclick = () => resolve(false);
  document.getElementById('btn-approve')!.onclick = () => resolve(true);
}

async function load(): Promise<void> {
  const res = await rpc<{ approvals: ApprovalRequest[]; unlocked: boolean; theme?: 'light' | 'dark' | 'system' }>(
    'wallet_getPendingApprovals',
  );
  approvals = res.approvals;
  unlocked = res.unlocked;
  if (res.theme) theme = res.theme;
  render();
}

load();
