(() => {
  'use strict';

  const STORAGE_KEY = 'kchat_web_session_v1';
  const LOCAL_WALLET_KEY = 'kchat_web_local_wallet_v1';
  const THEME_KEY = 'kchat_web_theme_v1';
  const LANG_KEY = 'kchat_web_lang_v1';
  const DEFAULT_ORG_NO = '100001';
  const appEl = document.getElementById('app');

  let lang = localStorage.getItem(LANG_KEY) || 'zh'; // zh | en | fa
  let showLangMenu = false;
  const LANG_OPTS = [
    { code: 'zh', label: '简体中文' },
    { code: 'en', label: 'English' },
    { code: 'fa', label: 'فارسی' },
  ];
  const tr = (zh, en, fa) => (lang === 'fa' ? (fa || en) : lang === 'en' ? en : zh);
  const GLOBE_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>';
  const WALLET_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M16 12h2"/><path d="M2 10h20"/></svg>';
  const QR_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v3M14 20h7"/></svg>';
  const FILE_KEY_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><circle cx="10.5" cy="15.5" r="2"/><path d="M12.5 15.5h4M15.5 15.5v1.5"/></svg>';
  const FOLDER_SVG = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>';
  const LOCK_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>';
  const KEY_SVG = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="7.5" cy="15.5" r="5.5"/><path d="m21 2-9.6 9.6"/><path d="m15.5 7.5 3 3L22 7l-3-3"/></svg>';
  const PLUS_CIRCLE_SVG = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="16"/><line x1="8" y1="12" x2="16" y2="12"/></svg>';
  const MONITOR_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/></svg>';

  const COINS = [
    { code: 'USDT', net: 'TRC-20 / ERC-20', color: '#26A17B', glyph: '₮', decimals: 6 },
    { code: 'USDC', net: 'ERC-20 / Base', color: '#2775CA', glyph: '$', decimals: 6 },
    { code: 'TRX', net: 'TRON', color: '#EF0027', glyph: '◈', decimals: 6 },
    { code: 'ETH', net: 'Ethereum', color: '#627EEA', glyph: '◆', decimals: 8 },
    { code: 'BTC', net: 'Bitcoin', color: '#F7931A', glyph: '₿', decimals: 8 },
    { code: 'SOL', net: 'Solana', color: '#9945FF', glyph: '◎', decimals: 9 },
  ];

  const AVATAR_COLORS = ['#07C160', '#2775CA', '#8B5CF6', '#D97706', '#E11D48', '#0D9488'];

  let session = loadSession();
  let theme = localStorage.getItem(THEME_KEY) || 'light';
  let navTab = 'chats'; // chats | contacts | wallet
  let filterTab = 'all'; // all | unread | groups
  let searchQuery = '';
  let conversations = [];
  let activeConv = null; // { target_id, channel_type, name }
  let messages = [];
  let friends = [];
  let groups = [];
  let friendApps = [];
  let walletData = null;
  let walletRefreshing = false;
  let modal = null; // null | 'add_friend' | 'create_group' | 'pay'
  let payMode = 'redpacket'; // redpacket | transfer
  let toastMsg = '';
  let toastTimer = null;
  let pollTimer = null;
  let loginStatus = '';
  let loginStatusOk = false;
  let loginBusy = false;
  let localWallet = loadLocalWallet(); // { address, blob }
  let loginTopTab = 'wallet'; // wallet | qr
  let loginMode = localWallet ? 'unlock' : 'import_kcb'; // unlock | import_kcb | import_key | create
  let selectedKcbFile = null;
  let qrTicket = null; // { ticket_id, poll_secret, qr_payload, expires_at, state }
  let qrPollTimer = null;
  let qrTickTimer = null;
  const DESKTOP_BRIDGE_URL = 'http://127.0.0.1:47391';
  let desktopUser = null; // { user_id, nickname, wallet_address, version }
  let kchatExtProvider = null;

  async function probeDesktopBridge() {
    try {
      const ctrl = new AbortController();
      const t = setTimeout(() => ctrl.abort(), 900);
      const res = await fetch(`${DESKTOP_BRIDGE_URL}/kchat-desktop/v1/status`, {
        method: 'GET',
        mode: 'cors',
        signal: ctrl.signal,
      });
      clearTimeout(t);
      if (!res.ok) return;
      const d = await res.json();
      if (d?.installed && d?.signed_in && d?.user_id) {
        desktopUser = d;
        if (!session) render();
      }
    } catch {
      // KChat Desktop not running locally; silently ignore
    }
  }
  if (!session) probeDesktopBridge();

  // Strictly detect KChat Wallet extension ONLY (never MetaMask or third-party wallets)
  window.addEventListener('eip6963:announceProvider', (ev) => {
    const d = ev?.detail;
    if (d?.provider && d.info?.rdns === 'io.kense.kchat.wallet') {
      kchatExtProvider = d.provider;
      if (!session) render();
    }
  });
  window.dispatchEvent(new Event('eip6963:requestProvider'));
  if (!kchatExtProvider && window.kchatWallet && window.kchatWallet.isKChatWallet) {
    kchatExtProvider = window.kchatWallet;
  }

  function loadLocalWallet() {
    try {
      const raw = localStorage.getItem(LOCAL_WALLET_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      return parsed?.address && parsed?.blob ? parsed : null;
    } catch {
      return null;
    }
  }

  function saveLocalWallet(w) {
    localWallet = w;
    if (w) localStorage.setItem(LOCAL_WALLET_KEY, JSON.stringify(w));
    else localStorage.removeItem(LOCAL_WALLET_KEY);
  }

  function loadSession() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      return parsed?.authorization && parsed?.appKey ? parsed : null;
    } catch {
      return null;
    }
  }

  function saveSession(s) {
    session = s;
    if (s) localStorage.setItem(STORAGE_KEY, JSON.stringify(s));
    else localStorage.removeItem(STORAGE_KEY);
  }

  function applyTheme() {
    document.documentElement.setAttribute('data-theme', theme);
    document.documentElement.setAttribute('lang', lang === 'fa' ? 'fa' : lang === 'en' ? 'en' : 'zh-CN');
    document.documentElement.setAttribute('dir', lang === 'fa' ? 'rtl' : 'ltr');
    localStorage.setItem(THEME_KEY, theme);
  }

  function esc(s) {
    return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  }

  function avatarColor(id) {
    let h = 0;
    const s = String(id || 'k');
    for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
    return AVATAR_COLORS[Math.abs(h) % AVATAR_COLORS.length];
  }

  function initials(name) {
    const clean = String(name || '?').trim();
    return clean.slice(0, 1).toUpperCase();
  }

  function formatTime(ms) {
    if (!ms) return '';
    const d = new Date(ms);
    const now = new Date();
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    if (d.toDateString() === now.toDateString()) return `${hh}:${mm}`;
    return `${d.getMonth() + 1}/${d.getDate()}`;
  }

  function showToast(msg) {
    toastMsg = msg;
    if (toastTimer) clearTimeout(toastTimer);
    renderToastOnly();
    toastTimer = setTimeout(() => {
      toastMsg = '';
      renderToastOnly();
    }, 2000);
  }

  function renderToastOnly() {
    let el = document.getElementById('kchat-toast');
    if (!toastMsg) {
      if (el) el.remove();
      return;
    }
    if (!el) {
      el = document.createElement('div');
      el.id = 'kchat-toast';
      el.className = 'toast';
      document.body.appendChild(el);
    }
    el.textContent = toastMsg;
  }

  async function api(path, opts = {}) {
    const headers = { 'Content-Type': 'application/json', ...(opts.headers || {}) };
    if (session?.appKey) headers['x-kchat-app'] = session.appKey;
    if (session?.authorization) headers['Authorization'] = session.authorization;
    const res = await fetch(path, {
      method: opts.method || 'GET',
      headers,
      body: opts.body ? JSON.stringify(opts.body) : undefined,
      cache: 'no-store',
    });
    const json = await res.json().catch(() => ({ code: -1, msg: `HTTP ${res.status}` }));
    if (res.status === 401 || json.code === 18004) {
      stopPolling();
      saveSession(null);
      render();
      throw new Error('登录已过期，请重新登录');
    }
    if (json.code !== 0) throw new Error(json.msg || '请求失败');
    return json.data;
  }

  async function resolveDefaultAppKey() {
    const res = await fetch(`/kchat/v1/serverinfos?no=${encodeURIComponent(DEFAULT_ORG_NO)}`, { cache: 'no-store' });
    const json = await res.json();
    const plain = json?.data?.server_info_plain;
    if (!plain) throw new Error('服务初始化失败，请稍后重试');
    const info = JSON.parse(plain);
    if (!info.app_key) throw new Error('服务配置异常');
    return info.app_key;
  }

  async function completeWalletAuth(signFn) {
    const appKey = await resolveDefaultAppKey();
    const chRes = await fetch('/kchat/v1/auth/wallet/challenge', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
      body: '{}',
    });
    const chJson = await chRes.json();
    if (chJson.code !== 0) throw new Error(chJson.msg || '创建登录挑战失败');
    const ch = chJson.data;

    const { address, signature } = await signFn(ch.message);
    const cleanAddr = String(address || '').toLowerCase();
    if (!/^0x[a-f0-9]{40}$/.test(cleanAddr)) throw new Error('无效的 KChat 钱包地址');

    const vRes = await fetch('/kchat/v1/auth/wallet/verify', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
      body: JSON.stringify({ challenge_id: ch.challenge_id, address: cleanAddr, signature }),
    });
    const vJson = await vRes.json();
    if (vJson.code === 18103) {
      loginStatus = '账号申请已提交，等待管理员审核通过后即可登录。';
      loginStatusOk = true;
      return;
    }
    if (vJson.code !== 0) throw new Error(vJson.msg || '签名验证失败');

    const pRes = await fetch('/kchat/v1/auth/wallet/poll', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
      body: JSON.stringify({
        challenge_id: ch.challenge_id,
        poll_secret: ch.poll_secret,
        device_id: 'web-' + Math.random().toString(36).slice(2, 10),
        label: 'KChat Web',
        platform: 'web',
      }),
    });
    const pJson = await pRes.json();
    if (pJson.code !== 0 || !pJson.data?.authorization) throw new Error(pJson.msg || '获取登录会话失败');

    saveSession({
      appKey,
      authorization: pJson.data.authorization,
      userId: pJson.data.user_id,
      nickname: pJson.data.nickname || cleanAddr.slice(0, 8),
      walletAddress: cleanAddr,
    });
    loginStatus = '';
    await bootstrapAuthed();
  }

  async function loginWithDesktopBridge() {
    if (!desktopUser) return;
    loginBusy = true;
    loginStatus = tr('正在通过本机 KChat 桌面端授权登录…', 'Authorizing via KChat Desktop…', 'در حال احراز هویت از طریق نسخه دسکتاپ…');
    loginStatusOk = true;
    render();
    try {
      const appKey = await resolveDefaultAppKey();
      const trRes = await fetch('/kchat/v1/auth/qr-login/ticket', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
        body: JSON.stringify({ device_name: 'KChat Web' }),
      });
      const trJson = await trRes.json();
      if (trJson.code !== 0 || !trJson.data?.ticket_id) {
        throw new Error(trJson.msg || tr('创建授权票据失败', 'Failed to create auth ticket'));
      }
      const { ticket_id, poll_secret } = trJson.data;

      const authRes = await fetch(`${DESKTOP_BRIDGE_URL}/kchat-desktop/v1/authorize`, {
        method: 'POST',
        mode: 'cors',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ ticket_id }),
      });
      const authJson = await authRes.json().catch(() => ({}));
      if (!authRes.ok || !authJson.ok) {
        throw new Error(authJson.error || tr('桌面端授权被拒绝或未登录', 'Desktop authorization failed'));
      }

      const deadline = Date.now() + 20_000;
      while (Date.now() < deadline) {
        await new Promise((r) => setTimeout(r, 600));
        const pRes = await fetch('/kchat/v1/auth/qr-login/poll', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
          body: JSON.stringify({ ticket_id, poll_secret }),
        });
        const pJson = await pRes.json();
        if (pJson.code === 0 && pJson.data?.status === 'authorized' && pJson.data?.authorization) {
          saveSession({
            appKey,
            authorization: pJson.data.authorization,
            userId: pJson.data.user_id,
            nickname: pJson.data.nickname || desktopUser.nickname || pJson.data.user_id,
            walletAddress: desktopUser.wallet_address || '',
          });
          loginStatus = '';
          await bootstrapAuthed();
          return;
        }
        if (pJson.data?.status === 'cancelled' || pJson.data?.status === 'expired') {
          throw new Error(tr('桌面端授权已取消或超时', 'Desktop authorization cancelled or expired'));
        }
      }
      throw new Error(tr('等待桌面端授权超时，请重试', 'Desktop authorization timed out'));
    } catch (e) {
      loginStatus = e.message || tr('桌面端授权登录失败', 'Desktop sign-in failed');
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  async function loginWithKChatExtension() {
    if (!kchatExtProvider) {
      loginStatus = '未检测到 KChat Wallet 浏览器插件';
      loginStatusOk = false;
      render();
      return;
    }
    loginBusy = true;
    loginStatus = '请在 KChat Wallet 插件弹窗中确认连接与签名…';
    loginStatusOk = true;
    render();
    try {
      await completeWalletAuth(async (msg) => {
        const accounts = await kchatExtProvider.request({ method: 'eth_requestAccounts' });
        const address = String(accounts?.[0] || '').toLowerCase();
        const signature = await kchatExtProvider.request({ method: 'personal_sign', params: [msg, address] });
        return { address, signature };
      });
    } catch (e) {
      loginStatus = e?.code === 4001 ? '已取消签名授权' : (e.message || '登录失败');
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  async function loginWithLocalPassword(password) {
    if (!localWallet) return;
    if (!password) {
      loginStatus = '请输入本机钱包密码';
      loginStatusOk = false;
      render();
      return;
    }
    loginBusy = true;
    loginStatus = '正在本机解密并签名登录…';
    loginStatusOk = true;
    render();
    try {
      const privHex = await window.KChatCrypto.decryptLocalKey(localWallet.blob, password);
      const address = window.KChatCrypto.addressFromPrivKeyHex(privHex);
      await completeWalletAuth(async (msg) => ({
        address,
        signature: window.KChatCrypto.signMessage(privHex, msg),
      }));
    } catch (e) {
      loginStatus = e.message || '密码错误或登录失败';
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  async function loginWithKcbImport(file, kcbPassword, localPassword) {
    if (!file) {
      loginStatus = '请先选择 KChat 桌面端导出的 .kcb 加密备份文件';
      loginStatusOk = false;
      render();
      return;
    }
    if (!kcbPassword) {
      loginStatus = '请输入桌面端 .kcb 备份密码';
      loginStatusOk = false;
      render();
      return;
    }
    const savePw = localPassword || kcbPassword;
    if (savePw.length < 6) {
      loginStatus = '本机加密密码至少需要 6 位';
      loginStatusOk = false;
      render();
      return;
    }
    loginBusy = true;
    loginStatus = '正在本机解密 .kcb 密钥并签名登录…';
    loginStatusOk = true;
    render();
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      const { privKeyHex } = window.KChatCrypto.decryptKcbBackup(bytes, kcbPassword);
      const address = window.KChatCrypto.addressFromPrivKeyHex(privKeyHex);
      const blob = await window.KChatCrypto.encryptLocalKey(privKeyHex, savePw);
      saveLocalWallet({ address, blob });
      loginMode = 'unlock';
      await completeWalletAuth(async (msg) => ({
        address,
        signature: window.KChatCrypto.signMessage(privKeyHex, msg),
      }));
    } catch (e) {
      loginStatus = e.message || '导入 .kcb 失败，请核对密码';
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  async function loginWithPrivateKeyImport(privHex, password) {
    if (!privHex.trim()) {
      loginStatus = '请输入 64 位私钥';
      loginStatusOk = false;
      render();
      return;
    }
    if (password.length < 8) {
      loginStatus = '请设置至少 8 位本机加密密码';
      loginStatusOk = false;
      render();
      return;
    }
    loginBusy = true;
    loginStatus = '正在加密保存本机密钥并登录…';
    loginStatusOk = true;
    render();
    try {
      const address = window.KChatCrypto.addressFromPrivKeyHex(privHex);
      const blob = await window.KChatCrypto.encryptLocalKey(privHex.trim().replace(/^0x/i, ''), password);
      saveLocalWallet({ address, blob });
      loginMode = 'unlock';
      await completeWalletAuth(async (msg) => ({
        address,
        signature: window.KChatCrypto.signMessage(privHex, msg),
      }));
    } catch (e) {
      loginStatus = e.message || '私钥导入失败';
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  async function createAndLoginLocalWallet(pw1, pw2) {
    if (pw1.length < 8) {
      loginStatus = '请设置至少 8 位本机钱包密码';
      loginStatusOk = false;
      render();
      return;
    }
    if (pw1 !== pw2) {
      loginStatus = '两次输入的密码不一致';
      loginStatusOk = false;
      render();
      return;
    }
    loginBusy = true;
    loginStatus = '正在本机生成 KChat 钱包并登录…';
    loginStatusOk = true;
    render();
    try {
      const privHex = window.KChatCrypto.generatePrivKeyHex();
      const address = window.KChatCrypto.addressFromPrivKeyHex(privHex);
      const blob = await window.KChatCrypto.encryptLocalKey(privHex, pw1);
      saveLocalWallet({ address, blob });
      loginMode = 'unlock';
      // Auto-trigger .kcb encrypted backup download for safety
      const kcbBytes = window.KChatCrypto.encryptKcbBackup(privHex, pw1, window.location.origin, DEFAULT_ORG_NO, 'desktop');
      const url = URL.createObjectURL(new Blob([kcbBytes], { type: 'application/octet-stream' }));
      const a = document.createElement('a');
      a.href = url;
      a.download = `kchat-wallet-${address.slice(2, 8)}.kcb`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 10000);
      await completeWalletAuth(async (msg) => ({
        address,
        signature: window.KChatCrypto.signMessage(privHex, msg),
      }));
    } catch (e) {
      loginStatus = e.message || '创建钱包失败';
      loginStatusOk = false;
    } finally {
      loginBusy = false;
      render();
    }
  }

  function parseMsgPreview(type, contentStr) {
    if (!contentStr) return '';
    try {
      const obj = JSON.parse(contentStr);
      if (type === 'kchat:text') return obj.content || '';
      if (type === 'kchat:img') return '[图片]';
      if (type === 'kchat:file') return `[文件] ${obj.name || ''}`;
      if (type === 'kchat:red_packet') return `[红包] ${obj.greeting || '恭喜发财，大吉大利'}`;
      if (type === 'kchat:transfer') return `[转账] ${obj.amount || ''} ${obj.asset || ''}`;
      if (obj.content) return obj.content;
    } catch {
      return contentStr;
    }
    return `[${type || '消息'}]`;
  }

  async function refreshConversations() {
    const data = await api('/kchat/v1/web/conversations');
    conversations = Array.isArray(data?.items) ? data.items : [];
  }

  async function refreshMessages(scrollBottom = false) {
    if (!activeConv) return;
    const url = `/kchat/v1/web/messages?target_id=${encodeURIComponent(activeConv.target_id)}&channel_type=${activeConv.channel_type}&limit=60`;
    const data = await api(url);
    const items = Array.isArray(data?.items) ? data.items.slice().reverse() : [];
    const prevLast = messages[messages.length - 1]?.msg_id;
    messages = items;
    const newLast = messages[messages.length - 1]?.msg_id;
    if (scrollBottom || newLast !== prevLast) {
      render();
      requestAnimationFrame(() => {
        const box = document.getElementById('msg-scroll');
        if (box) box.scrollTop = box.scrollHeight;
      });
    }
  }

  async function refreshContacts() {
    const [fData, gData, aData] = await Promise.all([
      api('/kchat/v1/friends/list').catch(() => ({ items: [] })),
      api('/kchat/v1/groups/mygroups').catch(() => ({ items: [] })),
      api('/kchat/v1/friends/applications').catch(() => ({ items: [] })),
    ]);
    friends = Array.isArray(fData?.items) ? fData.items : [];
    groups = Array.isArray(gData?.items) ? gData.items : [];
    friendApps = Array.isArray(aData?.items) ? aData.items : [];
  }

  async function refreshWallet() {
    walletRefreshing = true;
    render();
    try {
      walletData = await api('/kchat/v1/pay/wallet');
    } catch (e) {
      showToast(e.message);
    } finally {
      walletRefreshing = false;
      render();
    }
  }

  async function bootstrapAuthed() {
    try {
      const me = await api('/kchat/v1/users/info');
      if (me?.nickname) {
        session.nickname = me.nickname;
        saveSession(session);
      }
      await refreshConversations();
      if (!activeConv && conversations.length) {
        activeConv = conversations[0];
        await refreshMessages(true);
      }
      render();
      startPolling();
    } catch (e) {
      showToast(e.message);
    }
  }

  function startPolling() {
    stopPolling();
    pollTimer = setInterval(async () => {
      if (!session || document.hidden) return;
      try {
        await refreshConversations();
        if (navTab === 'chats' && activeConv) {
          await refreshMessages(false);
        } else {
          render();
        }
      } catch {
        // handled in api()
      }
    }, 3000);
  }

  function stopPolling() {
    if (pollTimer) {
      clearInterval(pollTimer);
      pollTimer = null;
    }
  }

  async function sendTextMessage(text) {
    const clean = text.trim();
    if (!clean || !activeConv) return;
    await api('/kchat/v1/web/messages/send', {
      method: 'POST',
      body: {
        target_id: activeConv.target_id,
        channel_type: activeConv.channel_type,
        content: clean,
      },
    });
    await Promise.all([refreshMessages(true), refreshConversations()]);
    render();
  }

  function stopQrPolling() {
    if (qrPollTimer) { clearInterval(qrPollTimer); qrPollTimer = null; }
    if (qrTickTimer) { clearInterval(qrTickTimer); qrTickTimer = null; }
  }

  async function startQrLogin() {
    stopQrPolling();
    qrTicket = { state: 'loading' };
    loginStatus = '';
    render();
    try {
      const appKey = await resolveDefaultAppKey();
      const res = await fetch('/kchat/v1/auth/qr-login/ticket', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
        body: JSON.stringify({ device_name: 'KChat Web' }),
      });
      const json = await res.json();
      if (json.code !== 0 || !json.data?.ticket_id) throw new Error(json.msg || tr('获取二维码失败', 'Failed to create QR ticket'));
      const d = json.data;
      qrTicket = {
        appKey,
        ticket_id: d.ticket_id,
        poll_secret: d.poll_secret,
        qr_payload: d.qr_payload,
        expires_at: Date.now() + (d.expires_in || 120) * 1000,
        state: 'pending',
      };
      render();

      qrTickTimer = setInterval(() => {
        if (!qrTicket || session || loginTopTab !== 'qr') { stopQrPolling(); return; }
        if (Date.now() >= qrTicket.expires_at && qrTicket.state === 'pending') {
          qrTicket.state = 'expired';
          stopQrPolling();
          render();
          return;
        }
        const el = document.getElementById('qr-remain');
        if (el) {
          const sec = Math.max(0, Math.ceil((qrTicket.expires_at - Date.now()) / 1000));
          el.textContent = lang === 'en' ? `${sec}s remaining` : `${sec} 秒后过期`;
        }
      }, 1000);

      qrPollTimer = setInterval(async () => {
        if (!qrTicket || session || loginTopTab !== 'qr') { stopQrPolling(); return; }
        try {
          const pr = await fetch('/kchat/v1/auth/qr-login/poll', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'x-kchat-app': qrTicket.appKey },
            body: JSON.stringify({ ticket_id: qrTicket.ticket_id, poll_secret: qrTicket.poll_secret }),
          });
          const pj = await pr.json();
          const st = pj?.data?.status;
          if (pj.code === 0 && st === 'authorized' && pj.data?.authorization) {
            stopQrPolling();
            saveSession({
              appKey: qrTicket.appKey,
              authorization: pj.data.authorization,
              userId: pj.data.user_id,
              nickname: pj.data.nickname || pj.data.user_id,
            });
            await bootstrapAuthed();
            return;
          }
          if (st === 'scanned' && qrTicket.state !== 'scanned') {
            qrTicket.state = 'scanned';
            render();
          } else if (st === 'cancelled' || st === 'expired') {
            qrTicket.state = st;
            stopQrPolling();
            render();
          }
        } catch {
          // retry next tick
        }
      }, 2000);
    } catch (e) {
      qrTicket = { state: 'error' };
      loginStatus = e.message || tr('二维码加载失败', 'QR load failed');
      loginStatusOk = false;
      render();
    }
  }

  function loginSubtitle() {
    if (loginTopTab === 'qr') return tr('连接人与智能', 'Connecting Humans & Intelligence', 'اتصال انسان‌ها و هوش');
    if (loginMode === 'unlock') return tr('解锁本机钱包', 'Unlock your device wallet', 'باز کردن قفل کیف پول دستگاه');
    if (loginMode === 'import_kcb') return tr('恢复桌面钱包', 'Restore your desktop wallet', 'بازیابی کیف پول دسکتاپ');
    if (loginMode === 'import_key') return tr('导入已有密钥', 'Import existing private key', 'وارد کردن کلید خصوصی');
    return tr('设置本机钱包密码', 'Set a password for this device', 'تنظیم رمز کیف پول دستگاه');
  }

  function renderLangMenu() {
    const cur = LANG_OPTS.find((o) => o.code === lang) || LANG_OPTS[0];
    return `
      <div class="login-lang-wrap" id="lang-wrap" dir="ltr">
        <button id="btn-lang-trigger" class="login-lang-trigger ${showLangMenu ? 'open' : ''}" type="button">
          ${GLOBE_SVG}
          <span>${cur.label}</span>
          <span class="login-lang-caret">${showLangMenu ? '▴' : '▾'}</span>
        </button>
        ${
          showLangMenu
            ? `<div class="login-lang-menu" role="menu">
                ${LANG_OPTS.map(
                  (o) => `
                  <button class="login-lang-opt ${o.code === lang ? 'active' : ''}" data-set-lang="${o.code}" type="button">
                    <span>${o.label}</span>
                    ${o.code === lang ? '<span class="login-lang-check">✓</span>' : ''}
                  </button>`,
                ).join('')}
              </div>`
            : ''
        }
      </div>`;
  }

  function renderLogin() {
    let qrSvg = '';
    if (loginTopTab === 'qr' && qrTicket?.qr_payload && window.KChatCrypto?.renderQrSvg) {
      try { qrSvg = window.KChatCrypto.renderQrSvg(qrTicket.qr_payload, 176); } catch {}
    }
    const remainSec = qrTicket?.expires_at ? Math.max(0, Math.ceil((qrTicket.expires_at - Date.now()) / 1000)) : 0;

    return `
      <div class="login-shell">
        ${renderLangMenu()}
        <div class="login-card">
          <img class="login-logo" src="/kchat/v1/auth/wallet/kchat.png" alt="KChat" />
          <h1>KChat</h1>
          <div class="login-sub">${esc(loginSubtitle())}</div>

          <div class="login-tabs">
            <button class="login-tab ${loginTopTab === 'wallet' ? 'active' : ''}" data-ltab="wallet">${WALLET_SVG}<span>${tr('本机钱包', 'This device', 'کیف پول دستگاه')}</span></button>
            <button class="login-tab ${loginTopTab === 'qr' ? 'active' : ''}" data-ltab="qr">${QR_SVG}<span>${tr('扫码登录', 'QR sign-in', 'ورود با کد QR')}</span></button>
          </div>

          ${
            loginTopTab === 'qr'
              ? `
            <div class="login-qr-box">
              ${qrSvg || `<span style="color:#6b7280;font-size:12px">${tr('加载二维码…', 'Loading QR…', 'در حال بارگذاری کد QR…')}</span>`}
              ${
                qrTicket?.state === 'scanned'
                  ? `<div class="login-qr-overlay">${tr('已扫描，请在手机上确认', 'Scanned. Confirm on phone.', 'اسکن شد. در گوشی تأیید کنید.')}</div>`
                  : qrTicket?.state === 'expired' || qrTicket?.state === 'cancelled'
                    ? `<div class="login-qr-overlay">${qrTicket.state === 'cancelled' ? tr('扫码登录已取消', 'Cancelled', 'لغو شد') : tr('二维码已过期', 'QR expired', 'کد QR منقضی شد')}</div>`
                    : ''
              }
            </div>
            <div style="font-size:13px;color:#b8bdd0;margin-bottom:4px">
              ${qrTicket?.state === 'scanned' ? tr('等待手机确认', 'Waiting for confirmation', 'در انتظار تأیید گوشی') : tr('请使用手机 KChat 扫码', 'Scan with KChat on your phone', 'با برنامه KChat در گوشی اسکن کنید')}
            </div>
            <div id="qr-remain" style="font-size:12px;color:#8b8f9e;margin-bottom:12px">
              ${qrTicket?.state === 'pending' ? (lang === 'fa' ? `${remainSec} ثانیه باقی‌مانده` : lang === 'en' ? `${remainSec}s remaining` : `${remainSec} 秒后过期`) : ''}
            </div>
            ${
              qrTicket?.state === 'expired' || qrTicket?.state === 'cancelled' || qrTicket?.state === 'error'
                ? `<button id="btn-qr-refresh" class="login-btn primary">${tr('刷新二维码', 'Refresh QR code', 'بارگذاری مجدد کد QR')}</button>`
                : ''
            }`
              : `
            ${
              desktopUser
                ? `
              <div class="login-desktop-card">
                <div class="avatar" style="width:40px;height:40px;border-radius:10px;background:${avatarColor(desktopUser.user_id)}">${esc(initials(desktopUser.nickname || desktopUser.user_id))}</div>
                <div style="min-width:0;flex:1">
                  <div style="font-weight:600;font-size:14px;color:#fff;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(desktopUser.nickname || desktopUser.user_id)}</div>
                  <div style="font-size:11.5px;color:#b8bdd0;margin-top:2px">
                    <span class="login-desktop-dot"></span>${tr('已检测到本机 KChat 桌面端', 'KChat Desktop detected', 'نسخه دسکتاپ KChat شناسایی شد')}
                  </div>
                </div>
              </div>
              <button id="btn-desktop-login" class="login-btn primary" style="margin-bottom:14px" ${loginBusy ? 'disabled' : ''}>
                ${MONITOR_SVG}<span>${loginBusy ? tr('正在桌面端授权…', 'Authorizing…', 'در حال تأیید…') : tr('通过桌面端一键授权登录', 'Sign in via KChat Desktop', 'ورود سریع با نسخه دسکتاپ')}</span><span class="login-btn-arrow">›</span>
              </button>`
                : ''
            }

            ${
              kchatExtProvider
                ? `<button id="btn-ext-login" class="login-btn ${desktopUser ? '' : 'primary'}" style="margin-bottom:14px" ${loginBusy ? 'disabled' : ''}>${WALLET_SVG}<span>${tr('使用 KChat Wallet 插件登录', 'Sign in with KChat Wallet', 'ورود با افزونه KChat Wallet')}</span><span class="login-btn-arrow">›</span></button>`
                : ''
            }

            ${
              loginMode === 'unlock' && localWallet
                ? `
              <div class="login-addr-pill" dir="ltr">${esc(localWallet.address.slice(0, 10))}…${esc(localWallet.address.slice(-8))}</div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-unlock-pw" class="login-input" type="password" placeholder="${tr('本机钱包密码（桌面端授权密码）', 'Wallet password', 'رمز کیف پول')}" autofocus />
              </div>
              <button id="btn-unlock-login" class="login-btn ${kchatExtProvider || desktopUser ? '' : 'primary'}" ${loginBusy ? 'disabled' : ''}>
                <span>${loginBusy ? tr('正在解锁登录…', 'Unlocking…', 'در حال باز کردن…') : tr('解锁并登录', 'Unlock and sign in', 'باز کردن و ورود')}</span><span class="login-btn-arrow">›</span>
              </button>
              <div class="login-links">
                <div class="login-link-row">
                  <button class="login-link-btn" data-lmode="import_kcb">${FILE_KEY_SVG}<span>${tr('恢复已有密钥', 'Restore wallet', 'بازیابی کیف پول')}</span></button>
                  <button id="btn-forget-local" class="login-link-btn">${tr('清除本机密钥', 'Forget device key', 'حذف کلید دستگاه')}</button>
                </div>
              </div>`
                : ''
            }

            ${
              loginMode === 'import_kcb'
                ? `
              <input id="in-kcb-file" type="file" accept=".kcb,application/octet-stream" style="display:none" />
              <div class="login-file-row">
                <div id="kcb-file-display" class="login-file-display ${selectedKcbFile ? 'selected' : ''}">
                  <span style="color:#8b8f9e;display:inline-flex;flex-shrink:0">${FILE_KEY_SVG}</span>
                  <span class="login-file-text">${esc(selectedKcbFile ? selectedKcbFile.name : tr('选择桌面端 .kcb 加密备份文件', 'Select .kcb backup file', 'انتخاب فایل پشتیبان .kcb'))}</span>
                </div>
                <button id="btn-kcb-browse" class="login-file-btn" type="button">${FOLDER_SVG}<span>${tr('选择', 'Browse', 'انتخاب')}</span></button>
              </div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-kcb-pw" class="login-input" type="password" placeholder="${tr('原钱包密码', 'Original wallet password', 'رمز اصلی کیف پول')}" />
              </div>
              <button id="btn-kcb-login" class="login-btn ${kchatExtProvider || desktopUser ? '' : 'primary'}" ${loginBusy ? 'disabled' : ''}>
                <span>${loginBusy ? tr('正在解密登录…', 'Restoring…', 'در حال بازیابی…') : tr('恢复并登录', 'Restore and sign in', 'بازیابی و ورود')}</span><span class="login-btn-arrow">›</span>
              </button>
              <div class="login-links">
                <div class="login-link-row">
                  <button class="login-link-btn" data-lmode="import_key">${KEY_SVG}<span>${tr('导入 64 位私钥', 'Import private key', 'وارد کردن کلید خصوصی')}</span></button>
                  <button class="login-link-btn" data-lmode="create">${PLUS_CIRCLE_SVG}<span>${tr('创建新本机钱包', 'Create new wallet', 'ایجاد کیف پول جدید')}</span></button>
                </div>
                ${localWallet ? `<button class="login-link-btn" data-lmode="unlock">${tr('返回本机密钥解锁', 'Back to device unlock', 'بازگشت به قفل دستگاه')}</button>` : ''}
              </div>`
                : ''
            }

            ${
              loginMode === 'import_key'
                ? `
              <div class="login-field-wrap">
                <span class="login-field-icon">${KEY_SVG}</span>
                <input id="in-priv-hex" class="login-input" type="password" placeholder="${tr('64 位十六进制私钥 (0x...)', '64-char hex private key', 'کلید خصوصی ۶۴ رقمی (0x...)')}" />
              </div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-priv-pw" class="login-input" type="password" placeholder="${tr('本机钱包密码 · 至少 8 位', 'Local password · 8+ chars', 'رمز محلی · حداقل ۸ کاراکتر')}" />
              </div>
              <button id="btn-priv-login" class="login-btn ${kchatExtProvider || desktopUser ? '' : 'primary'}" ${loginBusy ? 'disabled' : ''}>
                <span>${loginBusy ? tr('正在加密登录…', 'Importing…', 'در حال وارد کردن…') : tr('导入并登录', 'Import and sign in', 'وارد کردن و ورود')}</span><span class="login-btn-arrow">›</span>
              </button>
              <div class="login-links">
                <button class="login-link-btn" data-lmode="import_kcb">${FILE_KEY_SVG}<span>${tr('返回恢复 .kcb 备份', 'Back to .kcb restore', 'بازگشت به بازیابی .kcb')}</span></button>
              </div>`
                : ''
            }

            ${
              loginMode === 'create'
                ? `
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-new-pw1" class="login-input" type="password" placeholder="${tr('本机钱包密码 · 至少 8 位', 'Local password · 8+ chars', 'رمز محلی · حداقل ۸ کاراکتر')}" />
              </div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-new-pw2" class="login-input" type="password" placeholder="${tr('确认密码', 'Confirm password', 'تأیید رمز عبور')}" />
              </div>
              <button id="btn-create-login" class="login-btn ${kchatExtProvider || desktopUser ? '' : 'primary'}" ${loginBusy ? 'disabled' : ''}>
                <span>${loginBusy ? tr('正在创建并登录…', 'Creating…', 'در حال ایجاد…') : tr('创建并登录', 'Create and sign in', 'ایجاد و ورود')}</span><span class="login-btn-arrow">›</span>
              </button>
              <div class="login-links">
                <button class="login-link-btn" data-lmode="import_kcb">${FILE_KEY_SVG}<span>${tr('恢复已有 .kcb 备份', 'Restore from .kcb backup', 'بازیابی از فایل .kcb')}</span></button>
              </div>`
                : ''
            }`
          }

          <div class="login-status ${loginStatusOk ? 'ok' : ''}">${esc(loginStatus)}</div>
          <div class="login-footer">
            ${tr('下载桌面端 / Android / 插件：', 'Download apps & extension: ', 'دانلود نسخه دسکتاپ / اندروید / افزونه: ')}<a href="https://github.com/kense-labs/kchat/releases" target="_blank" rel="noreferrer">GitHub Releases</a>
          </div>
        </div>
      </div>`;
  }

  function renderMessageBubble(m) {
    let bodyHtml = '';
    if (m.msg_type === 'kchat:red_packet') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      bodyHtml = `
        <div class="pay-card redpacket" data-claim-rp="${esc(obj.packet_id || '')}">
          <div class="pay-card-body">
            <div style="font-size:24px">🧧</div>
            <div>
              <div style="font-weight:700;font-size:14px">${esc(obj.greeting || '恭喜发财，大吉大利')}</div>
              <div style="font-size:11px;opacity:0.9;margin-top:2px">点击领取 ${esc(obj.asset || 'USDT')} 红包</div>
            </div>
          </div>
          <div class="pay-card-foot">KChat 加密红包</div>
        </div>`;
    } else if (m.msg_type === 'kchat:transfer') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      bodyHtml = `
        <div class="pay-card transfer" data-accept-tx="${esc(obj.transfer_id || '')}">
          <div class="pay-card-body">
            <div style="font-size:24px">💰</div>
            <div>
              <div style="font-weight:700;font-size:15px">${esc(obj.amount || '')} ${esc(obj.asset || 'USDT')}</div>
              <div style="font-size:11px;opacity:0.9;margin-top:2px">${esc(obj.memo || '点击确认收款')}</div>
            </div>
          </div>
          <div class="pay-card-foot">KChat 加密转账</div>
        </div>`;
    } else {
      bodyHtml = `<div class="bubble">${esc(parseMsgPreview(m.msg_type, m.msg_content))}</div>`;
    }
    return `
      <div class="msg-row ${m.is_own ? 'own' : ''}">
        <div class="avatar" style="width:34px;height:34px;font-size:13px;background:${avatarColor(m.sender_id)}">${esc(initials(m.sender_name || m.sender_id))}</div>
        <div class="msg-col">
          ${!m.is_own && activeConv?.channel_type === 2 ? `<div class="msg-sender">${esc(m.sender_name || m.sender_id)}</div>` : ''}
          ${bodyHtml}
          <div class="msg-sender">${formatTime(m.msg_time)}</div>
        </div>
      </div>`;
  }

  function renderChatsStage() {
    if (!activeConv) {
      return `
        <div class="empty-state">
          <img src="/kchat/v1/auth/wallet/kchat.png" width="52" height="52" style="opacity:0.5;border-radius:12px" />
          <div>选择一个会话开始聊天</div>
        </div>`;
    }
    return `
      <div class="stage-header">
        <div>
          <div class="stage-title">${esc(activeConv.name || activeConv.target_id)}</div>
          <div class="stage-sub">${activeConv.channel_type === 2 ? '群聊' : '单聊'}</div>
        </div>
        <button id="btn-back-list" class="btn btn-secondary" style="display:none">返回</button>
      </div>
      <div id="msg-scroll" class="messages-scroll">
        ${messages.length ? messages.map(renderMessageBubble).join('') : '<div class="empty-state"><div>暂无消息，发一句打个招呼吧</div></div>'}
      </div>
      <div class="composer">
        <div class="composer-tools">
          <button id="btn-open-pay" class="tool-btn">🧧 红包 / 转账</button>
        </div>
        <div class="composer-row">
          <textarea id="msg-input" class="composer-input" placeholder="输入消息，按 Enter 发送，Shift+Enter 换行…"></textarea>
          <button id="btn-send" class="btn btn-primary">发送</button>
        </div>
      </div>`;
  }

  function renderContactsStage() {
    return `
      <div class="stage-header">
        <div class="stage-title">通讯录与群组</div>
        <div style="display:flex;gap:8px">
          <button id="btn-open-add-friend" class="btn btn-secondary">+ 添加好友</button>
          <button id="btn-open-create-group" class="btn btn-primary">+ 发起群聊</button>
        </div>
      </div>
      <div class="panel-body">
        ${
          friendApps.length
            ? `<div class="card-box">
                <div style="font-weight:700;margin-bottom:10px">新的好友请求 (${friendApps.length})</div>
                ${friendApps
                  .map(
                    (a) => `
                  <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 0;border-bottom:1px solid var(--border)">
                    <div><strong>${esc(a.nickname || a.sponsor_id)}</strong></div>
                    <button class="btn btn-primary" data-accept-friend="${esc(a.sponsor_id)}">同意</button>
                  </div>`,
                  )
                  .join('')}
              </div>`
            : ''
        }
        <div class="card-box">
          <div style="font-weight:700;margin-bottom:10px">我的好友 (${friends.length})</div>
          ${
            friends.length === 0
              ? '<div class="stage-sub">暂无好友</div>'
              : friends
                  .map(
                    (f) => `
                <div class="conv-item" data-start-chat="${esc(f.user_id)}" data-chat-type="1" data-chat-name="${esc(f.display_name || f.nickname || f.user_id)}">
                  <div class="avatar" style="background:${avatarColor(f.user_id)}">${esc(initials(f.display_name || f.nickname || f.user_id))}</div>
                  <div class="conv-meta"><div class="conv-name">${esc(f.display_name || f.nickname || f.user_id)}</div><div class="conv-preview">${esc(f.user_id)}</div></div>
                </div>`,
                  )
                  .join('')
          }
        </div>
        <div class="card-box">
          <div style="font-weight:700;margin-bottom:10px">我的群聊 (${groups.length})</div>
          ${
            groups.length === 0
              ? '<div class="stage-sub">暂无群聊</div>'
              : groups
                  .map(
                    (g) => `
                <div class="conv-item" data-start-chat="${esc(g.group_id)}" data-chat-type="2" data-chat-name="${esc(g.group_name || g.group_id)}">
                  <div class="avatar" style="background:${avatarColor(g.group_id)}">${esc(initials(g.group_name || 'G'))}</div>
                  <div class="conv-meta"><div class="conv-name">${esc(g.group_name || g.group_id)}</div><div class="conv-preview">${esc(g.group_id)}</div></div>
                </div>`,
                  )
                  .join('')
          }
        </div>
      </div>`;
  }

  function renderWalletStage() {
    const balances = walletData?.balances || [];
    const balMap = {};
    for (const b of balances) balMap[b.asset] = b;
    const totalUsd = walletData?.total_usd_formatted || '$0.00';
    const ledger = walletData?.ledger || [];
    return `
      <div class="stage-header">
        <div>
          <div class="stage-title">我的钱包</div>
          <div class="stage-sub">总估值 ≈ ${esc(totalUsd)}</div>
        </div>
        <button id="btn-refresh-wallet" class="btn btn-secondary ${walletRefreshing ? 'spin' : ''}" style="display:inline-flex;align-items:center;gap:6px">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><polyline points="21 3 21 9 15 9"/></svg>
          ${walletRefreshing ? '刷新中…' : '刷新余额'}
        </button>
      </div>
      <div class="panel-body">
        <div class="wallet-grid">
          ${COINS.map((c) => {
            const b = balMap[c.code];
            const amt = b?.available_formatted ?? (c.decimals <= 6 ? '0.00' : '0.0000');
            const usd = b?.usd_formatted ?? '$0.00';
            return `
              <div class="coin-card">
                <div class="coin-card-top">
                  <div class="coin-pill"><span class="coin-dot" style="background:${c.color}">${c.glyph}</span>${c.code}</div>
                  <span class="stage-sub">${c.net}</span>
                </div>
                <div class="coin-amount">${esc(amt)}</div>
                <div class="coin-usd">≈ ${esc(usd)}</div>
              </div>`;
          }).join('')}
        </div>
        <div class="card-box">
          <div style="font-weight:700;margin-bottom:10px">最近账单明细 (${ledger.length})</div>
          ${
            ledger.length === 0
              ? '<div class="stage-sub">暂无收支记录，可在聊天窗口发起加密红包或转账。</div>'
              : ledger
                  .slice(0, 20)
                  .map(
                    (r) => `
                <div style="display:flex;justify-content:space-between;padding:8px 0;border-bottom:1px solid var(--border)">
                  <div><div style="font-weight:600">${esc(r.kind || r.reason || '交易')}</div><div class="stage-sub">${formatTime(r.created_time)}</div></div>
                  <div style="font-weight:700">${esc(r.amount_formatted || r.amount_minor)} ${esc(r.asset || '')}</div>
                </div>`,
                  )
                  .join('')
          }
        </div>
      </div>`;
  }

  function renderModal() {
    if (!modal) return '';
    if (modal === 'add_friend') {
      return `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <h3>添加好友</h3>
            <div class="field"><label>好友 User ID / 昵称关键词</label><input id="af-input" placeholder="输入用户 ID" /></div>
            <div style="display:flex;gap:8px;justify-content:flex-end">
              <button id="modal-close" class="btn btn-secondary">取消</button>
              <button id="af-submit" class="btn btn-primary">发送申请</button>
            </div>
          </div>
        </div>`;
    }
    if (modal === 'create_group') {
      return `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <h3>发起群聊</h3>
            <div class="field"><label>群名称</label><input id="cg-name" placeholder="例如：Kense Core" /></div>
            <div class="field"><label>成员 User ID（逗号分隔，可选）</label><input id="cg-members" placeholder="uid1,uid2" /></div>
            <div style="display:flex;gap:8px;justify-content:flex-end">
              <button id="modal-close" class="btn btn-secondary">取消</button>
              <button id="cg-submit" class="btn btn-primary">创建群聊</button>
            </div>
          </div>
        </div>`;
    }
    if (modal === 'pay') {
      return `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <h3>${payMode === 'redpacket' ? '发加密红包' : '发起加密转账'}</h3>
            <div style="display:flex;gap:8px;margin-bottom:12px">
              <button id="pm-rp" class="btn ${payMode === 'redpacket' ? 'btn-red' : 'btn-secondary'}" style="flex:1">发红包</button>
              <button id="pm-tx" class="btn ${payMode === 'transfer' ? 'btn-gold' : 'btn-secondary'}" style="flex:1">发转账</button>
            </div>
            <div class="field">
              <label>币种</label>
              <select id="pay-asset">
                <option value="USDT">USDT</option>
                <option value="USDC">USDC</option>
                <option value="TRX">TRX</option>
                <option value="ETH">ETH</option>
              </select>
            </div>
            <div class="field"><label>金额</label><input id="pay-amt" type="number" step="0.01" placeholder="10.00" /></div>
            <div class="field"><label>${payMode === 'redpacket' ? '祝福语' : '转账说明'}</label><input id="pay-memo" placeholder="${payMode === 'redpacket' ? '恭喜发财，大吉大利' : '添加备注…'}" /></div>
            <div style="display:flex;gap:8px;justify-content:flex-end;margin-top:12px">
              <button id="modal-close" class="btn btn-secondary">取消</button>
              <button id="pay-submit" class="btn ${payMode === 'redpacket' ? 'btn-red' : 'btn-gold'}">${payMode === 'redpacket' ? '塞钱进红包' : '确认转账'}</button>
            </div>
          </div>
        </div>`;
    }
    return '';
  }

  function renderApp() {
    const totalUnread = conversations.reduce((acc, c) => acc + (c.unread_count || 0), 0);
    const filtered = conversations.filter((c) => {
      if (filterTab === 'unread' && !(c.unread_count > 0)) return false;
      if (filterTab === 'groups' && c.channel_type !== 2) return false;
      if (searchQuery && !(c.name || c.target_id).toLowerCase().includes(searchQuery.toLowerCase())) return false;
      return true;
    });

    return `
      <div class="shell">
        <aside class="rail">
          <div class="rail-avatar" title="${esc(session.nickname)} (${esc(session.userId)})">${esc(initials(session.nickname))}</div>
          <button class="rail-btn ${navTab === 'chats' ? 'active' : ''}" data-nav="chats" title="聊天">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>
            ${totalUnread > 0 ? `<span class="rail-badge">${totalUnread > 99 ? '99+' : totalUnread}</span>` : ''}
          </button>
          <button class="rail-btn ${navTab === 'contacts' ? 'active' : ''}" data-nav="contacts" title="通讯录">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
          </button>
          <button class="rail-btn ${navTab === 'wallet' ? 'active' : ''}" data-nav="wallet" title="钱包">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="2" y="5" width="20" height="14" rx="2"/><line x1="2" y1="10" x2="22" y2="10"/></svg>
          </button>
          <div class="rail-spacer"></div>
          <button id="btn-theme" class="rail-btn" title="切换浅色/深色">
            ${theme === 'dark' ? '☀️' : '🌙'}
          </button>
          <button id="btn-logout" class="rail-btn" title="退出登录">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" y1="12" x2="9" y2="12"/></svg>
          </button>
        </aside>

        ${
          navTab === 'chats'
            ? `<section class="sidebar">
                <div class="sidebar-top">
                  <input id="conv-search" class="search-input" value="${esc(searchQuery)}" placeholder="搜索会话…" />
                  <button id="btn-quick-group" class="plus-btn" title="发起群聊">+</button>
                </div>
                <div class="filter-tabs">
                  <button class="filter-tab ${filterTab === 'all' ? 'active' : ''}" data-filter="all">全部</button>
                  <button class="filter-tab ${filterTab === 'unread' ? 'active' : ''}" data-filter="unread">未读</button>
                  <button class="filter-tab ${filterTab === 'groups' ? 'active' : ''}" data-filter="groups">群聊</button>
                </div>
                <div class="list-scroll">
                  ${
                    filtered.length === 0
                      ? '<div class="empty-state" style="padding:32px"><div>暂无会话</div></div>'
                      : filtered
                          .map(
                            (c) => `
                        <div class="conv-item ${activeConv?.target_id === c.target_id && activeConv?.channel_type === c.channel_type ? 'active' : ''}"
                             data-conv-id="${esc(c.target_id)}" data-conv-type="${c.channel_type}" data-conv-name="${esc(c.name || c.target_id)}">
                          <div class="avatar" style="background:${avatarColor(c.target_id)}">
                            ${esc(initials(c.name || c.target_id))}
                            ${c.unread_count > 0 ? `<span class="rail-badge" style="top:-5px;right:-5px">${c.unread_count}</span>` : ''}
                          </div>
                          <div class="conv-meta">
                            <div class="conv-top">
                              <div class="conv-name">${esc(c.name || c.target_id)}</div>
                              <div class="conv-time">${formatTime(c.sort_time)}</div>
                            </div>
                            <div class="conv-preview">${esc(parseMsgPreview(c.latest_msg_type, c.latest_msg_content))}</div>
                          </div>
                        </div>`,
                          )
                          .join('')
                  }
                </div>
              </section>`
            : ''
        }

        <main class="stage">
          ${navTab === 'chats' ? renderChatsStage() : navTab === 'contacts' ? renderContactsStage() : renderWalletStage()}
        </main>
      </div>
      ${renderModal()}`;
  }

  // ---- Exact Desktop FBM Silk-Caustic Heat-Flow Capsule Shader (from src/interfaces/brand.k) ----
  let heatRaf = 0;
  let heatStartMs = performance.now();
  const heatStates = new WeakMap();

  function hfClamp(v, lo, hi) { return v < lo ? lo : v > hi ? hi : v; }
  function hfFract(v) { return v - Math.floor(v); }
  function hfSmooth(e0, e1, x) {
    const t = hfClamp((x - e0) / (e1 - e0), 0, 1);
    return t * t * (3 - 2 * t);
  }
  function hfMix(a, b, t) { return a + (b - a) * t; }
  function hfHash(x, y) {
    let px = hfFract(x * 123.34);
    let py = hfFract(y * 456.21);
    const d = px * (px + 45.32) + py * (py + 45.32);
    px += d;
    py += d;
    return hfFract(px * py);
  }
  function hfNoise(x, y) {
    const ix = Math.floor(x);
    const iy = Math.floor(y);
    let fx = x - ix;
    let fy = y - iy;
    fx = fx * fx * (3 - 2 * fx);
    fy = fy * fy * (3 - 2 * fy);
    const a = hfHash(ix, iy);
    const b = hfHash(ix + 1, iy);
    const c = hfHash(ix, iy + 1);
    const d = hfHash(ix + 1, iy + 1);
    return hfMix(hfMix(a, b, fx), hfMix(c, d, fx), fy);
  }
  function hfFbm(x0, y0) {
    let x = x0, y = y0, v = 0, a = 0.54;
    for (let i = 0; i < 4; i++) {
      v += a * hfNoise(x, y);
      const nx = (0.82 * x + 0.57 * y) * 1.88 + 8.17;
      const ny = (-0.57 * x + 0.82 * y) * 1.88 + 8.17;
      x = nx; y = ny; a *= 0.5;
    }
    return v;
  }

  function drawHeatPill(canvas, tSec, st) {
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    const w = canvas.width;
    const h = canvas.height;
    if (!st.img) st.img = ctx.createImageData(w, h);
    const data = st.img.data;
    const aspect = w / h;
    const halfH = h * 0.5;
    const halfSpan = w * 0.5 - halfH;
    const hover = st.hover;
    const t = tSec * (0.42 + hover * 0.28);
    const pxP = (st.ptrX - 0.5) * aspect;
    const pyP = st.ptrY - 0.5;
    const shade = st.pressed ? 0.86 : 1.0;

    for (let iy = 0; iy < h; iy++) {
      const fy = iy + 0.5;
      const uvY = 1.0 - fy / h;
      const py = uvY - 0.5;
      const dyC = fy - halfH;
      const absDy = dyC < 0 ? -dyC : dyC;
      for (let ix = 0; ix < w; ix++) {
        const fx = ix + 0.5;
        const dxC = fx - w * 0.5;
        const absDx = dxC < 0 ? -dxC : dxC;
        const qx = absDx > halfSpan ? absDx - halfSpan : 0;
        const sdf = Math.sqrt(qx * qx + absDy * absDy) - (halfH - 0.5);

        const uvX = fx / w;
        const px = (uvX - 0.5) * aspect;
        const wx = hfFbm(px * 0.95 + t * 0.45, py * 0.95 - t * 0.32);
        const wy = hfFbm(px * 1.15 - t * 0.28 + 4.7, py * 1.15 + t * 0.42 + 4.7);
        const fpx = px * 0.72 + wx * 1.65 + 0.1 * t;
        const fpy = py * 0.72 + wy * 1.65 - 0.55 * t;
        const s1 = Math.sin(fpx * 3.8 + wx * 1.8);
        const s2 = Math.sin(fpy * 4.4 - wy * 1.5 + t * 0.4);
        const caustic = Math.abs(s1 + s2) * 0.5;
        const cPow = Math.pow(hfClamp(caustic, 0, 1), 1.55);
        const field = cPow * 0.62 + hfFbm(fpx, fpy) * 0.34;

        const dpx = px - pxP;
        const dpy = py - pyP;
        const ptrHeat = Math.exp(-(dpx * dpx + dpy * dpy) * 2.2) * (0.22 + hover * 0.48);

        const edgeNorm = Math.abs(sdf) / h;
        const rim = Math.exp(-edgeNorm * 8.5) * (0.18 + hover * 0.24);
        const cx = px * 0.55;
        const centerLen = Math.sqrt(cx * cx + py * py);
        const centerCalm = hfSmooth(0.78, 0.14, centerLen);
        const heat = hfClamp(field * (0.50 + hover * 0.32) + ptrHeat + rim - centerCalm * 0.16, 0, 1);

        const t1 = hfSmooth(0.08, 0.36, heat);
        const t2 = hfSmooth(0.32, 0.58, heat);
        const t3 = hfSmooth(0.54, 0.78, heat);
        const t4 = hfSmooth(0.74, 0.98, heat);
        let r = hfMix(0.075, 0.16, t1);
        let g = hfMix(0.078, 0.24, t1);
        let b = hfMix(0.095, 0.44, t1);
        r = hfMix(r, 0.46, t2); g = hfMix(g, 0.20, t2); b = hfMix(b, 0.34, t2);
        r = hfMix(r, 0.86, t3); g = hfMix(g, 0.48, t3); b = hfMix(b, 0.22, t3);
        r = hfMix(r, 0.24, t4); g = hfMix(g, 0.52, t4); b = hfMix(b, 0.92, t4);

        const grain = (hfHash(ix, iy) - 0.5) * 0.032;
        const topSpec = sdf < 0 && sdf > -1.8 && dyC < 0 ? 0.18 * (1 - (-sdf) / 1.8) : 0;
        const edgeRing = sdf < 0 && sdf > -1.1 ? 0.09 : 0;
        const boost = topSpec + edgeRing;
        const textScrim = 1.0 - 0.24 * centerCalm;
        const off = (iy * w + ix) * 4;
        data[off]     = hfClamp((r * textScrim + grain) * shade + boost, 0, 1) * 255 | 0;
        data[off + 1] = hfClamp((g * textScrim + grain) * shade + boost, 0, 1) * 255 | 0;
        data[off + 2] = hfClamp((b * textScrim + grain) * shade + boost, 0, 1) * 255 | 0;
        data[off + 3] = 255;
      }
    }
    ctx.putImageData(st.img, 0, 0);
  }

  function stopHeatPills() {
    if (heatRaf) { cancelAnimationFrame(heatRaf); heatRaf = 0; }
  }

  function mountHeatPills() {
    stopHeatPills();
    const btns = Array.from(document.querySelectorAll('.login-btn.primary'));
    if (!btns.length) return;
    const canvases = [];
    for (const btn of btns) {
      let c = btn.querySelector('.heat-pill-canvas');
      if (!c) {
        c = document.createElement('canvas');
        c.className = 'heat-pill-canvas';
        c.width = 112;
        c.height = 22;
        btn.prepend(c);
      }
      const st = { ptrX: 0.5, ptrY: 0.5, hover: 0, targetHover: 0, pressed: false, img: null };
      heatStates.set(c, st);
      btn.onpointerenter = () => { st.targetHover = 1; };
      btn.onpointerleave = () => { st.targetHover = 0; st.pressed = false; };
      btn.onpointermove = (ev) => {
        const rect = btn.getBoundingClientRect();
        if (rect.width > 0 && rect.height > 0) {
          st.ptrX = hfClamp((ev.clientX - rect.left) / rect.width, 0, 1);
          st.ptrY = hfClamp(1 - (ev.clientY - rect.top) / rect.height, 0, 1);
        }
      };
      btn.onpointerdown = () => { st.pressed = true; };
      btn.onpointerup = () => { st.pressed = false; };
      canvases.push(c);
    }

    const tick = (now) => {
      if (session || !canvases.length || !document.body.contains(canvases[0])) {
        heatRaf = 0;
        return;
      }
      if (!document.hidden) {
        const tSec = (now - heatStartMs) * 0.001;
        for (const c of canvases) {
          const st = heatStates.get(c);
          if (!st) continue;
          st.hover += (st.targetHover - st.hover) * 0.12;
          drawHeatPill(c, tSec, st);
        }
      }
      heatRaf = requestAnimationFrame(tick);
    };
    heatRaf = requestAnimationFrame(tick);
  }

  function render() {
    applyTheme();
    appEl.innerHTML = session ? renderApp() : renderLogin();
    bindEvents();
    if (!session) mountHeatPills();
    else stopHeatPills();
    renderToastOnly();
  }

  function bindEvents() {
    if (!session) {
      const btnLangTrigger = document.getElementById('btn-lang-trigger');
      if (btnLangTrigger) {
        btnLangTrigger.onclick = (ev) => {
          ev.stopPropagation();
          showLangMenu = !showLangMenu;
          render();
        };
      }
      document.querySelectorAll('[data-set-lang]').forEach((el) => {
        el.onclick = (ev) => {
          ev.stopPropagation();
          lang = el.dataset.setLang;
          localStorage.setItem(LANG_KEY, lang);
          showLangMenu = false;
          render();
        };
      });
      if (showLangMenu) {
        const closeMenu = (ev) => {
          const wrap = document.getElementById('lang-wrap');
          if (wrap && !wrap.contains(ev.target)) {
            showLangMenu = false;
            document.removeEventListener('click', closeMenu);
            render();
          }
        };
        setTimeout(() => document.addEventListener('click', closeMenu, { once: true }), 0);
      }
      document.querySelectorAll('[data-ltab]').forEach((el) => {
        el.onclick = () => {
          loginTopTab = el.dataset.ltab;
          loginStatus = '';
          if (loginTopTab === 'qr') startQrLogin();
          else { stopQrPolling(); render(); }
        };
      });
      const btnQrRef = document.getElementById('btn-qr-refresh');
      if (btnQrRef) btnQrRef.onclick = startQrLogin;

      document.querySelectorAll('[data-lmode]').forEach((el) => {
        el.onclick = () => {
          loginMode = el.dataset.lmode;
          loginStatus = '';
          render();
        };
      });
      const btnDesktop = document.getElementById('btn-desktop-login');
      if (btnDesktop) btnDesktop.onclick = loginWithDesktopBridge;

      const btnExt = document.getElementById('btn-ext-login');
      if (btnExt) btnExt.onclick = loginWithKChatExtension;

      const btnUnlock = document.getElementById('btn-unlock-login');
      const inUnlockPw = document.getElementById('in-unlock-pw');
      if (btnUnlock && inUnlockPw) {
        btnUnlock.onclick = () => loginWithLocalPassword(inUnlockPw.value);
        inUnlockPw.onkeydown = (ev) => {
          if (ev.key === 'Enter' && !ev.isComposing) loginWithLocalPassword(inUnlockPw.value);
        };
      }
      const btnForget = document.getElementById('btn-forget-local');
      if (btnForget) {
        btnForget.onclick = () => {
          if (!window.confirm(tr('确认清除浏览器中保存的加密密钥？（请确保已备份 .kcb 文件）', 'Forget local encrypted key? Ensure your .kcb backup is safe.'))) return;
          saveLocalWallet(null);
          loginMode = 'import_kcb';
          loginStatus = '';
          render();
        };
      }

      const fileInput = document.getElementById('in-kcb-file');
      const btnBrowse = document.getElementById('btn-kcb-browse');
      const fileDisp = document.getElementById('kcb-file-display');
      if (fileInput) {
        const openPicker = () => fileInput.click();
        if (btnBrowse) btnBrowse.onclick = openPicker;
        if (fileDisp) fileDisp.onclick = openPicker;
        fileInput.onchange = () => {
          selectedKcbFile = fileInput.files?.[0] || null;
          render();
        };
      }
      const btnKcb = document.getElementById('btn-kcb-login');
      const inKcbPw = document.getElementById('in-kcb-pw');
      if (btnKcb) {
        const runKcb = () => loginWithKcbImport(selectedKcbFile, inKcbPw?.value || '', inKcbPw?.value || '');
        btnKcb.onclick = runKcb;
        if (inKcbPw) inKcbPw.onkeydown = (ev) => { if (ev.key === 'Enter' && !ev.isComposing) runKcb(); };
      }

      const btnPriv = document.getElementById('btn-priv-login');
      if (btnPriv) {
        btnPriv.onclick = () => {
          const hex = document.getElementById('in-priv-hex')?.value || '';
          const pw = document.getElementById('in-priv-pw')?.value || '';
          loginWithPrivateKeyImport(hex, pw);
        };
      }

      const btnCreate = document.getElementById('btn-create-login');
      if (btnCreate) {
        btnCreate.onclick = () => {
          const pw1 = document.getElementById('in-new-pw1')?.value || '';
          const pw2 = document.getElementById('in-new-pw2')?.value || '';
          createAndLoginLocalWallet(pw1, pw2);
        };
      }
      return;
    }

    document.querySelectorAll('[data-nav]').forEach((el) => {
      el.onclick = async () => {
        navTab = el.dataset.nav;
        render();
        if (navTab === 'contacts') {
          await refreshContacts();
          render();
        } else if (navTab === 'wallet') {
          await refreshWallet();
        }
      };
    });

    document.querySelectorAll('[data-filter]').forEach((el) => {
      el.onclick = () => {
        filterTab = el.dataset.filter;
        render();
      };
    });

    const searchEl = document.getElementById('conv-search');
    if (searchEl) {
      searchEl.oninput = () => {
        searchQuery = searchEl.value;
        render();
      };
    }

    document.querySelectorAll('[data-conv-id]').forEach((el) => {
      el.onclick = async () => {
        activeConv = {
          target_id: el.dataset.convId,
          channel_type: Number(el.dataset.convType) || 1,
          name: el.dataset.convName,
        };
        messages = [];
        render();
        await refreshMessages(true);
      };
    });

    document.querySelectorAll('[data-start-chat]').forEach((el) => {
      el.onclick = async () => {
        activeConv = {
          target_id: el.dataset.startChat,
          channel_type: Number(el.dataset.chatType) || 1,
          name: el.dataset.chatName,
        };
        navTab = 'chats';
        messages = [];
        render();
        await refreshMessages(true);
      };
    });

    document.querySelectorAll('[data-accept-friend]').forEach((el) => {
      el.onclick = async () => {
        try {
          await api('/kchat/v1/friends/confirm', { method: 'POST', body: { sponsor_id: el.dataset.acceptFriend, is_agree: true } });
          showToast('已同意好友申请');
          await refreshContacts();
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    });

    document.querySelectorAll('[data-claim-rp]').forEach((el) => {
      el.onclick = async () => {
        const pid = el.dataset.claimRp;
        if (!pid) return;
        try {
          await api(`/kchat/v1/pay/red-packets/${encodeURIComponent(pid)}/claim`, { method: 'POST', body: {} });
          showToast('红包领取成功！');
        } catch (e) {
          showToast(e.message);
        }
      };
    });

    document.querySelectorAll('[data-accept-tx]').forEach((el) => {
      el.onclick = async () => {
        const tid = el.dataset.acceptTx;
        if (!tid) return;
        try {
          await api(`/kchat/v1/pay/transfers/${encodeURIComponent(tid)}/accept`, { method: 'POST', body: {} });
          showToast('已确认收款！');
        } catch (e) {
          showToast(e.message);
        }
      };
    });

    const msgInput = document.getElementById('msg-input');
    const btnSend = document.getElementById('btn-send');
    if (msgInput && btnSend) {
      const doSend = async () => {
        const val = msgInput.value;
        if (!val.trim()) return;
        msgInput.value = '';
        try {
          await sendTextMessage(val);
        } catch (e) {
          showToast(e.message);
        }
      };
      btnSend.onclick = doSend;
      msgInput.onkeydown = (ev) => {
        if (ev.key === 'Enter' && !ev.shiftKey && !ev.isComposing) {
          ev.preventDefault();
          doSend();
        }
      };
    }

    const btnTheme = document.getElementById('btn-theme');
    if (btnTheme) {
      btnTheme.onclick = () => {
        theme = theme === 'dark' ? 'light' : 'dark';
        render();
      };
    }

    const btnLogout = document.getElementById('btn-logout');
    if (btnLogout) {
      btnLogout.onclick = async () => {
        await api('/kchat/v1/auth/logout', { method: 'POST', body: {} }).catch(() => {});
        stopPolling();
        saveSession(null);
        conversations = [];
        messages = [];
        activeConv = null;
        render();
      };
    }

    const btnRefWallet = document.getElementById('btn-refresh-wallet');
    if (btnRefWallet) btnRefWallet.onclick = refreshWallet;

    const btnQuickGroup = document.getElementById('btn-quick-group');
    if (btnQuickGroup) btnQuickGroup.onclick = () => { modal = 'create_group'; render(); };
    const btnAddFriend = document.getElementById('btn-open-add-friend');
    if (btnAddFriend) btnAddFriend.onclick = () => { modal = 'add_friend'; render(); };
    const btnCreateGroup = document.getElementById('btn-open-create-group');
    if (btnCreateGroup) btnCreateGroup.onclick = () => { modal = 'create_group'; render(); };
    const btnOpenPay = document.getElementById('btn-open-pay');
    if (btnOpenPay) btnOpenPay.onclick = () => { modal = 'pay'; render(); };

    const modalClose = document.getElementById('modal-close');
    const modalBg = document.getElementById('modal-bg');
    if (modalClose) modalClose.onclick = () => { modal = null; render(); };
    if (modalBg) modalBg.onclick = (e) => { if (e.target === modalBg) { modal = null; render(); } };

    const afSubmit = document.getElementById('af-submit');
    if (afSubmit) {
      afSubmit.onclick = async () => {
        const fid = document.getElementById('af-input').value.trim();
        if (!fid) return;
        try {
          await api('/kchat/v1/friends/apply', { method: 'POST', body: { friend_id: fid } });
          modal = null;
          showToast('好友申请已发送');
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }

    const cgSubmit = document.getElementById('cg-submit');
    if (cgSubmit) {
      cgSubmit.onclick = async () => {
        const gname = document.getElementById('cg-name').value.trim();
        const mems = document.getElementById('cg-members').value.split(',').map((s) => s.trim()).filter(Boolean);
        if (!gname) return;
        try {
          await api('/kchat/v1/groups/add', { method: 'POST', body: { group_name: gname, member_ids: mems } });
          modal = null;
          showToast('群聊创建成功');
          await Promise.all([refreshConversations(), refreshContacts()]);
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }

    const pmRp = document.getElementById('pm-rp');
    const pmTx = document.getElementById('pm-tx');
    if (pmRp) pmRp.onclick = () => { payMode = 'redpacket'; render(); };
    if (pmTx) pmTx.onclick = () => { payMode = 'transfer'; render(); };

    const paySubmit = document.getElementById('pay-submit');
    if (paySubmit) {
      paySubmit.onclick = async () => {
        if (!activeConv) return;
        const asset = document.getElementById('pay-asset').value;
        const amt = parseFloat(document.getElementById('pay-amt').value || '0');
        const memo = document.getElementById('pay-memo').value.trim();
        if (!amt || amt <= 0) {
          showToast('请输入有效金额');
          return;
        }
        const scale = asset === 'ETH' ? 1e8 : 1e6;
        const minor = Math.round(amt * scale);
        const clientTxId = 'web-' + Date.now() + '-' + Math.random().toString(36).slice(2, 8);
        try {
          if (payMode === 'redpacket') {
            await api('/kchat/v1/pay/red-packets', {
              method: 'POST',
              body: {
                target_id: activeConv.target_id,
                channel_type: activeConv.channel_type,
                asset,
                total_minor: minor,
                total_count: 1,
                greeting: memo || '恭喜发财，大吉大利',
                client_tx_id: clientTxId,
              },
            });
          } else {
            await api('/kchat/v1/pay/transfers', {
              method: 'POST',
              body: {
                recipient_id: activeConv.target_id,
                asset,
                amount_minor: minor,
                memo,
                client_tx_id: clientTxId,
              },
            });
          }
          modal = null;
          showToast(payMode === 'redpacket' ? '红包已发出！' : '转账已发起！');
          await refreshMessages(true);
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
  }

  render();
  if (session) bootstrapAuthed();
})();
