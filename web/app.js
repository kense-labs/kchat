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

  const AVATAR_COLORS = ['#245bc4', '#08776d', '#7142b6', '#2762cc', '#955a08', '#b93c67', '#217a53', '#7844c4'];
  const portraitCache = new Map(); // key -> dataUrl | 'loading' | ''
  const friendMap = new Map(); // user_id -> { display_name, nickname, avatar }

  let session = loadSession();
  let theme = localStorage.getItem(THEME_KEY) || 'light';
  let accent = localStorage.getItem('kchat_web_accent_v1') || 'neutral'; // neutral | blue | violet | teal | rose | amber
  const ACCENT_OPTS = [
    { id: 'neutral', color: '#1a1a1a', zh: '墨黑', en: 'Ink' },
    { id: 'blue', color: '#336fff', zh: '蓝色', en: 'Blue' },
    { id: 'violet', color: '#7142b6', zh: '紫色', en: 'Violet' },
    { id: 'teal', color: '#08776d', zh: '青色', en: 'Teal' },
    { id: 'rose', color: '#b93c67', zh: '玫红', en: 'Rose' },
    { id: 'amber', color: '#955a08', zh: '琥珀', en: 'Amber' },
  ];
  const DESKTOP_EMOJIS = [
    ['🙂','微笑 smile'],['🥺','委屈 please'],['😍','爱心喜欢 love'],['😳','发呆惊讶 blush'],['😎','酷墨镜 cool'],['😭','大哭 cry'],['😌','害羞安心 calm'],['🤐','闭嘴 zip'],['😴','睡觉 sleep'],['😫','大哭累 tired'],
    ['😰','冷汗 sweat'],['😡','生气 angry'],['😉','眨眼 wink'],['😁','呲牙笑 grin'],['🤫','嘘 quiet'],['🙁','难过 sad'],['🙄','白眼 roll'],['😆','大笑 laugh'],['🥲','含泪笑 tear'],['🫢','捂嘴惊讶 gasp'],
    ['😊','开心微笑 happy'],['😮','惊讶 wow'],['🤔','思考疑问 think'],['😒','无语 bored'],['😤','生气气愤 angry'],['😄','开心大笑 smile'],['😇','天使 angel'],['🤣','笑哭 lol'],['🤯','震惊 shock'],['🤨','疑问 doubt'],
    ['😵','晕 dizzy'],['😱','惊恐 scream'],['💀','骷髅 skull'],['😔','失落 sad'],['🤗','拥抱 hug'],['😅','汗笑 sweat'],['😧','担心 worry'],['🥱','困 yawn'],['😬','尴尬 awkward'],['😚','亲亲 kiss'],
    ['😏','坏笑 smirk'],['😑','无语 blank'],['😢','流泪 cry'],['😋','美味 yum'],['😘','飞吻 kiss'],['😥','伤心泪 tear'],['😀','笑 smile'],['😷','口罩 mask'],['😲','惊讶 surprise'],['😂','笑哭 joy'],
    ['😨','害怕 scared'],['😞','难过 sad'],['😩','累 tired'],['🧐','观察 look'],['🤦','捂脸 facepalm'],['😜','吐舌 wink'],['😐','无语 neutral'],['😪','困 sleep'],['🤤','流口水 hungry'],['🥳','庆祝 party'],
    ['👍','赞棒好 thumbs up like'],['👌','好的 ok'],['👏','鼓掌 clap'],['🙏','谢谢祈祷 thanks'],['🙌','举手庆祝 cheer'],['✌️','胜利耶 peace'],['👋','再见 hi wave'],['💪','加油肌肉 strong'],['👊','拳头 fist'],['🤞','好运 luck'],
    ['😈','恶魔 devil'],['🤩','崇拜星星 star'],['🥰','喜欢爱 love'],['😻','猫爱 cat'],['😹','猫笑哭 cat'],['🙈','捂脸 monkey'],['🐶','狗 dog'],['🐱','猫 cat'],['🐼','熊猫 panda'],['🐰','兔子 rabbit'],
    ['❤️','红心爱 heart'],['💔','心碎 broken'],['💕','心爱 love'],['💯','满分 100'],['🔥','火 hot fire'],['🌹','玫瑰花 rose'],['🌞','太阳 sun'],['🌙','月亮 moon'],['⭐','星星 star'],['🌈','彩虹 rainbow'],
    ['🎉','庆祝礼花 party'],['🎁','礼物 gift'],['🎂','生日蛋糕 cake'],['🍰','蛋糕 cake'],['🍻','啤酒干杯 beer'],['☕','咖啡 coffee'],['🍉','西瓜 melon'],['🍎','苹果 apple'],['🍔','汉堡 burger'],['🍕','披萨 pizza'],
    ['💡','灯泡 idea'],['🚀','火箭 rocket'],['🏆','奖杯 trophy'],['⚡','闪电 lightning'],['✅','对勾 ok'],['❌','错误 no'],['❓','问号 question'],['💬','消息 chat'],['📌','置顶 pin'],['⏰','闹钟 clock'],
    ['🥹','感动泪目 holding tears'],['🫠','融化尴尬 melting'],['🫡','敬礼收到 salute'],['🤭','偷笑 giggle'],['🤓','极客 nerd'],['🤪','搞怪 zany'],['🤑','财迷 money'],['🤠','牛仔 cowboy'],['🤡','小丑 clown'],['🤖','机器人 bot'],
    ['👎','踩 thumbs down'],['🤝','握手 handshake'],['🫶','比心 heart hands'],['👀','围观 eyes'],['🤷','摊手 shrug'],['🧠','大脑 brain'],['✨','闪亮 sparkles'],['💎','钻石 diamond'],['👑','皇冠 crown'],['🧧','红包 red packet'],
    ['💰','钱袋 money'],['💻','电脑 laptop'],['📱','手机 phone'],['📈','上涨 chart'],['🔒','安全 lock'],['🔑','钥匙 key'],['🐛','缺陷 bug'],['📦','发布 package'],['🎵','音乐 music'],['🌟','闪耀 star'],
  ];
  let emojiOpen = false;
  let emojiTab = 1; // 0: search, 1: all, 2: favorites, 3: edit favorites
  let emojiQuery = '';
  let recentEmojis = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_recent_emoji') || '[]'); } catch { return []; } })();
  let favEmojis = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_fav_emoji') || '["👍","😂","❤️","🔥","🎉","🙏","👌","🚀"]'); } catch { return ['👍','😂','❤️','🔥']; } })();
  let inspectorOpen = false;
  let editingRemark = false;
  let confirmRemoveFriend = '';
  let chatSearchOpen = false;
  let chatSearchQuery = '';
  let replyTarget = null; // { sender, text }
  let editTarget = null; // { mid, text }
  let loadingOlder = false;
  let noMoreOlder = false;
  let openPayCard = null; // { kind: 'redpacket'|'transfer', id, title, subtitle, amount, asset, sender }
  let forwardText = '';
  let profilePopoverOpen = false;
  let sidebarWidth = (() => { const v = Number(localStorage.getItem('kchat_web_sidebar_w')); return v >= 210 && v <= 420 ? v : 256; })();
  let composerHeight = (() => { const v = Number(localStorage.getItem('kchat_web_composer_h')); return v >= 96 && v <= 340 ? v : 112; })();

  function applyLayoutVars() {
    document.documentElement.style.setProperty('--sidebar-w', `${sidebarWidth}px`);
    document.documentElement.style.setProperty('--composer-h', `${composerHeight}px`);
  }
  applyLayoutVars();

  let ctxMenu = null; // { kind: 'conv'|'msg', x, y, ... }
  let reactPickerMid = ''; // non-empty when emoji-popover is picking a reaction for a message
  const msgTranslations = new Map(); // msg_id -> { loading, text, error }
  let msgReactions = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_reactions_v1') || '{}'); } catch { return {}; } })();
  let msgFavs = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_favs_v1') || '{}'); } catch { return {}; } })();
  let msgPins = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_pins_v1') || '{}'); } catch { return {}; } })();
  let convDrafts = (() => { try { return JSON.parse(localStorage.getItem('kchat_web_drafts_v1') || '{}'); } catch { return {}; } })();
  let netOffline = typeof navigator !== 'undefined' && navigator.onLine === false;
  window.addEventListener('online', () => { netOffline = false; scheduleRender(); });
  window.addEventListener('offline', () => { netOffline = true; scheduleRender(); });
  let fontScale = localStorage.getItem('kchat_web_font_scale') || 'default'; // small | default | large
  let compactDensity = localStorage.getItem('kchat_web_compact') === '1';
  let mobileEditingNick = false;

  function applyDisplayPrefs() {
    document.documentElement.dataset.fontScale = fontScale;
    document.documentElement.dataset.density = compactDensity ? 'compact' : 'default';
  }
  applyDisplayPrefs();

  let lightboxUrl = '';
  let mergeViewer = null; // { title, items }
  let confirmClearHistory = false;
  let uploadingFile = false;

  function formatFileSize(bytes) {
    const n = Number(bytes || 0);
    if (!n) return '';
    if (n >= 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
    if (n >= 1024) return `${Math.round(n / 1024)} KB`;
    return `${n} B`;
  }

  async function uploadAndSendFile(file) {
    if (!file || !activeConv || uploadingFile) return;
    if (file.size > 20 * 1024 * 1024) {
      showToast(tr('文件不能超过 20MB', 'File must be under 20MB'));
      return;
    }
    uploadingFile = true;
    showToast(tr('正在上传…', 'Uploading…'));
    try {
      const cred = await api('/kchat/v1/file_cred');
      const upUrl = cred?.upload_url;
      const dlUrl = cred?.download_url;
      if (!upUrl || !dlUrl) throw new Error(tr('获取上传凭证失败', 'Failed to get upload URL'));
      const buf = await file.arrayBuffer();
      const upRes = await fetch(upUrl, {
        method: 'POST',
        headers: {
          Authorization: session.authorization,
          'x-kchat-app': session.appKey,
          'Content-Type': file.type || 'application/octet-stream',
        },
        body: buf,
      });
      if (!upRes.ok) throw new Error(tr('文件上传失败', 'Upload failed'));
      const isImg = /^image\//i.test(file.type || '') || /\.(png|jpe?g|gif|webp)$/i.test(file.name || '');
      const msgType = isImg ? 'kchat:img' : 'kchat:file';
      const msgContent = isImg
        ? JSON.stringify({ url: dlUrl, name: file.name || 'image.png', size: file.size })
        : JSON.stringify({ url: dlUrl, name: file.name || 'file', size: file.size, type: file.type || '' });
      await api('/kchat/v1/web/messages/send', {
        method: 'POST',
        body: {
          target_id: activeConv.target_id,
          channel_type: activeConv.channel_type,
          msg_type: msgType,
          msg_content: msgContent,
        },
      });
      await Promise.all([refreshMessages(true), refreshConversations()]);
      render();
    } catch (e) {
      showToast(e.message || tr('发送失败', 'Send failed'));
    } finally {
      uploadingFile = false;
    }
  }

  let multiSelectMode = false;
  const multiSelected = new Set();

  function saveMsgMetaLocal() {
    try {
      localStorage.setItem('kchat_web_reactions_v1', JSON.stringify(msgReactions));
      localStorage.setItem('kchat_web_favs_v1', JSON.stringify(msgFavs));
      localStorage.setItem('kchat_web_pins_v1', JSON.stringify(msgPins));
    } catch {}
  }

  function toggleReaction(mid, emoji) {
    if (!mid || !emoji) return;
    const cur = msgReactions[mid] ? { ...msgReactions[mid] } : {};
    if (cur[emoji]) delete cur[emoji];
    else cur[emoji] = 1;
    if (Object.keys(cur).length === 0) delete msgReactions[mid];
    else msgReactions[mid] = cur;
    saveMsgMetaLocal();
    render();
  }

  async function translateMessage(mid, text) {
    if (!mid || !text) return;
    const existing = msgTranslations.get(mid);
    if (existing && !existing.loading) {
      msgTranslations.delete(mid);
      render();
      return;
    }
    msgTranslations.set(mid, { loading: true, text: '' });
    render();
    try {
      const hasCjk = /[\u4e00-\u9fff]/.test(text);
      const targetLang = lang === 'en' ? 'en' : (hasCjk ? 'en' : 'zh-CN');
      const sourceLang = hasCjk ? 'zh-CN' : 'en';
      const url = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(text.slice(0, 500))}&langpair=${encodeURIComponent(`${sourceLang}|${targetLang}`)}`;
      const res = await fetch(url);
      const json = await res.json();
      const translated = json?.responseData?.translatedText || '';
      if (!translated) throw new Error(tr('翻译失败', 'Translation failed'));
      msgTranslations.set(mid, { loading: false, text: translated });
      render();
    } catch (e) {
      msgTranslations.delete(mid);
      showToast(e.message || tr('翻译失败', 'Translation failed'));
      render();
    }
  }
  let editingGroupName = false;
  let editingGroupNick = false;
  let confirmLeaveGroup = false;
  let mobileInChat = false;
  let mobileInContactDetail = false;
  const blockedSet = new Set();
  const onlineSet = new Set();
  let lastOnlineSig = '';
  let lastContactsSyncMs = 0;
  let lastWalletSyncMs = 0;
  const groupMembersCache = new Map(); // group_id -> Array<{user_id, nickname, display_name, avatar}> | 'loading'
  const groupPickIds = new Set();
  let navTab = 'chats'; // chats | contacts | wallet
  let filterTab = 'all'; // all | unread | groups
  let searchQuery = '';
  let conversations = [];
  let activeConv = null; // { target_id, channel_type, name }
  let messages = [];
  let friends = [];
  let groups = [];
  let friendApps = [];
  let myFriendApps = [];
  let userSearchResults = [];
  let userSearchQuery = '';
  let memberSearchQuery = '';
  let ledgerFilterAsset = 'ALL';
  let walletData = null;
  let walletRefreshing = false;
  let modal = null; // null | 'add_friend' | 'create_group' | 'pay'
  let payMode = 'redpacket'; // redpacket | transfer
  let payAsset = 'USDT';
  let payRpKind = 'lucky'; // lucky | equal
  let quickMenuOpen = false;
  let contactsTab = 'friends'; // friends | groups | requests | add
  let contactsSearch = '';
  let selectedContact = null; // { kind: 'friend'|'group', id }
  let settingsPage = 0; // 0..8 matching Desktop 9-section settings
  let sendWithCtrlEnter = localStorage.getItem('kchat_web_ctrl_enter') === '1';
  let reduceMotion = localStorage.getItem('kchat_web_reduce_motion') === '1';
  if (reduceMotion) document.documentElement.dataset.reduceMotion = '1';
  const groupMetaCache = new Map();
  let editingGroupAnn = false;
  let confirmDissolveGroup = false;
  const annDismissed = new Set();
  const invitePickIds = new Set();
  let voiceRecording = false;
  let mediaRec = null;
  let voiceChunks = [];
  let mobPlusOpen = false;
  let mobVoiceMode = false;
  let mentionQuery = null; // null | string when '@' triggered in group
  let forwardMergeIds = null; // null | string[] for true merge-forward
  let lightboxRot = 0;
  let lightboxZoom = false;
  let unreadAnchorMid = '';
  let pendingUnreadCount = 0;
  const settledPayMap = {}; // id -> label
  const prevUnreadByConv = new Map();
  let draftTrOpen = false;
  let draftTrLang = 'en'; // en | zh-CN | fa
  let draftTrResult = '';
  let draftTrBusy = false;
  let reactDetailMid = '';
  let readDetailMsg = null;
  let playingVoiceId = '';
  let activeVoiceAudio = null;
  let activeSessions = null;
  let sessionsLoading = false;
  let notifSound = localStorage.getItem('kchat_web_sound') !== '0';
  let notifDnd = localStorage.getItem('kchat_web_dnd') === '1';
  let notifHidePreview = localStorage.getItem('kchat_web_hide_prev') === '1';
  let dirMode = localStorage.getItem('kchat_web_dir') || 'auto'; // auto | ltr | rtl
  let lastRttMs = null;
  let micDevices = [];
  let selectedMicId = localStorage.getItem('kchat_web_mic_id') || '';

  function playNotifChime() {
    try {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) return;
      const ctx = new Ctx();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(880, ctx.currentTime);
      osc.frequency.exponentialRampToValueAtTime(1320, ctx.currentTime + 0.12);
      gain.gain.setValueAtTime(0.08, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.22);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.23);
    } catch {}
  }

  async function refreshMicDevices() {
    if (!navigator.mediaDevices?.enumerateDevices) return;
    try {
      const list = await navigator.mediaDevices.enumerateDevices();
      micDevices = list.filter((d) => d.kind === 'audioinput');
      scheduleRender();
    } catch {}
  }

  async function uploadAvatarFile(file) {
    if (!file || !session) return;
    try {
      const cred = await api('/kchat/v1/file_cred', { method: 'POST', body: { file_name: file.name || 'avatar.png', file_size: file.size || 0 } });
      const uploadUrl = cred?.upload_url || '/kchat/files/upload';
      const fd = new FormData();
      fd.append('file', file, file.name || 'avatar.png');
      const res = await fetch(uploadUrl, {
        method: 'POST',
        headers: { Authorization: `Bearer ${session.token}`, 'X-KChat-Token': session.token },
        body: fd,
      });
      const raw = await res.json();
      const url = raw?.data?.url || raw?.url || cred?.url || '';
      if (!url) throw new Error(tr('头像上传失败', 'Avatar upload failed'));
      await api('/kchat/v1/users/update', { method: 'POST', body: { user_portrait: url, avatar: url } });
      session.avatar = url;
      saveSession(session);
      portraitCache.clear();
      showToast(tr('头像已更新', 'Avatar updated'));
      render();
    } catch (e) { showToast(e.message || tr('头像更新失败', 'Failed to update avatar')); }
  }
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
    const effTheme = theme === 'auto'
      ? (window.matchMedia?.('(prefers-color-scheme: dark)')?.matches ? 'dark' : 'light')
      : theme;
    document.documentElement.setAttribute('data-theme', effTheme);
    document.documentElement.setAttribute('data-accent', accent);
    document.documentElement.setAttribute('lang', lang === 'fa' ? 'fa' : lang === 'en' ? 'en' : 'zh-CN');
    document.documentElement.setAttribute('dir', dirMode === 'auto' ? (lang === 'fa' ? 'rtl' : 'ltr') : dirMode);
    localStorage.setItem(THEME_KEY, theme);
    localStorage.setItem('kchat_web_accent_v1', accent);
  }
  window.matchMedia?.('(prefers-color-scheme: dark)')?.addEventListener?.('change', () => {
    if (theme === 'auto') applyTheme();
  });

  function esc(s) {
    return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  }

  function avatarColor(id) {
    let h = 2166136261 >>> 0;
    const s = String(id || 'k');
    for (let i = 0; i < s.length; i++) {
      h ^= s.charCodeAt(i);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return AVATAR_COLORS[h % AVATAR_COLORS.length];
  }

  function initials(name) {
    const clean = String(name || '?').trim();
    if (!clean) return '?';
    if (/[\u4e00-\u9fff]/.test(clean)) return clean.slice(0, 2);
    return clean.slice(0, 1).toUpperCase();
  }

  function resolveConvName(c) {
    if (!c) return '';
    if (c.channel_type !== 2) {
      const f = friendMap.get(c.target_id);
      if (f?.display_name) return f.display_name;
      if (f?.nickname) return f.nickname;
    }
    return c.name || c.target_id;
  }

  function resolveAvatarRef(uid, ref, isGroup = false) {
    if (ref && String(ref).startsWith('portrait:')) return ref;
    if (!isGroup) {
      if (uid === session?.userId && session?.avatar) return session.avatar;
      const f = friendMap.get(uid);
      if (f?.avatar) return f.avatar;
    }
    return '';
  }

  function ensurePortrait(uid, ref, isGroup = false) {
    const cleanRef = resolveAvatarRef(uid, ref, isGroup);
    if (!cleanRef || !cleanRef.startsWith('portrait:') || !session) return '';
    const key = `${isGroup ? 'g' : 'u'}:${uid}:${cleanRef}`;
    const cached = portraitCache.get(key);
    if (cached && cached !== 'loading') return cached;
    if (cached === 'loading' || cached === '') return '';
    portraitCache.set(key, 'loading');
    const url = `/kchat/v1/web/portrait?uid=${encodeURIComponent(uid)}&ref=${encodeURIComponent(cleanRef)}&group=${isGroup ? '1' : '0'}`;
    fetch(url, {
      headers: { Authorization: session.authorization, 'x-kchat-app': session.appKey },
    })
      .then((r) => (r.ok ? r.arrayBuffer() : null))
      .then((buf) => {
        if (!buf || buf.byteLength < 8) {
          portraitCache.set(key, '');
          return;
        }
        const bytes = new Uint8Array(buf);
        const w = (bytes[0] << 8) | bytes[1];
        const h = (bytes[2] << 8) | bytes[3];
        if (w < 1 || h < 1 || w > 384 || h > 384 || bytes.length !== 4 + w * h * 4) {
          portraitCache.set(key, '');
          return;
        }
        const canvas = document.createElement('canvas');
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext('2d');
        const imgData = new ImageData(new Uint8ClampedArray(bytes.slice(4)), w, h);
        ctx.putImageData(imgData, 0, 0);
        portraitCache.set(key, canvas.toDataURL('image/png'));
        scheduleRender();
      })
      .catch(() => portraitCache.set(key, ''));
    return '';
  }

  function ensureGroupMembers(gid) {
    if (!gid || !session) return null;
    const cached = groupMembersCache.get(gid);
    if (Array.isArray(cached)) return cached;
    if (cached === 'loading') return null;
    groupMembersCache.set(gid, 'loading');
    api(`/kchat/v1/groups/members/list?group_id=${encodeURIComponent(gid)}`)
      .then((d) => {
        const items = Array.isArray(d?.items) ? d.items : [];
        groupMembersCache.set(gid, items);
        scheduleRender();
      })
      .catch(() => groupMembersCache.set(gid, []));
    return null;
  }

  function ensureGroupMeta(gid, force = false) {
    if (!gid || !session) return null;
    const cached = groupMetaCache.get(gid);
    if (!force && cached && cached !== 'loading') return cached;
    if (cached === 'loading') return null;
    groupMetaCache.set(gid, 'loading');
    api(`/kchat/v1/groups/getgrpannouncement?group_id=${encodeURIComponent(gid)}`)
      .then((d) => {
        groupMetaCache.set(gid, {
          content: d?.content || '',
          my_role: Number(d?.my_role || 0),
          is_mute: Number(d?.is_mute || 0),
        });
        scheduleRender();
      })
      .catch(() => groupMetaCache.set(gid, { content: '', my_role: 0, is_mute: 0 }));
    return null;
  }

  function ensureSessions(force = false) {
    if (!session) return;
    if (!force && (activeSessions !== null || sessionsLoading)) return;
    sessionsLoading = true;
    api('/kchat/v1/auth/sessions')
      .then((d) => {
        activeSessions = Array.isArray(d?.items) ? d.items : (Array.isArray(d?.sessions) ? d.sessions : []);
        sessionsLoading = false;
        scheduleRender();
      })
      .catch(() => {
        activeSessions = [];
        sessionsLoading = false;
        scheduleRender();
      });
  }

  function renderAvatarHtml(uid, name, ref, isGroup = false, sizeStyle = '', extraBadge = '') {
    const dataUrl = ensurePortrait(uid, ref, isGroup);
    if (dataUrl) {
      return `<div class="avatar" style="${sizeStyle}background:transparent"><img src="${dataUrl}" alt="" />${extraBadge}</div>`;
    }
    if (isGroup) {
      const members = ensureGroupMembers(uid);
      if (members && members.length >= 2) {
        // Exact Desktop group_avatar() pyramid formula from src/interfaces/ui.k:3330-3370
        const mSize = sizeStyle.match(/width:(\d+)px/);
        const size = mSize ? Number(mSize[1]) : 38;
        const n = Math.min(members.length, 9);
        const cols = n > 4 ? 3 : n > 1 ? 2 : 1;
        const rows = Math.ceil(n / cols);
        const first = n - (rows - 1) * cols;
        const gap = size >= 44 ? 2 : size / 24;
        const tile = (size - gap * (cols + 1)) / cols;
        const top = (size - rows * tile - (rows - 1) * gap) / 2;
        const tiles = members.slice(0, n).map((m, j) => {
          const fRec = friendMap.get(m.user_id);
          const mName = (m.user_id === session?.userId ? session.nickname : '') || fRec?.display_name || m.display_name || m.nickname || m.user_id;
          const mAv = ensurePortrait(m.user_id, m.avatar || m.user_portrait || fRec?.avatar || '', false);
          const row = j < first ? 0 : 1 + Math.floor((j - first) / cols);
          const col = j < first ? j : (j - first) % cols;
          const inset = row === 0 ? ((cols - first) * (tile + gap)) / 2 : 0;
          const left = (gap + inset + col * (tile + gap)).toFixed(1);
          const topPos = (top + row * (tile + gap)).toFixed(1);
          const rad = (tile / 7).toFixed(1);
          const fs = Math.max(8, tile * 0.54).toFixed(1);
          const posStyle = `left:${left}px;top:${topPos}px;width:${tile.toFixed(1)}px;height:${tile.toFixed(1)}px;border-radius:${rad}px;font-size:${fs}px;`;
          if (mAv) return `<div class="avatar-mosaic-cell" style="${posStyle}"><img src="${mAv}" alt="" /></div>`;
          const glyph = initials(mName).slice(0, 1);
          return `<div class="avatar-mosaic-cell" style="${posStyle}background:${avatarColor(m.user_id || mName)}">${esc(glyph)}</div>`;
        }).join('');
        return `<div class="avatar-mosaic" style="${sizeStyle}">${tiles}${extraBadge}</div>`;
      }
    }
    const label = initials(name || uid);
    const fs = label.length > 1 ? 'font-size:12px;' : '';
    return `<div class="avatar" style="${sizeStyle}${fs}background:${avatarColor(uid || name)}">${esc(label)}${extraBadge}</div>`;
  }

  const WEEKDAYS_ZH = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];
  const WEEKDAYS_EN = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  function formatTime(ms) {
    if (!ms) return '';
    const d = new Date(ms);
    const now = new Date();
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    if (d.toDateString() === now.toDateString()) return `${hh}:${mm}`;
    const diffDays = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
    if (diffDays === 1) return tr('昨天', 'Yesterday', 'دیروز');
    if (diffDays > 1 && diffDays < 7) return lang === 'en' ? WEEKDAYS_EN[d.getDay()] : WEEKDAYS_ZH[d.getDay()];
    return `${d.getMonth() + 1}/${d.getDate()}`;
  }

  function formatClock(ms) {
    if (!ms) return '';
    const d = new Date(ms);
    return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  }

  function formatDividerTime(ms) {
    if (!ms) return '';
    const d = new Date(ms);
    const now = new Date();
    const clk = formatClock(ms);
    if (d.toDateString() === now.toDateString()) return clk;
    const diffDays = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
    if (diffDays === 1) return `${tr('昨天', 'Yesterday', 'دیروز')} ${clk}`;
    if (diffDays > 1 && diffDays < 7) return `${lang === 'en' ? WEEKDAYS_EN[d.getDay()] : WEEKDAYS_ZH[d.getDay()]} ${clk}`;
    return `${d.getMonth() + 1}/${d.getDate()} ${clk}`;
  }

  function highlightText(raw, q) {
    const safe = esc(raw);
    if (!q) return safe;
    const rx = new RegExp(`(${q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')})`, 'gi');
    return safe.replace(rx, '<mark class="chat-search-mark">$1</mark>');
  }

  function formatBubbleHtml(raw, searchQ) {
    const str = String(raw ?? '');
    let quoteBlock = '';
    let rest = str;
    const qm = rest.match(/^「([^」\n]{1,40}):\s*([^」\n]{1,120})」\n([\s\S]*)$/);
    if (qm) {
      quoteBlock = `<div class="msg-quote-card" data-jump-quote="${esc(qm[2].slice(0, 32))}"><strong>${esc(qm[1])}</strong>: ${esc(qm[2])}</div>`;
      rest = qm[3];
    }
    const parts = rest.split(/```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)```/g);
    let outHtml = '';
    for (let i = 0; i < parts.length; i += 3) {
      let txt = esc(parts[i] || '');
      txt = txt.replace(/`([^`\n]+)`/g, '<code>$1</code>');
      txt = txt.replace(/\*\*([^*\n]+)\*\*/g, '<strong>$1</strong>');
      txt = txt.replace(/~~([^~\n]+)~~/g, '<del>$1</del>');
      txt = txt.replace(/(^|\s)(@[\w\u4e00-\u9fa5.-]{1,24})/g, '$1<span class="msg-mention">$2</span>');
      txt = txt.replace(/(https?:\/\/[^\s<>"']+)/g, '<a href="$1" target="_blank" rel="noreferrer">$1</a>');
      if (searchQ) {
        const rx = new RegExp(`(${searchQ.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')})`, 'gi');
        txt = txt.replace(/>([^<]+)</g, (m, t) => `>${t.replace(rx, '<mark class="chat-search-mark">$1</mark>')}<`);
        if (!txt.includes('<')) txt = txt.replace(rx, '<mark class="chat-search-mark">$1</mark>');
      }
      outHtml += txt;
      if (i + 2 < parts.length) {
        const langLbl = parts[i + 1] || 'code';
        const codeBody = (parts[i + 2] || '').trim();
        outHtml += `<div class="code-card"><div class="code-card-hdr"><span>${esc(langLbl)}</span><button class="code-copy-btn" data-copy-text="${esc(codeBody)}">${tr('复制', 'Copy')}</button></div><pre>${esc(codeBody)}</pre></div>`;
      }
    }
    return quoteBlock + outHtml;
  }

  function formatMinorValue(minor, asset) {
    const c = COINS.find((x) => x.code === asset) || COINS[0];
    const dec = c.decimals || 6;
    const val = Number(minor || 0) / Math.pow(10, dec);
    return val.toFixed(dec <= 6 ? 2 : 4);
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

  let lastConvSig = '';
  const seenMsgIds = new Set();
  const msgCache = new Map();
  let inFlightSends = 0;
  let pollTick = 0;
  let pollInFlight = false;
  let rafRenderId = 0;

  function convKey(c) {
    if (!c) return '';
    return `${session?.userId || ''}:${c.channel_type || 1}:${c.target_id || ''}`;
  }

  function scheduleRender() {
    if (rafRenderId) return;
    rafRenderId = requestAnimationFrame(() => {
      rafRenderId = 0;
      render();
    });
  }

  let activeConvNeedsClear = false;

  function isViewingActiveConv() {
    return Boolean(navTab === 'chats' && activeConv && !document.hidden && (window.innerWidth > 768 || mobileInChat));
  }

  async function refreshConversations() {
    const data = await api('/kchat/v1/web/conversations');
    const items = Array.isArray(data?.items) ? data.items : [];
    if (isViewingActiveConv()) {
      for (const c of items) {
        if (c.target_id === activeConv.target_id && c.channel_type === activeConv.channel_type && c.unread_count > 0) {
          activeConvNeedsClear = true;
          c.unread_count = 0;
        }
      }
    }
    // Trigger alert chime & browser notification on newly arrived unread messages
    if (prevUnreadByConv.size > 0 && !notifDnd) {
      let chimeFired = false;
      for (const c of items) {
        const k = convKey(c);
        const prevU = prevUnreadByConv.get(k) || 0;
        const curU = Number(c.unread_count || 0);
        if (curU > prevU && !c.is_muted) {
          if (notifSound && !chimeFired) { playNotifChime(); chimeFired = true; }
          if (document.hidden && typeof Notification !== 'undefined' && Notification.permission === 'granted') {
            try {
              const title = resolveConvName(c);
              const body = notifHidePreview ? tr('发来一条新消息', 'Sent a new message') : parseMsgPreview(c.latest_msg_type, c.latest_msg_content);
              const n = new Notification(title, { body });
              n.onclick = () => { window.focus(); activeConv = { target_id: c.target_id, channel_type: c.channel_type, name: title }; navTab = 'chats'; mobileInChat = true; render(); refreshMessages(true, true); };
            } catch {}
          }
        }
      }
    }
    prevUnreadByConv.clear();
    for (const c of items) prevUnreadByConv.set(convKey(c), Number(c.unread_count || 0));
    const sig = items.map((c) => `${c.target_id}:${c.channel_type}:${c.sort_time}:${c.unread_count}:${c.is_top}:${c.is_muted}:${c.latest_msg_content}`).join('|');
    conversations = items;
    if (sig !== lastConvSig) {
      lastConvSig = sig;
      return true;
    }
    return false;
  }

  async function refreshMessages(scrollBottom = false, clearUnread = false) {
    if (!activeConv) return false;
    const reqConv = activeConv;
    const reqKey = convKey(reqConv);
    const liveConv = conversations.find((c) => c.target_id === reqConv.target_id && c.channel_type === reqConv.channel_type);
    const enteredUnread = liveConv ? Number(liveConv.unread_count || 0) : 0;
    if (clearUnread && enteredUnread > 0) pendingUnreadCount = enteredUnread;
    const shouldClear = (clearUnread || activeConvNeedsClear || enteredUnread > 0) && !document.hidden;
    if (shouldClear) {
      activeConvNeedsClear = false;
      if (liveConv) liveConv.unread_count = 0;
    }
    const url = `/kchat/v1/web/messages?target_id=${encodeURIComponent(reqConv.target_id)}&channel_type=${reqConv.channel_type}&limit=60${shouldClear ? '&clear_unread=1' : ''}`;
    const data = await api(url);
    const serverItems = Array.isArray(data?.items) ? data.items.slice().reverse() : [];
    if (pendingUnreadCount > 0 && serverItems.length > 0) {
      const incoming = serverItems.filter((m) => !m.is_own);
      const anchor = incoming[Math.max(0, incoming.length - pendingUnreadCount)];
      unreadAnchorMid = anchor?.msg_id || '';
      pendingUnreadCount = 0;
    }
    const pendingOwn = (convKey(activeConv) === reqKey ? messages : (msgCache.get(reqKey) || [])).filter((m) => m._sending || m._failed);
    const items = pendingOwn.length ? serverItems.concat(pendingOwn) : serverItems;
    msgCache.set(reqKey, items);
    if (!activeConv || convKey(activeConv) !== reqKey) return false;
    const prevSig = messages.map((m) => `${m.msg_id}:${m.is_read ? 1 : 0}:${m._sending ? 1 : 0}`).join('|');
    const nextSig = items.map((m) => `${m.msg_id}:${m.is_read ? 1 : 0}:${m._sending ? 1 : 0}`).join('|');
    const hadMore = items.length > messages.length;
    messages = items;
    if (scrollBottom || nextSig !== prevSig) {
      const boxBefore = document.getElementById('msg-scroll');
      const nearBottom = !boxBefore || (boxBefore.scrollHeight - boxBefore.scrollTop - boxBefore.clientHeight < 120);
      render();
      if (scrollBottom || (hadMore && nearBottom)) {
        requestAnimationFrame(() => {
          const box = document.getElementById('msg-scroll');
          if (box) box.scrollTop = box.scrollHeight;
        });
      }
      return true;
    }
    return false;
  }

  async function refreshContacts() {
    const [fData, gData, aData, mData, bData] = await Promise.all([
      api('/kchat/v1/friends/list').catch(() => ({ items: [] })),
      api('/kchat/v1/groups/mygroups').catch(() => ({ items: [] })),
      api('/kchat/v1/friends/applications').catch(() => ({ items: [] })),
      api('/kchat/v1/friends/myapplications').catch(() => ({ items: [] })),
      api('/kchat/v1/users/blockusers/list').catch(() => ({ items: [] })),
    ]);
    friends = Array.isArray(fData?.items) ? fData.items : [];
    groups = Array.isArray(gData?.items) ? gData.items : [];
    friendApps = Array.isArray(aData?.items) ? aData.items : [];
    myFriendApps = Array.isArray(mData?.items) ? mData.items : [];
    blockedSet.clear();
    const bItems = Array.isArray(bData?.items) ? bData.items : [];
    for (const b of bItems) {
      const uid = typeof b === 'string' ? b : b?.user_id;
      if (uid) blockedSet.add(uid);
    }
    friendMap.clear();
    for (const f of friends) {
      friendMap.set(f.user_id, {
        display_name: f.display_name || '',
        nickname: f.nickname || '',
        avatar: f.avatar || f.user_portrait || '',
      });
    }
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

  async function refreshOnlineStatus() {
    const uids = new Set();
    for (const c of conversations) {
      if (c.channel_type === 1 && c.target_id) uids.add(c.target_id);
    }
    for (const f of friends) {
      if (f.user_id) uids.add(f.user_id);
    }
    if (uids.size === 0) return false;
    try {
      const res = await api('/kchat/v1/users/onlinestatus', {
        method: 'POST',
        body: { user_ids: Array.from(uids) },
      });
      const items = Array.isArray(res?.items) ? res.items : [];
      const next = new Set();
      for (const it of items) {
        if (it?.is_online && it.user_id) next.add(it.user_id);
      }
      const sig = Array.from(next).sort().join(',');
      if (sig === lastOnlineSig) return false;
      lastOnlineSig = sig;
      onlineSet.clear();
      for (const u of next) onlineSet.add(u);
      return true;
    } catch {
      return false;
    }
  }

  async function bootstrapAuthed() {
    try {
      const [me] = await Promise.all([
        api('/kchat/v1/users/info').catch(() => null),
        refreshContacts(),
        refreshConversations(),
      ]);
      await refreshOnlineStatus();
      if (me) {
        if (me.nickname) session.nickname = me.nickname;
        if (me.avatar || me.user_portrait) session.avatar = me.avatar || me.user_portrait;
        saveSession(session);
      }
      if (!activeConv && conversations.length) {
        activeConv = conversations[0];
        const autoClear = window.innerWidth > 768;
        if (autoClear) activeConv.unread_count = 0;
        await refreshMessages(true, autoClear);
      }
      render();
      startPolling();
    } catch (e) {
      showToast(e.message);
    }
  }

  let pollWakeBound = false;
  let runPollTickRef = null;

  function startPolling() {
    stopPolling();
    pollTick = 0;
    const runTick = async () => {
      if (!session || document.hidden || pollInFlight || inFlightSends > 0) return;
      pollInFlight = true;
      pollTick += 1;
      try {
        const checkOnline = pollTick % 10 === 1;
        const [convChanged, onlineChanged] = await Promise.all([
          refreshConversations(),
          checkOnline ? refreshOnlineStatus() : Promise.resolve(false),
        ]);
        let msgChanged = false;
        if (navTab === 'chats' && activeConv && inFlightSends === 0) {
          msgChanged = await refreshMessages(false, false);
        }
        if ((convChanged || onlineChanged) && !msgChanged) {
          if (navTab === 'chats' && document.getElementById('conv-list-scroll') && !onlineChanged) {
            updateConvListOnly();
          } else if (navTab === 'chats' || navTab === 'contacts') {
            scheduleRender();
          }
        }
      } catch {
        // handled in api()
      } finally {
        pollInFlight = false;
      }
    };
    runPollTickRef = runTick;
    if (!pollWakeBound) {
      pollWakeBound = true;
      const wakeSync = () => {
        if (!document.hidden && runPollTickRef) runPollTickRef();
      };
      document.addEventListener('visibilitychange', wakeSync);
      window.addEventListener('focus', wakeSync);
    }
    pollTimer = setInterval(runTick, 1500);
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
    const conv = activeConv;
    const cKey = convKey(conv);
    const nowMs = Date.now();
    const tempId = `opt_${nowMs}_${Math.random().toString(36).slice(2, 7)}`;
    const contentJson = JSON.stringify({ content: clean });
    const optMsg = {
      msg_id: tempId,
      sender_id: session.userId,
      sender_name: session.nickname || session.userId,
      sender_avatar: session.avatar || '',
      msg_type: 'kchat:text',
      msg_content: contentJson,
      msg_time: nowMs,
      is_own: true,
      is_read: false,
      _sending: true,
    };

    // 0ms optimistic UI update: append bubble + update conversation preview immediately
    messages = messages.concat([optMsg]);
    msgCache.set(cKey, messages.slice());
    const idx = conversations.findIndex((c) => c.target_id === conv.target_id && c.channel_type === conv.channel_type);
    if (idx >= 0) {
      conversations[idx] = {
        ...conversations[idx],
        latest_msg_type: 'kchat:text',
        latest_msg_content: contentJson,
        sort_time: nowMs,
        unread_count: 0,
      };
      conversations.sort((a, b) => (Number(Boolean(b.is_top)) - Number(Boolean(a.is_top))) || ((b.sort_time || 0) - (a.sort_time || 0)));
    }
    render();
    const boxNow = document.getElementById('msg-scroll');
    if (boxNow) boxNow.scrollTop = boxNow.scrollHeight;
    const inpNow = document.getElementById('msg-input');
    if (inpNow && window.innerWidth > 768) inpNow.focus();

    inFlightSends += 1;
    try {
      const res = await api('/kchat/v1/web/messages/send', {
        method: 'POST',
        body: {
          target_id: conv.target_id,
          channel_type: conv.channel_type,
          content: clean,
        },
      });
      const realId = res?.msg_id || tempId;
      seenMsgIds.add(realId);
      optMsg.msg_id = realId;
      if (res?.msg_time) optMsg.msg_time = res.msg_time;
      optMsg._sending = false;
      const cachedList = msgCache.get(cKey);
      if (Array.isArray(cachedList)) {
        const hit = cachedList.find((x) => x === optMsg || x.msg_id === tempId);
        if (hit) {
          hit.msg_id = realId;
          if (res?.msg_time) hit.msg_time = res.msg_time;
          hit._sending = false;
        }
      }
      // Patch the single bubble in-place without tearing down the DOM or refetching!
      const row = document.querySelector(`[data-ctx-mid="${tempId}"]`);
      if (row) {
        row.dataset.ctxMid = realId;
        const moreBtn = row.querySelector('[data-more-msg]');
        if (moreBtn) moreBtn.dataset.moreMsg = realId;
        const receipt = row.querySelector('.msg-receipt');
        if (receipt) {
          receipt.classList.remove('sending');
          receipt.textContent = tr('✓ 已送达', '✓ Sent');
        }
      }
    } catch (e) {
      // Preserve failed optimistic bubble with inline Retry / Restore actions
      optMsg._sending = false;
      optMsg._failed = true;
      optMsg._rawText = clean;
      msgCache.set(cKey, messages.slice());
      render();
      throw e;
    } finally {
      inFlightSends = Math.max(0, inFlightSends - 1);
    }
  }

  let qrGen = 0;
  let qrPollInFlight = false;
  let qrAutoRefreshTimer = null;
  let qrWakeBound = false;

  function stopQrPolling() {
    if (qrPollTimer) { clearInterval(qrPollTimer); qrPollTimer = null; }
    if (qrTickTimer) { clearInterval(qrTickTimer); qrTickTimer = null; }
    if (qrAutoRefreshTimer) { clearTimeout(qrAutoRefreshTimer); qrAutoRefreshTimer = null; }
    qrPollInFlight = false;
  }

  function bindQrWakeListener() {
    if (qrWakeBound) return;
    qrWakeBound = true;
    const onWake = () => {
      if (document.hidden || session || loginTopTab !== 'qr') return;
      if (!qrTicket || qrTicket.state === 'expired' || qrTicket.state === 'error' ||
          (qrTicket.state === 'pending' && qrTicket.expires_at && Date.now() >= qrTicket.expires_at - 3000)) {
        startQrLogin(true);
      }
    };
    document.addEventListener('visibilitychange', onWake);
    window.addEventListener('focus', onWake);
  }

  async function startQrLogin(silent = false) {
    stopQrPolling();
    bindQrWakeListener();
    const myGen = ++qrGen;
    if (!silent || !qrTicket?.qr_payload) {
      qrTicket = { state: 'loading' };
      loginStatus = '';
      render();
    }
    try {
      const appKey = await resolveDefaultAppKey();
      const res = await fetch('/kchat/v1/auth/qr-login/ticket', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-kchat-app': appKey },
        body: JSON.stringify({ device_name: 'KChat Web' }),
      });
      const json = await res.json();
      if (myGen !== qrGen || session || loginTopTab !== 'qr') return;
      if (json.code !== 0 || !json.data?.ticket_id) throw new Error(json.msg || tr('获取二维码失败', 'Failed to create QR ticket'));
      const d = json.data;
      const ttlMs = Math.max(15, Number(d.expires_in) || 120) * 1000;
      qrTicket = {
        appKey,
        ticket_id: d.ticket_id,
        poll_secret: d.poll_secret,
        qr_payload: d.qr_payload,
        expires_at: Date.now() + ttlMs,
        state: 'pending',
      };
      render();

      const pollOnce = async () => {
        if (myGen !== qrGen || !qrTicket || session || loginTopTab !== 'qr') { stopQrPolling(); return; }
        if (document.hidden || qrPollInFlight) return;
        qrPollInFlight = true;
        try {
          const pr = await fetch('/kchat/v1/auth/qr-login/poll', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'x-kchat-app': qrTicket.appKey },
            body: JSON.stringify({ ticket_id: qrTicket.ticket_id, poll_secret: qrTicket.poll_secret }),
          });
          const pj = await pr.json();
          if (myGen !== qrGen || !qrTicket || session || loginTopTab !== 'qr') return;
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
          } else if (st === 'expired') {
            if (!document.hidden) {
              startQrLogin(true);
            } else {
              qrTicket.state = 'expired';
              stopQrPolling();
              render();
            }
          } else if (st === 'cancelled') {
            qrTicket.state = 'cancelled';
            stopQrPolling();
            render();
            qrAutoRefreshTimer = setTimeout(() => {
              if (myGen === qrGen && !session && loginTopTab === 'qr' && !document.hidden) startQrLogin(true);
            }, 1800);
          }
        } catch {
          // retry next tick
        } finally {
          qrPollInFlight = false;
        }
      };

      qrTickTimer = setInterval(() => {
        if (myGen !== qrGen || !qrTicket || session || loginTopTab !== 'qr') { stopQrPolling(); return; }
        const remainMs = qrTicket.expires_at - Date.now();
        // Auto-refresh seamlessly 5s before server expiry while pending
        if (remainMs <= 5000 && qrTicket.state === 'pending') {
          if (!document.hidden) {
            startQrLogin(true);
          } else {
            qrTicket.state = 'expired';
            stopQrPolling();
            render();
          }
          return;
        }
        const el = document.getElementById('qr-remain');
        if (el && qrTicket.state === 'pending') {
          const sec = Math.max(1, Math.ceil((remainMs - 5000) / 1000));
          el.textContent = lang === 'fa' ? `بازنشانی خودکار تا ${sec} ثانیه` : lang === 'en' ? `Auto-refreshes in ${sec}s` : `${sec} 秒后自动刷新`;
        }
      }, 1000);

      qrPollTimer = setInterval(pollOnce, 1000);
    } catch (e) {
      if (myGen !== qrGen) return;
      qrTicket = { state: 'error' };
      loginStatus = e.message || tr('二维码加载失败', 'QR load failed');
      loginStatusOk = false;
      render();
      qrAutoRefreshTimer = setTimeout(() => {
        if (myGen === qrGen && !session && loginTopTab === 'qr' && !document.hidden) startQrLogin(false);
      }, 5000);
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
    const isMob = window.innerWidth <= 768;
    return `
      <div class="login-lang-wrap" id="lang-wrap" dir="ltr">
        <button id="btn-lang-trigger" class="login-lang-trigger ${showLangMenu ? 'open' : ''}" type="button">
          ${GLOBE_SVG}
          <span>${cur.label}</span>
          <span class="login-lang-caret">${showLangMenu ? '▴' : '▾'}</span>
        </button>
        ${
          showLangMenu && !isMob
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
      </div>
      ${
        showLangMenu && isMob
          ? `<div class="m-sheet-backdrop" id="lang-sheet-bg">
              <div class="m-sheet dark" onclick="event.stopPropagation()">
                <div class="m-sheet-handle"></div>
                ${LANG_OPTS.map(
                  (o) => `
                  <button class="m-sheet-row" data-set-lang="${o.code}" type="button">
                    <span>${o.label}</span>
                    ${o.code === lang ? '<span style="color:var(--primary);font-weight:700">✓</span>' : ''}
                  </button>`,
                ).join('')}
                <button class="m-sheet-cancel" id="lang-sheet-cancel" type="button">${tr('取消', 'Cancel', 'لغو')}</button>
              </div>
            </div>`
          : ''
      }`;
  }

  function renderLogin() {
    let qrSvg = '';
    if (loginTopTab === 'qr' && qrTicket?.qr_payload && window.KChatCrypto?.renderQrSvg) {
      try { qrSvg = window.KChatCrypto.renderQrSvg(qrTicket.qr_payload, 176); } catch {}
    }
    const remainSec = qrTicket?.expires_at ? Math.max(1, Math.ceil((qrTicket.expires_at - Date.now() - 5000) / 1000)) : 0;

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
            ${qrTicket?.verify_code ? `<div style="font-family:ui-monospace,monospace;font-size:18px;font-weight:700;letter-spacing:0.18em;color:#fff;margin:4px 0 6px">${esc(String(qrTicket.verify_code))}</div>` : ''}
            <div id="qr-remain" style="font-size:12px;color:#8b8f9e;margin-bottom:12px">
              ${qrTicket?.state === 'pending' ? (lang === 'fa' ? `بازنشانی خودکار تا ${remainSec} ثانیه` : lang === 'en' ? `Auto-refreshes in ${remainSec}s` : `${remainSec} 秒后自动刷新`) : qrTicket?.state === 'cancelled' ? tr('正在自动刷新二维码…', 'Refreshing QR code…', 'در حال بازنشانی خودکار…') : ''}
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
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-unlock-pw" title="${tr('显示/隐藏密码', 'Show/Hide')}">👁</button>
              </div>
              <button id="btn-unlock-login" class="login-btn ${kchatExtProvider || desktopUser ? '' : 'primary'}" ${loginBusy ? 'disabled' : ''}>
                <span>${loginBusy ? tr('正在解锁登录…', 'Unlocking…', 'در حال باز کردن…') : tr('解锁并登录', 'Unlock and sign in', 'باز کردن و ورود')}</span><span class="login-btn-arrow">›</span>
              </button>
              <div class="login-links">
                <div class="login-link-row">
                  <button class="login-link-btn" data-lmode="import_kcb">${FILE_KEY_SVG}<span>${tr('恢复已有密钥', 'Restore wallet', 'بازیابی کیف پول')}</span></button>
                  <button id="btn-login-export-kcb" class="login-link-btn">${tr('导出 .kcb 备份', 'Export .kcb', 'خروجی .kcb')}</button>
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
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-kcb-pw" title="${tr('显示/隐藏密码', 'Show/Hide')}">👁</button>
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
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-priv-hex" title="${tr('显示/隐藏私钥', 'Show/Hide')}">👁</button>
              </div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-priv-pw" class="login-input" type="password" placeholder="${tr('本机钱包密码 · 至少 8 位', 'Local password · 8+ chars', 'رمز محلی · حداقل ۸ کاراکتر')}" />
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-priv-pw" title="${tr('显示/隐藏密码', 'Show/Hide')}">👁</button>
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
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-new-pw1" title="${tr('显示/隐藏密码', 'Show/Hide')}">👁</button>
              </div>
              <div class="login-field-wrap">
                <span class="login-field-icon">${LOCK_SVG}</span>
                <input id="in-new-pw2" class="login-input" type="password" placeholder="${tr('确认密码', 'Confirm password', 'تأیید رمز عبور')}" />
                <button type="button" class="pw-eye-btn" data-toggle-pw="in-new-pw2" title="${tr('显示/隐藏密码', 'Show/Hide')}">👁</button>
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

  function isEmojiOnlyMsg(raw) {
    const t = String(raw || '').trim();
    if (!t || t.length > 36) return false;
    const stripped = t.replace(/\s+/g, '');
    if (!stripped) return false;
    let parts = [];
    if (typeof Intl !== 'undefined' && Intl.Segmenter) {
      const seg = new Intl.Segmenter('en', { granularity: 'grapheme' });
      for (const s of seg.segment(stripped)) parts.push(s.segment);
    } else {
      parts = Array.from(stripped);
    }
    if (parts.length < 1 || parts.length > 3) return false;
    return parts.every((g) => /\p{Extended_Pictographic}/u.test(g));
  }

  function renderMessageBubble(m, idx, arr) {
    const prev = idx > 0 ? arr[idx - 1] : null;
    const showTimeDivider = !prev || (m.msg_time && prev.msg_time && m.msg_time - prev.msg_time >= 5 * 60 * 1000);
    const dividerHtml = showTimeDivider ? `<div class="time-divider">${formatDividerTime(m.msg_time)}</div>` : '';
    if (m.msg_type === 'kchat:sys' || m.msg_type === 'kchat:recall' || m.msg_type === 'kchat:recallinfo') {
      const sysTxt = m.msg_type === 'kchat:recallinfo'
        ? (m.is_own ? tr('你撤回了一条消息', 'You recalled a message') : tr('对方撤回了一条消息', 'Message recalled'))
        : (parseMsgPreview(m.msg_type, m.msg_content) || tr('系统消息', 'System message'));
      return `${dividerHtml}<div class="sys-pill">${esc(sysTxt)}</div>`;
    }
    const isGrouped = Boolean(
      prev && !showTimeDivider && prev.sender_id === m.sender_id &&
      prev.msg_type !== 'kchat:sys' && prev.msg_type !== 'kchat:recall' && prev.msg_type !== 'kchat:recallinfo'
    );
    let bodyHtml = '';
    if (m.msg_type === 'kchat:img') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      const rawUrl = obj.url || obj.thumbnail || '';
      const safeUrl = rawUrl.startsWith('/') || rawUrl.startsWith('http://') || rawUrl.startsWith('https://') ? rawUrl : '';
      bodyHtml = safeUrl
        ? `<div class="msg-img-wrap" data-lightbox="${esc(safeUrl)}"><img class="msg-img-thumb" src="${esc(safeUrl)}" alt="${esc(obj.name || 'image')}" loading="lazy" /></div>`
        : `<div class="bubble">[${tr('图片', 'Image')}]</div>`;
    } else if (m.msg_type === 'kchat:file') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      const fname = obj.name || tr('文件', 'File');
      const fsize = formatFileSize(obj.size);
      const rawUrl = obj.url || '';
      const safeUrl = rawUrl.startsWith('/') || rawUrl.startsWith('http://') || rawUrl.startsWith('https://') ? rawUrl : '';
      const isVideo = /\.(mp4|mov|m4v|ogv)$/i.test(fname) || (/\.webm$/i.test(fname) && !/^voice-/i.test(fname));
      const isAudio = !isVideo && /\.(wav|mp3|m4a|ogg|webm|aac)$/i.test(fname);
      if (isVideo && safeUrl) {
        bodyHtml = `<div class="msg-file-card" style="padding:6px;flex-direction:column;align-items:flex-start"><video class="msg-video-player" controls playsinline preload="metadata" src="${esc(safeUrl)}"></video><div class="stage-sub" style="font-size:11px;margin-top:4px">${esc(fname)} ${fsize}</div></div>`;
      } else if (isAudio && safeUrl) {
        const isVoiceNote = /^voice-/i.test(fname);
        if (isVoiceNote) {
          const isPlaying = playingVoiceId === (m.msg_id || safeUrl);
          bodyHtml = `<button type="button" class="voice-bubble ${isPlaying ? 'playing' : ''}" data-play-voice="${esc(safeUrl)}" data-voice-id="${esc(m.msg_id || safeUrl)}">
            <span class="voice-wave ${isPlaying ? 'playing' : ''}"><i></i><i></i><i></i></span>
            <span style="font-size:13px;font-weight:500">${isPlaying ? tr('播放中…', 'Playing…') : tr('语音消息', 'Voice note')}</span>
            <span class="stage-sub" style="font-size:11px;margin-inline-start:4px">${esc(fsize)}</span>
          </button>`;
        } else {
          bodyHtml = `<div class="msg-file-card audio"><audio controls preload="none" src="${esc(safeUrl)}" style="max-width:220px;height:34px"></audio><div class="stage-sub" style="font-size:11px;margin-top:4px">${esc(fname)} ${fsize}</div></div>`;
        }
      } else {
        const ext = (fname.split('.').pop() || 'FILE').slice(0, 5).toUpperCase();
        bodyHtml = `
          <a class="msg-file-card" ${safeUrl ? `href="${esc(safeUrl)}" target="_blank" rel="noreferrer" download="${esc(fname)}"` : ''}>
            <div class="msg-file-badge">${esc(ext)}</div>
            <div style="flex:1;min-width:0">
              <div class="msg-file-name">${esc(fname)}</div>
              <div class="stage-sub" style="font-size:11px">${esc(fsize || tr('点击下载', 'Download'))}</div>
            </div>
          </a>`;
      }
    } else if (m.msg_type === 'kchat:merge') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      const mtitle = obj.title || tr('聊天记录', 'Chat History');
      const mlines = Array.isArray(obj.preview_list) ? obj.preview_list : (Array.isArray(obj.items) ? obj.items.map((x) => `${x.sender_name || ''}: ${x.content || ''}`) : []);
      bodyHtml = `
        <div class="msg-merge-card" data-open-merge="${esc(m.msg_content || '')}">
          <div class="msg-merge-title">${esc(mtitle)}</div>
          <div class="msg-merge-lines">${mlines.slice(0, 3).map((l) => `<div>${esc(String(l))}</div>`).join('') || `<div>${tr('点击查看合并转发记录', 'View forwarded messages')}</div>`}</div>
          <div class="msg-merge-foot">${tr('聊天记录', 'Chat history')}</div>
        </div>`;
    } else if (m.msg_type === 'kchat:red_packet') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      const pid = obj.packet_id || '';
      const stLbl = settledPayMap[pid] || (obj.status === 1 ? tr('已被领完', 'All claimed') : obj.status === 2 ? tr('已过期', 'Expired') : '');
      bodyHtml = `
        <div class="pay-card redpacket ${stLbl ? 'settled' : ''}" data-claim-rp="${esc(pid)}" data-rp-greeting="${esc(obj.greeting || '恭喜发财，大吉大利')}" data-rp-asset="${esc(obj.asset || 'USDT')}" data-rp-sender="${esc(m.sender_name || m.sender_id)}">
          <div class="pay-card-body">
            <div style="font-size:24px">🧧</div>
            <div>
              <div style="font-weight:700;font-size:14px">${esc(obj.greeting || '恭喜发财，大吉大利')}</div>
              <div style="font-size:11px;opacity:0.9;margin-top:2px">${stLbl ? esc(stLbl) : `点击领取 ${esc(obj.asset || 'USDT')} 红包`}</div>
            </div>
          </div>
          <div class="pay-card-foot">KChat 加密红包</div>
        </div>`;
    } else if (m.msg_type === 'kchat:transfer') {
      let obj = {};
      try { obj = JSON.parse(m.msg_content); } catch {}
      const tid = obj.transfer_id || '';
      const txLbl = settledPayMap[tid] || (obj.status === 1 ? tr('已收款', 'Accepted') : obj.status === 2 ? tr('已退回', 'Returned') : obj.status === 3 ? tr('已过期', 'Expired') : '');
      bodyHtml = `
        <div class="pay-card transfer ${txLbl ? 'settled' : ''}" data-accept-tx="${esc(tid)}" data-tx-amount="${esc(obj.amount_text || obj.amount || '')}" data-tx-asset="${esc(obj.asset || 'USDT')}" data-tx-memo="${esc(obj.memo || '')}" data-tx-sender="${esc(m.sender_name || m.sender_id)}">
          <div class="pay-card-body">
            <div style="font-size:24px">💰</div>
            <div>
              <div style="font-weight:700;font-size:15px">${esc(obj.amount_text || obj.amount || '')} ${esc(obj.asset || 'USDT')}</div>
              <div style="font-size:11px;opacity:0.9;margin-top:2px">${txLbl ? esc(txLbl) : esc(obj.memo || '点击确认收款')}</div>
            </div>
          </div>
          <div class="pay-card-foot">KChat 加密转账</div>
        </div>`;
    } else {
      const rawTxt = parseMsgPreview(m.msg_type, m.msg_content);
      const q = chatSearchOpen ? chatSearchQuery.trim() : '';
      const jumbo = !q && isEmojiOnlyMsg(rawTxt);
      bodyHtml = `<div class="bubble ${jumbo ? 'jumbo-emoji' : ''}" dir="auto">${formatBubbleHtml(rawTxt, q)}</div>`;
    }
    const senderDisplay = m.is_own ? (session.nickname || m.sender_name || m.sender_id) : (friendMap.get(m.sender_id)?.display_name || m.sender_name || m.sender_id);
    const avHtml = isGrouped
      ? '<div style="width:34px;flex-shrink:0"></div>'
      : `<div ${!m.is_own ? `data-start-chat="${esc(m.sender_id)}" data-chat-type="1" data-chat-name="${esc(senderDisplay)}" style="cursor:pointer;flex-shrink:0"` : 'style="flex-shrink:0"'}>${renderAvatarHtml(m.sender_id, senderDisplay, m.sender_avatar, false, 'width:34px;height:34px;')}</div>`;
    let isEdited = false;
    if (m.msg_type === 'kchat:text' && m.msg_content) {
      try { isEdited = Boolean(JSON.parse(m.msg_content)?.edited); } catch {}
    }
    const grpReadText = activeConv?.channel_type === 2 && m.member_count > 1 && m.read_count > 0
      ? `<button type="button" class="msg-trans-hide" style="font-size:11px;padding:0" data-read-detail="${esc(m.msg_id || '')}">${tr('已读', 'Read')} ${m.read_count}/${Math.max(1, m.member_count - 1)} ›</button>`
      : (m.is_read ? tr('✓ 已读', '✓ Read') : tr('✓ 已送达', '✓ Sent'));
    const receiptHtml = m.is_own
      ? (m._failed
          ? `<span>·</span><span style="color:var(--red);font-weight:500">${tr('发送失败', 'Failed')}</span> <button class="msg-trans-hide" style="color:var(--primary)" data-retry-mid="${esc(m.msg_id)}">${tr('重试', 'Retry')}</button> <button class="msg-trans-hide" data-restore-mid="${esc(m.msg_id)}">${tr('恢复草稿', 'Restore')}</button>`
          : `<span>·</span><span class="msg-receipt ${m._sending ? 'sending' : ''}">${m._sending ? tr('发送中…', 'Sending…') : grpReadText}</span>`)
      : '';
    const isNew = m.msg_id && !seenMsgIds.has(m.msg_id);
    if (m.msg_id) seenMsgIds.add(m.msg_id);
    const plainText = parseMsgPreview(m.msg_type, m.msg_content);
    const mid = m.msg_id || '';
    const trState = mid ? msgTranslations.get(mid) : null;
    const reactObj = mid && msgReactions[mid] ? msgReactions[mid] : null;
    const reactEntries = reactObj ? Object.entries(reactObj) : [];
    const isFav = Boolean(mid && msgFavs[mid]);
    const isSelected = Boolean(mid && multiSelected.has(mid));
    const transCardHtml = trState
      ? `<div class="msg-trans-card">
          <div class="msg-trans-text" dir="auto">${trState.loading ? tr('正在翻译…', 'Translating…') : esc(trState.text)}</div>
          <div class="msg-trans-foot">
            <span class="msg-trans-brand">
              <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="9"/><polyline points="9 12 11 14 15 10"/></svg>
              <span>${tr('由免费翻译引擎提供支持', 'Translated automatically')}</span>
            </span>
            <button class="msg-trans-hide" data-hide-trans="${esc(mid)}">${tr('收起', 'Hide')}</button>
          </div>
        </div>`
      : '';
    const reactRowHtml = reactEntries.length > 0
      ? `<div class="msg-react-row">
          ${reactEntries.map(([em, cnt]) => `<button class="msg-react-pill active" data-react-msg="${esc(mid)}" data-react-emoji="${esc(em)}"><span>${em}</span><span>${cnt}</span></button>`).join('')}
          <button class="msg-react-add" data-react-pick="${esc(mid)}" title="${tr('添加回应', 'Add reaction')}">+</button>
          <button class="msg-react-detail" data-react-detail="${esc(mid)}">${tr('详情', 'Who')}</button>
        </div>`
      : '';
    return `
      ${dividerHtml}
      <div class="msg-row ${m.is_own ? 'own' : ''} ${isGrouped ? 'grouped' : ''} ${isNew ? 'is-new' : ''} ${multiSelectMode ? 'selectable' : ''} ${isSelected ? 'selected' : ''}" data-ctx-mid="${esc(mid)}" data-ctx-own="${m.is_own ? '1' : '0'}" data-ctx-time="${formatClock(m.msg_time)}" data-ctx-msg="${esc(plainText)}" data-ctx-sender="${esc(senderDisplay)}">
        ${multiSelectMode ? `<button class="msg-select-check ${isSelected ? 'checked' : ''}" data-toggle-sel="${esc(mid)}" aria-label="select">${isSelected ? '✓' : ''}</button>` : ''}
        ${avHtml}
        <div class="msg-col">
          ${!m.is_own && !isGrouped && activeConv?.channel_type === 2 ? `<div class="msg-sender">${esc(senderDisplay)}</div>` : ''}
          <div class="msg-bubble-wrap">
            ${bodyHtml}
            ${
              multiSelectMode
                ? ''
                : `<div class="msg-actions">
              <button class="msg-act-btn" data-react-msg="${esc(mid)}" data-react-emoji="👍" title="${tr('点赞', 'Thumbs up')}">
                <svg width="13.5" height="13.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M14 9V5a3 3 0 0 0-3-3l-4 9v11h11.28a2 2 0 0 0 2-1.7l1.38-9a2 2 0 0 0-2-2.3zM7 22H4a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2h3"/></svg>
              </button>
              <button class="msg-act-btn" data-react-pick="${esc(mid)}" title="${tr('回应', 'React')}">
                <svg width="13.5" height="13.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="9"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" y1="9" x2="9.01" y2="9"/><line x1="15" y1="9" x2="15.01" y2="9"/></svg>
              </button>
              <button class="msg-act-btn" data-quote-msg="${esc(plainText)}" data-quote-sender="${esc(senderDisplay)}" title="${tr('引用', 'Quote')}">
                <svg width="13.5" height="13.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="9 14 4 9 9 4"/><path d="M20 20v-7a4 4 0 0 0-4-4H4"/></svg>
              </button>
              <button class="msg-act-btn" data-fwd-msg="${esc(plainText)}" title="${tr('转发', 'Forward')}">
                <svg width="13.5" height="13.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="15 14 20 9 15 4"/><path d="M4 20v-7a4 4 0 0 1 4-4h12"/></svg>
              </button>
              <button class="msg-act-btn ${trState ? 'active' : ''}" data-trans-msg="${esc(mid)}" data-trans-text="${esc(plainText)}" title="${tr('翻译', 'Translate')}">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M5 8l6 6"/><path d="M4 14l6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="M22 22l-5-10-5 10"/><path d="M14 18h6"/></svg>
              </button>
              <button class="msg-act-btn" data-more-msg="${esc(mid)}" data-more-own="${m.is_own ? '1' : '0'}" data-more-time="${formatClock(m.msg_time)}" data-more-text="${esc(plainText)}" data-more-sender="${esc(senderDisplay)}" title="${tr('更多', 'More')}">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="19" cy="12" r="1.7"/></svg>
              </button>
            </div>`
            }
          </div>
          ${transCardHtml}
          ${reactRowHtml}
          <div class="msg-meta"><span>${formatClock(m.msg_time)}</span>${isEdited ? `<span>·</span><span>${tr('已编辑', 'edited')}</span>` : ''}${isFav ? '<span>·</span><span title="已收藏">★</span>' : ''}${receiptHtml}</div>
        </div>
      </div>`;
  }

  function renderChatsStage() {
    if (!activeConv) {
      return `
        <div class="empty-state">
          <img src="/kchat/v1/auth/wallet/kchat.png" width="52" height="52" style="opacity:0.45;border-radius:12px" />
          <div>${tr('选择一个会话开始聊天', 'Select a conversation to start chatting')}</div>
        </div>`;
    }
    const title = resolveConvName(activeConv);
    const peerOnline = activeConv.channel_type === 1 && onlineSet.has(activeConv.target_id);
    const subText = activeConv.channel_type === 2
      ? `${activeConv.member_count || ''} ${tr('位成员', 'members')}`.trim()
      : `<span class="presence-dot ${peerOnline ? 'online' : ''}"></span><span>${peerOnline ? tr('在线', 'Online') : tr('离线', 'Offline')}</span>`;
    const drawerMembers = activeConv.channel_type === 2 ? ensureGroupMembers(activeConv.target_id) : null;
    const gMeta = activeConv.channel_type === 2 ? ensureGroupMeta(activeConv.target_id) : null;
    const convLive = conversations.find((c) => c.target_id === activeConv.target_id && c.channel_type === activeConv.channel_type) || activeConv;
    const isMuted = Boolean(convLive.is_muted);
    const isPinned = Boolean(convLive.is_top);
    const drawerHtml = inspectorOpen
      ? `<aside class="chat-drawer">
          <div class="drawer-hdr">
            <span>${activeConv.channel_type === 2 ? tr('群聊信息', 'Group info') : tr('聊天信息', 'Chat info')}</span>
            <button id="btn-close-drawer" class="pay-close-x" title="${tr('关闭', 'Close')}">×</button>
          </div>
          <div class="drawer-body">
            <div class="member-grid">
              ${
                activeConv.channel_type === 2 && drawerMembers && drawerMembers.length > 0
                  ? drawerMembers.slice(0, 15).map((m) => {
                      const fRec = friendMap.get(m.user_id);
                      const mn = (m.user_id === session?.userId ? session.nickname : '') || fRec?.display_name || m.display_name || m.nickname || m.user_id;
                      return `
                        <div class="member-tile" data-start-chat="${esc(m.user_id)}" data-chat-type="1" data-chat-name="${esc(mn)}" title="${esc(mn)}">
                          ${renderAvatarHtml(m.user_id, mn, m.avatar || m.user_portrait || fRec?.avatar || '', false, 'width:36px;height:36px;border-radius:7px;')}
                          <span class="member-tile-name">${esc(mn)}</span>
                        </div>`;
                    }).join('')
                  : `<div class="member-tile" id="drawer-view-profile" title="${esc(title)}">
                      ${renderAvatarHtml(activeConv.target_id, title, activeConv.avatar, false, 'width:36px;height:36px;border-radius:7px;')}
                      <span class="member-tile-name">${esc(title)}</span>
                    </div>`
              }
              <div class="member-tile" id="drawer-add-group" title="${tr('发起群聊', 'New group')}">
                <div class="member-add-tile">+</div>
                <span class="member-tile-name">${tr('添加', 'Add')}</span>
              </div>
            </div>
            ${
              activeConv.channel_type === 2
                ? `<button class="drawer-row-btn" id="drawer-all-members" style="margin-top:4px">
                     <span style="flex:1;text-align:left">${tr('查看全部群成员', 'All group members')} (${drawerMembers ? drawerMembers.length : activeConv.member_count || 0})</span>
                     <span style="color:var(--text-sub);font-size:16px">›</span>
                   </button>`
                : ''
            }
            <div class="drawer-sep"></div>
            <button class="drawer-row-btn" id="drawer-find-chat">
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>
              <span style="flex:1;text-align:left">${tr('查找聊天内容', 'Find in chat')}</span>
              <span style="color:var(--text-sub);font-size:16px">›</span>
            </button>
            <div class="drawer-sep"></div>
            <div class="drawer-switch-row">
              <span>${tr('消息免打扰', 'Mute notifications')}</span>
              <button id="drawer-toggle-mute" class="kui-switch ${isMuted ? 'on' : ''}" aria-pressed="${isMuted}"></button>
            </div>
            <div class="drawer-switch-row">
              <span>${tr('置顶聊天', 'Pin chat')}</span>
              <button id="drawer-toggle-pin" class="kui-switch ${isPinned ? 'on' : ''}" aria-pressed="${isPinned}"></button>
            </div>
            <div class="drawer-sep"></div>
            ${
              activeConv.channel_type === 2
                ? `<div class="drawer-edit-box">
                    <div class="drawer-edit-head">
                      <span>${tr('群聊名称', 'Group name')}</span>
                      ${
                        editingGroupName
                          ? `<span><button id="btn-gn-cancel" class="drawer-link-btn" style="color:var(--text-sub)">${tr('取消', 'Cancel')}</button><button id="btn-gn-save" class="drawer-link-btn">${tr('保存', 'Save')}</button></span>`
                          : `<button id="btn-gn-edit" class="drawer-link-btn">${tr('编辑', 'Edit')}</button>`
                      }
                    </div>
                    ${
                      editingGroupName
                        ? `<input id="gn-input" class="search-input" style="padding-left:10px" value="${esc(title)}" />`
                        : `<div style="font-size:13px;font-weight:500">${esc(title)}</div>`
                    }
                  </div>
                  <div class="drawer-edit-box">
                    <div class="drawer-edit-head">
                      <span>${tr('我在本群的昵称', 'My group nickname')}</span>
                      ${
                        editingGroupNick
                          ? `<span><button id="btn-gnick-cancel" class="drawer-link-btn" style="color:var(--text-sub)">${tr('取消', 'Cancel')}</button><button id="btn-gnick-save" class="drawer-link-btn">${tr('保存', 'Save')}</button></span>`
                          : `<button id="btn-gnick-edit" class="drawer-link-btn">${tr('编辑', 'Edit')}</button>`
                      }
                    </div>
                    ${(() => {
                      const myM = Array.isArray(drawerMembers) ? drawerMembers.find((x) => x.user_id === session.userId) : null;
                      const curGn = myM?.display_name || session.nickname || '';
                      return editingGroupNick
                        ? `<input id="gnick-input" class="search-input" style="padding-left:10px" value="${esc(curGn)}" />`
                        : `<div style="font-size:13px">${esc(curGn)}</div>`;
                    })()}
                  </div>
                  <div class="drawer-edit-box">
                    <div class="drawer-edit-head">
                      <span>${tr('群公告', 'Group announcement')}</span>
                      ${
                        gMeta && gMeta.my_role >= 1
                          ? (editingGroupAnn
                              ? `<span><button id="btn-gann-cancel" class="drawer-link-btn" style="color:var(--text-sub)">${tr('取消', 'Cancel')}</button><button id="btn-gann-save" class="drawer-link-btn">${tr('保存', 'Save')}</button></span>`
                              : `<button id="btn-gann-edit" class="drawer-link-btn">${tr('编辑', 'Edit')}</button>`)
                          : ''
                      }
                    </div>
                    ${
                      editingGroupAnn
                        ? `<textarea id="gann-input" class="search-input" style="padding:8px 10px;height:66px;resize:none;line-height:1.45">${esc(gMeta?.content || '')}</textarea>`
                        : `<div style="font-size:12.5px;color:${gMeta?.content ? 'var(--text)' : 'var(--text-sub)'};white-space:pre-wrap;word-break:break-word">${esc(gMeta?.content || tr('暂无群公告', 'No announcement'))}</div>`
                    }
                  </div>
                  ${
                    gMeta && gMeta.my_role >= 1
                      ? `<div class="drawer-switch-row">
                           <span>${tr('全员禁言', 'Mute all members')}</span>
                           <button id="drawer-toggle-grp-mute" class="kui-switch ${gMeta.is_mute ? 'on' : ''}" aria-pressed="${Boolean(gMeta.is_mute)}"></button>
                         </div>`
                      : ''
                  }
                  <div class="drawer-sep"></div>`
                : ''
            }
            <button class="drawer-row-btn" id="drawer-open-pay">
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="3" y="5" width="18" height="14" rx="2"/><polyline points="3 7 12 13 21 7"/></svg>
              <span style="flex:1;text-align:left">${tr('发加密红包 / 转账', 'Red Packet / Transfer')}</span>
              <span style="color:var(--text-sub);font-size:16px">›</span>
            </button>
            <button class="drawer-row-btn" id="drawer-copy-id">
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>
              <span style="flex:1;text-align:left">${tr('复制会话 ID', 'Copy ID')}</span>
              <span style="color:var(--text-sub);font-family:ui-monospace,monospace;font-size:11px">${esc(activeConv.target_id.slice(0, 8))}</span>
            </button>
            <button class="drawer-row-btn" id="drawer-clear-history" style="color:var(--red)">
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/></svg>
              <span style="flex:1;text-align:left">${confirmClearHistory ? tr('再次点击确认清空聊天记录', 'Confirm clear history') : tr('清空聊天记录', 'Clear chat history')}</span>
            </button>
            ${
              activeConv.channel_type === 2
                ? `<div class="drawer-sep"></div>
                   <button id="drawer-leave-group" class="btn btn-danger" style="width:100%;height:34px">
                     ${confirmLeaveGroup ? tr('确认退出群聊', 'Confirm leave group') : tr('退出群聊', 'Leave group')}
                   </button>
                   ${
                     gMeta && gMeta.my_role >= 2
                       ? `<button id="drawer-dissolve-group" class="btn btn-danger" style="width:100%;height:34px;margin-top:8px;opacity:0.92">
                            ${confirmDissolveGroup ? tr('确认解散该群聊（不可恢复）', 'Confirm dissolve group') : tr('解散群聊', 'Dissolve group')}
                          </button>`
                       : ''
                   }`
                : ''
            }
          </div>
        </aside>`
      : '';
    return `
      <div class="stage-header">
        ${
          multiSelectMode && window.innerWidth <= 768
            ? `<button id="btn-ms-hdr-cancel" class="btn btn-secondary" style="height:32px;padding:0 10px">${tr('取消', 'Cancel')}</button>
               <div class="stage-title" style="flex:1;text-align:center">${tr('已选择', 'Selected')} ${multiSelected.size} ${tr('条', '')}</div>
               <span style="width:48px"></span>`
            : `<div style="display:flex;align-items:center;gap:6px;min-width:0">
          <button id="btn-mobile-chat-back" class="mobile-back-btn" title="${tr('返回', 'Back')}">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div id="btn-header-title" style="cursor:pointer;min-width:0">
            <div class="stage-title">${esc(title)}</div>
            <div class="stage-sub">${subText}</div>
          </div>
        </div>
        <div class="header-actions">
          <button id="btn-back-list" class="btn btn-secondary" style="display:none">${tr('返回', 'Back')}</button>
          <button class="icon-btn" id="btn-header-search" title="${tr('搜索会话', 'Search chats')}">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>
          </button>
          <button class="icon-btn ${inspectorOpen ? 'active' : ''}" id="btn-header-more" title="${tr('会话详情', 'Chat info')}">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.6"/><circle cx="12" cy="12" r="1.6"/><circle cx="19" cy="12" r="1.6"/></svg>
          </button>
        </div>`
        }
      </div>
      <div class="chat-body-split">
        <div class="chat-main-col">
          ${(() => {
            if (activeConv.channel_type !== 2 || !gMeta?.content) return '';
            const aKey = `${activeConv.target_id}:${gMeta.content}`;
            if (annDismissed.has(aKey)) return '';
            return `<div class="pinned-msg-bar" style="background:var(--surface)">
              <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2" style="flex-shrink:0"><path d="M3 11l18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/></svg>
              <span class="pinned-msg-text"><strong>${tr('群公告', 'Notice')}:</strong> ${esc(gMeta.content)}</span>
              <button id="btn-dismiss-ann" data-ann-key="${esc(aKey)}" class="pay-close-x" title="${tr('收起', 'Dismiss')}">×</button>
            </div>`;
          })()}
          ${(() => {
            const pRec = msgPins[convKey(activeConv)];
            if (!pRec) return '';
            return `<div class="pinned-msg-bar" id="btn-jump-pin" data-pin-mid="${esc(pRec.mid || '')}">
              <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" style="flex-shrink:0;opacity:0.75"><path d="M12 17v5M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16h14v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1h1V4H7v2h1a1 1 0 0 1 1 1z"/></svg>
              <span class="pinned-msg-text"><strong>${esc(pRec.sender || '')}:</strong> ${esc(pRec.text || '')}</span>
              <button id="btn-unpin-banner" class="pay-close-x" title="${tr('取消置顶', 'Unpin')}">×</button>
            </div>`;
          })()}
          ${
            chatSearchOpen
              ? `<div class="chat-search-bar">
                  <input id="chat-msg-search" value="${esc(chatSearchQuery)}" placeholder="${tr('搜索当前会话消息…', 'Search in conversation…')}" />
                  <span class="stage-sub">${
                    chatSearchQuery.trim()
                      ? `${messages.filter((m) => parseMsgPreview(m.msg_type, m.msg_content).toLowerCase().includes(chatSearchQuery.trim().toLowerCase())).length} ${tr('条匹配', 'matches')}`
                      : ''
                  }</span>
                  <button id="btn-close-chat-search" class="pay-close-x">×</button>
                </div>`
              : ''
          }
          <div id="msg-scroll" class="messages-scroll">
            ${
              messages.length >= 20 && !noMoreOlder && !chatSearchOpen
                ? `<div style="text-align:center;margin-bottom:4px"><button id="btn-load-older" class="msg-trans-hide" style="font-size:12px;padding:4px 12px;border-radius:999px;background:var(--surface-hover)">${loadingOlder ? tr('正在加载更早消息…', 'Loading earlier…') : tr('加载更早消息', 'Load earlier messages')}</button></div>`
                : ''
            }
            ${(() => {
              const q = chatSearchOpen ? chatSearchQuery.trim().toLowerCase() : '';
              const list = q ? messages.filter((m) => parseMsgPreview(m.msg_type, m.msg_content).toLowerCase().includes(q)) : messages;
              return list.length
                ? list.map((m, i, a) => {
                    const divHtml = unreadAnchorMid && m.msg_id === unreadAnchorMid
                      ? `<div class="unread-divider">${tr('以下为新消息', 'New messages')}</div>`
                      : '';
                    return divHtml + renderMessageBubble(m, i, a);
                  }).join('')
                : `<div class="empty-state"><div>${q ? tr('未找到匹配消息', 'No matching messages') : tr('暂无消息，发一句打个招呼吧', 'No messages yet')}</div></div>`;
            })()}
          </div>
          <button id="btn-jump-bottom" class="jump-bottom-pill">↓ ${tr('回到底部', 'Latest')}</button>
          <div class="composer-wrap" style="position:relative">
            <div class="composer-resizer" id="composer-resizer" title="${tr('拖动调整输入框高度（双击重置）', 'Drag to resize (double-click to reset)')}"></div>
            ${
              editTarget
                ? `<div class="reply-bar" style="border-left:3px solid var(--primary)">
                    <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${tr('正在编辑消息', 'Editing message')}: ${esc(editTarget.text.slice(0, 60))}</span>
                    <button id="btn-clear-edit" class="pay-close-x" style="flex-shrink:0">×</button>
                  </div>`
                : replyTarget
                  ? `<div class="reply-bar">
                      <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${tr('回复', 'Reply to')} <strong>${esc(replyTarget.sender)}</strong>: ${esc(replyTarget.text)}</span>
                      <button id="btn-clear-reply" class="pay-close-x" style="flex-shrink:0">×</button>
                    </div>`
                  : ''
            }
            ${
              emojiOpen
                ? (() => {
                    const isFiltering = emojiTab === 0 || emojiQuery.trim().length > 0;
                    const q = emojiQuery.trim().toLowerCase();
                    const list = !isFiltering && emojiTab === 2
                      ? favEmojis.map((em) => [em, ''])
                      : DESKTOP_EMOJIS.filter(([em, term]) => !q || em.includes(q) || term.toLowerCase().includes(q));
                    const heading = isFiltering
                      ? tr('搜索结果', 'Results')
                      : emojiTab === 2
                        ? tr('收藏的表情', 'Favorites')
                        : emojiTab === 3
                          ? tr('点击表情添加或取消收藏', 'Choose favorites')
                          : tr('所有表情', 'All emoji');
                    return `
                      <div class="emoji-scrim" id="emoji-scrim"></div>
                      <div class="emoji-popover" id="emoji-popover">
                        ${
                          emojiTab !== 3
                            ? `<div class="emoji-search-bar">
                                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" style="color:var(--text-sub);flex-shrink:0"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>
                                <input id="emoji-search-in" value="${esc(emojiQuery)}" placeholder="${reactPickerMid ? tr('添加回应 · 搜索全部表情…', 'React · Search all emoji…') : tr('搜索全部表情…', 'Search all emoji…')}" />
                                ${emojiQuery ? '<button id="emoji-search-clear" class="pay-close-x" style="width:20px;height:20px;font-size:13px">×</button>' : ''}
                              </div>`
                            : ''
                        }
                        <div class="emoji-scroll">
                          ${
                            !isFiltering && emojiTab === 1 && recentEmojis.length > 0
                              ? `<div class="emoji-sec-hdr"><span>${tr('最近使用', 'Recently used')}</span></div>
                                 <div class="emoji-grid">${recentEmojis.slice(0, 9).map((em) => `<button class="emoji-cell" data-insert-emoji="${em}">${em}</button>`).join('')}</div>`
                              : ''
                          }
                          <div class="emoji-sec-hdr">
                            <span>${heading}</span>
                            ${
                              !isFiltering && emojiTab >= 2
                                ? `<button id="emoji-fav-edit" class="btn btn-secondary" style="height:24px;padding:0 10px;font-size:11.5px">${emojiTab === 2 ? tr('编辑', 'Edit') : tr('完成', 'Done')}</button>`
                                : ''
                            }
                          </div>
                          ${
                            list.length === 0
                              ? `<div style="text-align:center;color:var(--text-sub);padding:28px 0;font-size:13px">${emojiTab === 2 ? tr('点击编辑添加常用表情', 'Click Edit to add favorites') : tr('没有找到相关表情', 'No matches')}</div>`
                              : `<div class="emoji-grid">${list.map(([em]) => `<button class="emoji-cell ${emojiTab === 3 && favEmojis.includes(em) ? 'fav-on' : ''}" data-insert-emoji="${em}">${em}</button>`).join('')}</div>`
                          }
                        </div>
                        <div class="emoji-tabs">
                          <button class="emoji-tab-btn ${emojiTab === 0 ? 'active' : ''}" data-emoji-tab="0" title="${tr('搜索', 'Search')}">
                            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>
                          </button>
                          <button class="emoji-tab-btn ${emojiTab === 1 ? 'active' : ''}" data-emoji-tab="1" title="${tr('表情', 'Emoji')}">
                            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="9"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" y1="9" x2="9.01" y2="9"/><line x1="15" y1="9" x2="15.01" y2="9"/></svg>
                          </button>
                          <button class="emoji-tab-btn ${emojiTab >= 2 ? 'active' : ''}" data-emoji-tab="2" title="${tr('收藏', 'Favorites')}">
                            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>
                          </button>
                        </div>
                      </div>`;
                  })()
                : ''
            }
            ${
              draftTrOpen
                ? `<div class="draft-tr-bar">
                    <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap">
                      <div style="display:flex;align-items:center;gap:6px">
                        <span style="font-size:12px;font-weight:600">${tr('发前翻译', 'Draft Translate')}</span>
                        <div class="seg-group">
                          <button class="seg-btn ${draftTrLang === 'en' ? 'active' : ''}" style="height:22px;padding:0 7px;font-size:11px" data-dtr-lang="en">EN</button>
                          <button class="seg-btn ${draftTrLang === 'zh-CN' ? 'active' : ''}" style="height:22px;padding:0 7px;font-size:11px" data-dtr-lang="zh-CN">中文</button>
                          <button class="seg-btn ${draftTrLang === 'fa' ? 'active' : ''}" style="height:22px;padding:0 7px;font-size:11px" data-dtr-lang="fa">فارسی</button>
                        </div>
                        <button id="btn-dtr-run" class="btn btn-secondary" style="height:22px;padding:0 8px;font-size:11px">${draftTrBusy ? tr('翻译中…', 'Translating…') : tr('翻译', 'Translate')}</button>
                      </div>
                      <button id="btn-dtr-close" class="pay-close-x">×</button>
                    </div>
                    ${
                      draftTrResult
                        ? `<div style="font-size:13px;margin-top:6px;line-height:1.45;color:var(--text)" dir="auto">${esc(draftTrResult)}</div>
                           <div style="display:flex;gap:6px;margin-top:6px;flex-wrap:wrap">
                             <button id="btn-dtr-replace" class="btn btn-secondary" style="height:24px;padding:0 9px;font-size:11.5px">${tr('替换输入框', 'Replace')}</button>
                             <button id="btn-dtr-bilingual" class="btn btn-secondary" style="height:24px;padding:0 9px;font-size:11.5px">${tr('双语发送', 'Send Bilingual')}</button>
                             <button id="btn-dtr-send" class="btn btn-primary" style="height:24px;padding:0 9px;font-size:11.5px">${tr('发送译文', 'Send Translated')}</button>
                           </div>`
                        : `<div class="stage-sub" style="margin-top:4px">${tr('在输入框写好内容后点击「翻译」即可预览译文', 'Type in composer then click Translate')}</div>`
                    }
                  </div>`
                : ''
            }
            ${
              mentionQuery !== null && activeConv?.channel_type === 2
                ? (() => {
                    const mq = mentionQuery.toLowerCase();
                    const ms = (groupMembersCache.get(activeConv.target_id) || []).filter((m) => {
                      if (m.user_id === session.userId) return false;
                      const nm = (friendMap.get(m.user_id)?.display_name || m.display_name || m.nickname || m.user_id).toLowerCase();
                      return !mq || nm.includes(mq);
                    });
                    return `<div class="mention-popover">
                      ${!mq || 'all'.includes(mq) || '所有人'.includes(mq) ? `<button class="mention-item" data-pick-mention="${tr('所有人', 'All')}"><strong>@${tr('所有人', 'All')}</strong></button>` : ''}
                      ${ms.slice(0, 8).map((m) => {
                        const nm = friendMap.get(m.user_id)?.display_name || m.display_name || m.nickname || m.user_id;
                        return `<button class="mention-item" data-pick-mention="${esc(nm)}">${renderAvatarHtml(m.user_id, nm, m.avatar || '', false, 'width:22px;height:22px;border-radius:5px;')}<span>${esc(nm)}</span></button>`;
                      }).join('')}
                    </div>`;
                  })()
                : ''
            }
            ${
              multiSelectMode
                ? `<div class="multiselect-bar">
                    <span class="multiselect-count">${tr('已选择', 'Selected')} <strong>${multiSelected.size}</strong> ${tr('条消息', 'messages')}</span>
                    <div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap">
                      <button id="btn-ms-merge" class="btn btn-primary" ${multiSelected.size === 0 ? 'disabled' : ''}>${tr('合并转发', 'Merge Fwd')}</button>
                      <button id="btn-ms-fwd" class="btn btn-secondary" ${multiSelected.size === 0 ? 'disabled' : ''}>${tr('逐条转发', 'Forward')}</button>
                      <button id="btn-ms-fav" class="btn btn-secondary" ${multiSelected.size === 0 ? 'disabled' : ''}>${tr('收藏', 'Save')}</button>
                      <button id="btn-ms-del" class="btn btn-danger" ${multiSelected.size === 0 ? 'disabled' : ''}>${tr('删除', 'Delete')}</button>
                      <button id="btn-ms-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
                    </div>
                  </div>`
                : window.innerWidth <= 768
                  ? `<div class="composer-card" style="padding:5px 6px;gap:4px;align-items:center">
                      <button id="btn-mob-voice-mode" class="composer-icon-btn" title="${mobVoiceMode ? tr('切换键盘', 'Keyboard') : tr('语音消息', 'Voice')}">
                        ${mobVoiceMode
                          ? '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M8 15h8"/></svg>'
                          : '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="23"/></svg>'}
                      </button>
                      ${
                        mobVoiceMode
                          ? `<button id="btn-tool-voice" class="m-voice-hold-btn ${voiceRecording ? 'recording' : ''}">${voiceRecording ? tr('正在录音… 点击发送', 'Recording… Tap to send') : tr('点击开始录音', 'Tap to record voice')}</button>
                             <textarea id="msg-input" class="composer-input" style="display:none"></textarea>`
                          : `<textarea id="msg-input" class="composer-input" placeholder="${tr('发消息…', 'Message…')}"></textarea>`
                      }
                      <button id="btn-tool-emoji" class="composer-icon-btn" title="${tr('表情', 'Emoji')}">
                        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" y1="9" x2="9.01" y2="9"/><line x1="15" y1="9" x2="15.01" y2="9"/></svg>
                      </button>
                      <button id="btn-mob-plus" class="composer-icon-btn" title="${tr('更多功能', 'More')}">
                        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="16"/><line x1="8" y1="12" x2="16" y2="12"/></svg>
                      </button>
                      <button id="btn-send" class="send-btn" style="display:none">${tr('发送', 'Send')}</button>
                      <input type="file" id="in-file-upload" style="display:none" />
                      <input type="file" id="in-photo-upload" accept="image/*" style="display:none" />
                      <input type="file" id="in-camera-upload" accept="image/*" capture="environment" style="display:none" />
                    </div>
                    ${
                      mobPlusOpen
                        ? `<div class="m-plus-tray">
                            <button class="m-plus-tile" id="mp-photo"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg></span><span>${tr('相册', 'Photo')}</span></button>
                            <button class="m-plus-tile" id="mp-camera"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2z"/><circle cx="12" cy="13" r="4"/></svg></span><span>${tr('拍照', 'Camera')}</span></button>
                            <button class="m-plus-tile" id="mp-file"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg></span><span>${tr('文件', 'File')}</span></button>
                            <button class="m-plus-tile" id="mp-rp"><span class="m-plus-tile-ic" style="color:#e5484d"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="5" width="18" height="14" rx="2"/><polyline points="3 7 12 13 21 7"/></svg></span><span>${tr('红包', 'Red Packet')}</span></button>
                            <button class="m-plus-tile" id="mp-tx"><span class="m-plus-tile-ic" style="color:#d97706"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><polyline points="17 1 21 5 17 9"/><path d="M3 11V9a4 4 0 0 1 4-4h14"/><polyline points="7 23 3 19 7 15"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/></svg></span><span>${tr('转账', 'Transfer')}</span></button>
                            <button class="m-plus-tile" id="mp-search"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg></span><span>${tr('查找记录', 'Search')}</span></button>
                            <button class="m-plus-tile" id="mp-favs"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg></span><span>${tr('我的收藏', 'Saved')}</span></button>
                            <button class="m-plus-tile" id="mp-dtr"><span class="m-plus-tile-ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M5 8l6 6"/><path d="M4 14l6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="M22 22l-5-10-5 10"/><path d="M14 18h6"/></svg></span><span>${tr('发前翻译', 'Translate')}</span></button>
                          </div>`
                        : ''
                    }`
                  : `<div class="composer-card">
              <textarea id="msg-input" class="composer-input" placeholder="${sendWithCtrlEnter ? tr('输入消息，按 Ctrl / ⌘ + Enter 发送', 'Type a message…') : tr('输入消息，按 Enter 发送，Shift+Enter 换行', 'Type a message…')}"></textarea>
              <div class="composer-bar">
                <div class="composer-icons">
                  <button id="btn-tool-emoji" class="composer-icon-btn" title="${tr('表情', 'Emoji')}">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" y1="9" x2="9.01" y2="9"/><line x1="15" y1="9" x2="15.01" y2="9"/></svg>
                  </button>
                  <button id="btn-tool-attach" class="composer-icon-btn" title="${tr('发送图片 / 文件', 'Send image / file')}">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48"/></svg>
                  </button>
                  <input type="file" id="in-file-upload" style="display:none" />
                  <button id="btn-tool-voice" class="composer-icon-btn ${voiceRecording ? 'recording' : ''}" title="${voiceRecording ? tr('点击停止并发送语音', 'Stop & send voice') : tr('录制语音消息', 'Record voice note')}">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="23"/><line x1="8" y1="23" x2="16" y2="23"/></svg>
                  </button>
                  <button id="btn-open-pay" class="composer-icon-btn" title="${tr('发加密红包 / 转账', 'Red Packet / Transfer')}">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="5" width="18" height="14" rx="2"/><polyline points="3 7 12 13 21 7"/></svg>
                  </button>
                  <button id="btn-tool-draft-tr" class="composer-icon-btn ${draftTrOpen ? 'active' : ''}" title="${tr('发送前翻译草稿', 'Translate draft')}">
                    <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M5 8l6 6"/><path d="M4 14l6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="M22 22l-5-10-5 10"/><path d="M14 18h6"/></svg>
                  </button>
                </div>
                <div class="composer-right">
                  <span id="composer-char-count" class="composer-char-count" style="display:none"></span>
                  <button id="btn-send" class="send-btn">${tr('发送', 'Send')}</button>
                </div>
              </div>
            </div>`
            }
          </div>
        </div>
        ${drawerHtml}
      </div>`;
  }

  function renderSettingsStage() {
    const myAv = ensurePortrait(session.userId, session.avatar, false);
    const wAddr = walletData?.wallet_address || session.walletAddress || '';
    const shortWallet = wAddr.length > 12
      ? `${wAddr.slice(0, 6)}…${wAddr.slice(-4)}`
      : `ID ${session.userId}`;
    const usdtRec = (walletData?.balances || []).find((b) => b.asset === 'USDT');
    const usdtStr = usdtRec?.available_text ?? '0.00';
    const mobileMeHtml = `
      <div class="mobile-me-page">
        <div class="m-me-card">
          <div id="m-btn-upload-avatar" class="avatar" style="width:56px;height:56px;border-radius:10px;cursor:pointer;background:${myAv ? 'transparent' : avatarColor(session.userId || session.nickname)}" title="${tr('点击更换头像', 'Tap to change avatar')}">
            ${myAv ? `<img src="${myAv}" alt="" />` : esc(initials(session.nickname || session.userId))}
          </div>
          <input type="file" id="in-avatar-upload" accept="image/*" style="display:none" />
          <div style="flex:1;min-width:0">
            ${
              mobileEditingNick
                ? `<div style="display:flex;gap:6px;align-items:center">
                     <input id="m-nick-in" class="search-input" style="padding-left:10px;height:34px" value="${esc(session.nickname || '')}" />
                     <button id="m-nick-save" class="btn btn-primary" style="height:34px;padding:0 12px">${tr('保存', 'Save')}</button>
                   </div>`
                : `<div style="display:flex;align-items:center;gap:8px">
                     <div style="font-size:18px;font-weight:700;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(session.nickname || session.userId)}</div>
                     <button id="m-edit-nick" class="msg-trans-hide" style="font-size:12px">${tr('编辑', 'Edit')}</button>
                   </div>`
            }
            <div class="stage-sub" style="font-family:ui-monospace,monospace;margin-top:3px" data-copy-text="${esc(wAddr || session.userId)}">${tr('钱包号：', 'Wallet: ')}${esc(shortWallet)}</div>
            <div style="margin-top:6px"><span class="wallet-live-pill" style="background:var(--bg)"><span class="presence-dot online" style="margin-inline-end:5px"></span>${tr('在线', 'Online')}</span></div>
          </div>
          <button id="m-open-my-qr" class="icon-btn" title="${tr('我的二维码名片', 'My QR Code')}">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/><path d="M14 14h3v3h-3zM20 14v3M14 20h7"/></svg>
          </button>
        </div>
        <div class="m-me-band">
          <button class="m-me-row" data-nav="wallet">
            <span class="m-me-row-left">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/></svg>
              <span>${tr('我的钱包', 'Wallet')}</span>
            </span>
            <span class="stage-sub" style="font-family:ui-monospace,monospace">${esc(usdtStr)} USDT ›</span>
          </button>
          <button class="m-me-row" id="m-open-favs">
            <span class="m-me-row-left">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg>
              <span>${tr('我的收藏', 'Saved messages')}</span>
            </span>
            <span class="stage-sub">${Object.keys(msgFavs).length} ›</span>
          </button>
        </div>
        <div class="m-me-band">
          <div class="m-me-row" style="cursor:default">
            <span>${tr('深色模式', 'Dark Mode')}</span>
            <button id="m-toggle-theme" class="kui-switch ${theme === 'dark' ? 'on' : ''}"></button>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('界面语言', 'Language')}</span>
            <div class="seg-group">
              ${LANG_OPTS.map((o) => `<button class="seg-btn ${lang === o.code ? 'active' : ''}" data-set-lang="${o.code}">${o.label}</button>`).join('')}
            </div>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('主题色', 'Accent')}</span>
            <div class="m-me-accent-dots">
              ${ACCENT_OPTS.map((a) => `<button class="m-me-dot" style="background:${a.color}" data-set-accent="${a.id}" title="${a.zh}">${accent === a.id ? '✓' : ''}</button>`).join('')}
            </div>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('消息字号', 'Text Size')}</span>
            <div class="seg-group">
              <button class="seg-btn ${fontScale === 'small' ? 'active' : ''}" data-font-scale="small">${tr('小', 'S')}</button>
              <button class="seg-btn ${fontScale === 'default' ? 'active' : ''}" data-font-scale="default">${tr('默认', 'M')}</button>
              <button class="seg-btn ${fontScale === 'large' ? 'active' : ''}" data-font-scale="large">${tr('大', 'L')}</button>
            </div>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('消息提示音', 'Alert Sound')}</span>
            <button id="m-toggle-sound" class="kui-switch ${notifSound ? 'on' : ''}"></button>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('紧凑密度', 'Compact')}</span>
            <button id="m-toggle-compact" class="kui-switch ${compactDensity ? 'on' : ''}"></button>
          </div>
          <div class="m-me-row" style="cursor:default">
            <span>${tr('减弱动效', 'Reduce Motion')}</span>
            <button id="m-toggle-motion" class="kui-switch ${reduceMotion ? 'on' : ''}"></button>
          </div>
          <button class="m-me-row" id="m-clear-cache">
            <span>${tr('清理本地缓存与草稿', 'Clear Local Cache')}</span>
            <span class="stage-sub">›</span>
          </button>
          <button class="m-me-row" id="m-open-devices">
            <span class="m-me-row-left">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="2" y="3" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/></svg>
              <span>${tr('登录设备管理', 'Active Devices')}</span>
            </span>
            <span class="stage-sub">›</span>
          </button>
          <button class="m-me-row" id="m-open-blocked">
            <span class="m-me-row-left">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="10"/><line x1="4.93" y1="4.93" x2="19.07" y2="19.07"/></svg>
              <span>${tr('黑名单', 'Blocked Users')}</span>
            </span>
            <span class="stage-sub">${blockedSet.size} ›</span>
          </button>
          <button class="m-me-row" id="m-open-feedback">
            <span class="m-me-row-left">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>
              <span>${tr('问题反馈', 'Feedback')}</span>
            </span>
            <span class="stage-sub">›</span>
          </button>
          <a class="m-me-row" href="https://github.com/kense-labs/kchat/releases" target="_blank" rel="noreferrer" style="text-decoration:none">
            <span>${tr('关于 KChat', 'About KChat')}</span>
            <span class="stage-sub">v0.2.35 ›</span>
          </a>
        </div>
        <button id="m-btn-logout" class="m-me-logout">${tr('退出登录', 'Log Out')}</button>
      </div>`;
    if (![0, 1, 2, 3, 4, 5, 6, 7, 8].includes(settingsPage)) settingsPage = 0;
    const CAT_TITLES = {
      0: tr('个人资料', 'Profile'),
      1: tr('安全与设备', 'Security & Devices'),
      2: tr('外观', 'Appearance'),
      3: tr('快捷键', 'Shortcuts'),
      4: tr('通知与隐私', 'Notifications & Privacy'),
      5: tr('网络与存储', 'Network & Storage'),
      6: tr('语言与翻译', 'Language & Translation'),
      7: tr('语音与音频', 'Voice & Audio'),
      8: tr('关于 KChat', 'About KChat'),
    };
    const renderNavBtn = (id, icon) => `
      <button class="settings-cat-btn ${settingsPage === id ? 'active' : ''}" data-settings-page="${id}">
        <span style="display:inline-flex;opacity:0.78">${icon}</span>
        <span>${CAT_TITLES[id]}</span>
      </button>`;

    let bodyHtml = '';
    if (settingsPage === 0) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('个人资料', 'Profile')}</div>
        <div class="card-box">
          <div style="display:flex;align-items:center;gap:14px;padding:6px 0 14px;border-bottom:1px solid var(--border)">
            <div class="avatar" style="width:48px;height:48px;border-radius:9px;background:${myAv ? 'transparent' : avatarColor(session.nickname || session.userId)}">
              ${myAv ? `<img src="${myAv}" alt="" />` : esc(initials(session.nickname || session.userId))}
            </div>
            <div style="flex:1;min-width:0">
              <div style="font-size:15px;font-weight:600">${esc(session.nickname || session.userId)}</div>
              <div class="stage-sub" style="font-family:ui-monospace,monospace;cursor:pointer" id="btn-copy-my-wallet" title="${tr('点击复制', 'Click to copy')}">${esc(shortWallet)}</div>
            </div>
            <button id="btn-upload-avatar" class="btn btn-secondary" style="height:30px;padding:0 12px">${tr('更换头像', 'Change photo')}</button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('我的收藏', 'Saved messages')}</div>
              <div class="stage-sub">${tr('查看已收藏的重要聊天消息', 'View your bookmarked messages')} (${Object.keys(msgFavs).length})</div>
            </div>
            <button id="btn-settings-favs" class="btn btn-secondary">${tr('查看收藏', 'Open')}</button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('显示昵称', 'Display name')}</div>
              <div class="stage-sub">${tr('在单聊、群聊与通讯录中显示。', 'Visible in chats and contacts.')}</div>
            </div>
            <div style="display:flex;gap:6px;align-items:center">
              <input id="set-nick-in" class="search-input" style="width:168px;padding-left:10px" value="${esc(session.nickname || '')}" placeholder="${tr('输入昵称', 'Nickname')}" />
              <button id="btn-save-nick" class="btn btn-save-muted" style="height:30px;padding:0 12px" disabled>${tr('保存', 'Save')}</button>
            </div>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('退出当前账号', 'Sign out')}</div>
              <div class="stage-sub">${tr('退出网页端会话，不影响本机桌面端登录状态。', 'Sign out of KChat Web only.')}</div>
            </div>
            <button id="btn-logout" class="btn btn-danger">${tr('退出登录', 'Sign out')}</button>
          </div>
        </div>`;
    } else if (settingsPage === 1) {
      ensureSessions();
      const sList = Array.isArray(activeSessions) ? activeSessions : [];
      bodyHtml = `
        <div class="settings-sec-title">${tr('钱包与会话安全', 'Wallet & Session Security')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('钱包身份地址', 'Wallet identity')}</div>
              <div class="stage-sub" style="font-family:ui-monospace,monospace">${esc(session.walletAddress || session.userId)}</div>
            </div>
            <button id="btn-copy-my-wallet" class="btn btn-secondary">${tr('复制', 'Copy')}</button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('登录方式', 'Authentication')}</div>
              <div class="stage-sub">${tr('仅支持 KChat 钱包签名或本机桌面端一键授权，私钥永不离机。', 'KChat Wallet / Desktop bridge only.')}</div>
            </div>
            <span class="coin-net-tag">EIP-191</span>
          </div>
          ${
            localWallet
              ? `<div class="settings-row">
                  <div>
                    <div style="font-weight:500">${tr('导出加密密钥备份 (.kcb)', 'Export .kcb Backup')}</div>
                    <div class="stage-sub">${tr('下载当前浏览器保存的加密钱包备份文件。', 'Download encrypted wallet backup.')}</div>
                  </div>
                  <button id="btn-export-kcb" class="btn btn-secondary">${tr('导出 .kcb', 'Export')}</button>
                </div>
                <div class="settings-row">
                  <div>
                    <div style="font-weight:500">${tr('清除浏览器本机密钥', 'Clear browser local wallet')}</div>
                    <div class="stage-sub">${tr('移除保存在当前浏览器中的加密密钥，不影响 .kcb 备份文件。', 'Remove encrypted key from this browser.')}</div>
                  </div>
                  <button id="btn-clear-local-wallet" class="btn btn-danger">${tr('清除', 'Clear')}</button>
                </div>`
              : ''
          }
        </div>
        <div class="settings-sec-title" style="margin-top:18px;display:flex;align-items:center;justify-content:space-between">
          <span>${tr('已登录设备', 'Active Sessions')}</span>
          ${sList.length > 1 ? `<button id="btn-revoke-other-sessions" class="btn btn-secondary" style="height:26px;font-size:12px">${tr('下线其他全部设备', 'Revoke all others')}</button>` : ''}
        </div>
        <div class="card-box">
          ${
            sessionsLoading
              ? `<div class="stage-sub" style="padding:14px 0">${tr('正在加载设备列表…', 'Loading sessions…')}</div>`
              : sList.length === 0
                ? `<div class="stage-sub" style="padding:14px 0">${tr('当前仅此一台设备在线', 'Only this device is active')}</div>`
                : sList.map((s) => `
                    <div class="settings-row">
                      <div>
                        <div style="font-weight:500">${esc(s.device_name || s.platform || 'KChat Client')} ${s.is_current ? `<span class="coin-net-tag">${tr('当前设备', 'Current')}</span>` : ''}</div>
                        <div class="stage-sub">${esc(s.ip || '')} ${s.last_active_at ? `· ${formatTime(s.last_active_at)}` : ''}</div>
                      </div>
                      ${s.is_current ? '' : `<button class="btn btn-secondary" data-revoke-sid="${esc(s.session_id || s.id || '')}">${tr('下线', 'Revoke')}</button>`}
                    </div>`).join('')
          }
        </div>`;
    } else if (settingsPage === 2) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('外观主题', 'Appearance')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('主题模式', 'Theme mode')}</div>
              <div class="stage-sub">${tr('与 KChat 桌面端 Kense OS Zeron 视觉完全对齐。', 'Aligned 1:1 with Desktop Zeron palette.')}</div>
            </div>
            <div class="seg-group">
              <button class="seg-btn ${theme === 'auto' ? 'active' : ''}" data-set-theme="auto">${tr('跟随系统', 'Auto')}</button>
              <button class="seg-btn ${theme === 'light' ? 'active' : ''}" data-set-theme="light">${tr('浅色', 'Light')}</button>
              <button class="seg-btn ${theme === 'dark' ? 'active' : ''}" data-set-theme="dark">${tr('深色', 'Dark')}</button>
            </div>
          </div>
          <div class="settings-row" style="flex-direction:column;align-items:flex-start;gap:10px">
            <div>
              <div style="font-weight:500">${tr('强调色', 'Accent color')}</div>
              <div class="stage-sub">${tr('与桌面端 6 款强调色一致，实时应用于气泡与主按钮。', 'Matches Desktop 6 accent palettes.')}</div>
            </div>
            <div class="accent-swatches">
              ${ACCENT_OPTS.map((a) => `
                <button class="accent-swatch ${accent === a.id ? 'active' : ''}" data-set-accent="${a.id}">
                  <span class="accent-dot" style="background:${a.color}"></span>
                  <span>${lang === 'en' ? a.en : a.zh}</span>
                </button>`).join('')}
            </div>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('消息字号', 'Message text size')}</div>
              <div class="stage-sub">${tr('调整聊天消息气泡文字大小', 'Adjust chat bubble font scale')}</div>
            </div>
            <div class="seg-group">
              <button class="seg-btn ${fontScale === 'small' ? 'active' : ''}" data-font-scale="small">${tr('小', 'Small')}</button>
              <button class="seg-btn ${fontScale === 'default' ? 'active' : ''}" data-font-scale="default">${tr('默认', 'Default')}</button>
              <button class="seg-btn ${fontScale === 'large' ? 'active' : ''}" data-font-scale="large">${tr('大', 'Large')}</button>
            </div>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('紧凑密度', 'Compact density')}</div>
              <div class="stage-sub">${tr('减小列表与消息间距，一屏展示更多内容', 'Tighter rows and message spacing')}</div>
            </div>
            <button id="btn-toggle-compact" class="kui-switch ${compactDensity ? 'on' : ''}"></button>
          </div>
        </div>`;
    } else if (settingsPage === 3) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('消息发送快捷键', 'Message Sending')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('发送按键', 'Send key')}</div>
              <div class="stage-sub">${sendWithCtrlEnter ? tr('按 Ctrl / ⌘ + Enter 发送，Enter 换行', 'Ctrl/Cmd+Enter sends') : tr('按 Enter 发送，Shift + Enter 换行', 'Enter sends, Shift+Enter newline')}</div>
            </div>
            <div class="seg-group">
              <button class="seg-btn ${!sendWithCtrlEnter ? 'active' : ''}" data-send-key="enter">Enter</button>
              <button class="seg-btn ${sendWithCtrlEnter ? 'active' : ''}" data-send-key="ctrl">Ctrl / ⌘ + Enter</button>
            </div>
          </div>
        </div>
        <div class="settings-sec-title" style="margin-top:18px">${tr('全局快捷键', 'Global Shortcuts')}</div>
        <div class="card-box">
          <div class="settings-row"><span>${tr('快速搜索会话与联系人', 'Quick search chats & contacts')}</span><span class="kbd-badge">⌘ / Ctrl + K</span></div>
          <div class="settings-row"><span>${tr('搜索当前聊天记录', 'Find in current chat')}</span><span class="kbd-badge">⌘ / Ctrl + F</span></div>
          <div class="settings-row"><span>${tr('打开偏好设置', 'Open Settings')}</span><span class="kbd-badge">⌘ / Ctrl + ,</span></div>
          <div class="settings-row"><span>${tr('关闭弹窗 / 抽屉 / 搜索栏', 'Dismiss modal / drawer')}</span><span class="kbd-badge">Esc</span></div>
        </div>`;
    } else if (settingsPage === 4) {
      const notifPerm = typeof Notification !== 'undefined' ? Notification.permission : 'unsupported';
      bodyHtml = `
        <div class="settings-sec-title">${tr('消息通知', 'Notifications')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('浏览器桌面通知', 'Desktop notifications')}</div>
              <div class="stage-sub">${notifPerm === 'granted' ? tr('已授权接收系统推送提醒', 'Permission granted') : tr('点击开启浏览器新消息提醒', 'Enable browser alerts for new messages')}</div>
            </div>
            <button id="btn-toggle-sys-notif" class="btn btn-secondary">${notifPerm === 'granted' ? tr('测试通知', 'Test') : tr('开启权限', 'Enable')}</button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('新消息提示音', 'Notification sound')}</div>
              <div class="stage-sub">${tr('收到新消息时播放轻柔提示音', 'Play a subtle chime on incoming messages')}</div>
            </div>
            <div style="display:flex;align-items:center;gap:8px">
              <button id="btn-test-sound" class="btn btn-secondary" style="height:26px;font-size:12px">${tr('试听', 'Test')}</button>
              <button id="btn-toggle-sound" class="kui-switch ${notifSound ? 'on' : ''}"></button>
            </div>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('全局免打扰', 'Do Not Disturb')}</div>
              <div class="stage-sub">${tr('开启后暂停所有通知弹窗与提示音', 'Silence all alerts and chimes')}</div>
            </div>
            <button id="btn-toggle-dnd" class="kui-switch ${notifDnd ? 'on' : ''}"></button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('隐藏通知消息正文', 'Hide message preview')}</div>
              <div class="stage-sub">${tr('通知仅显示发件人，保护屏幕隐私', 'Show sender only in alerts')}</div>
            </div>
            <button id="btn-toggle-hide-prev" class="kui-switch ${notifHidePreview ? 'on' : ''}"></button>
          </div>
        </div>
        <div class="settings-sec-title" style="margin-top:18px">${tr('隐私与性能偏好', 'Privacy & Motion')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('减弱动效', 'Reduce motion')}</div>
              <div class="stage-sub">${tr('减少界面过渡动画，适合低功耗或高帧率偏好。', 'Disable UI transitions and animations.')}</div>
            </div>
            <button id="btn-toggle-motion" class="kui-switch ${reduceMotion ? 'on' : ''}"></button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('黑名单管理', 'Blocked users')}</div>
              <div class="stage-sub">${tr('当前已拉黑', 'Currently blocked')}: ${blockedSet.size}</div>
            </div>
            <button id="btn-go-blocked" class="btn btn-secondary">${tr('查看黑名单', 'Manage')}</button>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('清理本地缓存与草稿', 'Clear local cache & drafts')}</div>
              <div class="stage-sub">${tr('清空浏览器中的消息缓存、草稿与译文缓存，不影响云端消息。', 'Clears browser caches and drafts only.')}</div>
            </div>
            <button id="btn-clear-local-cache" class="btn btn-secondary">${tr('立即清理', 'Clear')}</button>
          </div>
        </div>`;
    } else if (settingsPage === 5) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('网络连接状态', 'Network Status')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('网关延迟检测', 'Gateway Latency (RTT)')}</div>
              <div class="stage-sub">${esc(window.location.origin)} · ${lastRttMs !== null ? `${lastRttMs} ms` : tr('点击测速', 'Click to test')}</div>
            </div>
            <button id="btn-ping-rtt" class="btn btn-secondary">${tr('测速', 'Ping')}</button>
          </div>
        </div>
        <div class="settings-sec-title" style="margin-top:18px">${tr('本地存储统计', 'Local Storage')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('缓存与草稿占用', 'Cached data')}</div>
              <div class="stage-sub">${msgCache.size} ${tr('个会话缓存', 'chats')} · ${Object.keys(convDrafts).length} ${tr('条草稿', 'drafts')} · ${Object.keys(msgFavs).length} ${tr('条收藏', 'saved')}</div>
            </div>
            <button id="btn-clear-local-cache" class="btn btn-secondary">${tr('清理缓存', 'Clear')}</button>
          </div>
        </div>`;
    } else if (settingsPage === 6) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('语言与排版', 'Language & Layout')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('界面语言', 'Interface language')}</div>
              <div class="stage-sub">${tr('支持简体中文、English、فارسی（自动 RTL）。', 'Chinese, English, and Persian (RTL).')}</div>
            </div>
            <div class="seg-group">
              ${LANG_OPTS.map((o) => `<button class="seg-btn ${lang === o.code ? 'active' : ''}" data-set-lang="${o.code}">${o.label}</button>`).join('')}
            </div>
          </div>
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('排版文字方向', 'Text direction')}</div>
              <div class="stage-sub">${tr('可手动强制从左到右（LTR）或从右到左（RTL）。', 'Override automatic layout direction.')}</div>
            </div>
            <div class="seg-group">
              <button class="seg-btn ${dirMode === 'auto' ? 'active' : ''}" data-set-dir="auto">${tr('自动', 'Auto')}</button>
              <button class="seg-btn ${dirMode === 'ltr' ? 'active' : ''}" data-set-dir="ltr">LTR</button>
              <button class="seg-btn ${dirMode === 'rtl' ? 'active' : ''}" data-set-dir="rtl">RTL</button>
            </div>
          </div>
        </div>`;
    } else if (settingsPage === 7) {
      bodyHtml = `
        <div class="settings-sec-title">${tr('麦克风输入设备', 'Microphone Input')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:500">${tr('录音输入源', 'Input device')}</div>
              <div class="stage-sub">${tr('用于聊天窗口录制语音消息', 'Used when recording voice notes')}</div>
            </div>
            <div style="display:flex;gap:8px;align-items:center">
              <select id="sel-mic-device" class="search-input" style="width:200px;padding-left:8px">
                <option value="">${tr('系统默认麦克风', 'System default')}</option>
                ${micDevices.map((d, i) => `<option value="${esc(d.deviceId)}" ${selectedMicId === d.deviceId ? 'selected' : ''}>${esc(d.label || `${tr('麦克风', 'Microphone')} ${i + 1}`)}</option>`).join('')}
              </select>
              <button id="btn-refresh-mics" class="btn btn-secondary">${tr('刷新', 'Refresh')}</button>
            </div>
          </div>
        </div>`;
    } else {
      bodyHtml = `
        <div class="settings-sec-title">${tr('关于 KChat', 'About KChat')}</div>
        <div class="card-box">
          <div class="settings-row">
            <div>
              <div style="font-weight:600">KChat Web</div>
              <div class="stage-sub">v0.2.35 · Kense OS Zeron UI · ${esc(window.location.origin)}</div>
            </div>
            <a href="https://github.com/kense-labs/kchat/releases" target="_blank" rel="noreferrer" class="btn btn-secondary" style="text-decoration:none">GitHub Releases</a>
          </div>
        </div>
        <div class="settings-sec-title" style="margin-top:18px">${tr('问题反馈', 'Send Feedback')}</div>
        <div class="card-box" style="padding:14px">
          <textarea id="in-feedback" class="search-input" style="width:100%;height:88px;padding:10px;resize:vertical;line-height:1.5" placeholder="${tr('遇到问题或有功能建议？写在这里直接提交给团队…', 'Describe a bug or feature request…')}"></textarea>
          <div style="display:flex;justify-content:flex-end;margin-top:10px">
            <button id="btn-submit-feedback" class="btn btn-primary">${tr('提交反馈', 'Submit Feedback')}</button>
          </div>
        </div>`;
    }

    return `
      ${mobileMeHtml}
      <div class="settings-shell">
        <aside class="settings-nav">
          <div class="settings-nav-hdr">${tr('偏好设置', 'Settings')}</div>
          <div class="settings-nav-list">
            <div class="settings-group-lbl">${tr('账号', 'Account')}</div>
            ${renderNavBtn(0, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>')}
            ${renderNavBtn(1, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>')}
            <div class="settings-group-lbl">${tr('偏好设置', 'Preferences')}</div>
            ${renderNavBtn(2, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2"/></svg>')}
            ${renderNavBtn(4, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 0 1-3.46 0"/></svg>')}
            ${renderNavBtn(5, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M21 12c0 1.66-4 3-9 3s-9-1.34-9-3"/><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5"/></svg>')}
            ${renderNavBtn(6, GLOBE_SVG)}
            ${renderNavBtn(7, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/></svg>')}
            ${renderNavBtn(3, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="2" y="4" width="20" height="16" rx="2"/><path d="M6 8h.01M10 8h.01M14 8h.01M18 8h.01M8 16h8"/></svg>')}
            <div class="settings-group-lbl">${tr('系统', 'System')}</div>
            ${renderNavBtn(8, '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="10"/><line x1="12" y1="16" x2="12" y2="12"/><line x1="12" y1="8" x2="12.01" y2="8"/></svg>')}
          </div>
        </aside>
        <section class="settings-detail">
          <div class="settings-detail-hdr">${CAT_TITLES[settingsPage]}</div>
          <div class="settings-detail-body">
            <div class="settings-section">${bodyHtml}</div>
          </div>
        </section>
      </div>`;
  }

  function renderContactsStage() {
    const q = contactsSearch.trim().toLowerCase();
    const filteredFriends = friends.filter((f) => {
      if (!q) return true;
      const n = (f.display_name || f.nickname || f.user_id || '').toLowerCase();
      return n.includes(q) || String(f.user_id || '').toLowerCase().includes(q);
    });
    const filteredGroups = groups.filter((g) => {
      if (!q) return true;
      return (g.group_name || g.group_id || '').toLowerCase().includes(q);
    });

    let rightHtml = '';
    if (contactsTab === 'requests') {
      rightHtml = `
        <div class="stage-header">
          <div style="display:flex;align-items:center;gap:8px">
            <button class="mobile-back-btn" data-ctab="friends" title="${tr('返回', 'Back')}"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><polyline points="15 18 9 12 15 6"/></svg></button>
            <button class="btn btn-secondary m-hide" data-ctab="friends">← ${tr('返回', 'Back')}</button>
            <div class="stage-title">${tr('新的朋友', 'New friends')}</div>
          </div>
          <button class="btn btn-primary" data-ctab="add">+ ${tr('添加朋友', 'Add contact')}</button>
        </div>
        <div class="panel-body">
          <div class="settings-section" style="margin:0 auto">
            ${
              friendApps.length === 0
                ? `<div class="card-box" style="text-align:center;color:var(--text-sub);padding:32px">${tr('暂无新的好友申请', 'No friend requests')}</div>`
                : `<div class="card-box">
                    ${friendApps.map((a) => `
                      <div class="settings-row">
                        <div style="display:flex;align-items:center;gap:10px">
                          ${renderAvatarHtml(a.sponsor_id, a.nickname || a.sponsor_id, a.avatar || '', false, 'width:38px;height:38px;')}
                          <div>
                            <div style="font-weight:600">${esc(a.nickname || a.sponsor_id)}</div>
                            <div class="stage-sub">${esc(a.greeting || a.sponsor_id)}</div>
                          </div>
                        </div>
                        <div style="display:flex;gap:8px">
                          <button class="btn btn-secondary" data-decline-friend="${esc(a.sponsor_id)}">${tr('拒绝', 'Decline')}</button>
                          <button class="btn btn-primary" data-accept-friend="${esc(a.sponsor_id)}">${tr('同意', 'Accept')}</button>
                        </div>
                      </div>`).join('')}
                  </div>`
            }
            ${
              myFriendApps.length > 0
                ? `<div class="settings-sec-title" style="margin-top:18px">${tr('我发出的申请', 'Sent Requests')} (${myFriendApps.length})</div>
                   <div class="card-box">
                     ${myFriendApps.map((a) => {
                       const tid = a.recipient_id || a.friend_id || a.user_id || '';
                       return `
                         <div class="settings-row">
                           <div style="display:flex;align-items:center;gap:10px">
                             ${renderAvatarHtml(tid, a.nickname || tid, a.avatar || '', false, 'width:36px;height:36px;')}
                             <div>
                               <div style="font-weight:600">${esc(a.nickname || tid)}</div>
                               <div class="stage-sub">${esc(a.greeting || tr('等待对方同意', 'Pending'))}</div>
                             </div>
                           </div>
                           <button class="btn btn-secondary" data-cancel-app="${esc(tid)}">${tr('撤回', 'Cancel')}</button>
                         </div>`;
                     }).join('')}
                   </div>`
                : ''
            }
          </div>
        </div>`;
    } else if (contactsTab === 'blocked') {
      const bArr = Array.from(blockedSet);
      rightHtml = `
        <div class="stage-header">
          <div style="display:flex;align-items:center;gap:8px">
            <button class="mobile-back-btn" data-ctab="friends" title="${tr('返回', 'Back')}"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><polyline points="15 18 9 12 15 6"/></svg></button>
            <button class="btn btn-secondary m-hide" data-ctab="friends">← ${tr('返回', 'Back')}</button>
            <div class="stage-title">${tr('黑名单', 'Blocked Users')}</div>
          </div>
        </div>
        <div class="panel-body">
          <div class="settings-section" style="margin:0 auto">
            ${
              bArr.length === 0
                ? `<div class="card-box" style="text-align:center;color:var(--text-sub);padding:32px">${tr('黑名单为空', 'No blocked users')}</div>`
                : `<div class="card-box">
                    ${bArr.map((uid) => {
                      const fRec = friendMap.get(uid);
                      const nm = fRec?.display_name || fRec?.nickname || uid;
                      return `
                        <div class="settings-row">
                          <div style="display:flex;align-items:center;gap:10px">
                            ${renderAvatarHtml(uid, nm, fRec?.avatar || '', false, 'width:36px;height:36px;')}
                            <div>
                              <div style="font-weight:600">${esc(nm)}</div>
                              <div class="stage-sub" style="font-family:ui-monospace,monospace">${esc(uid)}</div>
                            </div>
                          </div>
                          <button class="btn btn-secondary" data-unblock-uid="${esc(uid)}">${tr('解除拉黑', 'Unblock')}</button>
                        </div>`;
                    }).join('')}
                  </div>`
            }
          </div>
        </div>`;
    } else if (contactsTab === 'add') {
      rightHtml = `
        <div class="stage-header">
          <div style="display:flex;align-items:center;gap:8px">
            <button class="mobile-back-btn" data-ctab="friends" title="${tr('返回', 'Back')}"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><polyline points="15 18 9 12 15 6"/></svg></button>
            <button class="btn btn-secondary m-hide" data-ctab="friends">← ${tr('返回', 'Back')}</button>
            <div class="stage-title">${tr('添加朋友', 'Add contact')}</div>
          </div>
        </div>
        <div class="panel-body">
          <div class="card-box" style="max-width:520px;margin:0 auto 14px">
            <div style="font-weight:600;margin-bottom:8px">${tr('搜索用户（昵称 / User ID / 钱包地址）', 'Search users')}</div>
            <div style="display:flex;gap:8px">
              <input id="dir-user-search" class="search-input" style="padding-left:10px;flex:1" value="${esc(userSearchQuery)}" placeholder="${tr('输入关键词搜索…', 'Enter keyword…')}" />
              <button id="btn-user-search" class="btn btn-primary">${tr('搜索', 'Search')}</button>
            </div>
            ${
              userSearchResults.length > 0
                ? `<div style="margin-top:10px;border-top:1px solid var(--border);padding-top:6px">
                     ${userSearchResults.map((u) => {
                       const uid = u.user_id || '';
                       const isFr = friends.some((f) => f.user_id === uid);
                       return `
                         <div class="settings-row">
                           <div style="display:flex;align-items:center;gap:10px">
                             ${renderAvatarHtml(uid, u.nickname || uid, u.avatar || u.user_portrait || '', false, 'width:34px;height:34px;')}
                             <div>
                               <div style="font-weight:600">${esc(u.nickname || uid)}</div>
                               <div class="stage-sub" style="font-family:ui-monospace,monospace">${esc(uid)}</div>
                             </div>
                           </div>
                           ${isFr
                             ? `<button class="btn btn-secondary" data-start-chat="${esc(uid)}" data-chat-type="1" data-chat-name="${esc(u.nickname || uid)}">${tr('发消息', 'Message')}</button>`
                             : `<button class="btn btn-primary" data-quick-apply="${esc(uid)}">${tr('添加', 'Add')}</button>`}
                         </div>`;
                     }).join('')}
                   </div>`
                : ''
            }
          </div>
          <div class="card-box" style="max-width:520px;margin:0 auto">
            <div class="field"><label>${tr('直接按 User ID 或 0x 钱包地址添加', 'User ID or 0x wallet address')}</label><input id="dir-add-uid" placeholder="${tr('输入 User ID', 'Enter User ID')}" /></div>
            <div class="field"><label>${tr('打招呼附言（选填）', 'Greeting (optional)')}</label><input id="dir-add-greet" placeholder="${tr('你好，我是…', 'Hi, I am…')}" /></div>
            <div style="display:flex;justify-content:flex-end;margin-top:10px">
              <button id="dir-add-submit" class="btn btn-primary">${tr('发送好友申请', 'Send request')}</button>
            </div>
          </div>
        </div>`;
    } else if (selectedContact?.kind === 'friend') {
      const f = friends.find((x) => x.user_id === selectedContact.id);
      if (f) {
        const disp = f.display_name || f.nickname || f.user_id;
        const isConfRm = confirmRemoveFriend === f.user_id;
        rightHtml = `
          <div class="dir-detail-center">
            <div class="profile-card">
              <div class="profile-top">
                ${renderAvatarHtml(f.user_id, disp, f.avatar || f.user_portrait || '', false, 'width:54px;height:54px;border-radius:10px;')}
                <div style="flex:1;min-width:0">
                  <div style="font-size:17px;font-weight:700">${esc(disp)}</div>
                  ${f.display_name && f.nickname && f.display_name !== f.nickname ? `<div class="stage-sub">${tr('昵称：', 'Nickname: ')}${esc(f.nickname)}</div>` : ''}
                  <div style="display:flex;align-items:center;gap:6px;margin-top:4px">
                    <span class="stage-sub" style="font-family:ui-monospace,monospace">ID: ${esc(f.user_id)}</span>
                    <button class="btn btn-secondary" style="height:22px;padding:0 7px;font-size:11px" data-copy-text="${esc(f.user_id)}">${tr('复制', 'Copy')}</button>
                  </div>
                </div>
              </div>
              <div style="height:1px;background:var(--border)"></div>
              ${
                editingRemark
                  ? `<div style="padding:12px 0;display:flex;flex-direction:column;gap:8px">
                      <input id="remark-input" class="search-input" style="padding-left:10px" value="${esc(f.display_name || '')}" placeholder="${tr('备注名（仅自己可见）', 'Private remark')}" />
                      <div style="display:flex;justify-content:flex-end;gap:6px">
                        <button id="btn-remark-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
                        <button id="btn-remark-save" class="btn btn-primary" data-remark-uid="${esc(f.user_id)}">${tr('保存', 'Save')}</button>
                      </div>
                    </div>`
                  : `<div class="profile-row">
                      <div class="profile-row-lbl">${tr('备注', 'Remark')}</div>
                      <button id="btn-remark-edit" style="border:none;background:transparent;color:var(--accent);font-size:13px;cursor:pointer;padding:2px 4px;font-weight:500">
                        ${esc(f.display_name || tr('设置备注', 'Set remark'))} ›
                      </button>
                    </div>`
              }
              <div class="profile-row">
                <div class="profile-row-lbl">${tr('状态', 'Status')}</div>
                <div style="display:flex;align-items:center;gap:6px">
                  <span class="presence-dot ${onlineSet.has(f.user_id) ? 'online' : ''}"></span>
                  <span>${onlineSet.has(f.user_id) ? tr('在线', 'Online') : tr('离线', 'Offline')}</span>
                </div>
              </div>
              ${(() => {
                const mutual = groups.filter((g) => {
                  const ms = groupMembersCache.get(g.group_id);
                  return Array.isArray(ms) && ms.some((m) => m.user_id === f.user_id);
                });
                if (!mutual.length) return '';
                return `
                  <div class="profile-row">
                    <div class="profile-row-lbl">${tr('共同群聊', 'Groups')}</div>
                    <div class="mutual-chips">
                      ${mutual.slice(0, 3).map((g) => `<button class="mutual-chip" data-start-chat="${esc(g.group_id)}" data-chat-type="2" data-chat-name="${esc(g.group_name || g.group_id)}">${esc(g.group_name || g.group_id)}</button>`).join('')}
                    </div>
                  </div>`;
              })()}
              <div style="height:1px;background:var(--border)"></div>
              <div class="profile-actions">
                <button class="btn btn-primary" data-start-chat="${esc(f.user_id)}" data-chat-type="1" data-chat-name="${esc(disp)}">
                  <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>
                  <span>${tr('发消息', 'Message')}</span>
                </button>
                <button class="btn btn-secondary" id="btn-open-create-group">
                  <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
                  <span>${tr('发起群聊', 'New group')}</span>
                </button>
              </div>
              <div class="profile-danger-row">
                <button class="profile-danger-btn" style="display:inline-flex;align-items:center;justify-content:center;gap:5px" data-toggle-block="${esc(f.user_id)}">
                  <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="10"/><line x1="4.93" y1="4.93" x2="19.07" y2="19.07"/></svg>
                  <span>${blockedSet.has(f.user_id) ? tr('取消拉黑', 'Unblock') : tr('拉黑用户', 'Block user')}</span>
                </button>
                <div style="width:1px;height:18px;background:var(--border)"></div>
                <button class="profile-danger-btn danger" style="display:inline-flex;align-items:center;justify-content:center;gap:5px" data-remove-friend="${esc(f.user_id)}">
                  <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/><path d="M10 11v6M14 11v6"/></svg>
                  <span>${isConfRm ? tr('确认删除好友', 'Confirm removal') : tr('删除好友', 'Remove contact')}</span>
                </button>
              </div>
            </div>
          </div>`;
      }
    } else if (selectedContact?.kind === 'group') {
      const g = groups.find((x) => x.group_id === selectedContact.id);
      if (g) {
        const gname = g.group_name || g.group_id;
        const gMembers = ensureGroupMembers(g.group_id) || [];
        rightHtml = `
          <div class="dir-detail-center">
            <div class="profile-card">
              <div class="profile-top">
                ${renderAvatarHtml(g.group_id, gname, g.group_portrait || '', true, 'width:54px;height:54px;border-radius:10px;')}
                <div style="flex:1;min-width:0">
                  <div style="font-size:17px;font-weight:700">${esc(gname)}</div>
                  <div class="stage-sub" style="margin-top:3px">${g.member_count || gMembers.length ? `${g.member_count || gMembers.length} ${tr('位成员', 'members')}` : esc(g.group_id)}</div>
                </div>
              </div>
              ${
                gMembers.length > 0
                  ? `<div style="height:1px;background:var(--border);margin-bottom:12px"></div>
                     <div class="member-grid" style="margin-bottom:12px">
                       ${gMembers.slice(0, 12).map((m) => {
                         const fRec = friendMap.get(m.user_id);
                         const mn = (m.user_id === session?.userId ? session.nickname : '') || fRec?.display_name || m.display_name || m.nickname || m.user_id;
                         return `
                           <div class="member-tile" data-start-chat="${esc(m.user_id)}" data-chat-type="1" data-chat-name="${esc(mn)}" title="${esc(mn)}">
                             ${renderAvatarHtml(m.user_id, mn, m.avatar || m.user_portrait || fRec?.avatar || '', false, 'width:34px;height:34px;border-radius:6px;')}
                             <span class="member-tile-name">${esc(mn)}</span>
                           </div>`;
                       }).join('')}
                     </div>`
                  : ''
              }
              <div style="height:1px;background:var(--border)"></div>
              <div class="profile-actions">
                <button class="btn btn-primary" data-start-chat="${esc(g.group_id)}" data-chat-type="2" data-chat-name="${esc(gname)}">
                  <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>
                  <span>${tr('进入群聊', 'Open group chat')}</span>
                </button>
              </div>
            </div>
          </div>`;
      }
    }

    if (!rightHtml) {
      rightHtml = `
        <div class="empty-state">
          <img src="/kchat/v1/auth/wallet/kchat.png" width="52" height="52" style="opacity:0.4;border-radius:12px" />
          <div>${tr('选择联系人或群聊查看详情', 'Select a contact or group')}</div>
        </div>`;
    }

    return `
      <div style="display:flex;flex:1;height:100%;overflow:hidden">
        <section class="sidebar ${mobileInContactDetail ? 'm-hide' : ''}">
          <div class="mobile-top-hdr">
            <span></span>
            <span class="mobile-top-title">${tr('通讯录', 'Contacts')}</span>
            <button class="icon-btn" data-ctab="add" title="${tr('添加朋友', 'Add contact')}">
              <svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M16 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="8.5" cy="7" r="4"/><line x1="20" y1="8" x2="20" y2="14"/><line x1="23" y1="11" x2="17" y2="11"/></svg>
            </button>
          </div>
          <div class="sidebar-top">
            <div class="search-wrap">
              <span class="search-icon"><svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg></span>
              <input id="dir-search" class="search-input" value="${esc(contactsSearch)}" placeholder="${tr('搜索', 'Search')}" />
              ${contactsSearch ? '<button id="dir-search-clear" class="search-clear-btn">×</button>' : ''}
            </div>
            <button id="btn-quick-group" class="plus-btn m-hide" title="${tr('添加', 'Add')}">+</button>
          </div>
          <div class="dir-new-friends ${contactsTab === 'requests' ? 'active' : ''}" data-ctab="requests">
            <div class="dir-nf-icon">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M16 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="8.5" cy="7" r="4"/><line x1="20" y1="8" x2="20" y2="14"/><line x1="23" y1="11" x2="17" y2="11"/></svg>
            </div>
            <div style="flex:1;font-size:13.5px;font-weight:500">${tr('新的朋友', 'New friends')}</div>
            ${friendApps.length > 0 ? `<span class="rail-badge" style="position:static">${friendApps.length}</span>` : ''}
          </div>
          <div class="list-scroll">
            <div class="dir-section-head ${contactsTab === 'friends' ? 'open' : ''}" data-ctab="friends">
              <span class="dir-chevron">▸</span>
              <span>${tr('联系人', 'Contacts')}  ${friends.length}</span>
            </div>
            ${
              contactsTab === 'friends'
                ? (() => {
                    if (!filteredFriends.length) return `<div class="stage-sub" style="padding:14px 16px">${tr('暂无联系人', 'No contacts')}</div>`;
                    const sorted = filteredFriends.slice().sort((a, b) => (a.display_name || a.nickname || a.user_id).localeCompare(b.display_name || b.nickname || b.user_id, 'zh-CN'));
                    let lastLetter = '';
                    return sorted.map((f) => {
                      const disp = f.display_name || f.nickname || f.user_id;
                      const ch = (disp[0] || '#').toUpperCase();
                      const grp = /[A-Z]/.test(ch) ? ch : '#';
                      const hdr = grp !== lastLetter ? `<div class="search-sec-hdr">${grp}</div>` : '';
                      lastLetter = grp;
                      const active = selectedContact?.kind === 'friend' && selectedContact.id === f.user_id;
                      const onlineBadge = onlineSet.has(f.user_id) ? '<span class="avatar-online-dot"></span>' : '';
                      return `${hdr}
                        <div class="conv-item ${active ? 'active' : ''}" data-pick-friend="${esc(f.user_id)}">
                          <div style="position:relative;flex-shrink:0">${renderAvatarHtml(f.user_id, disp, f.avatar || f.user_portrait || '', false, 'width:36px;height:36px;')}${onlineBadge}</div>
                          <div class="conv-meta"><div class="conv-name">${highlightText(disp, q)}</div></div>
                        </div>`;
                    }).join('') + `<div class="stage-sub" style="text-align:center;padding:14px 0">${sorted.length} ${tr('位朋友', 'contacts')}</div>`;
                  })()
                : ''
            }
            <div class="dir-section-head ${contactsTab === 'groups' ? 'open' : ''}" data-ctab="groups">
              <span class="dir-chevron">▸</span>
              <span>${tr('群聊', 'Groups')}  ${groups.length}</span>
            </div>
            ${
              contactsTab === 'groups'
                ? filteredGroups.map((g) => {
                    const gname = g.group_name || g.group_id;
                    const active = selectedContact?.kind === 'group' && selectedContact.id === g.group_id;
                    return `
                      <div class="conv-item ${active ? 'active' : ''}" data-pick-group="${esc(g.group_id)}">
                        ${renderAvatarHtml(g.group_id, gname, g.group_portrait || '', true, 'width:36px;height:36px;')}
                        <div class="conv-meta">
                          <div class="conv-top">
                            <div class="conv-name">${highlightText(gname, q)}</div>
                            ${g.member_count ? `<div class="conv-time">(${g.member_count})</div>` : ''}
                          </div>
                        </div>
                      </div>`;
                  }).join('') || `<div class="stage-sub" style="padding:14px 16px">${tr('暂无群聊', 'No groups')}</div>`
                : ''
            }
            <div class="dir-section-head ${contactsTab === 'blocked' ? 'open' : ''}" data-ctab="blocked">
              <span class="dir-chevron">▸</span>
              <span>${tr('黑名单', 'Blocked')}  ${blockedSet.size}</span>
            </div>
          </div>
          <div class="sidebar-resizer" id="sidebar-resizer" title="${tr('拖动调整侧栏宽度（双击重置）', 'Drag to resize sidebar (double-click to reset)')}"></div>
        </section>
        <div class="${!mobileInContactDetail ? 'm-hide' : ''}" style="flex:1;display:flex;flex-direction:column;min-width:0;background:var(--stage-bg)">
          ${
            mobileInContactDetail && contactsTab !== 'requests' && contactsTab !== 'add' && contactsTab !== 'blocked'
              ? `<div class="mobile-top-hdr">
                  <button id="btn-mobile-dir-back" class="mobile-back-btn"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><polyline points="15 18 9 12 15 6"/></svg></button>
                  <span class="mobile-top-title">${tr('详细资料', 'Profile')}</span>
                  <span></span>
                </div>`
              : ''
          }
          ${rightHtml}
        </div>
      </div>`;
  }

  function ledgerKindLabel(kind) {
    const map = {
      transfer_send: tr('发起转账', 'Transfer sent'),
      transfer_receive: tr('收到转账', 'Transfer received'),
      transfer_refund: tr('转账退回', 'Transfer refunded'),
      red_packet_send: tr('发红包', 'Red packet sent'),
      red_packet_claim: tr('抢红包', 'Red packet claimed'),
      red_packet_refund: tr('红包退回', 'Red packet refunded'),
      faucet: tr('测试入账', 'Faucet credit'),
    };
    return map[kind] || kind || tr('交易', 'Activity');
  }

  function formatSpotPrice(micro) {
    const n = Number(micro || 0);
    if (!n || n <= 0) return '';
    const v = n / 1e6;
    if (v >= 100) return `$${v.toLocaleString('en-US', { maximumFractionDigits: 2 })}`;
    if (v >= 1) return `$${v.toFixed(2)}`;
    return `$${v.toFixed(4)}`;
  }

  function renderWalletStage() {
    const balances = walletData?.balances || [];
    const balMap = {};
    for (const b of balances) balMap[b.asset] = b;
    const totalUsd = walletData?.total_usd_text || walletData?.total_usd_formatted || '$0.00';
    const ledger = walletData?.ledger || [];
    const wAddr = walletData?.wallet_address || session.walletAddress || '';
    const shortAddr = wAddr.length > 12 ? `${wAddr.slice(0, 6)}…${wAddr.slice(-4)}` : wAddr;
    const coinMap = Object.fromEntries(COINS.map((c) => [c.code, c]));
    return `
      <div class="mobile-top-hdr">
        <span></span>
        <span class="mobile-top-title">${tr('我的钱包', 'Wallet')}</span>
        <button id="m-btn-refresh-wallet" class="icon-btn ${walletRefreshing ? 'spin' : ''}" title="${tr('刷新余额', 'Refresh')}">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><polyline points="21 3 21 9 15 9"/></svg>
        </button>
      </div>
      <div class="wallet-canvas">
        <div class="wallet-inner">
          <div class="wallet-header">
            <div>
              <div class="wallet-title">${tr('我的钱包', 'Wallet')}</div>
              <div class="wallet-sub">${tr('多链数字资产余额与收支明细', 'Multi-chain balances & recent activity')}</div>
            </div>
            <div class="wallet-hdr-actions">
              ${shortAddr ? `<button id="btn-copy-my-wallet" data-copy-text="${esc(wAddr)}" class="wallet-addr-pill">${esc(shortAddr)} · ${tr('复制地址', 'Copy')}</button>` : ''}
              ${shortAddr ? `<button id="btn-open-receive-qr-desk" class="btn btn-secondary" style="height:30px;padding:0 10px">${tr('收款码', 'Receive QR')}</button>` : ''}
              <button id="btn-refresh-wallet" class="btn btn-secondary ${walletRefreshing ? 'spin' : ''}" style="height:30px;padding:0 12px;display:inline-flex;align-items:center;gap:6px">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><polyline points="21 3 21 9 15 9"/></svg>
                ${walletRefreshing ? tr('刷新中…', 'Refreshing…') : tr('刷新余额', 'Refresh')}
              </button>
            </div>
          </div>

          <div class="wallet-total-card">
            <div>
              <div class="stage-sub" style="font-weight:500">${tr('总资产估值（USD）', 'Estimated Total Balance (USD)')}</div>
              <div class="wallet-total-val">${esc(totalUsd)}</div>
            </div>
            <span class="wallet-live-pill">${tr('实时行情折算', 'Live market cache')}</span>
          </div>
          ${
            shortAddr
              ? `<div class="m-wallet-addr-card">
                   <div style="min-width:0">
                     <div class="stage-sub">${tr('收款钱包地址', 'Wallet Address')}</div>
                     <div style="font-family:ui-monospace,monospace;font-size:13.5px;font-weight:600;margin-top:2px">${esc(shortAddr)}</div>
                   </div>
                   <div style="display:flex;gap:6px;flex-shrink:0">
                     <button class="btn btn-secondary" style="height:32px;padding:0 10px;font-size:12px" data-copy-text="${esc(wAddr)}">${tr('复制', 'Copy')}</button>
                     <button class="btn btn-primary" style="height:32px;padding:0 10px;font-size:12px" id="btn-open-receive-qr">${tr('收款码', 'QR')}</button>
                   </div>
                 </div>`
              : ''
          }

          <div class="wallet-grid">
            ${COINS.map((c) => {
              const b = balMap[c.code];
              const amt = b?.available_text ?? b?.available_formatted ?? (c.decimals <= 6 ? '0.00' : '0.0000');
              const usd = b?.usd_text ?? b?.usd_formatted ?? '$0.00';
              const hasLocked = Number(b?.locked_minor || 0) > 0;
              const spot = formatSpotPrice(b?.usd_price_micro);
              const rightFoot = hasLocked
                ? `<span class="coin-spot" style="color:#d97706">${tr('冻结', 'Locked')} ${esc(b?.locked_text || '')}</span>`
                : spot
                  ? `<span class="coin-spot">@${esc(spot)}</span>`
                  : '';
              return `
                <div class="coin-card">
                  <div class="coin-card-top">
                    <div class="coin-pill"><span class="coin-dot" style="background:${c.color}">${c.glyph}</span>${c.code}</div>
                    <span class="coin-net-tag">${c.net}</span>
                  </div>
                  <div class="coin-amount">${esc(amt)}</div>
                  <div class="coin-foot">
                    <span>≈ ${esc(usd)}</span>
                    ${rightFoot}
                  </div>
                </div>`;
            }).join('')}
          </div>

          <div class="card-box">
            <div style="display:flex;align-items:center;justify-content:space-between;padding-bottom:10px;border-bottom:1px solid var(--border);gap:8px;flex-wrap:wrap">
              <div style="font-weight:600;font-size:14.5px">${tr('最近账单明细', 'Recent Activity')}</div>
              <div style="display:flex;gap:4px;flex-wrap:wrap">
                ${['ALL', ...COINS.map((c) => c.code)].map((ac) => `<button class="seg-btn ${ledgerFilterAsset === ac ? 'active' : ''}" style="height:24px;padding:0 8px;font-size:11px" data-ledger-asset="${ac}">${ac === 'ALL' ? tr('全部', 'All') : ac}</button>`).join('')}
              </div>
            </div>
            ${(() => {
              const shown = ledgerFilterAsset === 'ALL' ? ledger : ledger.filter((r) => r.asset === ledgerFilterAsset);
              return shown.length === 0
                ? `<div style="text-align:center;color:var(--text-sub);padding:26px 0;font-size:13px">${tr('暂无收支记录 · 可在任意聊天窗口发起加密红包或转账', 'No transactions yet · Send a red packet or transfer in any chat')}</div>`
                : shown.slice(0, 30).map((r) => {
                    const coin = coinMap[r.asset] || COINS[0];
                    const delta = Number(r.delta_available ?? r.delta_minor ?? r.amount_minor ?? 0);
                    const pos = delta > 0;
                    const deltaStr = r.delta_text || r.amount_formatted || String(delta);
                    const balAfter = r.balance_after != null ? `${tr('变动后余额：', 'Balance after: ')}${formatMinorValue(r.balance_after, r.asset)} ${r.asset || ''}` : '';
                    return `
                      <div class="ledger-row">
                        <span class="coin-dot" style="width:24px;height:24px;font-size:11.5px;background:${coin.color}">${coin.glyph}</span>
                        <div style="flex:1;min-width:0">
                          <div style="font-weight:500;font-size:13px">${esc(ledgerKindLabel(r.kind))}</div>
                          <div class="stage-sub" style="font-family:ui-monospace,monospace">${esc(balAfter)}${balAfter ? ' · ' : ''}${formatTime(r.created_time)}</div>
                        </div>
                        <div style="font-weight:600;font-family:ui-monospace,monospace;color:${pos ? '#07c160' : 'var(--text)'}">
                          ${pos && !String(deltaStr).startsWith('+') ? '+' : ''}${esc(deltaStr)} ${esc(r.asset || '')}
                        </div>
                      </div>`;
                  }).join('');
            })()}
          </div>
        </div>
      </div>`;
  }

  function renderModal() {
    let html = '';
    if (ctxMenu) {
      const menuH = ctxMenu.kind === 'msg' ? 375 : 160;
      const left = Math.min(Math.max(8, ctxMenu.x), window.innerWidth - 205);
      const top = Math.min(Math.max(8, ctxMenu.y), window.innerHeight - menuH);
      const IC_COPY = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>';
      const IC_TRANS = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M5 8l6 6"/><path d="M4 14l6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="M22 22l-5-10-5 10"/><path d="M14 18h6"/></svg>';
      const IC_QUOTE = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="9 14 4 9 9 4"/><path d="M20 20v-7a4 4 0 0 0-4-4H4"/></svg>';
      const IC_FWD = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="15 14 20 9 15 4"/><path d="M4 20v-7a4 4 0 0 1 4-4h12"/></svg>';
      const IC_MULTI = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="3" y="5" width="6" height="6" rx="1"/><polyline points="4.5 8 5.5 9 7.5 7"/><line x1="13" y1="8" x2="21" y2="8"/><rect x="3" y="14" width="6" height="6" rx="1"/><line x1="13" y1="17" x2="21" y2="17"/></svg>';
      const IC_FAV = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg>';
      const IC_DEL = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/><path d="M10 11v6M14 11v6"/></svg>';
      const IC_PIN = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 17v5M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16h14v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1h1V4H7v2h1a1 1 0 0 1 1 1z"/></svg>';
      const IC_MUTE = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M13.73 21a2 2 0 0 1-3.46 0"/><path d="M18.63 13A17.89 17.89 0 0 1 18 8"/><path d="M6.26 6.26A5.86 5.86 0 0 0 6 8c0 7-3 9-3 9h14"/><line x1="1" y1="1" x2="23" y2="23"/></svg>';
      const IC_CHAT = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>';
      const isMob = window.innerWidth <= 768;
      if (isMob && ctxMenu.kind === 'conv') {
        html += `
          <div class="m-sheet-backdrop" id="ctx-bg">
            <div class="m-sheet" onclick="event.stopPropagation()">
              <div class="m-sheet-handle"></div>
              <button class="m-sheet-row" id="ctx-pin"><span>${ctxMenu.is_top ? tr('取消置顶', 'Unpin') : tr('置顶聊天', 'Pin chat')}</span><span>${IC_PIN}</span></button>
              <button class="m-sheet-row" id="ctx-mute"><span>${ctxMenu.is_muted ? tr('取消免打扰', 'Unmute') : tr('消息免打扰', 'Mute')}</span><span>${IC_MUTE}</span></button>
              <button class="m-sheet-row" id="ctx-mark-unread"><span>${tr('标为未读', 'Mark unread')}</span><span>●</span></button>
              <button class="m-sheet-row" id="ctx-open"><span>${tr('打开会话', 'Open chat')}</span><span>${IC_CHAT}</span></button>
              <button class="m-sheet-row" id="ctx-del-conv" style="color:var(--red)"><span>${tr('清空聊天记录', 'Clear history')}</span><span>${IC_DEL}</span></button>
              <button class="m-sheet-cancel" id="ctx-cancel">${tr('取消', 'Cancel')}</button>
            </div>
          </div>`;
      } else if (isMob && ctxMenu.kind === 'msg') {
        const isTranslated = Boolean(ctxMenu.mid && msgTranslations.has(ctxMenu.mid));
        const isFav = Boolean(ctxMenu.mid && msgFavs[ctxMenu.mid]);
        const isPinned = Boolean(ctxMenu.mid && activeConv && msgPins[convKey(activeConv)]?.mid === ctxMenu.mid);
        const curReacts = ctxMenu.mid && msgReactions[ctxMenu.mid] ? msgReactions[ctxMenu.mid] : {};
        html += `
          <div class="m-sheet-backdrop" id="ctx-bg">
            <div class="m-sheet" onclick="event.stopPropagation()">
              <div class="m-sheet-handle"></div>
              <div class="ctx-react-bar" style="padding:2px 4px 8px">
                ${['👍', '❤️', '😂', '🎉', '🔥', '👏'].map((em) => `<button class="ctx-react-btn ${curReacts[em] ? 'reacted' : ''}" data-ctx-react="${em}" style="height:36px;font-size:20px">${em}</button>`).join('')}
                <button class="ctx-react-btn plus" id="ctx-react-more" style="width:36px;height:36px" title="${tr('更多表情', 'More emoji')}">
                  <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>
                </button>
              </div>
              <div class="quick-menu-sep"></div>
              <div class="m-sheet-grid">
                <button class="m-sheet-tile" id="ctx-copy"><span class="m-sheet-tile-ic">${IC_COPY}</span><span>${tr('复制', 'Copy')}</span></button>
                <button class="m-sheet-tile" id="ctx-trans"><span class="m-sheet-tile-ic">${IC_TRANS}</span><span>${isTranslated ? tr('收起译文', 'Hide') : tr('翻译', 'Translate')}</span></button>
                <button class="m-sheet-tile" id="ctx-reply"><span class="m-sheet-tile-ic">${IC_QUOTE}</span><span>${tr('引用', 'Quote')}</span></button>
                <button class="m-sheet-tile" id="ctx-fwd"><span class="m-sheet-tile-ic">${IC_FWD}</span><span>${tr('转发', 'Forward')}</span></button>
                <button class="m-sheet-tile" id="ctx-multi"><span class="m-sheet-tile-ic">${IC_MULTI}</span><span>${tr('多选', 'Select')}</span></button>
                <button class="m-sheet-tile" id="ctx-fav"><span class="m-sheet-tile-ic">${IC_FAV}</span><span>${isFav ? tr('取消收藏', 'Unsave') : tr('收藏', 'Save')}</span></button>
                <button class="m-sheet-tile" id="ctx-pin-msg"><span class="m-sheet-tile-ic">${IC_PIN}</span><span>${isPinned ? tr('取消置顶', 'Unpin') : tr('置顶', 'Pin')}</span></button>
                ${ctxMenu.isOwn && ctxMenu.mid ? `<button class="m-sheet-tile" id="ctx-edit"><span class="m-sheet-tile-ic">${IC_COPY}</span><span>${tr('编辑', 'Edit')}</span></button>` : ''}
                ${ctxMenu.isOwn && ctxMenu.mid ? `<button class="m-sheet-tile" id="ctx-recall"><span class="m-sheet-tile-ic">${IC_QUOTE}</span><span>${tr('撤回', 'Recall')}</span></button>` : ''}
                ${ctxMenu.mid ? `<button class="m-sheet-tile danger" id="ctx-del"><span class="m-sheet-tile-ic">${IC_DEL}</span><span>${tr('删除', 'Delete')}</span></button>` : ''}
              </div>
              <button class="m-sheet-cancel" id="ctx-cancel">${tr('取消', 'Cancel')}</button>
            </div>
          </div>`;
      } else {
        html += `<div class="quick-menu-backdrop" id="ctx-bg"></div><div class="ctx-menu" style="left:${left}px;top:${top}px">`;
        if (ctxMenu.kind === 'conv') {
          html += `
            <button class="quick-menu-item" id="ctx-pin"><span style="display:inline-flex;opacity:0.78">${IC_PIN}</span><span>${ctxMenu.is_top ? tr('取消置顶', 'Unpin') : tr('置顶聊天', 'Pin chat')}</span></button>
            <button class="quick-menu-item" id="ctx-mute"><span style="display:inline-flex;opacity:0.78">${IC_MUTE}</span><span>${ctxMenu.is_muted ? tr('取消免打扰', 'Unmute') : tr('消息免打扰', 'Mute')}</span></button>
            <button class="quick-menu-item" id="ctx-mark-unread"><span style="display:inline-flex;opacity:0.78;font-size:11px">●</span><span>${tr('标为未读', 'Mark unread')}</span></button>
            <div class="quick-menu-sep"></div>
            <button class="quick-menu-item" id="ctx-open"><span style="display:inline-flex;opacity:0.78">${IC_CHAT}</span><span>${tr('打开会话', 'Open chat')}</span></button>
            <button class="quick-menu-item danger" id="ctx-del-conv"><span style="display:inline-flex">${IC_DEL}</span><span>${tr('清空聊天记录', 'Clear history')}</span></button>`;
        } else {
          const isTranslated = Boolean(ctxMenu.mid && msgTranslations.has(ctxMenu.mid));
          const isFav = Boolean(ctxMenu.mid && msgFavs[ctxMenu.mid]);
          const isPinned = Boolean(ctxMenu.mid && activeConv && msgPins[convKey(activeConv)]?.mid === ctxMenu.mid);
          const curReacts = ctxMenu.mid && msgReactions[ctxMenu.mid] ? msgReactions[ctxMenu.mid] : {};
          html += `
            ${ctxMenu.time ? `<div class="ctx-time-hdr">${esc(ctxMenu.time)}</div>` : ''}
            <div class="ctx-react-bar">
              ${['👍', '❤️', '😂', '🎉'].map((em) => `<button class="ctx-react-btn ${curReacts[em] ? 'reacted' : ''}" data-ctx-react="${em}">${em}</button>`).join('')}
              <button class="ctx-react-btn plus" id="ctx-react-more" title="${tr('更多表情', 'More emoji')}">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>
              </button>
            </div>
            <div class="quick-menu-sep"></div>
            <button class="quick-menu-item" id="ctx-copy"><span style="display:inline-flex;opacity:0.78">${IC_COPY}</span><span>${tr('复制', 'Copy')}</span></button>
            <button class="quick-menu-item" id="ctx-trans"><span style="display:inline-flex;opacity:0.78">${IC_TRANS}</span><span>${isTranslated ? tr('收起译文', 'Hide translation') : tr('翻译', 'Translate')}</span></button>
            <button class="quick-menu-item" id="ctx-reply"><span style="display:inline-flex;opacity:0.78">${IC_QUOTE}</span><span>${tr('引用', 'Quote')}</span></button>
            <button class="quick-menu-item" id="ctx-fwd"><span style="display:inline-flex;opacity:0.78">${IC_FWD}</span><span>${tr('转发', 'Forward')}</span></button>
            <button class="quick-menu-item" id="ctx-multi"><span style="display:inline-flex;opacity:0.78">${IC_MULTI}</span><span>${tr('多选', 'Select')}</span></button>
            <button class="quick-menu-item" id="ctx-fav"><span style="display:inline-flex;opacity:0.78">${IC_FAV}</span><span>${isFav ? tr('取消收藏', 'Unfavorite') : tr('收藏', 'Favorite')}</span></button>
            <button class="quick-menu-item" id="ctx-pin-msg"><span style="display:inline-flex;opacity:0.78">${IC_PIN}</span><span>${isPinned ? tr('取消置顶', 'Unpin') : tr('置顶', 'Pin')}</span></button>
            ${ctxMenu.isOwn && ctxMenu.mid ? `<button class="quick-menu-item" id="ctx-edit"><span style="display:inline-flex;opacity:0.78">${IC_COPY}</span><span>${tr('编辑', 'Edit')}</span></button>` : ''}
            ${ctxMenu.mid ? `<div class="quick-menu-sep"></div>${ctxMenu.isOwn ? `<button class="quick-menu-item" id="ctx-recall"><span style="display:inline-flex;opacity:0.78">${IC_QUOTE}</span><span>${tr('撤回', 'Recall')}</span></button>` : ''}<button class="quick-menu-item danger" id="ctx-del"><span style="display:inline-flex">${IC_DEL}</span><span>${tr('删除', 'Delete')}</span></button>` : ''}`;
        }
        html += '</div>';
      }
    }
    if (profilePopoverOpen) {
      const myAv = ensurePortrait(session.userId, session.avatar, false);
      const wAddr = walletData?.wallet_address || session.walletAddress || '';
      const shortW = wAddr.length > 12 ? `${wAddr.slice(0, 6)}…${wAddr.slice(-4)}` : session.userId;
      html += `
        <div class="quick-menu-backdrop" id="pp-bg"></div>
        <div class="profile-popover">
          <div style="display:flex;align-items:center;gap:11px;margin-bottom:12px">
            <div class="avatar" style="width:42px;height:42px;border-radius:9px;background:${myAv ? 'transparent' : avatarColor(session.nickname || session.userId)}">
              ${myAv ? `<img src="${myAv}" alt="" />` : esc(initials(session.nickname || session.userId))}
            </div>
            <div style="flex:1;min-width:0">
              <div style="font-weight:700;font-size:14.5px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(session.nickname || session.userId)}</div>
              <div class="stage-sub" style="font-family:ui-monospace,monospace;cursor:pointer" data-copy-text="${esc(wAddr || session.userId)}">${esc(shortW)} · ${tr('复制', 'Copy')}</div>
            </div>
          </div>
          <div style="display:flex;gap:8px">
            <button id="pp-settings" class="btn btn-secondary" style="flex:1;height:32px;padding:0;display:inline-flex;align-items:center;justify-content:center;gap:5px">
              <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
              <span>${tr('偏好设置', 'Settings')}</span>
            </button>
            <button id="btn-logout" class="btn btn-danger" style="flex:1;height:32px;padding:0;display:inline-flex;align-items:center;justify-content:center;gap:5px">
              <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" y1="12" x2="9" y2="12"/></svg>
              <span>${tr('退出登录', 'Sign out')}</span>
            </button>
          </div>
        </div>`;
    }
    if (quickMenuOpen) {
      const QM_GROUP_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>';
      const QM_ADD_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M16 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="8.5" cy="7" r="4"/><line x1="20" y1="8" x2="20" y2="14"/><line x1="23" y1="11" x2="17" y2="11"/></svg>';
      const QM_WALLET_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/><circle cx="16.5" cy="14.5" r="1" fill="currentColor"/></svg>';
      const QM_FAV_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg>';
      html += `
        <div class="quick-menu-backdrop" id="qm-bg"></div>
        <div class="quick-menu">
          <button class="quick-menu-item" id="qm-group"><span style="display:inline-flex;opacity:0.78">${QM_GROUP_SVG}</span><span>${tr('发起群聊', 'New group')}</span></button>
          <button class="quick-menu-item" id="qm-friend"><span style="display:inline-flex;opacity:0.78">${QM_ADD_SVG}</span><span>${tr('添加朋友', 'Add contact')}</span></button>
          <div class="quick-menu-sep"></div>
          <button class="quick-menu-item" id="qm-favs"><span style="display:inline-flex;opacity:0.78">${QM_FAV_SVG}</span><span>${tr('我的收藏', 'Saved messages')}</span></button>
          <button class="quick-menu-item" id="qm-wallet"><span style="display:inline-flex;opacity:0.78">${QM_WALLET_SVG}</span><span>${tr('我的钱包', 'Wallet')}</span></button>
        </div>`;
    }
    if (lightboxUrl) {
      const imgUrls = messages
        .filter((m) => m.msg_type === 'kchat:img')
        .map((m) => { try { return JSON.parse(m.msg_content)?.url || ''; } catch { return ''; } })
        .filter(Boolean);
      const curIdx = imgUrls.indexOf(lightboxUrl);
      html += `
        <div class="lightbox-backdrop" id="lightbox-bg">
          <img class="lightbox-img ${lightboxZoom ? 'zoomed' : ''}" id="lightbox-img" style="transform:rotate(${lightboxRot}deg)" src="${esc(lightboxUrl)}" alt="preview" onclick="event.stopPropagation()" />
          <div class="lightbox-bar" onclick="event.stopPropagation()">
            ${curIdx > 0 ? `<button class="btn btn-secondary" id="btn-lb-prev" data-lb-url="${esc(imgUrls[curIdx - 1])}">‹ ${tr('上一张', 'Prev')}</button>` : ''}
            ${curIdx >= 0 && curIdx < imgUrls.length - 1 ? `<button class="btn btn-secondary" id="btn-lb-next" data-lb-url="${esc(imgUrls[curIdx + 1])}">${tr('下一张', 'Next')} ›</button>` : ''}
            <button class="btn btn-secondary" id="btn-lb-rot">↻ ${tr('旋转', 'Rotate')}</button>
            <a class="btn btn-secondary" href="${esc(lightboxUrl)}" download target="_blank" rel="noreferrer">${tr('下载原图', 'Download')}</a>
            <button class="btn btn-secondary" id="btn-lightbox-close">${tr('关闭', 'Close')}</button>
          </div>
        </div>`;
    }
    if (mergeViewer) {
      html += `
        <div class="modal-backdrop" id="merge-bg">
          <div class="modal" style="max-width:460px">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">
              <h3 style="margin:0">${esc(mergeViewer.title || tr('聊天记录', 'Chat History'))}</h3>
              <button class="pay-close-x" id="btn-merge-close">×</button>
            </div>
            <div style="max-height:380px;overflow-y:auto;display:flex;flex-direction:column;gap:8px">
              ${(mergeViewer.lines || []).map((l) => `<div style="padding:8px 10px;border-radius:8px;background:var(--bg);font-size:13px;line-height:1.45">${esc(String(l))}</div>`).join('')}
            </div>
          </div>
        </div>`;
    }
    if (!modal) return html;
    if (modal === 'favorites') {
      const favList = Object.entries(msgFavs);
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal" style="max-width:440px">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">
              <h3 style="margin:0">${tr('我的收藏', 'Saved Messages')} (${favList.length})</h3>
              <button class="pay-close-x" id="modal-close">×</button>
            </div>
            <div style="max-height:360px;overflow-y:auto;display:flex;flex-direction:column;gap:8px">
              ${
                favList.length === 0
                  ? `<div class="stage-sub" style="text-align:center;padding:32px 0">${tr('暂无收藏消息 · 右键或长按消息可点击「收藏」', 'No saved messages yet')}</div>`
                  : favList.map(([fid, f]) => `
                    <div style="padding:10px 12px;border:1px solid var(--border);border-radius:10px;background:var(--bg)">
                      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:4px">
                        <strong style="font-size:12.5px">${esc(f.sender || '')}</strong>
                        <span class="stage-sub" style="font-size:11px">${esc(f.time || '')}</span>
                      </div>
                      <div style="font-size:13.5px;line-height:1.45;word-break:break-word">${esc(f.text || '')}</div>
                      <div style="display:flex;justify-content:flex-end;gap:10px;margin-top:6px">
                        <button class="msg-trans-hide" data-copy-text="${esc(f.text || '')}">${tr('复制', 'Copy')}</button>
                        <button class="msg-trans-hide" style="color:var(--red)" data-rm-fav="${esc(fid)}">${tr('移除', 'Remove')}</button>
                      </div>
                    </div>`).join('')
              }
            </div>
          </div>
        </div>`;
      return html;
    }
    if (modal === 'add_friend') {
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('添加好友', 'Add Contact')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div class="field"><label>${tr('好友 User ID', 'Friend User ID')}</label><input id="af-input" placeholder="${tr('输入用户 ID', 'Enter user ID')}" /></div>
            <div style="display:flex;gap:8px;justify-content:flex-end;margin-top:12px">
              <button id="modal-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
              <button id="af-submit" class="btn btn-primary">${tr('发送申请', 'Send Request')}</button>
            </div>
          </div>
        </div>`;
    } else if (modal === 'create_group') {
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('发起群聊', 'Create Group')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div class="field"><label>${tr('群名称', 'Group Name')}</label><input id="cg-name" placeholder="${tr('例如：Kense Core', 'e.g. Kense Core')}" /></div>
            <div class="field">
              <label>${tr('选择好友成员', 'Select Friends')} (${groupPickIds.size})</label>
              ${
                friends.length > 0
                  ? `<div class="picker-list">
                      ${friends.map((f) => {
                        const disp = f.display_name || f.nickname || f.user_id;
                        const checked = groupPickIds.has(f.user_id);
                        return `
                          <div class="picker-row" data-pick-cg="${esc(f.user_id)}">
                            <span class="picker-check ${checked ? 'checked' : ''}">${checked ? '✓' : ''}</span>
                            ${renderAvatarHtml(f.user_id, disp, f.avatar || f.user_portrait || '', false, 'width:26px;height:26px;border-radius:6px;')}
                            <span style="flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(disp)}</span>
                          </div>`;
                      }).join('')}
                    </div>`
                  : `<input id="cg-members" placeholder="uid1,uid2" />`
              }
            </div>
            <div style="display:flex;gap:8px;justify-content:flex-end;margin-top:12px">
              <button id="modal-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
              <button id="cg-submit" class="btn btn-primary">${tr('创建群聊', 'Create')}</button>
            </div>
          </div>
        </div>`;
    } else if (modal === 'pay') {
      const isRp = payMode === 'redpacket';
      const isGrp = activeConv?.channel_type === 2;
      const coinObj = COINS.find((c) => c.code === payAsset) || COINS[0];
      const balRec = (walletData?.balances || []).find((b) => b.asset === payAsset);
      const balStr = balRec?.available_text ?? balRec?.available_formatted ?? (coinObj.decimals <= 6 ? '0.00' : '0.0000');
      const balAvailMinor = Number(balRec?.available_minor || 0);
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${isRp ? tr('发加密红包', 'Send Red Packet') : tr('发起加密转账', 'Crypto Transfer')}</h3>
              <div style="display:flex;align-items:center;gap:6px">
                <button class="pay-bal-pill" id="pay-go-wallet">${tr('余额', 'Bal')} ${esc(balStr)} ${payAsset}</button>
                <button id="modal-close" class="pay-close-x">×</button>
              </div>
            </div>
            <div class="stage-sub" style="margin-bottom:10px">${tr('发送给：', 'To: ')}${esc(resolveConvName(activeConv))}</div>
            ${
              !isGrp
                ? `<div style="display:flex;gap:6px;margin-bottom:12px">
                    <button id="pm-rp" class="btn ${isRp ? 'btn-red' : 'btn-secondary'}" style="flex:1">${tr('发红包', 'Red Packet')}</button>
                    <button id="pm-tx" class="btn ${!isRp ? 'btn-gold' : 'btn-secondary'}" style="flex:1">${tr('发转账', 'Transfer')}</button>
                  </div>`
                : ''
            }
            <div class="pay-asset-grid">
              ${COINS.map((c) => `
                <button class="pay-asset-pill ${payAsset === c.code ? 'active' : ''}" data-pay-asset="${c.code}">
                  <span class="coin-dot" style="width:18px;height:18px;font-size:10px;background:${c.color}">${c.glyph}</span>
                  <span>${c.code}</span>
                </button>`).join('')}
            </div>
            ${
              isRp && isGrp
                ? `<div style="display:flex;gap:6px;margin-bottom:10px">
                    <button class="btn ${payRpKind === 'lucky' ? 'btn-red' : 'btn-secondary'}" style="flex:1" data-rp-kind="lucky">${tr('拼手气红包', 'Lucky Draw')}</button>
                    <button class="btn ${payRpKind === 'equal' ? 'btn-red' : 'btn-secondary'}" style="flex:1" data-rp-kind="equal">${tr('普通等额红包', 'Equal Split')}</button>
                  </div>
                  <div class="field"><label>${tr('红包个数（1~100）', 'Number of packets (1-100)')}</label><input id="pay-count" type="number" min="1" max="100" value="3" /></div>`
                : ''
            }
            <div class="field">
              <label>${isRp && isGrp ? tr('总金额', 'Total amount') : tr('金额', 'Amount')}（${payAsset} · ${coinObj.net}）</label>
              <input id="pay-amt" data-avail-minor="${balAvailMinor}" data-decimals="${coinObj.decimals}" type="number" step="0.01" placeholder="10.00" />
              <div id="pay-over-warn" class="pay-over-warn" style="display:none">${tr('余额不足，请先充值或调整金额', 'Insufficient balance')}</div>
            </div>
            <div class="field"><label>${isRp ? tr('祝福语', 'Greeting') : tr('转账说明（选填）', 'Memo (optional)')}</label><input id="pay-memo" placeholder="${isRp ? tr('恭喜发财，大吉大利', 'Best wishes!') : tr('添加转账备注…', 'Add a note…')}" /></div>
            <button id="pay-submit" class="btn ${isRp ? 'btn-red' : 'btn-gold'}" style="width:100%;height:38px;margin-top:6px">
              ${isRp ? tr('塞钱进红包', 'Send Red Packet') : tr('确认转账', 'Send Transfer')}
            </button>
          </div>
        </div>`;
    } else if (modal === 'forward' && forwardText) {
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('转发消息', 'Forward Message')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div class="stage-sub" style="margin-bottom:10px;padding:8px 10px;border-radius:7px;background:var(--sidebar-bg);max-height:56px;overflow:hidden">${esc(forwardText)}</div>
            <div class="picker-list">
              ${conversations.map((c) => {
                const disp = resolveConvName(c);
                return `
                  <div class="picker-row" data-fwd-to="${esc(c.target_id)}" data-fwd-ch="${c.channel_type}" data-fwd-name="${esc(disp)}">
                    ${renderAvatarHtml(c.target_id, disp, c.avatar, c.channel_type === 2, 'width:28px;height:28px;border-radius:6px;')}
                    <span style="flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(disp)}</span>
                    <span class="stage-sub">${tr('发送', 'Send')} ›</span>
                  </div>`;
              }).join('')}
            </div>
          </div>
        </div>`;
    } else if (modal === 'invite_group' && activeConv?.channel_type === 2) {
      const existing = new Set((groupMembersCache.get(activeConv.target_id) || []).map((m) => m.user_id));
      const cands = friends.filter((f) => !existing.has(f.user_id));
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('邀请好友进群', 'Invite to Group')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div class="picker-list" style="margin:12px 0">
              ${
                cands.length === 0
                  ? `<div class="stage-sub" style="padding:20px;text-align:center">${tr('暂无可邀请的好友', 'All friends are already in this group')}</div>`
                  : cands.map((f) => {
                      const disp = f.display_name || f.nickname || f.user_id;
                      const picked = invitePickIds.has(f.user_id);
                      return `
                        <div class="picker-row ${picked ? 'picked' : ''}" data-pick-invite="${esc(f.user_id)}">
                          ${renderAvatarHtml(f.user_id, disp, f.avatar || '', false, 'width:28px;height:28px;border-radius:6px;')}
                          <span style="flex:1">${esc(disp)}</span>
                          <span style="font-size:14px;color:var(--primary)">${picked ? '✓' : '+'}</span>
                        </div>`;
                    }).join('')
              }
            </div>
            <div style="display:flex;justify-content:flex-end;gap:8px">
              <button id="modal-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
              <button id="btn-invite-submit" class="btn btn-primary" ${invitePickIds.size === 0 ? 'disabled' : ''}>${tr('邀请', 'Invite')} (${invitePickIds.size})</button>
            </div>
          </div>
        </div>`;
    } else if (modal === 'devices') {
      ensureSessions();
      const sList = Array.isArray(activeSessions) ? activeSessions : [];
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('登录设备管理', 'Active Devices')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div style="max-height:55vh;overflow-y:auto;margin-top:10px">
              ${
                sessionsLoading
                  ? `<div class="stage-sub" style="padding:18px;text-align:center">${tr('正在加载…', 'Loading…')}</div>`
                  : sList.length === 0
                    ? `<div class="stage-sub" style="padding:18px;text-align:center">${tr('当前仅此一台设备在线', 'Only this device is active')}</div>`
                    : sList.map((s) => `
                        <div class="settings-row">
                          <div>
                            <div style="font-weight:500">${esc(s.device_name || s.platform || 'KChat')} ${s.is_current ? `<span class="coin-net-tag">${tr('当前', 'Current')}</span>` : ''}</div>
                            <div class="stage-sub">${esc(s.ip || '')} ${s.last_active_at ? `· ${formatTime(s.last_active_at)}` : ''}</div>
                          </div>
                          ${s.is_current ? '' : `<button class="btn btn-secondary" data-revoke-sid="${esc(s.session_id || s.id || '')}">${tr('下线', 'Revoke')}</button>`}
                        </div>`).join('')
              }
            </div>
            ${sList.length > 1 ? `<button id="btn-revoke-other-sessions" class="btn btn-danger" style="width:100%;margin-top:12px">${tr('下线其他全部设备', 'Revoke all other devices')}</button>` : ''}
          </div>
        </div>`;
    } else if (modal === 'feedback') {
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('问题反馈', 'Send Feedback')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <textarea id="in-feedback" class="search-input" style="width:100%;height:110px;padding:10px;margin-top:10px;resize:vertical;line-height:1.5" placeholder="${tr('遇到问题或有功能建议？写在这里…', 'Describe an issue or suggestion…')}"></textarea>
            <div style="display:flex;justify-content:flex-end;gap:8px;margin-top:12px">
              <button id="modal-cancel" class="btn btn-secondary">${tr('取消', 'Cancel')}</button>
              <button id="btn-submit-feedback" class="btn btn-primary">${tr('提交', 'Submit')}</button>
            </div>
          </div>
        </div>`;
    } else if (modal === 'react_detail' && reactDetailMid) {
      const rec = Object.entries(msgReactions[reactDetailMid] || {});
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal" style="max-width:340px">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('表情回应详情', 'Reactions')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div style="margin-top:10px">
              ${rec.map(([em, cnt]) => `<div class="settings-row"><span style="font-size:20px">${em}</span><span style="font-weight:500">${esc(session?.nickname || tr('我', 'Me'))}</span><span class="coin-net-tag">${cnt}</span></div>`).join('')}
            </div>
          </div>
        </div>`;
    } else if (modal === 'read_detail' && readDetailMsg && activeConv?.channel_type === 2) {
      const gms = groupMembersCache.get(activeConv.target_id) || [];
      const totalOthers = Math.max(1, (readDetailMsg.member_count || gms.length) - 1);
      const rc = Number(readDetailMsg.read_count || 0);
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal" style="max-width:380px">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('消息已读详情', 'Read Receipts')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div class="stage-sub" style="margin:10px 0">${tr('已读', 'Read')} ${rc} / ${totalOthers} · ${tr('未读', 'Unread')} ${Math.max(0, totalOthers - rc)}</div>
            <div style="max-height:240px;overflow-y:auto">
              ${gms.filter((m) => m.user_id !== session.userId).map((m) => {
                const mn = friendMap.get(m.user_id)?.display_name || m.display_name || m.nickname || m.user_id;
                return `<div class="settings-row"><div style="display:flex;align-items:center;gap:8px">${renderAvatarHtml(m.user_id, mn, m.avatar || '', false, 'width:28px;height:28px;border-radius:6px;')}<span>${esc(mn)}</span></div></div>`;
              }).join('')}
            </div>
          </div>
        </div>`;
    } else if (modal === 'confirm_logout') {
      html += `
        <div class="m-sheet-backdrop" id="modal-bg">
          <div class="m-sheet" onclick="event.stopPropagation()">
            <div class="m-sheet-handle"></div>
            <div style="text-align:center;padding:8px 16px 14px;font-size:13.5px;color:var(--text-sub)">${tr('确定要退出当前 KChat 账号吗？', 'Sign out of this KChat account?')}</div>
            <button class="m-sheet-row" id="btn-confirm-mob-logout" style="justify-content:center;color:var(--red);font-weight:600">${tr('退出登录', 'Sign out')}</button>
            <button class="m-sheet-cancel" id="modal-cancel">${tr('取消', 'Cancel')}</button>
          </div>
        </div>`;
    } else if (modal === 'group_members' && activeConv?.channel_type === 2) {
      const gMeta = groupMetaCache.get(activeConv.target_id) || { my_role: 0 };
      const allM = groupMembersCache.get(activeConv.target_id) || [];
      const mq = memberSearchQuery.trim().toLowerCase();
      const shownM = allM.filter((m) => {
        if (!mq) return true;
        const mn = (friendMap.get(m.user_id)?.display_name || m.display_name || m.nickname || m.user_id).toLowerCase();
        return mn.includes(mq) || String(m.user_id || '').toLowerCase().includes(mq);
      });
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal" style="max-width:460px">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('群成员管理', 'Group Members')} (${allM.length})</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <input id="in-member-search" class="search-input" style="width:100%;padding-left:10px;margin:10px 0" value="${esc(memberSearchQuery)}" placeholder="${tr('搜索群成员…', 'Search members…')}" />
            <div style="max-height:54vh;overflow-y:auto">
              ${shownM.map((m) => {
                const fRec = friendMap.get(m.user_id);
                const mn = (m.user_id === session.userId ? session.nickname : '') || fRec?.display_name || m.display_name || m.nickname || m.user_id;
                const r = Number(m.role ?? m.member_role ?? 0);
                const roleTag = r >= 2 ? `<span class="coin-net-tag" style="color:var(--primary)">${tr('群主', 'Owner')}</span>` : (r === 1 ? `<span class="coin-net-tag">${tr('管理员', 'Admin')}</span>` : '');
                const canKick = gMeta.my_role >= 1 && m.user_id !== session.userId && r < gMeta.my_role;
                const canAdmin = gMeta.my_role >= 2 && m.user_id !== session.userId && r < 2;
                return `
                  <div class="settings-row">
                    <div style="display:flex;align-items:center;gap:9px;min-width:0">
                      ${renderAvatarHtml(m.user_id, mn, m.avatar || fRec?.avatar || '', false, 'width:32px;height:32px;border-radius:7px;')}
                      <div style="min-width:0">
                        <div style="font-weight:500;font-size:13.5px;display:flex;align-items:center;gap:5px">${esc(mn)} ${roleTag}</div>
                        <div class="stage-sub" style="font-family:ui-monospace,monospace">${esc(m.user_id)}</div>
                      </div>
                    </div>
                    <div style="display:flex;gap:5px;flex-shrink:0">
                      ${canAdmin ? `<button class="btn btn-secondary" style="height:26px;padding:0 8px;font-size:11.5px" data-toggle-admin-uid="${esc(m.user_id)}" data-is-admin="${r === 1 ? '1' : '0'}">${r === 1 ? tr('撤管', 'Demote') : tr('设管', 'Admin')}</button>` : ''}
                      ${canAdmin ? `<button class="btn btn-secondary" style="height:26px;padding:0 8px;font-size:11.5px" data-transfer-owner-uid="${esc(m.user_id)}">${tr('转让', 'Owner')}</button>` : ''}
                      ${canKick ? `<button class="btn btn-danger" style="height:26px;padding:0 8px;font-size:11.5px" data-kick-uid="${esc(m.user_id)}">${tr('移出', 'Kick')}</button>` : ''}
                    </div>
                  </div>`;
              }).join('')}
            </div>
          </div>
        </div>`;
    } else if (modal === 'receive_qr') {
      const wAddr = walletData?.wallet_address || session.walletAddress || session.userId;
      const qrSvg = window.KChatCrypto?.renderQrSvg ? window.KChatCrypto.renderQrSvg(wAddr, 200) : '';
      html += `
        <div class="modal-backdrop" id="modal-bg">
          <div class="modal" style="text-align:center;max-width:340px">
            <div class="pay-modal-hdr">
              <h3 style="margin:0">${tr('我的收款 / 名片二维码', 'My QR Code')}</h3>
              <button id="modal-close" class="pay-close-x">×</button>
            </div>
            <div style="background:#fff;padding:14px;border-radius:12px;display:inline-flex;margin:14px auto">${qrSvg || '<div style="width:180px;height:180px;display:flex;align-items:center;justify-content:center;color:#666">QR</div>'}</div>
            <div style="font-size:12px;font-family:ui-monospace,monospace;word-break:break-all;color:var(--text-sub);margin-bottom:14px">${esc(wAddr)}</div>
            <button class="btn btn-primary" style="width:100%" data-copy-text="${esc(wAddr)}">${tr('复制地址', 'Copy Address')}</button>
          </div>
        </div>`;
    } else if (modal === 'open_pay' && openPayCard) {
      if (openPayCard.kind === 'redpacket') {
        const det = openPayCard.detail;
        const claims = Array.isArray(det?.claims) ? det.claims : [];
        const myClaim = claims.find((c) => c.user_id === session.userId) || det?.my_claim;
        const isDone = Boolean(myClaim || det?.status === 1 || det?.status === 2 || det?.remaining_count === 0);
        if (det && isDone) {
          const maxAmt = claims.reduce((m, c) => Math.max(m, Number(c.amount_minor || 0)), 0);
          html += `
            <div class="modal-backdrop" id="modal-bg">
              <div class="modal" style="max-width:380px">
                <div class="pay-modal-hdr">
                  <h3 style="margin:0">${esc(openPayCard.sender || '')} ${tr('的红包详情', 'Red Packet')}</h3>
                  <button id="modal-close" class="pay-close-x">×</button>
                </div>
                <div style="text-align:center;padding:14px 0;border-bottom:1px solid var(--border)">
                  <div class="stage-sub">${esc(det.greeting || openPayCard.title || '')}</div>
                  ${myClaim ? `<div style="font-size:28px;font-weight:700;color:#d97706;font-family:ui-monospace,monospace;margin-top:6px">${esc(myClaim.amount_text || formatMinorValue(myClaim.amount_minor, openPayCard.asset))} ${esc(openPayCard.asset)}</div>` : `<div style="font-size:15px;font-weight:600;margin-top:8px;color:var(--text-sub)">${det.status === 2 ? tr('红包已过期', 'Expired') : tr('红包已被领完', 'All claimed')}</div>`}
                  <div class="stage-sub" style="margin-top:6px">${tr('已领取', 'Claimed')} ${det.claimed_count ?? claims.length}/${det.total_count ?? '?'}</div>
                </div>
                <div style="max-height:220px;overflow-y:auto;margin-top:8px">
                  ${claims.map((c) => {
                    const isBest = claims.length > 1 && Number(c.amount_minor || 0) === maxAmt && maxAmt > 0;
                    return `<div class="settings-row">
                      <div>
                        <div style="font-weight:500">${esc(c.nickname || c.user_id || '')} ${isBest ? `<span class="coin-net-tag" style="color:#d97706">★ ${tr('手气最佳', 'Best Luck')}</span>` : ''}</div>
                        <div class="stage-sub">${formatTime(c.claimed_time || c.created_time)}</div>
                      </div>
                      <div style="font-weight:600;font-family:ui-monospace,monospace">${esc(c.amount_text || formatMinorValue(c.amount_minor, openPayCard.asset))} ${esc(openPayCard.asset)}</div>
                    </div>`;
                  }).join('')}
                </div>
              </div>
            </div>`;
        } else {
          html += `
            <div class="modal-backdrop" id="modal-bg">
              <div class="rp-cover-card">
                <button id="modal-close" class="pay-close-x" style="position:absolute;top:10px;right:12px;color:rgba(255,245,225,0.8)">×</button>
                <div style="font-size:13px;opacity:0.9">${esc(openPayCard.sender || '')} ${tr('发出的加密红包', 'sent a red packet')}</div>
                <div style="font-size:20px;font-weight:700;margin-top:10px;line-height:1.4">${esc(openPayCard.title || '恭喜发财，大吉大利')}</div>
                <div style="font-size:12px;opacity:0.85;margin-top:6px">${esc(openPayCard.asset || 'USDT')}</div>
                <button id="btn-confirm-claim-rp" class="rp-open-coin">開</button>
                <div style="font-size:11px;opacity:0.75;margin-top:8px">KChat 加密红包</div>
              </div>
            </div>`;
        }
      } else {
        const det = openPayCard.detail;
        const st = Number(det?.status ?? 0);
        const stLbl = st === 1 ? tr('已收款', 'Accepted') : st === 2 ? tr('已退回', 'Returned') : st === 3 ? tr('已过期', 'Expired') : tr('待确认收款', 'Pending');
        const isSender = det && det.sender_id === session.userId;
        html += `
          <div class="modal-backdrop" id="modal-bg">
            <div class="modal" style="text-align:center">
              <div class="pay-modal-hdr">
                <h3 style="margin:0">${tr('加密转账详情', 'Transfer Detail')}</h3>
                <button id="modal-close" class="pay-close-x">×</button>
              </div>
              <div style="font-size:28px;font-weight:700;font-family:ui-monospace,monospace;margin:16px 0 6px">${esc(det?.amount_text || openPayCard.amount || '')} ${esc(det?.asset || openPayCard.asset || 'USDT')}</div>
              <div class="stage-sub" style="margin-bottom:6px">${esc(det?.memo || openPayCard.title || tr('来自好友的加密转账', 'Crypto transfer'))}</div>
              <div style="margin-bottom:16px"><span class="coin-net-tag">${stLbl}</span></div>
              ${
                st === 0 && !isSender
                  ? `<div style="display:flex;flex-direction:column;gap:8px">
                       <button id="btn-confirm-accept-tx" class="btn btn-gold" style="width:100%;height:38px">${tr('确认收款', 'Accept Transfer')}</button>
                       <button id="btn-confirm-decline-tx" class="btn btn-secondary" style="width:100%;height:36px">${tr('立即退回', 'Return Transfer')}</button>
                     </div>`
                  : ''
              }
            </div>
          </div>`;
      }
    }
    return html;
  }

  const MUTE_SVG_GLOBAL = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M13.73 21a2 2 0 0 1-3.46 0"/><path d="M18.63 13A17.89 17.89 0 0 1 18 8"/><path d="M6.26 6.26A5.86 5.86 0 0 0 6 8c0 7-3 9-3 9h14"/><path d="M18 8a6 6 0 0 0-9.33-5"/><line x1="1" y1="1" x2="23" y2="23"/></svg>';

  function renderConvListHtml() {
    const q = searchQuery.trim().toLowerCase();
    const filtered = conversations.filter((c) => {
      if (filterTab === 'unread' && !(c.unread_count > 0)) return false;
      if (filterTab === 'groups' && c.channel_type !== 2) return false;
      if (filterTab === 'pinned' && !c.is_top) return false;
      if (q) {
        const disp = resolveConvName(c).toLowerCase();
        const nick = String(c.nickname || '').toLowerCase();
        const tid = String(c.target_id || '').toLowerCase();
        const preview = parseMsgPreview(c.latest_msg_type, c.latest_msg_content).toLowerCase();
        if (!disp.includes(q) && !nick.includes(q) && !tid.includes(q) && !preview.includes(q)) return false;
      }
      return true;
    });
    let out = filtered
      .map((c) => {
        const disp = resolveConvName(c);
        const isOnlinePeer = c.channel_type === 1 && onlineSet.has(c.target_id);
        const unreadHtml = c.unread_count > 0
          ? (c.is_muted ? '<span class="conv-muted-dot"></span>' : `<span class="rail-badge">${c.unread_count > 99 ? '99+' : c.unread_count}</span>`)
          : '';
        const onlineHtml = isOnlinePeer ? '<span class="conv-online-dot"></span>' : '';
        const badge = unreadHtml + onlineHtml;
        const avHtml = renderAvatarHtml(c.target_id, disp, c.avatar, c.channel_type === 2, '', badge);
        const pinMark = c.is_top ? '<span class="conv-pin-tag" title="置顶"><svg width="11" height="11" viewBox="0 0 24 24" fill="currentColor"><path d="M16 3l5 5-4 4 1 6-5-3-5 5-1-1 5-5-3-5 6 1z"/></svg></span>' : '';
        const draftTxt = convDrafts[convKey(c)];
        const previewHtml = draftTxt
          ? `<span style="color:var(--red);font-weight:500">${tr('[草稿]', '[Draft]')} </span>${esc(draftTxt)}`
          : esc(parseMsgPreview(c.latest_msg_type, c.latest_msg_content));
        return `
          <div class="conv-item ${c.is_top ? 'pinned' : ''} ${activeConv?.target_id === c.target_id && activeConv?.channel_type === c.channel_type ? 'active' : ''}"
               data-conv-id="${esc(c.target_id)}" data-conv-type="${c.channel_type}" data-conv-name="${esc(disp)}" data-conv-top="${c.is_top ? '1' : '0'}" data-conv-muted="${c.is_muted ? '1' : '0'}">
            ${avHtml}
            <div class="conv-meta">
              <div class="conv-top">
                <div class="conv-name">${pinMark}${highlightText(disp, q)}</div>
                <div class="conv-time">${formatTime(c.sort_time)}</div>
              </div>
              <div class="conv-bottom">
                <div class="conv-preview">${previewHtml}</div>
                ${c.is_muted ? `<span class="conv-mute">${MUTE_SVG_GLOBAL}</span>` : ''}
              </div>
            </div>
          </div>`;
      })
      .join('');
    if (q) {
      const fHits = friends.filter((f) => {
        const n = `${f.display_name || ''} ${f.nickname || ''} ${f.user_id || ''}`.toLowerCase();
        return n.includes(q) && !filtered.some((c) => c.channel_type === 1 && c.target_id === f.user_id);
      });
      if (fHits.length) {
        out += `<div class="search-sec-hdr">${tr('联系人', 'Contacts')}</div>` + fHits.slice(0, 6).map((f) => {
          const fn = f.display_name || f.nickname || f.user_id;
          return `<div class="conv-item" data-start-chat="${esc(f.user_id)}" data-chat-type="1" data-chat-name="${esc(fn)}">${renderAvatarHtml(f.user_id, fn, f.avatar || f.user_portrait, false)}<div class="conv-meta"><div class="conv-name">${esc(fn)}</div><div class="conv-preview">${esc(f.user_id)}</div></div></div>`;
        }).join('');
      }
      const gHits = groups.filter((g) => {
        const n = `${g.group_name || ''} ${g.group_id || ''}`.toLowerCase();
        return n.includes(q) && !filtered.some((c) => c.channel_type === 2 && c.target_id === g.group_id);
      });
      if (gHits.length) {
        out += `<div class="search-sec-hdr">${tr('群聊', 'Groups')}</div>` + gHits.slice(0, 6).map((g) => {
          const gn = g.group_name || g.group_id;
          return `<div class="conv-item" data-start-chat="${esc(g.group_id)}" data-chat-type="2" data-chat-name="${esc(gn)}">${renderAvatarHtml(g.group_id, gn, g.group_portrait || '', true)}<div class="conv-meta"><div class="conv-name">${esc(gn)}</div><div class="conv-preview">${g.member_count || ''} ${tr('人', 'members')}</div></div></div>`;
        }).join('');
      }
    }
    return out || `<div class="empty-state" style="padding:32px"><div>${q ? tr('未找到匹配会话', 'No matching chats') : tr('暂无会话', 'No chats')}</div></div>`;
  }

  function renderApp() {
    const totalUnread = conversations.reduce((acc, c) => acc + (c.unread_count || 0), 0);
    document.title = totalUnread > 0 ? `(${totalUnread > 99 ? '99+' : totalUnread}) KChat` : 'KChat';
    const myAv = ensurePortrait(session.userId, session.avatar, false);
    const SUN_SVG = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>';
    const MOON_SVG = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>';
    const GEAR_SVG = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>';
    const MUTE_SVG = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M13.73 21a2 2 0 0 1-3.46 0"/><path d="M18.63 13A17.89 17.89 0 0 1 18 8"/><path d="M6.26 6.26A5.86 5.86 0 0 0 6 8c0 7-3 9-3 9h14"/><path d="M18 8a6 6 0 0 0-9.33-5"/><line x1="1" y1="1" x2="23" y2="23"/></svg>';

    const showMobileTabs = !(navTab === 'chats' && mobileInChat) && !(navTab === 'contacts' && mobileInContactDetail);
    return `
      ${netOffline ? `<div class="offline-banner" style="position:fixed;top:0;left:0;right:0;z-index:80"><span>${tr('网络连接已断开', 'Network offline')}</span><button id="btn-net-retry" class="msg-trans-hide" style="color:inherit;font-weight:600">${tr('重试', 'Retry')}</button></div>` : ''}
      <div class="shell ${showMobileTabs ? 'm-has-tabs' : ''}">
        <aside class="rail">
          ${(() => {
            const topY = navTab === 'chats' ? 68 : navTab === 'contacts' ? 114 : navTab === 'wallet' ? 160 : -1;
            return `<div class="rail-indicator" style="top:0;transform:translateY(${topY >= 0 ? topY : 68}px);opacity:${topY >= 0 ? 1 : 0}"></div>`;
          })()}
          <div id="btn-rail-avatar" class="rail-avatar" style="${myAv ? 'background:transparent' : `background:${avatarColor(session.nickname || session.userId)}`}" title="${esc(session.nickname)} (${esc(session.userId)})">
            ${myAv ? `<img src="${myAv}" alt="" />` : esc(initials(session.nickname))}
          </div>
          <button class="rail-btn ${navTab === 'chats' ? 'active' : ''}" data-nav="chats" title="${tr('聊天', 'Chats')}">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="${navTab === 'chats' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>
            ${totalUnread > 0 ? `<span class="rail-badge">${totalUnread > 99 ? '99+' : totalUnread}</span>` : ''}
          </button>
          <button class="rail-btn ${navTab === 'contacts' ? 'active' : ''}" data-nav="contacts" title="${tr('通讯录', 'Contacts')}">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="${navTab === 'contacts' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
            ${friendApps.length > 0 ? `<span class="rail-badge">${friendApps.length > 99 ? '99+' : friendApps.length}</span>` : ''}
          </button>
          <button class="rail-btn ${navTab === 'wallet' ? 'active' : ''}" data-nav="wallet" title="${tr('钱包', 'Wallet')}">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/><circle cx="16.5" cy="14.5" r="1" fill="currentColor"/></svg>
          </button>
          <div class="rail-spacer"></div>
          <button id="btn-theme" class="rail-btn" title="${tr('切换浅色/深色', 'Toggle theme')}">
            ${theme === 'dark' ? MOON_SVG : SUN_SVG}
          </button>
          <button class="rail-btn static-pill ${navTab === 'settings' ? 'active' : ''}" data-nav="settings" title="${tr('设置', 'Settings')}">
            ${GEAR_SVG}
          </button>
        </aside>

        ${
          navTab === 'chats'
            ? `<section class="sidebar ${mobileInChat ? 'm-hide' : ''}">
                <div class="mobile-top-hdr">
                  <span></span>
                  <span class="mobile-top-title">KChat${totalUnread > 0 ? ` (${totalUnread})` : ''}</span>
                  <button id="m-btn-quick-plus" class="icon-btn" title="${tr('更多', 'More')}">
                    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="16"/><line x1="8" y1="12" x2="16" y2="12"/></svg>
                  </button>
                </div>
                <div class="sidebar-top">
                  <div class="search-wrap">
                    <span class="search-icon"><svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="7"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg></span>
                    <input id="conv-search" class="search-input" value="${esc(searchQuery)}" placeholder="${tr('搜索', 'Search')}" />
                    <button id="conv-search-clear" class="search-clear-btn" style="display:${searchQuery ? 'flex' : 'none'}">×</button>
                  </div>
                  <button id="btn-quick-group" class="plus-btn m-hide" title="${tr('发起群聊', 'New group')}">+</button>
                </div>
                ${netOffline ? `<div class="offline-banner"><span>${tr('网络连接已断开', 'Network offline')}</span><button id="btn-net-retry" class="msg-trans-hide" style="color:inherit;font-weight:600">${tr('重试', 'Retry')}</button></div>` : ''}
                <div class="filter-tabs">
                  <button class="filter-tab ${filterTab === 'all' ? 'active' : ''}" data-filter="all">${tr('全部', 'All')}</button>
                  <button class="filter-tab ${filterTab === 'unread' ? 'active' : ''}" data-filter="unread">${tr('未读', 'Unread')}${totalUnread > 0 ? `<span class="filter-tab-count">${totalUnread}</span>` : ''}</button>
                  <button class="filter-tab ${filterTab === 'groups' ? 'active' : ''}" data-filter="groups">${tr('群聊', 'Groups')}</button>
                  <button class="filter-tab ${filterTab === 'pinned' ? 'active' : ''}" data-filter="pinned">${tr('置顶', 'Pinned')}</button>
                  <button id="btn-open-favs" class="filter-fav-btn" title="${tr('我的收藏', 'Saved messages')}">
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z"/></svg>
                  </button>
                </div>
                <div class="list-scroll" id="conv-list-scroll">
                  ${renderConvListHtml()}
                </div>
                <div class="sidebar-resizer" id="sidebar-resizer" title="${tr('拖动调整侧栏宽度（双击重置）', 'Drag to resize sidebar (double-click to reset)')}"></div>
              </section>`
            : ''
        }

        <main class="stage ${navTab === 'chats' && !mobileInChat ? 'm-hide' : ''}">
          ${
            navTab === 'chats'
              ? renderChatsStage()
              : navTab === 'contacts'
                ? renderContactsStage()
                : navTab === 'wallet'
                  ? renderWalletStage()
                  : renderSettingsStage()
          }
        </main>
        ${
          showMobileTabs
            ? `<nav class="mobile-bottom-tabs">
                <button class="m-tab-btn ${navTab === 'chats' ? 'active' : ''}" data-nav="chats">
                  <span class="m-tab-icon-wrap">
                    <svg width="21" height="21" viewBox="0 0 24 24" fill="${navTab === 'chats' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>
                    ${totalUnread > 0 ? `<span class="m-tab-badge">${totalUnread > 99 ? '99+' : totalUnread}</span>` : ''}
                  </span>
                  <span>${tr('消息', 'Chats')}</span>
                </button>
                <button class="m-tab-btn ${navTab === 'contacts' ? 'active' : ''}" data-nav="contacts">
                  <span class="m-tab-icon-wrap">
                    <svg width="21" height="21" viewBox="0 0 24 24" fill="${navTab === 'contacts' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
                    ${friendApps.length > 0 ? `<span class="m-tab-badge">${friendApps.length > 99 ? '99+' : friendApps.length}</span>` : ''}
                  </span>
                  <span>${tr('通讯录', 'Contacts')}</span>
                </button>
                <button class="m-tab-btn ${navTab === 'wallet' ? 'active' : ''}" data-nav="wallet">
                  <span class="m-tab-icon-wrap">
                    <svg width="21" height="21" viewBox="0 0 24 24" fill="${navTab === 'wallet' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/><circle cx="16.5" cy="14.5" r="1" fill="currentColor"/></svg>
                  </span>
                  <span>${tr('钱包', 'Wallet')}</span>
                </button>
                <button class="m-tab-btn ${navTab === 'settings' ? 'active' : ''}" data-nav="settings">
                  <span class="m-tab-icon-wrap">
                    <svg width="21" height="21" viewBox="0 0 24 24" fill="${navTab === 'settings' ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.9"><path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>
                  </span>
                  <span>${tr('我', 'Me')}</span>
                </button>
              </nav>`
            : ''
        }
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

  let imeComposing = false;
  let pendingRenderAfterIme = false;
  document.addEventListener('compositionstart', () => { imeComposing = true; }, true);
  document.addEventListener('compositionend', () => {
    imeComposing = false;
    if (pendingRenderAfterIme) {
      pendingRenderAfterIme = false;
      scheduleRender();
    }
  }, true);

  function bindSearchInput(el, setQuery) {
    if (!el) return;
    let localComposing = false;
    el.oncompositionstart = () => {
      localComposing = true;
      imeComposing = true;
    };
    el.oncompositionend = () => {
      localComposing = false;
      imeComposing = false;
      setTimeout(() => {
        setQuery(el.value);
        render();
      }, 0);
    };
    el.oninput = () => {
      if (localComposing) return;
      setQuery(el.value);
      render();
    };
  }

  function bindConvListItems(root) {
    if (!root) return;
    root.querySelectorAll('[data-conv-id]').forEach((el) => {
      el.onclick = () => {
        activeConv = {
          target_id: el.dataset.convId,
          channel_type: Number(el.dataset.convType) || 1,
          name: el.dataset.convName,
        };
        mobileInChat = true;
        const cached = msgCache.get(convKey(activeConv));
        messages = cached ? cached.slice() : [];
        const cItem = conversations.find((c) => c.target_id === activeConv.target_id && c.channel_type === activeConv.channel_type);
        if (cItem) cItem.unread_count = 0;
        render();
        if (messages.length) {
          const box = document.getElementById('msg-scroll');
          if (box) box.scrollTop = box.scrollHeight;
        }
        refreshMessages(!cached, true);
      };
      el.oncontextmenu = (ev) => {
        ev.preventDefault();
        ctxMenu = {
          kind: 'conv',
          x: ev.clientX,
          y: ev.clientY,
          target_id: el.dataset.convId,
          channel_type: Number(el.dataset.convType) || 1,
          name: el.dataset.convName,
          is_top: el.dataset.convTop === '1',
          is_muted: el.dataset.convMuted === '1',
        };
        quickMenuOpen = false;
        profilePopoverOpen = false;
        render();
      };
      // Mobile long-press on conversation row opens Android bottom action sheet
      let clpTimer = null;
      el.ontouchstart = (ev) => {
        if (ev.touches.length !== 1) return;
        const t = ev.touches[0];
        clpTimer = setTimeout(() => {
          clpTimer = null;
          ctxMenu = {
            kind: 'conv',
            x: t.clientX,
            y: t.clientY,
            target_id: el.dataset.convId,
            channel_type: Number(el.dataset.convType) || 1,
            name: el.dataset.convName,
            is_top: el.dataset.convTop === '1',
            is_muted: el.dataset.convMuted === '1',
          };
          quickMenuOpen = false;
          render();
        }, 420);
      };
      const cancelClp = () => { if (clpTimer) { clearTimeout(clpTimer); clpTimer = null; } };
      el.ontouchend = cancelClp;
      el.ontouchmove = cancelClp;
      el.ontouchcancel = cancelClp;
    });
    root.querySelectorAll('[data-start-chat]').forEach((el) => {
      el.onclick = () => {
        activeConv = {
          target_id: el.dataset.startChat,
          channel_type: Number(el.dataset.chatType) || 1,
          name: el.dataset.chatName,
        };
        navTab = 'chats';
        mobileInChat = true;
        const cached = msgCache.get(convKey(activeConv));
        messages = cached ? cached.slice() : [];
        render();
        if (messages.length) {
          const box = document.getElementById('msg-scroll');
          if (box) box.scrollTop = box.scrollHeight;
        }
        refreshMessages(!cached, true);
      };
    });
  }

  function updateConvListOnly() {
    const listBox = document.getElementById('conv-list-scroll');
    if (listBox) {
      listBox.innerHTML = renderConvListHtml();
      bindConvListItems(listBox);
    }
    const clr = document.getElementById('conv-search-clear');
    if (clr) clr.style.display = searchQuery ? 'flex' : 'none';
  }

  // Mobile virtual keyboard viewport adaptation (100dvh + visualViewport)
  if (window.visualViewport) {
    const syncVv = () => {
      const vv = window.visualViewport;
      document.documentElement.style.setProperty('--vvh', `${Math.round(vv.height)}px`);
      const kbOpen = window.innerHeight - vv.height > 120;
      document.body.classList.toggle('kb-open', kbOpen);
      if (kbOpen) {
        const box = document.getElementById('msg-scroll');
        if (box) box.scrollTop = box.scrollHeight;
      }
    };
    window.visualViewport.addEventListener('resize', syncVv);
    syncVv();
  }

  let prevRailTopY = 68;
  function render() {
    if (imeComposing) {
      pendingRenderAfterIme = true;
      return;
    }
    const scrollSelectors = ['#msg-scroll', '.list-scroll', '.wallet-canvas', '.mobile-me-page', '.drawer-body', '.emoji-scroll', '.settings-content'];
    const savedScrolls = {};
    for (const sel of scrollSelectors) {
      const el = document.querySelector(sel);
      if (el) savedScrolls[sel] = el.scrollTop;
    }
    const prevInput = document.getElementById('msg-input');
    const draftVal = prevInput ? prevInput.value : null;
    const activeEl = document.activeElement;
    const activeId = activeEl && (activeEl.tagName === 'INPUT' || activeEl.tagName === 'TEXTAREA') && activeEl.id ? activeEl.id : '';
    const activeSelStart = activeId && typeof activeEl.selectionStart === 'number' ? activeEl.selectionStart : null;
    const activeSelEnd = activeId && typeof activeEl.selectionEnd === 'number' ? activeEl.selectionEnd : null;
    applyTheme();
    appEl.innerHTML = session ? renderApp() : renderLogin();
    for (const sel of scrollSelectors) {
      if (savedScrolls[sel] != null) {
        const el = document.querySelector(sel);
        if (el) el.scrollTop = savedScrolls[sel];
      }
    }
    if (draftVal) {
      const inp = document.getElementById('msg-input');
      if (inp) inp.value = draftVal;
    }
    // Glide desktop rail indicator smoothly from previous tab Y
    const railInd = document.querySelector('.rail-indicator');
    const nextTopY = navTab === 'chats' ? 68 : navTab === 'contacts' ? 114 : navTab === 'wallet' ? 160 : -1;
    if (railInd && nextTopY >= 0 && prevRailTopY !== nextTopY) {
      railInd.style.transition = 'none';
      railInd.style.transform = `translateY(${prevRailTopY}px)`;
      requestAnimationFrame(() => {
        railInd.style.transition = '';
        railInd.style.transform = `translateY(${nextTopY}px)`;
      });
    }
    if (nextTopY >= 0) prevRailTopY = nextTopY;
    bindEvents();
    document.querySelectorAll('[data-toggle-pw]').forEach((el) => {
      el.onclick = () => {
        const inp = document.getElementById(el.dataset.togglePw);
        if (inp) inp.type = inp.type === 'password' ? 'text' : 'password';
      };
    });
    const btnLoginExportKcb = document.getElementById('btn-login-export-kcb');
    if (btnLoginExportKcb && localWallet?.blob) {
      btnLoginExportKcb.onclick = () => {
        const blob = new Blob([typeof localWallet.blob === 'string' ? localWallet.blob : JSON.stringify(localWallet.blob)], { type: 'application/octet-stream' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        a.download = `kchat-${(localWallet.address || 'wallet').slice(0, 10)}.kcb`;
        a.click();
        setTimeout(() => URL.revokeObjectURL(a.href), 2000);
        showToast(tr('已导出 .kcb 备份', 'Exported .kcb backup'));
      };
    }
    if (activeId) {
      const nextEl = document.getElementById(activeId);
      if (nextEl && typeof nextEl.focus === 'function') {
        nextEl.focus({ preventScroll: true });
        if (activeSelStart != null && activeSelEnd != null && typeof nextEl.setSelectionRange === 'function') {
          try {
            const maxLen = nextEl.value.length;
            nextEl.setSelectionRange(Math.min(activeSelStart, maxLen), Math.min(activeSelEnd, maxLen));
          } catch {}
        }
      }
    }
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
      const langSheetBg = document.getElementById('lang-sheet-bg');
      const langSheetCancel = document.getElementById('lang-sheet-cancel');
      if (langSheetBg) langSheetBg.onclick = () => { showLangMenu = false; render(); };
      if (langSheetCancel) langSheetCancel.onclick = () => { showLangMenu = false; render(); };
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
      el.onclick = () => {
        const nextTab = el.dataset.nav;
        if (nextTab === navTab && !(navTab === 'chats' && mobileInChat) && !(navTab === 'contacts' && mobileInContactDetail)) return;
        navTab = nextTab;
        if (navTab === 'chats') mobileInChat = false;
        if (navTab === 'contacts') mobileInContactDetail = false;
        render();
        const now = Date.now();
        if (navTab === 'contacts' && (friends.length === 0 || now - lastContactsSyncMs > 15000)) {
          lastContactsSyncMs = now;
          refreshContacts().then(() => scheduleRender()).catch(() => {});
        } else if (navTab === 'wallet' && (!walletData || now - lastWalletSyncMs > 15000)) {
          lastWalletSyncMs = now;
          if (!walletData) {
            refreshWallet();
          } else {
            api('/kchat/v1/pay/wallet').then((d) => { walletData = d; scheduleRender(); }).catch(() => {});
          }
        }
      };
    });

    document.querySelectorAll('[data-filter]').forEach((el) => {
      el.onclick = () => {
        filterTab = el.dataset.filter;
        render();
      };
    });

    const sidebarResizer = document.getElementById('sidebar-resizer');
    if (sidebarResizer) {
      sidebarResizer.onpointerdown = (ev) => {
        if (window.innerWidth <= 768) return;
        ev.preventDefault();
        const startX = ev.clientX;
        const startW = sidebarWidth;
        sidebarResizer.classList.add('dragging');
        document.body.classList.add('resizing-col');
        const onMove = (me) => {
          const maxW = Math.min(440, Math.floor(window.innerWidth * 0.45));
          sidebarWidth = Math.max(210, Math.min(maxW, Math.round(startW + (me.clientX - startX))));
          applyLayoutVars();
        };
        const onUp = () => {
          sidebarResizer.classList.remove('dragging');
          document.body.classList.remove('resizing-col');
          localStorage.setItem('kchat_web_sidebar_w', String(sidebarWidth));
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
        };
        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);
      };
      sidebarResizer.ondblclick = () => {
        sidebarWidth = 256;
        localStorage.setItem('kchat_web_sidebar_w', String(sidebarWidth));
        applyLayoutVars();
      };
    }

    const composerResizer = document.getElementById('composer-resizer');
    if (composerResizer) {
      composerResizer.onpointerdown = (ev) => {
        if (window.innerWidth <= 768) return;
        ev.preventDefault();
        const startY = ev.clientY;
        const startH = composerHeight;
        composerResizer.classList.add('dragging');
        document.body.classList.add('resizing-row');
        const onMove = (me) => {
          const maxH = Math.min(360, Math.floor(window.innerHeight * 0.48));
          composerHeight = Math.max(96, Math.min(maxH, Math.round(startH - (me.clientY - startY))));
          applyLayoutVars();
        };
        const onUp = () => {
          composerResizer.classList.remove('dragging');
          document.body.classList.remove('resizing-row');
          localStorage.setItem('kchat_web_composer_h', String(composerHeight));
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
        };
        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);
      };
      composerResizer.ondblclick = () => {
        composerHeight = 112;
        localStorage.setItem('kchat_web_composer_h', String(composerHeight));
        applyLayoutVars();
      };
    }

    const convSearchEl = document.getElementById('conv-search');
    if (convSearchEl) {
      const syncConvSearch = () => {
        searchQuery = convSearchEl.value;
        updateConvListOnly();
      };
      convSearchEl.oninput = syncConvSearch;
      convSearchEl.oncompositionend = () => setTimeout(syncConvSearch, 0);
    }

    bindConvListItems(document.getElementById('conv-list-scroll') || document);

    document.querySelectorAll('[data-start-chat]').forEach((el) => {
      el.onclick = () => {
        activeConv = {
          target_id: el.dataset.startChat,
          channel_type: Number(el.dataset.chatType) || 1,
          name: el.dataset.chatName,
        };
        navTab = 'chats';
        mobileInChat = true;
        mobileInContactDetail = false;
        const cached = msgCache.get(convKey(activeConv));
        messages = cached ? cached.slice() : [];
        render();
        if (messages.length) {
          const box = document.getElementById('msg-scroll');
          if (box) box.scrollTop = box.scrollHeight;
        }
        refreshMessages(!cached, true);
      };
    });

    const btnMobChatBack = document.getElementById('btn-mobile-chat-back');
    if (btnMobChatBack) btnMobChatBack.onclick = () => { mobileInChat = false; inspectorOpen = false; chatSearchOpen = false; render(); };
    const btnMobDirBack = document.getElementById('btn-mobile-dir-back');
    if (btnMobDirBack) btnMobDirBack.onclick = () => { mobileInContactDetail = false; render(); };
    const mBtnQuickPlus = document.getElementById('m-btn-quick-plus');
    if (mBtnQuickPlus) mBtnQuickPlus.onclick = () => { quickMenuOpen = !quickMenuOpen; render(); };
    const mToggleTheme = document.getElementById('m-toggle-theme');
    if (mToggleTheme) mToggleTheme.onclick = () => { theme = theme === 'dark' ? 'light' : 'dark'; render(); };
    const mBtnLogout = document.getElementById('m-btn-logout');
    if (mBtnLogout) {
      mBtnLogout.onclick = () => { modal = 'confirm_logout'; render(); };
    }
    const btnConfirmMobLogout = document.getElementById('btn-confirm-mob-logout');
    if (btnConfirmMobLogout) {
      btnConfirmMobLogout.onclick = async () => {
        modal = null;
        await api('/kchat/v1/auth/logout', { method: 'POST', body: {} }).catch(() => {});
        stopPolling();
        saveSession(null);
        conversations = [];
        messages = [];
        activeConv = null;
        mobileInChat = false;
        render();
      };
    }

    document.querySelectorAll('[data-decline-friend]').forEach((el) => {
      el.onclick = async () => {
        try {
          await api('/kchat/v1/friends/confirm', { method: 'POST', body: { sponsor_id: el.dataset.declineFriend, is_agree: false } });
          showToast(tr('已拒绝好友申请', 'Friend request declined'));
          await refreshContacts();
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    const mRefreshWallet = document.getElementById('m-btn-refresh-wallet');
    if (mRefreshWallet) mRefreshWallet.onclick = () => refreshWallet();
    const mOpenFavs = document.getElementById('m-open-favs');
    if (mOpenFavs) mOpenFavs.onclick = () => { modal = 'favorites'; render(); };
    const mEditNick = document.getElementById('m-edit-nick');
    if (mEditNick) mEditNick.onclick = () => { mobileEditingNick = true; render(); document.getElementById('m-nick-in')?.focus(); };
    const mNickSave = document.getElementById('m-nick-save');
    if (mNickSave) {
      mNickSave.onclick = async () => {
        const v = (document.getElementById('m-nick-in')?.value || '').trim();
        if (!v) return;
        try {
          await api('/kchat/v1/users/update', { method: 'POST', body: { nickname: v } });
          session.nickname = v;
          saveSession(session);
          mobileEditingNick = false;
          showToast(tr('昵称已更新', 'Nickname updated'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    document.querySelectorAll('[data-font-scale]').forEach((el) => {
      el.onclick = () => {
        fontScale = el.dataset.fontScale || 'default';
        localStorage.setItem('kchat_web_font_scale', fontScale);
        applyDisplayPrefs();
        render();
      };
    });
    const btnCompact = document.getElementById('btn-toggle-compact');
    if (btnCompact) {
      btnCompact.onclick = () => {
        compactDensity = !compactDensity;
        localStorage.setItem('kchat_web_compact', compactDensity ? '1' : '0');
        applyDisplayPrefs();
        render();
      };
    }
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
      el.onclick = () => {
        const pid = el.dataset.claimRp;
        if (!pid) return;
        openPayCard = {
          kind: 'redpacket',
          id: pid,
          title: el.dataset.rpGreeting || '恭喜发财，大吉大利',
          asset: el.dataset.rpAsset || 'USDT',
          sender: el.dataset.rpSender || '',
          detail: null,
        };
        modal = 'open_pay';
        render();
        api(`/kchat/v1/pay/red-packets/${encodeURIComponent(pid)}`).then((d) => {
          if (openPayCard?.id === pid) { openPayCard.detail = d; scheduleRender(); }
        }).catch(() => {});
      };
    });

    document.querySelectorAll('[data-accept-tx]').forEach((el) => {
      el.onclick = () => {
        const tid = el.dataset.acceptTx;
        if (!tid) return;
        openPayCard = {
          kind: 'transfer',
          id: tid,
          amount: el.dataset.txAmount || '',
          asset: el.dataset.txAsset || 'USDT',
          title: el.dataset.txMemo || '',
          sender: el.dataset.txSender || '',
          detail: null,
        };
        modal = 'open_pay';
        render();
        api(`/kchat/v1/pay/transfers/${encodeURIComponent(tid)}`).then((d) => {
          if (openPayCard?.id === tid) { openPayCard.detail = d; scheduleRender(); }
        }).catch(() => {});
      };
    });

    const btnConfirmClaimRp = document.getElementById('btn-confirm-claim-rp');
    if (btnConfirmClaimRp && openPayCard?.kind === 'redpacket') {
      btnConfirmClaimRp.onclick = async () => {
        try {
          await api(`/kchat/v1/pay/red-packets/${encodeURIComponent(openPayCard.id)}/claim`, { method: 'POST', body: {} });
          settledPayMap[openPayCard.id] = tr('已领取', 'Claimed');
          showToast(tr('红包领取成功！', 'Red packet claimed!'));
          const d = await api(`/kchat/v1/pay/red-packets/${encodeURIComponent(openPayCard.id)}`).catch(() => null);
          if (d && openPayCard) { openPayCard.detail = d; }
          else { modal = null; openPayCard = null; }
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }

    const btnConfirmAcceptTx = document.getElementById('btn-confirm-accept-tx');
    if (btnConfirmAcceptTx && openPayCard?.kind === 'transfer') {
      btnConfirmAcceptTx.onclick = async () => {
        try {
          await api(`/kchat/v1/pay/transfers/${encodeURIComponent(openPayCard.id)}/accept`, { method: 'POST', body: {} });
          settledPayMap[openPayCard.id] = tr('已收款', 'Accepted');
          modal = null;
          openPayCard = null;
          showToast(tr('已确认收款！', 'Transfer accepted!'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
    const btnConfirmDeclineTx = document.getElementById('btn-confirm-decline-tx');
    if (btnConfirmDeclineTx && openPayCard?.kind === 'transfer') {
      btnConfirmDeclineTx.onclick = async () => {
        try {
          await api(`/kchat/v1/pay/transfers/${encodeURIComponent(openPayCard.id)}/decline`, { method: 'POST', body: {} });
          settledPayMap[openPayCard.id] = tr('已退回', 'Returned');
          modal = null;
          openPayCard = null;
          showToast(tr('已退回转账', 'Transfer returned'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
    document.querySelectorAll('[data-retry-mid]').forEach((el) => {
      el.onclick = () => {
        const mid = el.dataset.retryMid;
        const m = messages.find((x) => x.msg_id === mid);
        if (!m) return;
        const txt = m._rawText || parseMsgPreview(m.msg_type, m.msg_content);
        messages = messages.filter((x) => x.msg_id !== mid);
        if (activeConv) msgCache.set(convKey(activeConv), messages.slice());
        sendMessage(txt).catch((e) => showToast(e.message));
      };
    });
    document.querySelectorAll('[data-restore-mid]').forEach((el) => {
      el.onclick = () => {
        const mid = el.dataset.restoreMid;
        const m = messages.find((x) => x.msg_id === mid);
        if (!m) return;
        const txt = m._rawText || parseMsgPreview(m.msg_type, m.msg_content);
        messages = messages.filter((x) => x.msg_id !== mid);
        if (activeConv) msgCache.set(convKey(activeConv), messages.slice());
        render();
        const mi = document.getElementById('msg-input');
        if (mi) { mi.value = txt; mi.focus(); }
      };
    });
    const drAllMembers = document.getElementById('drawer-all-members');
    if (drAllMembers) drAllMembers.onclick = () => { memberSearchQuery = ''; modal = 'group_members'; render(); };
    const inMemSearch = document.getElementById('in-member-search');
    if (inMemSearch) inMemSearch.oninput = () => { memberSearchQuery = inMemSearch.value; render(); document.getElementById('in-member-search')?.focus(); };
    document.querySelectorAll('[data-kick-uid]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.kickUid;
        if (!uid || !activeConv) return;
        try {
          await api('/kchat/v1/groups/members/del', { method: 'POST', body: { group_id: activeConv.target_id, member_ids: [uid] } });
          groupMembersCache.delete(activeConv.target_id);
          showToast(tr('已移出群聊', 'Member removed'));
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    document.querySelectorAll('[data-toggle-admin-uid]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.toggleAdminUid;
        const isAdm = el.dataset.isAdmin === '1';
        if (!uid || !activeConv) return;
        try {
          await api(isAdm ? '/kchat/v1/groups/management/administrators/del' : '/kchat/v1/groups/management/administrators/add', {
            method: 'POST',
            body: { group_id: activeConv.target_id, admin_ids: [uid] },
          });
          groupMembersCache.delete(activeConv.target_id);
          showToast(isAdm ? tr('已撤销管理员', 'Admin removed') : tr('已设为管理员', 'Admin granted'));
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    document.querySelectorAll('[data-transfer-owner-uid]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.transferOwnerUid;
        if (!uid || !activeConv) return;
        if (!window.confirm(tr('确定将群主身份转让给该成员？', 'Transfer group ownership to this member?'))) return;
        try {
          await api('/kchat/v1/groups/management/chgowner', {
            method: 'POST',
            body: { group_id: activeConv.target_id, owner_id: uid },
          });
          groupMembersCache.delete(activeConv.target_id);
          ensureGroupMeta(activeConv.target_id, true);
          showToast(tr('群主已转让', 'Ownership transferred'));
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    const btnUserSearch = document.getElementById('btn-user-search');
    const inUserSearch = document.getElementById('dir-user-search');
    if (btnUserSearch && inUserSearch) {
      const doSearchUsers = async () => {
        userSearchQuery = inUserSearch.value.trim();
        if (!userSearchQuery) { userSearchResults = []; render(); return; }
        try {
          const d = await api('/kchat/v1/users/search', { method: 'POST', body: { keyword: userSearchQuery } });
          userSearchResults = Array.isArray(d?.items) ? d.items : [];
          render();
        } catch (e) { showToast(e.message); }
      };
      btnUserSearch.onclick = doSearchUsers;
      inUserSearch.onkeydown = (ev) => { if (ev.key === 'Enter') doSearchUsers(); };
    }
    document.querySelectorAll('[data-quick-apply]').forEach((el) => {
      el.onclick = async () => {
        const fid = el.dataset.quickApply;
        if (!fid) return;
        try {
          await api('/kchat/v1/friends/apply', { method: 'POST', body: { friend_id: fid } });
          showToast(tr('好友申请已发送', 'Friend request sent'));
          await refreshContacts();
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    document.querySelectorAll('[data-cancel-app]').forEach((el) => {
      el.onclick = async () => {
        const tid = el.dataset.cancelApp;
        if (!tid) return;
        try {
          await api('/kchat/v1/friends/cancel', { method: 'POST', body: { friend_id: tid } });
          showToast(tr('已撤回好友申请', 'Request cancelled'));
          await refreshContacts();
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    const btnRecQr = document.getElementById('btn-open-receive-qr');
    const btnRecQrDesk = document.getElementById('btn-open-receive-qr-desk');
    if (btnRecQr) btnRecQr.onclick = () => { modal = 'receive_qr'; render(); };
    if (btnRecQrDesk) btnRecQrDesk.onclick = () => { modal = 'receive_qr'; render(); };
    document.querySelectorAll('[data-ledger-asset]').forEach((el) => {
      el.onclick = () => { ledgerFilterAsset = el.dataset.ledgerAsset || 'ALL'; render(); };
    });

    const msgScrollBox = document.getElementById('msg-scroll');
    const btnJumpBottom = document.getElementById('btn-jump-bottom');
    if (msgScrollBox && btnJumpBottom) {
      const syncJump = () => {
        const dist = msgScrollBox.scrollHeight - msgScrollBox.scrollTop - msgScrollBox.clientHeight;
        btnJumpBottom.classList.toggle('visible', dist > 160);
      };
      msgScrollBox.onscroll = syncJump;
      syncJump();
      btnJumpBottom.onclick = () => {
        msgScrollBox.scrollTo({ top: msgScrollBox.scrollHeight, behavior: 'smooth' });
      };
    }

    bindSearchInput(document.getElementById('chat-msg-search'), (v) => { chatSearchQuery = v; });
    const btnCloseChatSearch = document.getElementById('btn-close-chat-search');
    if (btnCloseChatSearch) {
      btnCloseChatSearch.onclick = () => { chatSearchOpen = false; chatSearchQuery = ''; render(); };
    }
    const btnClearEdit = document.getElementById('btn-clear-edit');
    if (btnClearEdit) {
      btnClearEdit.onclick = () => { editTarget = null; const mi = document.getElementById('msg-input'); if (mi) mi.value = ''; render(); };
    }
    const btnLoadOlder = document.getElementById('btn-load-older');
    if (btnLoadOlder && activeConv && !loadingOlder) {
      btnLoadOlder.onclick = async () => {
        const firstSeq = messages[0]?.msg_seq;
        if (!firstSeq || firstSeq <= 1) { noMoreOlder = true; render(); return; }
        loadingOlder = true;
        render();
        try {
          const box = document.getElementById('msg-scroll');
          const oldH = box ? box.scrollHeight : 0;
          const res = await api(`/kchat/v1/web/messages?target_id=${encodeURIComponent(activeConv.target_id)}&channel_type=${activeConv.channel_type}&limit=50&before_seq=${firstSeq}`);
          const older = Array.isArray(res?.items) ? res.items.slice().reverse() : [];
          if (older.length === 0) {
            noMoreOlder = true;
          } else {
            const existingIds = new Set(messages.map((m) => m.msg_id));
            const fresh = older.filter((m) => !existingIds.has(m.msg_id));
            messages = fresh.concat(messages);
            msgCache.set(convKey(activeConv), messages.slice());
          }
          loadingOlder = false;
          render();
          requestAnimationFrame(() => {
            const b2 = document.getElementById('msg-scroll');
            if (b2 && oldH) b2.scrollTop = b2.scrollHeight - oldH;
          });
        } catch (e) {
          loadingOlder = false;
          showToast(e.message);
          render();
        }
      };
    }
    const btnClearReply = document.getElementById('btn-clear-reply');
    if (btnClearReply) {
      btnClearReply.onclick = () => { replyTarget = null; render(); };
    }

    const msgInput = document.getElementById('msg-input');
    const btnSend = document.getElementById('btn-send');
    if (msgInput && btnSend) {
      const syncSendState = () => {
        const len = msgInput.value.length;
        btnSend.classList.toggle('ready', msgInput.value.trim().length > 0);
        if (activeConv) {
          const ck = convKey(activeConv);
          const v = msgInput.value.trim();
          if (v) convDrafts[ck] = v.slice(0, 120);
          else delete convDrafts[ck];
          try { localStorage.setItem('kchat_web_drafts_v1', JSON.stringify(convDrafts)); } catch {}
        }
        const cc = document.getElementById('composer-char-count');
        if (cc) {
          cc.style.display = len > 1600 ? 'inline' : 'none';
          cc.textContent = `${len}/3500`;
          cc.classList.toggle('over', len >= 3400);
        }
      };
      msgInput.oninput = () => {
        syncSendState();
        if (activeConv?.channel_type === 2) {
          const caret = msgInput.selectionStart ?? msgInput.value.length;
          const before = msgInput.value.slice(0, caret);
          const mm = before.match(/(?:^|\s)@([^\s@]{0,20})$/);
          const nextMq = mm ? mm[1] : null;
          if (nextMq !== mentionQuery) {
            mentionQuery = nextMq;
            render();
          }
        }
      };
      msgInput.onpaste = (ev) => {
        const items = ev.clipboardData?.items;
        if (!items) return;
        for (const it of items) {
          if (it.kind === 'file') {
            const f = it.getAsFile();
            if (f) { ev.preventDefault(); uploadAndSendFile(f); return; }
          }
        }
      };
      syncSendState();
      const btnAttach = document.getElementById('btn-tool-attach');
      const inFile = document.getElementById('in-file-upload');
      if (btnAttach && inFile) {
        btnAttach.onclick = () => inFile.click();
        inFile.onchange = () => {
          const f = inFile.files?.[0];
          inFile.value = '';
          if (f) uploadAndSendFile(f);
        };
      }
      const btnMobVoiceMode = document.getElementById('btn-mob-voice-mode');
      if (btnMobVoiceMode) {
        btnMobVoiceMode.onclick = () => {
          mobVoiceMode = !mobVoiceMode;
          mobPlusOpen = false;
          emojiOpen = false;
          render();
        };
      }
      const btnMobPlus = document.getElementById('btn-mob-plus');
      if (btnMobPlus) {
        btnMobPlus.onclick = () => {
          mobPlusOpen = !mobPlusOpen;
          emojiOpen = false;
          render();
        };
      }
      const inPhoto = document.getElementById('in-photo-upload');
      const inCam = document.getElementById('in-camera-upload');
      if (inPhoto) inPhoto.onchange = () => { const f = inPhoto.files?.[0]; inPhoto.value = ''; mobPlusOpen = false; if (f) uploadAndSendFile(f); };
      if (inCam) inCam.onchange = () => { const f = inCam.files?.[0]; inCam.value = ''; mobPlusOpen = false; if (f) uploadAndSendFile(f); };
      const mpPhoto = document.getElementById('mp-photo');
      if (mpPhoto && inPhoto) mpPhoto.onclick = () => inPhoto.click();
      const mpCam = document.getElementById('mp-camera');
      if (mpCam && inCam) mpCam.onclick = () => inCam.click();
      const mpFile = document.getElementById('mp-file');
      if (mpFile && inFile) mpFile.onclick = () => { mobPlusOpen = false; inFile.click(); };
      const mpRp = document.getElementById('mp-rp');
      if (mpRp) mpRp.onclick = () => { mobPlusOpen = false; payMode = 'redpacket'; modal = 'pay'; if (!walletData) refreshWallet(); render(); };
      const mpTx = document.getElementById('mp-tx');
      if (mpTx) mpTx.onclick = () => { mobPlusOpen = false; payMode = 'transfer'; modal = 'pay'; if (!walletData) refreshWallet(); render(); };
      const mpSearch = document.getElementById('mp-search');
      if (mpSearch) mpSearch.onclick = () => { mobPlusOpen = false; chatSearchOpen = true; render(); document.getElementById('chat-msg-search')?.focus(); };
      const mpFavs = document.getElementById('mp-favs');
      if (mpFavs) mpFavs.onclick = () => { mobPlusOpen = false; modal = 'favorites'; render(); };
      const mpDtr = document.getElementById('mp-dtr');
      if (mpDtr) mpDtr.onclick = () => { mobPlusOpen = false; draftTrOpen = true; render(); };
      const btnDraftTr = document.getElementById('btn-tool-draft-tr');
      if (btnDraftTr) btnDraftTr.onclick = () => { draftTrOpen = !draftTrOpen; render(); };
      const btnDtrClose = document.getElementById('btn-dtr-close');
      if (btnDtrClose) btnDtrClose.onclick = () => { draftTrOpen = false; render(); };
      document.querySelectorAll('[data-dtr-lang]').forEach((el) => {
        el.onclick = () => { draftTrLang = el.dataset.dtrLang || 'en'; render(); };
      });
      const btnDtrRun = document.getElementById('btn-dtr-run');
      if (btnDtrRun) {
        btnDtrRun.onclick = async () => {
          const raw = (document.getElementById('msg-input')?.value || '').trim();
          if (!raw) { showToast(tr('请先输入内容', 'Type a message first')); return; }
          draftTrBusy = true;
          render();
          try {
            const hasCjk = /[\u4e00-\u9fff]/.test(raw);
            const src = hasCjk ? 'zh-CN' : 'en';
            const tgt = draftTrLang === src ? (src === 'en' ? 'zh-CN' : 'en') : draftTrLang;
            const res = await fetch(`https://api.mymemory.translated.net/get?q=${encodeURIComponent(raw.slice(0, 500))}&langpair=${encodeURIComponent(`${src}|${tgt}`)}`);
            const json = await res.json();
            draftTrResult = json?.responseData?.translatedText || '';
            if (!draftTrResult) throw new Error(tr('翻译失败', 'Translation failed'));
          } catch (e) { showToast(e.message || tr('翻译失败', 'Translation failed')); }
          draftTrBusy = false;
          render();
        };
      }
      const btnDtrReplace = document.getElementById('btn-dtr-replace');
      if (btnDtrReplace) btnDtrReplace.onclick = () => { const mi = document.getElementById('msg-input'); if (mi && draftTrResult) { mi.value = draftTrResult; mi.dispatchEvent(new Event('input')); } draftTrOpen = false; render(); };
      const btnDtrBilingual = document.getElementById('btn-dtr-bilingual');
      if (btnDtrBilingual) btnDtrBilingual.onclick = () => { const mi = document.getElementById('msg-input'); const orig = (mi?.value || '').trim(); if (!draftTrResult) return; if (mi) mi.value = ''; draftTrOpen = false; const combined = orig ? `${orig}\n${draftTrResult}` : draftTrResult; draftTrResult = ''; sendMessage(combined).catch((e) => showToast(e.message)); };
      const btnDtrSend = document.getElementById('btn-dtr-send');
      if (btnDtrSend) btnDtrSend.onclick = () => { const mi = document.getElementById('msg-input'); if (!draftTrResult) return; if (mi) mi.value = ''; const t = draftTrResult; draftTrOpen = false; draftTrResult = ''; sendMessage(t).catch((e) => showToast(e.message)); };
      const btnMsHdrCancel = document.getElementById('btn-ms-hdr-cancel');
      if (btnMsHdrCancel) btnMsHdrCancel.onclick = () => { multiSelectMode = false; multiSelected.clear(); render(); };
      if (window.innerWidth <= 768 && btnSend && btnMobPlus) {
        const syncMobSend = () => {
          const has = msgInput.value.trim().length > 0;
          btnSend.style.display = has ? 'inline-flex' : 'none';
          btnMobPlus.style.display = has ? 'none' : 'inline-flex';
        };
        msgInput.addEventListener('input', syncMobSend);
        syncMobSend();
      }
      const btnVoice = document.getElementById('btn-tool-voice');
      if (btnVoice) {
        btnVoice.onclick = async () => {
          if (voiceRecording && mediaRec) {
            voiceRecording = false;
            try { mediaRec.stop(); } catch {}
            render();
            return;
          }
          if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === 'undefined') {
            showToast(tr('当前浏览器不支持录音', 'Voice recording not supported'));
            return;
          }
          try {
            const micId = localStorage.getItem('kchat_web_mic_id') || '';
            const stream = await navigator.mediaDevices.getUserMedia({ audio: micId ? { deviceId: { exact: micId } } : true });
            voiceChunks = [];
            const prefMimes = ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4', 'audio/aac'];
            const chosenMime = prefMimes.find((m) => MediaRecorder.isTypeSupported && MediaRecorder.isTypeSupported(m)) || '';
            mediaRec = chosenMime ? new MediaRecorder(stream, { mimeType: chosenMime }) : new MediaRecorder(stream);
            mediaRec.ondataavailable = (ev) => { if (ev.data?.size > 0) voiceChunks.push(ev.data); };
            mediaRec.onstop = () => {
              stream.getTracks().forEach((t) => t.stop());
              const realMime = mediaRec?.mimeType || chosenMime || 'audio/webm';
              const ext = realMime.includes('mp4') || realMime.includes('aac') ? 'm4a' : 'webm';
              const blob = new Blob(voiceChunks, { type: realMime });
              mediaRec = null;
              voiceChunks = [];
              if (blob.size > 0) {
                const vf = new File([blob], `voice-${Date.now()}.${ext}`, { type: realMime });
                uploadAndSendFile(vf);
              }
            };
            mediaRec.start();
            voiceRecording = true;
            showToast(tr('正在录音… 再次点击发送', 'Recording… click again to send'));
            render();
          } catch {
            showToast(tr('无法访问麦克风权限', 'Microphone permission denied'));
          }
        };
      }
      const doSend = async () => {
        const val = msgInput.value;
        if (!val.trim()) return;
        if (editTarget) {
          const et = editTarget;
          editTarget = null;
          msgInput.value = '';
          syncSendState();
          try {
            await api('/kchat/v1/web/messages/edit', { method: 'POST', body: { msg_id: et.mid, content: val.trim() } });
            const hit = messages.find((m) => m.msg_id === et.mid);
            if (hit) hit.msg_content = JSON.stringify({ content: val.trim(), edited: true });
            if (activeConv) msgCache.set(convKey(activeConv), messages.slice());
            showToast(tr('消息已编辑', 'Message edited'));
            render();
          } catch (e) { showToast(e.message); }
          return;
        }
        const fullText = replyTarget ? `「${replyTarget.sender}: ${replyTarget.text.slice(0, 60)}」\n${val}` : val;
        replyTarget = null;
        msgInput.value = '';
        syncSendState();
        try {
          await sendTextMessage(fullText);
        } catch (e) {
          showToast(e.message);
        }
      };
      btnSend.onclick = doSend;
      msgInput.onkeydown = (ev) => {
        if (ev.key === 'Enter' && !ev.isComposing) {
          const shouldSend = sendWithCtrlEnter ? (ev.ctrlKey || ev.metaKey) : !ev.shiftKey;
          if (shouldSend) {
            ev.preventDefault();
            doSend();
          }
        }
      };
    }

    document.querySelectorAll('[data-copy-msg]').forEach((el) => {
      el.onclick = () => {
        navigator.clipboard?.writeText(el.dataset.copyMsg || '').then(() => showToast(tr('已复制', 'Copied'))).catch(() => {});
      };
    });
    document.querySelectorAll('[data-quote-msg]').forEach((el) => {
      el.onclick = () => {
        replyTarget = {
          sender: el.dataset.quoteSender || '',
          text: el.dataset.quoteMsg || '',
        };
        render();
        document.getElementById('msg-input')?.focus();
      };
    });
    document.querySelectorAll('[data-set-theme]').forEach((el) => {
      el.onclick = () => {
        theme = el.dataset.setTheme;
        render();
      };
    });
    document.querySelectorAll('[data-set-lang]').forEach((el) => {
      el.onclick = () => {
        lang = el.dataset.setLang;
        localStorage.setItem(LANG_KEY, lang);
        render();
      };
    });
    const btnEmoji = document.getElementById('btn-tool-emoji');
    if (btnEmoji) {
      btnEmoji.onclick = (ev) => {
        ev.stopPropagation();
        if (emojiOpen && reactPickerMid) {
          reactPickerMid = '';
        } else {
          emojiOpen = !emojiOpen;
          reactPickerMid = '';
        }
        if (emojiOpen) { emojiTab = 1; emojiQuery = ''; }
        render();
      };
    }
    const emojiScrim = document.getElementById('emoji-scrim');
    if (emojiScrim) {
      emojiScrim.onclick = () => { emojiOpen = false; reactPickerMid = ''; render(); };
    }
    bindSearchInput(document.getElementById('emoji-search-in'), (v) => { emojiQuery = v; });
    const emojiSearchClear = document.getElementById('emoji-search-clear');
    if (emojiSearchClear) {
      emojiSearchClear.onclick = () => { emojiQuery = ''; render(); document.getElementById('emoji-search-in')?.focus(); };
    }
    const emojiFavEdit = document.getElementById('emoji-fav-edit');
    if (emojiFavEdit) {
      emojiFavEdit.onclick = () => { emojiTab = emojiTab === 2 ? 3 : 2; render(); };
    }
    document.querySelectorAll('[data-emoji-tab]').forEach((el) => {
      el.onclick = () => {
        emojiTab = Number(el.dataset.emojiTab) || 0;
        if (emojiTab !== 0) emojiQuery = '';
        render();
        if (emojiTab === 0) document.getElementById('emoji-search-in')?.focus();
      };
    });
    document.querySelectorAll('[data-insert-emoji]').forEach((el) => {
      el.onclick = () => {
        const em = el.dataset.insertEmoji || '';
        if (emojiTab === 3) {
          if (favEmojis.includes(em)) favEmojis = favEmojis.filter((x) => x !== em);
          else favEmojis = [em, ...favEmojis];
          localStorage.setItem('kchat_web_fav_emoji', JSON.stringify(favEmojis));
          render();
          return;
        }
        recentEmojis = [em, ...recentEmojis.filter((x) => x !== em)].slice(0, 18);
        localStorage.setItem('kchat_web_recent_emoji', JSON.stringify(recentEmojis));
        emojiOpen = false;
        if (reactPickerMid) {
          const mid = reactPickerMid;
          reactPickerMid = '';
          toggleReaction(mid, em);
          return;
        }
        render();
        const inp = document.getElementById('msg-input');
        if (inp) {
          inp.value += em;
          inp.focus();
          inp.dispatchEvent(new Event('input'));
        }
      };
    });
    const btnHdrSearch = document.getElementById('btn-header-search');
    if (btnHdrSearch) {
      btnHdrSearch.onclick = () => {
        chatSearchOpen = !chatSearchOpen;
        if (!chatSearchOpen) chatSearchQuery = '';
        render();
        if (chatSearchOpen) document.getElementById('chat-msg-search')?.focus();
      };
    }
    const btnHdrMore = document.getElementById('btn-header-more');
    if (btnHdrMore) {
      btnHdrMore.onclick = () => {
        inspectorOpen = !inspectorOpen;
        render();
      };
    }
    const convSearchClear = document.getElementById('conv-search-clear');
    if (convSearchClear) convSearchClear.onclick = () => { searchQuery = ''; render(); document.getElementById('conv-search')?.focus(); };
    const dirSearchClear = document.getElementById('dir-search-clear');
    if (dirSearchClear) dirSearchClear.onclick = () => { contactsSearch = ''; render(); document.getElementById('dir-search')?.focus(); };

    const btnHdrTitle = document.getElementById('btn-header-title');
    if (btnHdrTitle) btnHdrTitle.onclick = () => { inspectorOpen = !inspectorOpen; render(); };

    document.querySelectorAll('[data-conv-id]').forEach((el) => {
      el.oncontextmenu = (ev) => {
        ev.preventDefault();
        ctxMenu = {
          kind: 'conv',
          x: ev.clientX,
          y: ev.clientY,
          target_id: el.dataset.convId,
          channel_type: Number(el.dataset.convType) || 1,
          name: el.dataset.convName,
          is_top: el.dataset.convTop === '1',
          is_muted: el.dataset.convMuted === '1',
        };
        quickMenuOpen = false;
        profilePopoverOpen = false;
        render();
      };
    });
    document.querySelectorAll('[data-fwd-msg]').forEach((el) => {
      el.onclick = () => {
        forwardText = el.dataset.fwdMsg || '';
        modal = 'forward';
        render();
      };
    });
    document.querySelectorAll('[data-react-msg]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        toggleReaction(el.dataset.reactMsg || '', el.dataset.reactEmoji || '👍');
      };
    });
    document.querySelectorAll('[data-react-pick]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        reactPickerMid = el.dataset.reactPick || '';
        emojiOpen = true;
        emojiTab = 1;
        emojiQuery = '';
        ctxMenu = null;
        render();
      };
    });
    document.querySelectorAll('[data-trans-msg]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        translateMessage(el.dataset.transMsg || '', el.dataset.transText || '');
      };
    });
    document.querySelectorAll('[data-hide-trans]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        const mid = el.dataset.hideTrans || '';
        if (mid) {
          msgTranslations.delete(mid);
          render();
        }
      };
    });
    document.querySelectorAll('[data-react-detail]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        const mid = el.dataset.reactDetail || '';
        if (!mid || !msgReactions[mid]) return;
        reactDetailMid = mid;
        modal = 'react_detail';
        render();
      };
    });
    document.querySelectorAll('[data-read-detail]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        const mid = el.dataset.readDetail || '';
        const m = messages.find((x) => x.msg_id === mid);
        if (!m) return;
        readDetailMsg = m;
        modal = 'read_detail';
        render();
      };
    });
    document.querySelectorAll('[data-play-voice]').forEach((el) => {
      el.onclick = () => {
        const url = el.dataset.playVoice;
        const vid = el.dataset.voiceId || url;
        if (activeVoiceAudio) {
          try { activeVoiceAudio.pause(); } catch {}
          activeVoiceAudio = null;
        }
        if (playingVoiceId === vid) {
          playingVoiceId = '';
          render();
          return;
        }
        playingVoiceId = vid;
        render();
        const au = new Audio(url);
        activeVoiceAudio = au;
        au.onended = () => { playingVoiceId = ''; activeVoiceAudio = null; scheduleRender(); };
        au.onerror = () => { playingVoiceId = ''; activeVoiceAudio = null; showToast(tr('语音播放失败', 'Playback failed')); scheduleRender(); };
        au.play().catch(() => { playingVoiceId = ''; activeVoiceAudio = null; scheduleRender(); });
      };
    });
    document.querySelectorAll('[data-toggle-sel]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        const mid = el.dataset.toggleSel || '';
        if (!mid) return;
        if (multiSelected.has(mid)) multiSelected.delete(mid);
        else multiSelected.add(mid);
        render();
      };
    });
    if (multiSelectMode) {
      document.querySelectorAll('.msg-row.selectable').forEach((row) => {
        row.onclick = () => {
          const mid = row.dataset.ctxMid || '';
          if (!mid) return;
          if (multiSelected.has(mid)) multiSelected.delete(mid);
          else multiSelected.add(mid);
          render();
        };
      });
    }
    const btnMsCancel = document.getElementById('btn-ms-cancel');
    if (btnMsCancel) btnMsCancel.onclick = () => { multiSelectMode = false; multiSelected.clear(); render(); };
    const btnMsMerge = document.getElementById('btn-ms-merge');
    if (btnMsMerge) {
      btnMsMerge.onclick = () => {
        const picked = messages.filter((m) => multiSelected.has(m.msg_id));
        if (!picked.length) return;
        forwardMergeIds = picked.map((m) => m.msg_id);
        forwardText = `[${tr('合并转发', 'Merge Forward')} ${picked.length} ${tr('条消息', 'messages')}]`;
        multiSelectMode = false;
        multiSelected.clear();
        modal = 'forward';
        render();
      };
    }
    const btnMsFav = document.getElementById('btn-ms-fav');
    if (btnMsFav) {
      btnMsFav.onclick = () => {
        const picked = messages.filter((m) => multiSelected.has(m.msg_id));
        for (const m of picked) {
          msgFavs[m.msg_id] = { text: parseMsgPreview(m.msg_type, m.msg_content), sender: m.sender_name || m.sender_id, time: formatTime(m.sent_time) };
        }
        saveMsgMetaLocal();
        multiSelectMode = false;
        multiSelected.clear();
        showToast(`${tr('已收藏', 'Saved')} ${picked.length} ${tr('条消息', 'messages')}`);
        render();
      };
    }
    const btnMsFwd = document.getElementById('btn-ms-fwd');
    if (btnMsFwd) {
      btnMsFwd.onclick = () => {
        const picked = messages.filter((m) => multiSelected.has(m.msg_id));
        if (!picked.length) return;
        forwardMergeIds = null;
        forwardText = picked.map((m) => `${m.sender_name || m.sender_id}: ${parseMsgPreview(m.msg_type, m.msg_content)}`).join('\n');
        multiSelectMode = false;
        multiSelected.clear();
        modal = 'forward';
        render();
      };
    }
    const btnMsDel = document.getElementById('btn-ms-del');
    if (btnMsDel) {
      btnMsDel.onclick = async () => {
        const ids = Array.from(multiSelected);
        if (!ids.length) return;
        multiSelectMode = false;
        multiSelected.clear();
        for (const id of ids) {
          await api('/kchat/v1/web/messages/delete', { method: 'POST', body: { msg_id: id } }).catch(() => {});
        }
        messages = messages.filter((m) => !ids.includes(m.msg_id));
        if (activeConv) msgCache.set(convKey(activeConv), messages.slice());
        showToast(`${tr('已删除', 'Deleted')} ${ids.length} ${tr('条消息', 'messages')}`);
        render();
      };
    }
    const btnJumpPin = document.getElementById('btn-jump-pin');
    if (btnJumpPin) {
      btnJumpPin.onclick = () => {
        const target = document.querySelector(`[data-ctx-mid="${btnJumpPin.dataset.pinMid}"]`);
        if (target) target.scrollIntoView({ behavior: 'smooth', block: 'center' });
      };
    }
    const btnUnpinBanner = document.getElementById('btn-unpin-banner');
    if (btnUnpinBanner && activeConv) {
      btnUnpinBanner.onclick = (ev) => {
        ev.stopPropagation();
        delete msgPins[convKey(activeConv)];
        saveMsgMetaLocal();
        showToast(tr('已取消置顶', 'Unpinned'));
        render();
      };
    }
    document.querySelectorAll('[data-more-msg]').forEach((el) => {
      el.onclick = (ev) => {
        ev.stopPropagation();
        const rect = el.getBoundingClientRect();
        ctxMenu = {
          kind: 'msg',
          x: rect.right - 188,
          y: Math.max(12, rect.top - 340),
          mid: el.dataset.moreMsg || '',
          isOwn: el.dataset.moreOwn === '1',
          time: el.dataset.moreTime || '',
          text: el.dataset.moreText || '',
          sender: el.dataset.moreSender || '',
        };
        quickMenuOpen = false;
        profilePopoverOpen = false;
        emojiOpen = false;
        reactPickerMid = '';
        render();
      };
    });
    document.querySelectorAll('[data-fwd-to]').forEach((el) => {
      el.onclick = async () => {
        const tid = el.dataset.fwdTo;
        const ch = Number(el.dataset.fwdCh) || 1;
        const text = forwardText;
        const mergeIds = forwardMergeIds;
        modal = null;
        forwardText = '';
        forwardMergeIds = null;
        try {
          if (Array.isArray(mergeIds) && mergeIds.length > 0 && activeConv) {
            await api('/kchat/v1/messages/merge_forward', {
              method: 'POST',
              body: {
                target_id: tid,
                channel_type: ch,
                msg_ids: mergeIds,
                title: `${resolveConvName(activeConv)} ${tr('的聊天记录', 'Chat History')}`,
              },
            });
          } else {
            await api('/kchat/v1/web/messages/send', { method: 'POST', body: { target_id: tid, channel_type: ch, content: text } });
          }
          showToast(`${tr('已转发给', 'Forwarded to')} ${el.dataset.fwdName || tid}`);
          await refreshConversations();
          if (activeConv && activeConv.target_id === tid && activeConv.channel_type === ch) await refreshMessages(true);
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    const chatCol = document.querySelector('.chat-main-col');
    if (chatCol && activeConv) {
      chatCol.ondragover = (ev) => { ev.preventDefault(); chatCol.classList.add('chat-drop-active'); };
      chatCol.ondragleave = () => chatCol.classList.remove('chat-drop-active');
      chatCol.ondrop = (ev) => {
        ev.preventDefault();
        chatCol.classList.remove('chat-drop-active');
        const f = ev.dataTransfer?.files?.[0];
        if (f) uploadAndSendFile(f);
      };
    }
    document.querySelectorAll('[data-jump-quote]').forEach((el) => {
      el.onclick = () => {
        const needle = (el.dataset.jumpQuote || '').toLowerCase();
        if (!needle) return;
        const hit = messages.find((m) => parseMsgPreview(m.msg_type, m.msg_content).toLowerCase().includes(needle));
        if (hit) document.querySelector(`[data-ctx-mid="${hit.msg_id}"]`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      };
    });
    document.querySelectorAll('[data-pick-mention]').forEach((el) => {
      el.onclick = () => {
        const name = el.dataset.pickMention;
        const mi = document.getElementById('msg-input');
        if (mi) {
          mi.value = mi.value.replace(/@[^\s@]*$/, `@${name} `);
          if (activeConv) convDrafts[convKey(activeConv)] = mi.value;
          mentionQuery = null;
          render();
          document.getElementById('msg-input')?.focus();
        }
      };
    });
    const lbPrev = document.getElementById('btn-lb-prev');
    const lbNext = document.getElementById('btn-lb-next');
    const lbRot = document.getElementById('btn-lb-rot');
    const lbImg = document.getElementById('lightbox-img');
    if (lbPrev) lbPrev.onclick = () => { lightboxUrl = lbPrev.dataset.lbUrl; lightboxRot = 0; lightboxZoom = false; render(); };
    if (lbNext) lbNext.onclick = () => { lightboxUrl = lbNext.dataset.lbUrl; lightboxRot = 0; lightboxZoom = false; render(); };
    if (lbRot) lbRot.onclick = () => { lightboxRot = (lightboxRot + 90) % 360; render(); };
    if (lbImg) lbImg.ondblclick = () => { lightboxZoom = !lightboxZoom; render(); };
    document.querySelectorAll('[data-ctx-msg]').forEach((el) => {
      const openMsgMenuAt = (x, y) => {
        ctxMenu = {
          kind: 'msg',
          x,
          y,
          mid: el.dataset.ctxMid || '',
          isOwn: el.dataset.ctxOwn === '1',
          time: el.dataset.ctxTime || '',
          text: el.dataset.ctxMsg || '',
          sender: el.dataset.ctxSender || '',
        };
        quickMenuOpen = false;
        profilePopoverOpen = false;
        emojiOpen = false;
        reactPickerMid = '';
        render();
      };
      el.oncontextmenu = (ev) => {
        ev.preventDefault();
        openMsgMenuAt(ev.clientX, ev.clientY);
      };
      // Mobile long-press to open message action menu (aligned with Android)
      let lpTimer = null;
      el.ontouchstart = (ev) => {
        if (multiSelectMode || ev.touches.length !== 1) return;
        const t = ev.touches[0];
        lpTimer = setTimeout(() => {
          lpTimer = null;
          openMsgMenuAt(t.clientX, Math.max(16, t.clientY - 120));
        }, 420);
      };
      const cancelLp = () => { if (lpTimer) { clearTimeout(lpTimer); lpTimer = null; } };
      el.ontouchend = cancelLp;
      el.ontouchmove = cancelLp;
      el.ontouchcancel = cancelLp;
    });
    document.querySelectorAll('[data-lightbox]').forEach((el) => {
      el.onclick = () => { lightboxUrl = el.dataset.lightbox || ''; render(); };
    });
    const lbBg = document.getElementById('lightbox-bg');
    const lbClose = document.getElementById('btn-lightbox-close');
    if (lbBg) lbBg.onclick = () => { lightboxUrl = ''; render(); };
    if (lbClose) lbClose.onclick = () => { lightboxUrl = ''; render(); };
    document.querySelectorAll('[data-open-merge]').forEach((el) => {
      el.onclick = () => {
        try {
          const obj = JSON.parse(el.dataset.openMerge || '{}');
          const lines = Array.isArray(obj.preview_list) ? obj.preview_list : (Array.isArray(obj.items) ? obj.items.map((x) => `${x.sender_name || ''}: ${x.content || ''}`) : []);
          mergeViewer = { title: obj.title || tr('聊天记录', 'Chat History'), lines };
          render();
        } catch {}
      };
    });
    const mergeBg = document.getElementById('merge-bg');
    const mergeClose = document.getElementById('btn-merge-close');
    if (mergeBg) mergeBg.onclick = () => { mergeViewer = null; render(); };
    if (mergeClose) mergeClose.onclick = () => { mergeViewer = null; render(); };
    const drawerClear = document.getElementById('drawer-clear-history');
    if (drawerClear && activeConv) {
      drawerClear.onclick = async () => {
        if (!confirmClearHistory) { confirmClearHistory = true; render(); return; }
        confirmClearHistory = false;
        try {
          await api('/kchat/v1/web/conversations/clear', { method: 'POST', body: { target_id: activeConv.target_id, channel_type: activeConv.channel_type } });
          messages = [];
          msgCache.set(convKey(activeConv), []);
          showToast(tr('已清空聊天记录', 'Chat history cleared'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const ctxBg = document.getElementById('ctx-bg');
    if (ctxBg) ctxBg.onclick = () => { ctxMenu = null; render(); };
    const ctxCancel = document.getElementById('ctx-cancel');
    if (ctxCancel) ctxCancel.onclick = () => { ctxMenu = null; render(); };
    const btnOpenFavs = document.getElementById('btn-open-favs');
    if (btnOpenFavs) btnOpenFavs.onclick = () => { modal = 'favorites'; render(); };
    const qmFavs = document.getElementById('qm-favs');
    if (qmFavs) qmFavs.onclick = () => { quickMenuOpen = false; modal = 'favorites'; render(); };
    const btnNetRetry = document.getElementById('btn-net-retry');
    if (btnNetRetry) btnNetRetry.onclick = () => { netOffline = !navigator.onLine; refreshConversations().then(() => render()).catch(() => {}); };
    document.querySelectorAll('[data-rm-fav]').forEach((el) => {
      el.onclick = () => {
        delete msgFavs[el.dataset.rmFav];
        saveMsgMetaLocal();
        render();
      };
    });
    const ctxPin = document.getElementById('ctx-pin');
    if (ctxPin && ctxMenu?.kind === 'conv') {
      ctxPin.onclick = async () => {
        const m = ctxMenu; ctxMenu = null;
        try {
          await api('/kchat/v1/web/conversations/prefs', { method: 'POST', body: { target_id: m.target_id, channel_type: m.channel_type, is_top: m.is_top ? 0 : 1 } });
          await refreshConversations();
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const ctxMute = document.getElementById('ctx-mute');
    if (ctxMute && ctxMenu?.kind === 'conv') {
      ctxMute.onclick = async () => {
        const m = ctxMenu; ctxMenu = null;
        try {
          await api('/kchat/v1/web/conversations/prefs', { method: 'POST', body: { target_id: m.target_id, channel_type: m.channel_type, is_muted: m.is_muted ? 0 : 1 } });
          await refreshConversations();
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const ctxOpen = document.getElementById('ctx-open');
    if (ctxOpen && ctxMenu?.kind === 'conv') {
      ctxOpen.onclick = async () => {
        const m = ctxMenu; ctxMenu = null;
        activeConv = { target_id: m.target_id, channel_type: m.channel_type, name: m.name };
        messages = [];
        render();
        await refreshMessages(true);
      };
    }
    const ctxMarkUnread = document.getElementById('ctx-mark-unread');
    if (ctxMarkUnread && ctxMenu?.kind === 'conv') {
      ctxMarkUnread.onclick = () => {
        const m = ctxMenu; ctxMenu = null;
        const c = conversations.find((x) => x.target_id === m.target_id && x.channel_type === m.channel_type);
        if (c) c.unread_count = Math.max(1, Number(c.unread_count || 0));
        showToast(tr('已标为未读', 'Marked as unread'));
        render();
      };
    }
    const ctxDelConv = document.getElementById('ctx-del-conv');
    if (ctxDelConv && ctxMenu?.kind === 'conv') {
      ctxDelConv.onclick = async () => {
        const m = ctxMenu; ctxMenu = null;
        try {
          await api('/kchat/v1/web/conversations/clear', { method: 'POST', body: { target_id: m.target_id, channel_type: m.channel_type } });
          if (activeConv && activeConv.target_id === m.target_id) { messages = []; msgCache.delete(convKey(activeConv)); }
          await refreshConversations();
          showToast(tr('已清空会话记录', 'Conversation cleared'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    document.querySelectorAll('[data-ctx-react]').forEach((el) => {
      el.onclick = () => {
        const mid = ctxMenu?.mid || '';
        ctxMenu = null;
        toggleReaction(mid, el.dataset.ctxReact || '👍');
      };
    });
    const ctxReactMore = document.getElementById('ctx-react-more');
    if (ctxReactMore && ctxMenu?.kind === 'msg') {
      ctxReactMore.onclick = () => {
        reactPickerMid = ctxMenu.mid || '';
        ctxMenu = null;
        emojiOpen = true;
        emojiTab = 1;
        emojiQuery = '';
        render();
      };
    }
    const ctxCopy = document.getElementById('ctx-copy');
    if (ctxCopy && ctxMenu?.kind === 'msg') {
      ctxCopy.onclick = () => {
        navigator.clipboard?.writeText(ctxMenu.text).then(() => showToast(tr('已复制', 'Copied'))).catch(() => {});
        ctxMenu = null;
        render();
      };
    }
    const ctxTrans = document.getElementById('ctx-trans');
    if (ctxTrans && ctxMenu?.kind === 'msg') {
      ctxTrans.onclick = () => {
        const m = ctxMenu;
        ctxMenu = null;
        translateMessage(m.mid, m.text);
      };
    }
    const ctxReply = document.getElementById('ctx-reply');
    if (ctxReply && ctxMenu?.kind === 'msg') {
      ctxReply.onclick = () => {
        replyTarget = { sender: ctxMenu.sender, text: ctxMenu.text };
        ctxMenu = null;
        render();
        document.getElementById('msg-input')?.focus();
      };
    }
    const ctxFwd = document.getElementById('ctx-fwd');
    if (ctxFwd && ctxMenu?.kind === 'msg') {
      ctxFwd.onclick = () => {
        forwardText = ctxMenu.text;
        ctxMenu = null;
        modal = 'forward';
        render();
      };
    }
    const ctxMulti = document.getElementById('ctx-multi');
    if (ctxMulti && ctxMenu?.kind === 'msg') {
      ctxMulti.onclick = () => {
        const mid = ctxMenu.mid;
        ctxMenu = null;
        multiSelectMode = true;
        multiSelected.clear();
        if (mid) multiSelected.add(mid);
        render();
      };
    }
    const ctxFav = document.getElementById('ctx-fav');
    if (ctxFav && ctxMenu?.kind === 'msg' && ctxMenu.mid) {
      ctxFav.onclick = () => {
        const m = ctxMenu;
        ctxMenu = null;
        if (msgFavs[m.mid]) {
          delete msgFavs[m.mid];
          showToast(tr('已取消收藏', 'Removed from favorites'));
        } else {
          msgFavs[m.mid] = { text: m.text, sender: m.sender, time: m.time };
          showToast(tr('已收藏', 'Added to favorites'));
        }
        saveMsgMetaLocal();
        render();
      };
    }
    const ctxPinMsg = document.getElementById('ctx-pin-msg');
    if (ctxPinMsg && ctxMenu?.kind === 'msg' && ctxMenu.mid && activeConv) {
      ctxPinMsg.onclick = () => {
        const m = ctxMenu;
        ctxMenu = null;
        const ck = convKey(activeConv);
        if (msgPins[ck]?.mid === m.mid) {
          delete msgPins[ck];
          showToast(tr('已取消置顶', 'Unpinned'));
        } else {
          msgPins[ck] = { mid: m.mid, text: m.text, sender: m.sender };
          showToast(tr('已置顶消息', 'Message pinned'));
        }
        saveMsgMetaLocal();
        render();
      };
    }
    const ctxEdit = document.getElementById('ctx-edit');
    if (ctxEdit && ctxMenu?.kind === 'msg' && ctxMenu.mid) {
      ctxEdit.onclick = () => {
        editTarget = { mid: ctxMenu.mid, text: ctxMenu.text };
        replyTarget = null;
        ctxMenu = null;
        render();
        const mi = document.getElementById('msg-input');
        if (mi) { mi.value = editTarget.text; mi.focus(); mi.dispatchEvent(new Event('input')); }
      };
    }
    const ctxRecall = document.getElementById('ctx-recall');
    if (ctxRecall && ctxMenu?.kind === 'msg' && ctxMenu.mid) {
      ctxRecall.onclick = async () => {
        const mid = ctxMenu.mid;
        ctxMenu = null;
        try {
          await api('/kchat/v1/web/messages/recall', { method: 'POST', body: { msg_id: mid } });
          const hit = messages.find((m) => m.msg_id === mid);
          if (hit) { hit.msg_type = 'kchat:recallinfo'; hit.msg_content = '{"recall":true}'; }
          if (activeConv) msgCache.set(convKey(activeConv), messages.slice());
          showToast(tr('已撤回消息', 'Message recalled'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const ctxDel = document.getElementById('ctx-del');
    if (ctxDel && ctxMenu?.kind === 'msg' && ctxMenu.mid) {
      ctxDel.onclick = async () => {
        const mid = ctxMenu.mid;
        ctxMenu = null;
        try {
          await api('/kchat/v1/web/messages/delete', { method: 'POST', body: { msg_id: mid } });
          messages = messages.filter((m) => m.msg_id !== mid);
          showToast(tr('已删除消息', 'Message deleted'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }

    const btnGnEdit = document.getElementById('btn-gn-edit');
    if (btnGnEdit) btnGnEdit.onclick = () => { editingGroupName = true; render(); document.getElementById('gn-input')?.focus(); };
    const btnGnCancel = document.getElementById('btn-gn-cancel');
    if (btnGnCancel) btnGnCancel.onclick = () => { editingGroupName = false; render(); };
    const btnGnSave = document.getElementById('btn-gn-save');
    if (btnGnSave && activeConv) {
      btnGnSave.onclick = async () => {
        const nm = document.getElementById('gn-input')?.value.trim();
        if (!nm) return;
        try {
          await api('/kchat/v1/groups/update', { method: 'POST', body: { group_id: activeConv.target_id, group_name: nm } });
          editingGroupName = false;
          activeConv.name = nm;
          await Promise.all([refreshConversations(), refreshContacts()]);
          showToast(tr('群名称已更新', 'Group renamed'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const btnGnickEdit = document.getElementById('btn-gnick-edit');
    if (btnGnickEdit) btnGnickEdit.onclick = () => { editingGroupNick = true; render(); document.getElementById('gnick-input')?.focus(); };
    const btnGnickCancel = document.getElementById('btn-gnick-cancel');
    if (btnGnickCancel) btnGnickCancel.onclick = () => { editingGroupNick = false; render(); };
    const btnGnickSave = document.getElementById('btn-gnick-save');
    if (btnGnickSave && activeConv) {
      btnGnickSave.onclick = async () => {
        const dn = document.getElementById('gnick-input')?.value.trim() || '';
        try {
          await api('/kchat/v1/groups/members/setdisplayname', { method: 'POST', body: { group_id: activeConv.target_id, member_id: session.userId, display_name: dn } });
          editingGroupNick = false;
          groupMembersCache.delete(activeConv.target_id);
          showToast(tr('群昵称已更新', 'Group nickname saved'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const btnLeaveGrp = document.getElementById('drawer-leave-group');
    if (btnLeaveGrp && activeConv) {
      btnLeaveGrp.onclick = async () => {
        if (!confirmLeaveGroup) { confirmLeaveGroup = true; render(); return; }
        try {
          await api('/kchat/v1/groups/quit', { method: 'POST', body: { group_id: activeConv.target_id } });
          confirmLeaveGroup = false;
          inspectorOpen = false;
          activeConv = null;
          messages = [];
          await Promise.all([refreshConversations(), refreshContacts()]);
          showToast(tr('已退出群聊', 'Left group'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }

    const setNickIn = document.getElementById('set-nick-in');
    const btnSaveNickRef = document.getElementById('btn-save-nick');
    if (setNickIn && btnSaveNickRef) {
      setNickIn.oninput = () => {
        const dirty = setNickIn.value.trim().length > 0 && setNickIn.value.trim() !== (session.nickname || '').trim();
        btnSaveNickRef.disabled = !dirty;
        btnSaveNickRef.className = dirty ? 'btn btn-primary' : 'btn btn-save-muted';
      };
    }

    const btnCloseDrawer = document.getElementById('btn-close-drawer');
    if (btnCloseDrawer) btnCloseDrawer.onclick = () => { inspectorOpen = false; render(); };
    const drAddGroup = document.getElementById('drawer-add-group');
    if (drAddGroup) {
      drAddGroup.onclick = () => {
        if (activeConv?.channel_type === 2) { invitePickIds.clear(); modal = 'invite_group'; }
        else modal = 'create_group';
        render();
      };
    }
    const btnDismissAnn = document.getElementById('btn-dismiss-ann');
    if (btnDismissAnn) {
      btnDismissAnn.onclick = () => {
        if (btnDismissAnn.dataset.annKey) annDismissed.add(btnDismissAnn.dataset.annKey);
        render();
      };
    }
    const btnGannEdit = document.getElementById('btn-gann-edit');
    if (btnGannEdit) btnGannEdit.onclick = () => { editingGroupAnn = true; render(); document.getElementById('gann-input')?.focus(); };
    const btnGannCancel = document.getElementById('btn-gann-cancel');
    if (btnGannCancel) btnGannCancel.onclick = () => { editingGroupAnn = false; render(); };
    const btnGannSave = document.getElementById('btn-gann-save');
    if (btnGannSave && activeConv) {
      btnGannSave.onclick = async () => {
        const content = document.getElementById('gann-input')?.value.trim() || '';
        try {
          await api('/kchat/v1/groups/setgrpannouncement', { method: 'POST', body: { group_id: activeConv.target_id, content } });
          editingGroupAnn = false;
          ensureGroupMeta(activeConv.target_id, true);
          showToast(tr('群公告已更新', 'Announcement updated'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const drToggleGrpMute = document.getElementById('drawer-toggle-grp-mute');
    if (drToggleGrpMute && activeConv) {
      drToggleGrpMute.onclick = async () => {
        const cur = groupMetaCache.get(activeConv.target_id);
        const next = cur?.is_mute ? 0 : 1;
        try {
          await api('/kchat/v1/groups/management/setmute', { method: 'POST', body: { group_id: activeConv.target_id, is_mute: next } });
          ensureGroupMeta(activeConv.target_id, true);
          showToast(next ? tr('已开启全员禁言', 'Group muted') : tr('已解除全员禁言', 'Group unmuted'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const drDissolve = document.getElementById('drawer-dissolve-group');
    if (drDissolve && activeConv) {
      drDissolve.onclick = async () => {
        if (!confirmDissolveGroup) { confirmDissolveGroup = true; render(); return; }
        try {
          await api('/kchat/v1/groups/dissolve', { method: 'POST', body: { group_id: activeConv.target_id } });
          confirmDissolveGroup = false;
          inspectorOpen = false;
          activeConv = null;
          messages = [];
          await Promise.all([refreshConversations(), refreshContacts()]);
          showToast(tr('群聊已解散', 'Group dissolved'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    document.querySelectorAll('[data-pick-invite]').forEach((el) => {
      el.onclick = () => {
        const uid = el.dataset.pickInvite;
        if (invitePickIds.has(uid)) invitePickIds.delete(uid);
        else invitePickIds.add(uid);
        render();
      };
    });
    const btnInviteSubmit = document.getElementById('btn-invite-submit');
    if (btnInviteSubmit && activeConv) {
      btnInviteSubmit.onclick = async () => {
        const ids = Array.from(invitePickIds);
        if (!ids.length) return;
        try {
          await api('/kchat/v1/groups/members/add', { method: 'POST', body: { group_id: activeConv.target_id, member_ids: ids } });
          invitePickIds.clear();
          modal = null;
          groupMembersCache.delete(activeConv.target_id);
          showToast(tr('已邀请好友入群', 'Members added'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const drFindChat = document.getElementById('drawer-find-chat');
    if (drFindChat) {
      drFindChat.onclick = () => {
        chatSearchOpen = true;
        render();
        document.getElementById('chat-msg-search')?.focus();
      };
    }
    const drToggleMute = document.getElementById('drawer-toggle-mute');
    if (drToggleMute && activeConv) {
      drToggleMute.onclick = async () => {
        const cur = conversations.find((c) => c.target_id === activeConv.target_id && c.channel_type === activeConv.channel_type);
        const next = cur?.is_muted ? 0 : 1;
        try {
          await api('/kchat/v1/web/conversations/prefs', {
            method: 'POST',
            body: { target_id: activeConv.target_id, channel_type: activeConv.channel_type, is_muted: next },
          });
          await refreshConversations();
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const drTogglePin = document.getElementById('drawer-toggle-pin');
    if (drTogglePin && activeConv) {
      drTogglePin.onclick = async () => {
        const cur = conversations.find((c) => c.target_id === activeConv.target_id && c.channel_type === activeConv.channel_type);
        const next = cur?.is_top ? 0 : 1;
        try {
          await api('/kchat/v1/web/conversations/prefs', {
            method: 'POST',
            body: { target_id: activeConv.target_id, channel_type: activeConv.channel_type, is_top: next },
          });
          await refreshConversations();
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const drCopyId = document.getElementById('drawer-copy-id');
    if (drCopyId && activeConv) {
      drCopyId.onclick = () => navigator.clipboard?.writeText(activeConv.target_id).then(() => showToast(tr('已复制 ID', 'ID copied'))).catch(() => {});
    }
    const drPay = document.getElementById('drawer-open-pay');
    if (drPay) {
      drPay.onclick = () => { modal = 'pay'; if (!walletData) refreshWallet(); render(); };
    }
    const drProfile = document.getElementById('drawer-view-profile');
    if (drProfile && activeConv) {
      drProfile.onclick = () => {
        inspectorOpen = false;
        navTab = 'contacts';
        contactsTab = 'friends';
        selectedContact = { kind: 'friend', id: activeConv.target_id };
        render();
      };
    }
    document.querySelectorAll('[data-set-accent]').forEach((el) => {
      el.onclick = () => {
        accent = el.dataset.setAccent || 'neutral';
        render();
      };
    });
    document.querySelectorAll('[data-copy-text]').forEach((el) => {
      el.onclick = () => navigator.clipboard?.writeText(el.dataset.copyText || '').then(() => showToast(tr('已复制', 'Copied'))).catch(() => {});
    });
    const btnRemarkEdit = document.getElementById('btn-remark-edit');
    if (btnRemarkEdit) {
      btnRemarkEdit.onclick = () => { editingRemark = true; render(); document.getElementById('remark-input')?.focus(); };
    }
    const btnRemarkCancel = document.getElementById('btn-remark-cancel');
    if (btnRemarkCancel) {
      btnRemarkCancel.onclick = () => { editingRemark = false; render(); };
    }
    const btnRemarkSave = document.getElementById('btn-remark-save');
    if (btnRemarkSave) {
      btnRemarkSave.onclick = async () => {
        const uid = btnRemarkSave.dataset.remarkUid;
        const note = document.getElementById('remark-input')?.value.trim() || '';
        try {
          await api('/kchat/v1/friends/setdisplayname', { method: 'POST', body: { friend_id: uid, friend_display_name: note } });
          editingRemark = false;
          await refreshContacts();
          showToast(tr('备注已保存', 'Remark saved'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
    document.querySelectorAll('[data-toggle-block]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.toggleBlock;
        const isBlk = blockedSet.has(uid);
        try {
          await api(isBlk ? '/kchat/v1/users/unblock' : '/kchat/v1/users/block', { method: 'POST', body: { user_id: uid } });
          await refreshContacts();
          showToast(isBlk ? tr('已取消拉黑', 'User unblocked') : tr('已拉黑该用户', 'User blocked'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    });
    document.querySelectorAll('[data-remove-friend]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.removeFriend;
        if (confirmRemoveFriend !== uid) {
          confirmRemoveFriend = uid;
          render();
          return;
        }
        try {
          await api('/kchat/v1/friends/del', { method: 'POST', body: { friend_ids: [uid] } });
          confirmRemoveFriend = '';
          selectedContact = null;
          await refreshContacts();
          showToast(tr('已删除好友', 'Contact removed'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    });
    const btnClearLocal = document.getElementById('btn-clear-local-wallet');
    if (btnClearLocal) {
      btnClearLocal.onclick = () => {
        saveLocalWallet(null);
        showToast(tr('已清除浏览器本机密钥', 'Local browser wallet cleared'));
        render();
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
    if (btnQuickGroup) btnQuickGroup.onclick = () => { quickMenuOpen = !quickMenuOpen; render(); };
    const qmBg = document.getElementById('qm-bg');
    if (qmBg) qmBg.onclick = () => { quickMenuOpen = false; render(); };
    const qmGroup = document.getElementById('qm-group');
    if (qmGroup) qmGroup.onclick = () => { quickMenuOpen = false; modal = 'create_group'; render(); };
    const qmFriend = document.getElementById('qm-friend');
    if (qmFriend) qmFriend.onclick = () => { quickMenuOpen = false; navTab = 'contacts'; contactsTab = 'add'; mobileInContactDetail = true; render(); };
    const qmWallet = document.getElementById('qm-wallet');
    if (qmWallet) qmWallet.onclick = () => { quickMenuOpen = false; navTab = 'wallet'; refreshWallet(); render(); };

    bindSearchInput(document.getElementById('dir-search'), (v) => { contactsSearch = v; });
    document.querySelectorAll('[data-ctab]').forEach((el) => {
      el.onclick = () => {
        contactsTab = el.dataset.ctab;
        mobileInContactDetail = contactsTab === 'requests' || contactsTab === 'add' || contactsTab === 'blocked';
        render();
      };
    });
    document.querySelectorAll('[data-unblock-uid]').forEach((el) => {
      el.onclick = async () => {
        const uid = el.dataset.unblockUid;
        if (!uid) return;
        try {
          await api('/kchat/v1/users/unblock', { method: 'POST', body: { user_id: uid } });
          blockedSet.delete(uid);
          showToast(tr('已解除拉黑', 'Unblocked'));
          render();
        } catch (e) { showToast(e.message); }
      };
    });
    document.querySelectorAll('[data-pick-friend]').forEach((el) => {
      el.onclick = () => {
        selectedContact = { kind: 'friend', id: el.dataset.pickFriend };
        mobileInContactDetail = true;
        render();
      };
    });
    document.querySelectorAll('[data-pick-group]').forEach((el) => {
      el.onclick = () => {
        selectedContact = { kind: 'group', id: el.dataset.pickGroup };
        mobileInContactDetail = true;
        render();
      };
    });
    const dirAddSubmit = document.getElementById('dir-add-submit');
    if (dirAddSubmit) {
      dirAddSubmit.onclick = async () => {
        const fid = document.getElementById('dir-add-uid')?.value.trim();
        const greet = document.getElementById('dir-add-greet')?.value.trim() || '';
        if (!fid) return;
        try {
          const body = { friend_id: fid };
          if (greet) body.greeting = greet;
          await api('/kchat/v1/friends/apply', { method: 'POST', body });
          showToast(tr('好友申请已发送', 'Friend request sent'));
          contactsTab = 'friends';
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
    const btnExportKcb = document.getElementById('btn-export-kcb');
    if (btnExportKcb && localWallet?.blob) {
      btnExportKcb.onclick = () => {
        const blob = new Blob([typeof localWallet.blob === 'string' ? localWallet.blob : JSON.stringify(localWallet.blob)], { type: 'application/octet-stream' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        a.download = `kchat-${(localWallet.address || 'wallet').slice(0, 10)}.kcb`;
        a.click();
        setTimeout(() => URL.revokeObjectURL(a.href), 2000);
        showToast(tr('已导出 .kcb 密钥备份', 'Exported .kcb backup'));
      };
    }
    document.querySelectorAll('[data-revoke-sid]').forEach((el) => {
      el.onclick = async () => {
        const sid = el.dataset.revokeSid;
        if (!sid) return;
        try {
          await api('/kchat/v1/auth/sessions/revoke', { method: 'POST', body: { session_id: sid } });
          showToast(tr('已下线该设备', 'Session revoked'));
          ensureSessions(true);
        } catch (e) { showToast(e.message); }
      };
    });
    const btnRevokeOthers = document.getElementById('btn-revoke-other-sessions');
    if (btnRevokeOthers) {
      btnRevokeOthers.onclick = async () => {
        try {
          await api('/kchat/v1/auth/sessions/revoke', { method: 'POST', body: { others_only: true } });
          showToast(tr('已下线其他全部设备', 'Other sessions revoked'));
          ensureSessions(true);
        } catch (e) { showToast(e.message); }
      };
    }
    const btnToggleMotion = document.getElementById('btn-toggle-motion');
    if (btnToggleMotion) {
      btnToggleMotion.onclick = () => {
        reduceMotion = !reduceMotion;
        localStorage.setItem('kchat_web_reduce_motion', reduceMotion ? '1' : '0');
        document.documentElement.dataset.reduceMotion = reduceMotion ? '1' : '';
        render();
      };
    }
    const btnGoBlocked = document.getElementById('btn-go-blocked');
    if (btnGoBlocked) {
      btnGoBlocked.onclick = () => { navTab = 'contacts'; contactsTab = 'blocked'; mobileInContactDetail = true; render(); };
    }
    const btnClearCache = document.getElementById('btn-clear-local-cache');
    if (btnClearCache) {
      btnClearCache.onclick = () => {
        msgCache.clear();
        for (const k of Object.keys(draftsMap)) delete draftsMap[k];
        localStorage.removeItem('kchat_web_drafts_v1');
        for (const k of Object.keys(msgTranslations)) delete msgTranslations[k];
        showToast(tr('已清理本地缓存与草稿', 'Local cache cleared'));
        render();
      };
    }
    const btnSubmitFeedback = document.getElementById('btn-submit-feedback');
    if (btnSubmitFeedback) {
      btnSubmitFeedback.onclick = async () => {
        const content = document.getElementById('in-feedback')?.value.trim() || '';
        if (!content) { showToast(tr('请输入反馈内容', 'Please enter feedback')); return; }
        try {
          await api('/kchat/v1/feedbacks/add', { method: 'POST', body: { content } });
          if (modal === 'feedback') modal = null;
          const el = document.getElementById('in-feedback');
          if (el) el.value = '';
          showToast(tr('感谢反馈，我们已收到！', 'Feedback submitted, thank you!'));
          render();
        } catch (e) { showToast(e.message); }
      };
    }
    const mOpenDevices = document.getElementById('m-open-devices');
    if (mOpenDevices) mOpenDevices.onclick = () => { modal = 'devices'; ensureSessions(true); render(); };
    const mOpenBlocked = document.getElementById('m-open-blocked');
    if (mOpenBlocked) mOpenBlocked.onclick = () => { navTab = 'contacts'; contactsTab = 'blocked'; mobileInContactDetail = true; render(); };
    const mOpenFeedback = document.getElementById('m-open-feedback');
    if (mOpenFeedback) mOpenFeedback.onclick = () => { modal = 'feedback'; render(); };
    const mOpenMyQr = document.getElementById('m-open-my-qr');
    if (mOpenMyQr) mOpenMyQr.onclick = () => { modal = 'receive_qr'; render(); };
    const btnUpAv = document.getElementById('btn-upload-avatar');
    const mBtnUpAv = document.getElementById('m-btn-upload-avatar');
    const inAv = document.getElementById('in-avatar-upload');
    if (btnUpAv && inAv) btnUpAv.onclick = () => inAv.click();
    if (mBtnUpAv && inAv) mBtnUpAv.onclick = () => inAv.click();
    if (inAv) inAv.onchange = () => { const f = inAv.files?.[0]; inAv.value = ''; if (f) uploadAvatarFile(f); };
    const btnSetFavs = document.getElementById('btn-settings-favs');
    if (btnSetFavs) btnSetFavs.onclick = () => { modal = 'favorites'; render(); };
    const btnSysNotif = document.getElementById('btn-toggle-sys-notif');
    if (btnSysNotif) {
      btnSysNotif.onclick = async () => {
        if (typeof Notification === 'undefined') { showToast(tr('当前浏览器不支持桌面通知', 'Notifications unsupported')); return; }
        const p = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
        if (p === 'granted') { new Notification('KChat', { body: tr('通知已开启！', 'Notifications enabled!') }); }
        render();
      };
    }
    const btnTestSound = document.getElementById('btn-test-sound');
    if (btnTestSound) btnTestSound.onclick = playNotifChime;
    const toggleSoundFn = () => {
      notifSound = !notifSound;
      localStorage.setItem('kchat_web_sound', notifSound ? '1' : '0');
      if (notifSound) playNotifChime();
      render();
    };
    const btnToggleSound = document.getElementById('btn-toggle-sound');
    const mToggleSound = document.getElementById('m-toggle-sound');
    if (btnToggleSound) btnToggleSound.onclick = toggleSoundFn;
    if (mToggleSound) mToggleSound.onclick = toggleSoundFn;
    const btnToggleDnd = document.getElementById('btn-toggle-dnd');
    if (btnToggleDnd) btnToggleDnd.onclick = () => { notifDnd = !notifDnd; localStorage.setItem('kchat_web_dnd', notifDnd ? '1' : '0'); render(); };
    const btnToggleHidePrev = document.getElementById('btn-toggle-hide-prev');
    if (btnToggleHidePrev) btnToggleHidePrev.onclick = () => { notifHidePreview = !notifHidePreview; localStorage.setItem('kchat_web_hide_prev', notifHidePreview ? '1' : '0'); render(); };
    const mToggleCompact = document.getElementById('m-toggle-compact');
    if (mToggleCompact) mToggleCompact.onclick = () => { compactDensity = !compactDensity; localStorage.setItem('kchat_web_compact', compactDensity ? '1' : '0'); document.documentElement.dataset.density = compactDensity ? 'compact' : ''; render(); };
    const mToggleMotion = document.getElementById('m-toggle-motion');
    if (mToggleMotion) mToggleMotion.onclick = () => { reduceMotion = !reduceMotion; localStorage.setItem('kchat_web_reduce_motion', reduceMotion ? '1' : '0'); document.documentElement.dataset.reduceMotion = reduceMotion ? '1' : ''; render(); };
    const mClearCache = document.getElementById('m-clear-cache');
    if (mClearCache && btnClearCache) mClearCache.onclick = btnClearCache.onclick;
    else if (mClearCache) mClearCache.onclick = () => { msgCache.clear(); for (const k of Object.keys(convDrafts)) delete convDrafts[k]; showToast(tr('已清理本地缓存与草稿', 'Local cache cleared')); render(); };
    const btnPingRtt = document.getElementById('btn-ping-rtt');
    if (btnPingRtt) {
      btnPingRtt.onclick = async () => {
        const t0 = performance.now();
        await fetch('/healthz').catch(() => {});
        lastRttMs = Math.max(1, Math.round(performance.now() - t0));
        showToast(`RTT: ${lastRttMs} ms`);
        render();
      };
    }
    document.querySelectorAll('[data-set-dir]').forEach((el) => {
      el.onclick = () => {
        dirMode = el.dataset.setDir || 'auto';
        localStorage.setItem('kchat_web_dir', dirMode);
        document.documentElement.dir = dirMode === 'auto' ? (lang === 'fa' ? 'rtl' : 'ltr') : dirMode;
        render();
      };
    });
    const selMic = document.getElementById('sel-mic-device');
    if (selMic) {
      selMic.onchange = () => {
        selectedMicId = selMic.value || '';
        localStorage.setItem('kchat_web_mic_id', selectedMicId);
        showToast(tr('已保存麦克风设置', 'Microphone saved'));
      };
    }
    const btnRefMics = document.getElementById('btn-refresh-mics');
    if (btnRefMics) btnRefMics.onclick = () => refreshMicDevices();
    document.querySelectorAll('[data-settings-page]').forEach((el) => {
      el.onclick = () => {
        settingsPage = Number(el.dataset.settingsPage) || 0;
        render();
      };
    });
    document.querySelectorAll('[data-send-key]').forEach((el) => {
      el.onclick = () => {
        sendWithCtrlEnter = el.dataset.sendKey === 'ctrl';
        localStorage.setItem('kchat_web_ctrl_enter', sendWithCtrlEnter ? '1' : '0');
        render();
      };
    });
    const btnCopyWallet = document.getElementById('btn-copy-my-wallet');
    if (btnCopyWallet) {
      btnCopyWallet.onclick = () => {
        navigator.clipboard?.writeText(session.walletAddress || session.userId).then(() => showToast(tr('已复制地址', 'Copied'))).catch(() => {});
      };
    }
    const btnSaveNick = document.getElementById('btn-save-nick');
    if (btnSaveNick) {
      btnSaveNick.onclick = async () => {
        const nk = document.getElementById('set-nick-in')?.value.trim();
        if (!nk) return;
        try {
          await api('/kchat/v1/users/update', { method: 'POST', body: { nickname: nk } });
          session.nickname = nk;
          saveSession(session);
          showToast(tr('昵称已保存', 'Nickname saved'));
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }

    const btnAddFriend = document.getElementById('btn-open-add-friend');
    if (btnAddFriend) btnAddFriend.onclick = () => { modal = 'add_friend'; render(); };
    const btnCreateGroup = document.getElementById('btn-open-create-group');
    if (btnCreateGroup) btnCreateGroup.onclick = () => { modal = 'create_group'; render(); };
    const btnOpenPay = document.getElementById('btn-open-pay');
    if (btnOpenPay) btnOpenPay.onclick = () => { modal = 'pay'; if (!walletData) refreshWallet(); render(); };

    const modalClose = document.getElementById('modal-close');
    const modalCancel = document.getElementById('modal-cancel');
    const modalBg = document.getElementById('modal-bg');
    if (modalClose) modalClose.onclick = () => { modal = null; render(); };
    if (modalCancel) modalCancel.onclick = () => { modal = null; render(); };
    if (modalBg) modalBg.onclick = (e) => { if (e.target === modalBg) { modal = null; render(); } };
    const payGoWallet = document.getElementById('pay-go-wallet');
    if (payGoWallet) payGoWallet.onclick = () => { modal = null; navTab = 'wallet'; refreshWallet(); render(); };
    document.querySelectorAll('[data-pay-asset]').forEach((el) => {
      el.onclick = () => { payAsset = el.dataset.payAsset; render(); };
    });
    document.querySelectorAll('[data-rp-kind]').forEach((el) => {
      el.onclick = () => { payRpKind = el.dataset.rpKind; render(); };
    });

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

    const btnRailAvatar = document.getElementById('btn-rail-avatar');
    if (btnRailAvatar) btnRailAvatar.onclick = () => { profilePopoverOpen = !profilePopoverOpen; quickMenuOpen = false; render(); };
    const ppBg = document.getElementById('pp-bg');
    if (ppBg) ppBg.onclick = () => { profilePopoverOpen = false; render(); };
    const ppSettings = document.getElementById('pp-settings');
    if (ppSettings) ppSettings.onclick = () => { profilePopoverOpen = false; navTab = 'settings'; render(); };

    document.querySelectorAll('[data-pick-cg]').forEach((el) => {
      el.onclick = () => {
        const uid = el.dataset.pickCg;
        if (groupPickIds.has(uid)) groupPickIds.delete(uid);
        else groupPickIds.add(uid);
        const nameVal = document.getElementById('cg-name')?.value || '';
        render();
        const nameEl = document.getElementById('cg-name');
        if (nameEl && nameVal) nameEl.value = nameVal;
      };
    });

    const payAmtEl = document.getElementById('pay-amt');
    if (payAmtEl) {
      payAmtEl.oninput = () => {
        const avail = Number(payAmtEl.dataset.availMinor || 0);
        const dec = Number(payAmtEl.dataset.decimals || 6);
        const v = parseFloat(payAmtEl.value || '0');
        const over = v > 0 && Math.round(v * Math.pow(10, dec)) > avail;
        payAmtEl.classList.toggle('input-err', over);
        const warn = document.getElementById('pay-over-warn');
        if (warn) warn.style.display = over ? 'block' : 'none';
      };
    }

    const cgSubmit = document.getElementById('cg-submit');
    if (cgSubmit) {
      cgSubmit.onclick = async () => {
        const gname = document.getElementById('cg-name').value.trim();
        const rawEl = document.getElementById('cg-members');
        const mems = friends.length > 0
          ? Array.from(groupPickIds)
          : (rawEl ? rawEl.value.split(',').map((s) => s.trim()).filter(Boolean) : []);
        if (!gname) return;
        try {
          await api('/kchat/v1/groups/add', { method: 'POST', body: { group_name: gname, member_ids: mems } });
          modal = null;
          groupPickIds.clear();
          showToast(tr('群聊创建成功', 'Group created'));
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
        const asset = payAsset;
        const amt = parseFloat(document.getElementById('pay-amt').value || '0');
        const memo = document.getElementById('pay-memo').value.trim();
        const cntEl = document.getElementById('pay-count');
        const cnt = cntEl ? Math.max(1, Math.min(100, parseInt(cntEl.value || '1', 10) || 1)) : 1;
        if (!amt || amt <= 0) {
          showToast(tr('请输入有效金额', 'Enter a valid amount'));
          return;
        }
        const coinObj = COINS.find((c) => c.code === asset) || COINS[0];
        const minor = Math.round(amt * Math.pow(10, coinObj.decimals));
        const clientTxId = 'web-' + Date.now() + '-' + Math.random().toString(36).slice(2, 8);
        try {
          if (payMode === 'redpacket') {
            await api('/kchat/v1/pay/red-packets', {
              method: 'POST',
              body: {
                target_id: activeConv.target_id,
                channel_type: activeConv.channel_type,
                asset,
                kind: payRpKind === 'equal' ? 1 : 0,
                total_minor: minor,
                total_count: activeConv.channel_type === 2 ? cnt : 1,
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
          showToast(payMode === 'redpacket' ? tr('红包已发出！', 'Red packet sent!') : tr('转账已发起！', 'Transfer sent!'));
          await refreshMessages(true);
          render();
        } catch (e) {
          showToast(e.message);
        }
      };
    }
  }

  window.addEventListener('keydown', (ev) => {
    if (session && (ev.metaKey || ev.ctrlKey)) {
      const k = ev.key.toLowerCase();
      if (k === 'k') {
        ev.preventDefault();
        navTab = 'chats';
        render();
        document.getElementById('conv-search')?.focus();
        return;
      }
      if (k === 'f' && navTab === 'chats' && activeConv) {
        ev.preventDefault();
        chatSearchOpen = true;
        render();
        document.getElementById('chat-msg-search')?.focus();
        return;
      }
      if (ev.key === ',') {
        ev.preventDefault();
        navTab = 'settings';
        render();
        return;
      }
    }
    if (ev.key !== 'Escape') return;
    if (emojiOpen || quickMenuOpen || profilePopoverOpen || ctxMenu || modal || chatSearchOpen || inspectorOpen) {
      emojiOpen = false;
      quickMenuOpen = false;
      profilePopoverOpen = false;
      ctxMenu = null;
      modal = null;
      chatSearchOpen = false;
      chatSearchQuery = '';
      inspectorOpen = false;
      render();
    }
  });

  // Mobile left-edge swipe-back & bottom-sheet swipe-down gestures
  let _touchStartX = 0, _touchStartY = 0, _touchOnSheet = false;
  window.addEventListener('touchstart', (ev) => {
    const t = ev.touches?.[0];
    if (!t) return;
    _touchStartX = t.clientX;
    _touchStartY = t.clientY;
    _touchOnSheet = Boolean(ev.target?.closest?.('.m-sheet'));
  }, { passive: true });
  window.addEventListener('touchend', (ev) => {
    if (window.innerWidth > 768) return;
    const t = ev.changedTouches?.[0];
    if (!t) return;
    const dx = t.clientX - _touchStartX;
    const dy = t.clientY - _touchStartY;
    if (_touchOnSheet && dy > 64 && Math.abs(dx) < 60) {
      if (ctxMenu || modal) { ctxMenu = null; modal = null; render(); }
      return;
    }
    if (_touchStartX < 26 && dx > 68 && Math.abs(dy) < 52) {
      if (inspectorOpen) { inspectorOpen = false; render(); }
      else if (mobileInChat) { mobileInChat = false; mobPlusOpen = false; emojiOpen = false; render(); }
      else if (mobileInContactDetail) { mobileInContactDetail = false; render(); }
    }
  }, { passive: true });

  render();
  if (session) bootstrapAuthed();
})();
