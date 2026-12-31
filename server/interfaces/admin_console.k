// Browser presentation served by kchat-admin. No external assets or build step.
namespace admin_console;

fn page() -> const u8[:] {
    return """
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>KChat · 管理控制台</title>
<link rel="icon" href="/admin/kchat.png" type="image/png" sizes="128x128">
<link rel="apple-touch-icon" href="/admin/kchat.png">
<link rel="stylesheet" href="/admin/console.css">
<script defer src="/admin/console.js"></script>
</head>
<body>
<div id="boot" role="status" aria-label="正在恢复登录状态">
<div class="boot-mark" aria-hidden="true">
<svg viewBox="0 0 100 100" focusable="false">
<g transform="translate(6 6) scale(.88)">
<path class="boot-k boot-k-body" d="M33.8 14.6V46.7L47 35.8L52.2 41.3L38 54H57.4L85.8 86.4H57.3L34 61.2V72.5L17.6 86.8H14.2V34Z"/>
<path class="boot-k boot-k-mark" d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/>
<path class="boot-k boot-k-mark" d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/>
<path class="boot-k boot-k-mark" d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/>
</g>
</svg>
</div>
</div>
<div id="tooltip" role="tooltip" hidden></div>
<section id="login">
<form id="signIn" method="post" aria-label="管理控制台登录" novalidate>
<img src="/admin/kchat.png" width="84" height="84" alt="KChat">
<p class="tagline">连接人与智能</p>
<div class="inputBox"><svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M4 21a8 7 0 0 1 16 0"/></svg><input id="account" name="account" aria-label="账号" aria-describedby="accountHint" autocomplete="username" autocapitalize="none" spellcheck="false" enterkeyhint="next" required placeholder="请输入账号"></div>
<p class="hint" id="accountHint" aria-live="polite"></p>
<div class="inputBox"><svg viewBox="0 0 24 24"><rect x="4" y="10" width="16" height="11" rx="3"/><path d="M7 10V7a5 5 0 1 1 10 0v3M12 14v3"/></svg>
<input id="password" aria-label="密码" aria-describedby="passwordHint" enterkeyhint="go" name="password" type="password" autocomplete="current-password" required placeholder="请输入密码">
<button id="reveal" type="button" aria-label="显示密码" aria-pressed="false"><svg viewBox="0 0 24 24"><path d="M2 12Q12 -3 22 12Q12 27 2 12Z"/><circle cx="12" cy="12" r="3"/><path id="slash" d="M3 3L21 21"/></svg></button></div>
<p class="hint" id="passwordHint" aria-live="polite"></p>
<button class="primary" type="submit"><span>登录管理控制台</span><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M4 12h16m-7-7 7 7-7 7"/></svg></button>
<p id="loginError" role="alert"></p>
</form>
</section>
<div id="shell" hidden>
<header><strong><img src="/admin/kchat.png" width="30" height="30" alt="">KChat</strong><span class="subtitle">管理控制台</span>
<select id="scope" aria-label="当前应用" hidden></select>
<div class="spacer"></div><button id="theme"></button><span id="identity"></span><button id="logout"></button></header>
<aside><nav></nav><button id="fold"></button></aside>
<main><div class="row"><h1 id="heading"></h1><div class="spacer"></div><button class="primary" id="add"></button></div>
<section id="policy" hidden></section>
<div class="toolbar row">
<label class="search"><input id="query" type="search" aria-label="搜索"></label>
<div class="spacer"></div><button id="refresh"></button>
<div class="anchor"><button id="settings"></button><div id="columns" hidden></div></div>
</div>
<div id="content" aria-live="polite"></div><footer></footer>
</main>
</div>
<dialog aria-labelledby="dialogTitle"><div class="row"><h2 id="dialogTitle"></h2><div class="spacer"></div><button id="close"></button></div>
<form id="editor"><div id="fields"></div><p role="alert"></p><div class="row actions"><button type="button" id="cancel">取消</button><button class="primary" id="submit">确定</button></div></form>
</dialog>
<div role="status" id="toast" hidden></div>
</body></html>
""";
}

fn styles() -> const u8[:] {
    return """
:root {
  --surface-base:#f5f5f5; --surface:#fff; --raised:#eee; --fg:#0a0a0a; --subtle:#0a0a0a99;
  --brand:#1a1a1a; --fg-on-brand:#fff; --border:#00000018; --success:#176b3a; --danger:#b0140c;
  --control:8px; --panel:12px; --rail:200px; --gap:12px; --shadow:0 8px 32px #0002;
  font:14px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;
}
:root.dark {
  color-scheme:dark; --surface-base:#1b1b1b; --surface:#1f1f1f; --raised:#292929; --fg:#f9f9f9;
  --subtle:#b8b8b8; --brand:#f2f2f2; --fg-on-brand:#111; --border:#ffffff21;
  --success:#9de7b4; --danger:#febeac;
}
* {box-sizing:border-box}
[hidden] {display:none!important}
body {margin:0;background:var(--surface-base);color:var(--fg)}
button,input,select {font:inherit;color:inherit;background:var(--surface);border:1px solid var(--border);border-radius:var(--control);height:32px;padding:0 10px;min-width:0}
button,select {cursor:pointer}
button,.row,header,strong,.search,footer {display:flex;align-items:center;gap:8px}
button {justify-content:center;white-space:nowrap;font-weight:500}
button:hover,tr:hover {background:var(--surface-base)}
button:disabled {opacity:.45;cursor:default}
button.primary,#toast {background:var(--brand);color:var(--fg-on-brand)}
button.primary:hover {opacity:.86}
button.icon {width:32px;padding:0;flex:none}
svg {flex:none}
strong {font-size:19px;letter-spacing:-.65px}
.spacer {flex:1}
header {height:44px;padding:0 12px 0 18px}
.subtitle {border-left:1px solid var(--border);padding-left:14px;margin:0 18px 0 6px;color:var(--subtle)}
#scope {max-width:34vw;height:28px}
#identity {max-width:20vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
aside {position:fixed;top:44px;bottom:0;width:var(--rail);padding:0 12px 12px;display:flex;flex-direction:column}
nav {flex:1;overflow:auto;border-bottom:1px solid var(--border);margin-bottom:10px}
nav small {display:block;color:var(--subtle);padding:16px 10px 6px;font-size:12px}
aside button,header button {background:transparent;border:0}
aside button {width:100%;justify-content:flex-start;margin-bottom:4px;gap:10px;font-weight:400}
aside button:hover,header button:hover,aside [aria-current] {background:var(--raised)}
aside [aria-current] {font-weight:600}
.fold {--rail:56px}
.fold aside span,.fold nav small {display:none}
.fold aside button {padding:0;justify-content:center}
.fold nav {padding-top:12px}
main,dialog,#columns {background:var(--surface);border:1px solid var(--border);border-radius:var(--panel);color:inherit}
main {margin:0 var(--gap) var(--gap) var(--rail);height:calc(100dvh - 56px);padding:20px;overflow:auto}
h1,h2 {font-size:18px;font-weight:600;margin:0}
main h1 {display:flex;align-items:center;gap:8px}
main h1:before {content:"";width:4px;height:18px;background:var(--brand);border-radius:var(--control)}
.toolbar {margin:12px 0 16px}
.search {position:relative;min-width:0}
.search svg {position:absolute;left:10px;color:var(--subtle)}
#query {width:260px;padding-left:34px;max-width:100%}
.anchor {position:relative}
#columns {position:absolute;right:0;top:38px;z-index:2;padding:10px;box-shadow:var(--shadow);width:170px}
#columns label {display:flex;align-items:center;gap:8px}
input[type=checkbox] {accent-color:var(--brand);margin:0}
.grid {overflow:auto;border:1px solid var(--border);border-radius:var(--control)}
table {width:100%;border-collapse:collapse;text-align:left;white-space:nowrap}
th,td {padding:9px 14px;max-width:340px;overflow:hidden;text-overflow:ellipsis}
th {background:var(--surface-base);font-weight:600}
td {border-top:1px solid var(--border)}
th button,button.link {border:0;background:none;padding:0;height:auto;font-weight:inherit;border-radius:0}
.link:hover {text-decoration:underline}
.table-actions {width:1%;white-space:nowrap;text-align:right}
.icon-action {width:30px;height:30px;padding:0;border:1px solid transparent;background:transparent;border-radius:var(--control);color:var(--fg)}
.icon-action:hover {background:var(--raised);border-color:var(--border)}
.icon-action svg {width:16px;height:16px}
.icon-action.action-danger {color:var(--danger)}
#tooltip {position:fixed;z-index:100000;pointer-events:none;padding:5px 8px;border-radius:6px;background:#20242c;color:#fff;font-size:12px;line-height:1.2;white-space:nowrap;box-shadow:0 4px 14px #0003;opacity:0;transform:translate(-50%,4px);transition:opacity .14s ease,transform .14s ease}
#tooltip.visible {opacity:1;transform:translate(-50%,0)}
th svg {color:var(--subtle)}
.badge {font-size:12px;padding:3px 8px;border-radius:var(--control);color:var(--success);background:color-mix(in srgb,currentColor 9%,transparent)}
.danger,[role=alert] {color:var(--danger)}
footer {justify-content:flex-end;margin-top:14px;color:var(--subtle)}
.empty {display:grid;justify-items:center;gap:12px;padding:64px 0;color:var(--subtle)}
.empty.loading {min-height:168px;align-content:center}
.loading-mark {width:34px;height:34px;display:block;animation:loading-mark 1.25s ease-in-out infinite}
.loading-k {fill:var(--fg)}
@keyframes loading-mark {0%,100%{opacity:.42;transform:scale(.9) rotate(-4deg)}50%{opacity:1;transform:scale(1) rotate(0)}}
.action-danger {color:var(--danger)!important}
.dialog-warning {padding:10px 12px;border:1px solid color-mix(in srgb,var(--danger) 28%,transparent);background:color-mix(in srgb,var(--danger) 7%,transparent);border-radius:var(--control);color:var(--danger)}
.review-summary {padding:12px;background:var(--surface-base);border-radius:var(--control);line-height:1.8}

dialog {width:min(392px,94vw);padding:28px;box-shadow:var(--shadow)}
dialog > .row {margin-bottom:20px}
dialog h2 {font-size:18px}
dialog #close {width:32px;height:32px;padding:0;border:1px solid var(--border);background:var(--surface)}
dialog #fields {display:grid;gap:14px}
dialog #fields p {margin:0;line-height:1.7}
dialog .actions {margin-top:22px;padding-top:16px;border-top:1px solid var(--border);gap:8px}
dialog .actions button {min-width:76px}
form label {display:grid;gap:6px;margin-top:14px}
form input,#signIn button {width:100%;height:38px}
form [role=alert] {min-height:21px;margin:8px 0}
#boot {position:fixed;inset:0;display:grid;place-items:center;background:var(--surface-base);z-index:10}
.boot-mark {width:136px;height:136px;display:grid;place-items:center}
.boot-mark svg {width:100%;height:100%;overflow:visible}
.boot-k {fill:#111318;stroke:#111318;stroke-linejoin:round;stroke-linecap:round;stroke-dasharray:260;stroke-dashoffset:260;animation:boot-k-draw 1.25s cubic-bezier(.65,0,.25,1) forwards}
.dark .boot-k {fill:#fff;stroke:#fff}
.boot-k-mark {stroke-dasharray:80;stroke-dashoffset:80;animation-delay:.35s,1.6s}
@keyframes boot-k-draw {0% {fill-opacity:0;stroke-opacity:1}78% {fill-opacity:0;stroke-opacity:1}100% {fill-opacity:1;stroke-opacity:1;stroke-dashoffset:0}}
@media (prefers-reduced-motion:reduce) {.boot-k {animation:none;stroke-dashoffset:0;fill-opacity:1}}
#login {visibility:hidden;min-height:100vh;min-height:100dvh;display:grid;place-items:center;padding:36px 24px;
  background:#101116 url("/admin/auth-bg.png") center/100% 100% no-repeat;color:white;color-scheme:dark}
#signIn {width:min(100%,324px);text-align:center}
#signIn img {display:block;margin:auto;filter:drop-shadow(0 9px 18px #0006)}
.tagline {color:#b8bdd0;font-size:14px;line-height:24px;margin:16px 0 28px;letter-spacing:.08em}
#signIn .hint {min-height:24px;margin:0;padding:0 12px;text-align:left;color:#ffadb5;font-size:13px;line-height:23px}
#signIn .hint[data-caps] {color:#ffd38c}
#signIn input[aria-invalid=true] {border-color:#ff919e;outline-color:#ff919e30}
#signIn button:focus-visible {outline:2px solid #a6c4ff;outline-offset:3px}
#signIn .inputBox:focus-within {color:#c8dcff}
.inputBox {display:flex;align-items:center;position:relative;color:#a7adc0}
.inputBox svg {width:18px;height:18px;stroke:currentColor;stroke-width:1.65;fill:none;stroke-linecap:round}
.inputBox>svg {position:absolute;left:17px;pointer-events:none}
#signIn input {height:48px;padding:0 46px;border-radius:16px;background:#20212bc9;color:white;font-size:16px;border-color:#ffffff24}
#signIn input::placeholder {color:#a8aaba;font-size:14px}
#signIn input:focus {outline:3px solid #719aff26;border-color:#89acff}
#signIn #reveal {position:absolute;right:5px;width:42px;height:42px;border:0;background:none}
#reveal:hover {color:white}
#reveal[aria-pressed=true] #slash {display:none}
#signIn .primary {height:48px;border-radius:99px;color:white;font-size:15px;font-weight:600;gap:10px;
  background:radial-gradient(ellipse 46% 170% at 0 110%,#f49559,#8c3859 42%,transparent 94%),
    radial-gradient(ellipse 45% 170% at 100% 0,#548aff,#334779 52%,transparent 98%),#1a1c2b;
  border:1px solid #ffffff30;box-shadow:inset 0 1px 2px #ffffff20,0 7px 24px #0004;transition:filter .2s}
#signIn .primary:hover {filter:brightness(1.25);opacity:1}
#signIn .primary:disabled {cursor:progress;opacity:.8}
#signIn [role=alert] {margin:8px 0 0;color:#ffadb5;font-size:14px;line-height:22px;min-height:22px}
#signIn .primary:disabled svg {display:none}
@media(max-aspect-ratio:1/1) {
  #login {background-size:128% 100%}
}
dialog::backdrop {background:#0005}
dialog.drawer {margin:0 0 0 auto;height:100dvh;max-height:none;width:min(460px,100vw);border-radius:0;padding:20px}
.actions {justify-content:flex-end}
dl {display:grid;grid-template-columns:100px 1fr;gap:16px;margin-top:28px}
dt {color:var(--subtle)}
dd {margin:0;overflow-wrap:anywhere}
#fields {overflow-wrap:anywhere}
#toast {position:fixed;bottom:28px;left:50%;transform:translateX(-50%);padding:9px 16px;border-radius:var(--control)}
#policy {padding:12px;background:var(--surface-base);border-radius:var(--panel);margin:16px 0}
#policy h2 {font-size:16px}
#policy form {background:var(--surface);border:1px solid var(--border);border-radius:var(--panel);margin-top:10px;padding:0 16px}
#policy label {display:flex;justify-content:space-between;align-items:center;gap:16px;padding:13px 0;margin:0;cursor:pointer}
#policy label+label {border-top:1px solid var(--border)}
#policy small {display:block;color:var(--subtle);font-size:13px;margin-top:3px}
#policy input {appearance:none;width:36px;flex:none;height:21px;padding:2px;background:var(--subtle);border-radius:24px;cursor:pointer;border:0}
#policy input:before {content:"";display:block;width:17px;height:17px;border-radius:50%;background:var(--surface)}
#policy input:checked {background:var(--brand)}
#policy input:checked:before {transform:translateX(15px)}
#policy input:disabled {opacity:.35;cursor:default}
#policy h3 {font-size:16px;margin:0}
@media(max-width:700px){
  .subtitle,#identity {display:none}
  header {padding:0 8px;gap:4px}
  strong {font-size:16px;gap:4px}
  main {padding:12px;margin-right:6px}
  aside {background:var(--surface-base);z-index:3}
  body:not(.fold) main {margin-left:56px}
  footer {flex-wrap:wrap;font-size:12px}
  .toolbar {gap:4px}
}
""";
}

// Keep access tokens in memory. Only the color preference survives a reload.
fn script() -> const u8[:] {
    return """
'use strict';
const $ = selector => document.querySelector(selector);
const paths = {
  apps:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  users:'M16 21v-2a5 5 0 0 0-5-5H7a5 5 0 0 0-5 5v2M9 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8M16 4q6 3 0 6M18 14q4 1 4 7',
  groups:'M3 17V9a5 5 0 0 1 5-5h8a5 5 0 0 1 5 5v5a5 5 0 0 1-5 5H9l-6 3zM8 11h.2M12 11h.2M16 11h.2',
  sensitivewords:'M12 2l9 4v5q0 7-9 11-9-4-9-11V6zM8 12l3 3 5-6',
  reviews:'M9 5H5v16h14V5h-4M9 3h6v4H9zM8 14l3 3 5-6',
  accounts:'M4 4h16v16H4zM8 17q4-6 8 0M12 7a2.5 2.5 0 1 0 .01 0',
  search:'M10 3a7 7 0 1 0 .01 0M15 15l6 6', add:'M5 12h14M12 5v14',
  refresh:'M21 5v6h-6M20 10a8 8 0 1 0-1 7',
  columns:'M3 4h18v16H3zM9 4v16M15 4v16',
  fold:'M3 4h18v16H3zM9 4v16M16 9l-3 3 3 3', expand:'M3 4h18v16H3zM9 4v16M14 9l3 3-3 3',
  moon:'M21 14A9 9 0 0 1 10 3a9 9 0 1 0 11 11Z',
  sun:'M12 7a5 5 0 1 0 .01 0M12 1v2M12 21v2M1 12h2M21 12h2M4 4l2 2M18 18l2 2M4 20l2-2M18 6l2-2',
  logout:'M11 3H4v18h7M9 12h13M17 7l5 5-5 5', close:'M6 6l12 12M18 6L6 18',
  prev:'M15 6l-6 6 6 6', next:'M9 6l6 6-6 6', sort:'M8 4v16M4 8l4-4 4 4M16 20V4M12 16l4 4 4-4',
  view:'M2 12Q12 -3 22 12Q12 27 2 12ZM12 9a3 3 0 1 0 .01 0', ban:'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM6 18 18 6', unban:'M5 12a7 7 0 1 0 2-5M5 4v5h5', trash:'M4 7h16M10 11v6M14 11v6M6 7l1 14h10l1-14M9 7V4h6v3', power:'M12 3v9M6.5 6.5a8 8 0 1 0 11 0', check:'M5 12l4 4L19 6'
};
function icon(name) {
  return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round" stroke-linecap="round" aria-hidden="true"><path d="'+paths[name]+'"/></svg>';
}
function tool(id,name,label,action) {
  const button = $('#'+id);
  button.className='icon';
  button.innerHTML=icon(name);
  button.title=label;
  button.dataset.tooltip=label;
  button.setAttribute('aria-label',label);
  button.onclick=action;
}
const pages = {
  apps:['应用管理','app_name app_key cur_user_count max_user_count created_time','创建应用'],
  users:['用户管理','nickname user_id account status created_time'],
  groups:['群组管理','group_name group_id member_count created_time'],
  sensitivewords:['敏感词','word word_type','添加敏感词'],
  reviews:['注册审核','subject source reviewState createdTime reviewedBy reviewedTime'],
  accounts:['管理账号','account role_type state parent_account created_time','新增管理账号']
};
const titles = {
  subject:'申请标识',source:'来源',reviewState:'审核状态',createdTime:'申请时间',reviewedBy:'审核人',reviewedTime:'审核时间',
  app_name:'应用名称',app_key:'App Key',cur_user_count:'用户数',max_user_count:'用户上限',
  created_time:'创建时间',nickname:'昵称',user_id:'用户 ID',account:'账号',status:'状态',
  group_name:'群名称',group_id:'群 ID',member_count:'成员数',word:'敏感词',word_type:'类型编号',
  role_type:'角色',state:'状态',parent_account:'创建人',phone:'手机',email:'邮箱',updated_time:'更新时间'
};
const scope=$('#scope'), query=$('#query'), content=$('#content'), modal=$('dialog');
let morePath='', loadingMore=false;
let session, page='apps', rows=[], visible=[], order='', direction=0, number=1, generation=0, timer;
const fields=()=>pages[page][1].split(' ');
const scoped=()=>!['apps','accounts'].includes(page);
const escapeText=value=>String(value).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
function notify(message) {
  clearTimeout(timer);
  $('#toast').textContent=message;
  $('#toast').hidden=false;
  timer=setTimeout(()=>$('#toast').hidden=true,2600);
}
function logout() {
  generation++;
  fetch('/admin/api/logout',{method:'POST',credentials:'same-origin',cache:'no-store'}).catch(()=>{});
  session=null;
  modal.close();
  rows=[];
  scope.replaceChildren();
  content.replaceChildren();
  $('#fields').replaceChildren();
  $('#policy').replaceChildren();
  $('#identity').textContent='';
  $('#shell').hidden=true;
  $('#login').hidden=false;
  $('#login').style.visibility='visible';
  $('#boot').hidden=true;
  $('#signIn').reset();
  resetLoginHints();
  $('#signIn input').focus();
}
async function request(path,body,signal) {
  const current=session;
  const headers={'Content-Type':'application/json'};
  let response, result;
  try {
    response=await fetch('/admin/api/'+path,{headers,signal,method:body?'POST':'GET',body:JSON.stringify(body),cache:'no-store',credentials:'same-origin'});
    if(response.status!==429 && response.status<500) result=await response.json();
  } catch {
    if(signal?.aborted) throw Error('登录超时，请重试');
    throw Error('无法连接管理服务，请稍后重试');
  }
  if(current!==session) throw Error('登录状态已变更');
  if(response.status>=500) throw Error('管理服务暂不可用，请稍后重试');
  if(response.status===429) throw Error('尝试次数过多，请稍后再试');
  if(path==='login' && (response.status===401 || response.status===403 || result.code===17002 || result.code===17004)) throw Error('无法登录，请检查账号和密码');
  if(response.status===401) {
    if(current && current===session) { logout(); notify('登录已失效，请重新登录'); }
    else if(path!=='session') notify('登录已失效，请重新登录');
  }
  if(!response.ok || result.code!==0) {
    if(result.code===17002) throw Error('账号或密码错误');
    if(result.code===17004) throw Error('账号已停用');
    if(response.status===403) throw Error('没有操作权限');
    if(response.status===409&&path.includes('decisions')) throw Error('申请已处理，请刷新列表');
    if(response.status===409) throw Error('创建失败，请检查账号是否已存在');
    throw Error('请求失败（'+(result.code||response.status)+'）');
  }
  return result.data;
}
function showPassword(visible) {
  $('#password').type=visible?'text':'password';
  $('#reveal').setAttribute('aria-pressed',String(visible));
  $('#reveal').setAttribute('aria-label',visible?'隐藏密码':'显示密码');
}
$('#reveal').onclick=()=>showPassword($('#password').type==='password');
const loginForm=$('#signIn'), loginError=$('#loginError'), submitLogin=$('#signIn .primary');
const accountInput=$('#account'), passwordInput=$('#password');
const loginFields=[accountInput,passwordInput];
function loginHint(input,message,caps=false) {
  const hint=$('#'+input.id+'Hint');
  hint.toggleAttribute('data-caps',caps);
  if(hint.textContent!==message) hint.textContent=message;
  if(message && !caps) input.setAttribute('aria-invalid','true');
  else input.removeAttribute('aria-invalid');
}
function validateLogin(input) {
  const missing=input===accountInput ? !input.value.trim() : !input.value;
  loginHint(input,missing ? input.placeholder : '');
  return !missing;
}
function resetLoginHints() {
  loginError.textContent='';
  for(const input of loginFields) {loginHint(input,'');delete input.dataset.edited;}
  showPassword(false);
}
for(const input of loginFields) {
  input.oninput=()=>{
    loginError.textContent='';
    input.dataset.edited='true';
    if(input.hasAttribute('aria-invalid')) validateLogin(input);
  };
  input.onblur=()=>{
    if(input.dataset.edited || input.hasAttribute('aria-invalid')) validateLogin(input);
    else loginHint(input,'');
  };
}
accountInput.onkeydown=event=>{
  if(event.key==='Enter' && !event.isComposing && !passwordInput.value) {
    event.preventDefault();
    if(validateLogin(accountInput)) passwordInput.focus();
  }
};
passwordInput.onkeyup=passwordInput.onkeydown=event=>{
  if(passwordInput.hasAttribute('aria-invalid') || !event.getModifierState) return;
  const caps=event.getModifierState('CapsLock');
  loginHint(passwordInput,caps?'大写锁定已开启':'',caps);
};
loginForm.onsubmit=async event=>{
  event.preventDefault();
  if(submitLogin.disabled) return;
  resetLoginHints();
  const invalid=loginFields.filter(input=>!validateLogin(input));
  if(invalid.length) {invalid[0].focus();return;}
  accountInput.value=accountInput.value.trim();
  const controller=new AbortController();
  const timeout=setTimeout(()=>controller.abort(),15000);
  submitLogin.disabled=true;
  submitLogin.querySelector('span').textContent='正在登录…';
  loginForm.setAttribute('aria-busy','true');
  for(const input of loginFields) input.readOnly=true;
  $('#reveal').disabled=true;
  try {
    session=await request('login',Object.fromEntries(new FormData(loginForm)),controller.signal);
    loginForm.reset();
    $('#identity').textContent=session.account;
    $('#login').hidden=true;
    $('#boot').hidden=true;
    $('nav [data-key=reviews]').hidden=session.role_type!==0;
    $('#shell').hidden=false;
    navigate('users');
  } catch(error) {loginError.textContent=error.message;}
  finally {
    clearTimeout(timeout);
    loginForm.removeAttribute('aria-busy');
    for(const input of loginFields) input.readOnly=false;
    $('#reveal').disabled=false;
    submitLogin.disabled=false;
    submitLogin.querySelector('span').textContent='登录管理控制台';
  }
};
async function restoreSession() {
  try {
    session=await request('session');
    $('#identity').textContent=session.account;
    $('#login').hidden=true;
    $('#boot').hidden=true;
    $('nav [data-key=reviews]').hidden=session.role_type!==0;
    $('#shell').hidden=false;
    navigate('users');
  } catch {
    // A stale restore request must not clear a newer interactive login.
    if (!session) { session=null; $('#boot').hidden=true; $('#login').style.visibility='visible'; }
  }
}
function navigate(key) {
  page=key;
  scope.hidden=!scoped() || !scope.options.length;
  if(innerWidth<=700) fold(true);
  document.querySelectorAll('nav button').forEach(b=>{
    if(b.dataset.key===key) b.setAttribute('aria-current','page');
    else b.removeAttribute('aria-current');
  });
  const [title,,add]=pages[key];
  $('#heading').textContent=title;
  query.placeholder='搜索'+fields().slice(0,2).map(k=>titles[k]).join('、');
  query.value='';
  visible=fields();
  order=''; direction=0; number=1;
  $('#columns').hidden=true;
  $('#columns').innerHTML=fields().map((k,i)=>'<label><input type="checkbox" checked value="'+k+'" '+(i?'':'disabled')+'>'+titles[k]+'</label>').join('');
  $('#add').innerHTML=icon('add')+(add||'');
  $('#add').hidden=!add || (key==='accounts' && session.role_type!==0);
  load();
}
function nextPath(url, data) {
  if(!data.has_more) return '';
  if(!data.offset) throw Error('无效的分页标记，请刷新');
  return url+(url.includes('?')?'&':'?')+'offset='+encodeURIComponent(data.offset);
}
async function loadMore() {
  if(loadingMore || !morePath) return;
  const version=generation, path=morePath;
  loadingMore=true;
  $('#more').disabled=true;
  try {
    const result=await request(path);
    if(version!==generation) return;
    const next=nextPath(path.split(/[?&]offset=/)[0],result);
    if(next===path) throw Error('分页标记未更新，请刷新');
    rows.push(...result.items);
    morePath=next;
    if(page==='apps') {
      for(const a of result.items) scope.add(new Option(a.app_name+' · '+a.app_key,a.app_key));
    }
  } catch(error) {
    if(version===generation) notify(error.message);
  } finally {
    if(version===generation) {loadingMore=false; render();}
  }
}
async function load() {
  const version=++generation;
  morePath=''; loadingMore=false;
  rows=[];
  $('#policy').hidden=true;
  $('#policy').replaceChildren();
  $('#refresh').disabled=true;
  $('#add').disabled=true;
  $('footer').replaceChildren();
  content.innerHTML='<div class="empty loading"><svg class="loading-mark" viewBox="0 0 100 100" aria-hidden="true"><g transform="translate(6 6) scale(.88)"><path class="loading-k" d="M33.8 14.6V46.7L47 35.8L52.2 41.3L38 54H57.4L85.8 86.4H57.3L34 61.2V72.5L17.6 86.8H14.2V34Z"/><path class="loading-k" d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/><path class="loading-k" d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/><path class="loading-k" d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/></g></svg><span>加载中…</span></div>';
  try {
    if(page==='apps' || (scoped()&&!scope.value)) {
      const result=await request('apps/list');
      const apps=result.items;
      if(page==='apps') morePath=nextPath('apps/list',result);
      if(version!==generation) return;
      const selected=scope.value || 'kchat';
      scope.replaceChildren(...apps.map(a=>new Option(a.app_name+' · '+a.app_key,a.app_key,false,a.app_key===selected)));
      scope.hidden=!scoped() || !apps.length;
      rows=apps;
    }
    if(page!=='apps') {
      if(scoped()&&!scope.value) {
        content.innerHTML='<div class="empty">暂无可用数据</div>';
        return;
      }
      if(page==='reviews') {
        const params='?appKey='+encodeURIComponent(scope.value);
        const [settings,list]=await Promise.all([
          request('apps/admission-policies'+params),
          request('apps/registration-requests'+params)
        ]);
        if(version!==generation) return;
        showPolicy(settings,params);
        rows=list.items;
        morePath=nextPath('apps/registration-requests'+params,list);
      } else {
      const url=scoped()?'apps/'+page+'/list?app_key='+encodeURIComponent(scope.value):'accounts/list';
      const data=await request(url);
      if(version!==generation) return;
      rows=data.items;
      morePath=nextPath(url,data);
      }
    }
    $('#add').disabled=false;
    render();
  } catch(error) {
    if(version===generation) content.innerHTML='<div class="empty">'+escapeText(error.message)+'<button id="retry">重试</button></div>';
    if($('#retry')) $('#retry').onclick=load;
  } finally {if(version===generation) $('#refresh').disabled=false;}
}

function showPolicy(settings,params) {
  const box=$('#policy');
  box.hidden=false;
  box.innerHTML='<div class="row"><h2>访问策略</h2><div class="spacer"></div><button class="primary" id="savePolicy" disabled>保存设置</button></div>'+
    '<form><label><span>开放登录<small>关闭后暂停新登录，已登录会话不受影响。</small></span><input type="checkbox" role="switch" id="allowLogin"></label>'+
    '<label><span>开放注册<small>关闭后仅已有用户可以登录。</small></span><input type="checkbox" role="switch" id="allowSignup"></label>'+
    '<label><span>注册需管理员审核<small>通过后，申请人需重新登录完成注册。已有申请仍需处理。</small></span><input type="checkbox" role="switch" id="approval"></label></form>';
  const login=$('#allowLogin'),signup=$('#allowSignup'),approval=$('#approval'),save=$('#savePolicy');
  login.checked=settings.loginEnabled===1;
  signup.checked=settings.registrationMode!==0;
  approval.checked=settings.registrationMode===2;
  const mode=()=>signup.checked?(approval.checked?2:1):0;
  function update() {
    approval.disabled=!signup.checked;
    save.disabled=Number(login.checked)===settings.loginEnabled&&mode()===settings.registrationMode;
  }
  box.onchange=update;
  update();
  save.onclick=()=>{
    const next={loginEnabled:Number(login.checked),registrationMode:mode()};
    const summary=(next.loginEnabled?'允许登录':'暂停所有新登录')+'，'+['关闭注册','直接注册','注册需审核'][next.registrationMode];
    dialog('确认访问策略','<p>'+escapeText(scope.selectedOptions[0].textContent)+'</p><p>'+summary+'</p>','保存',()=>request('apps/admission-policies'+params,next));
  };
}
function value(row,key) {
  const v=row[key];
  if(key==='source') return v==='wallet'?'钱包':'API';
  if(key==='reviewState') return '<span class="badge '+(v===3?'danger':'')+'">'+['','待审核','已通过','已拒绝'][v]+'</span>';
  if(key.endsWith('_time')||key.endsWith('Time')) return v?new Date(v).toLocaleString('zh-CN',{hour12:false}):'—';
  if(key==='role_type') return v===0?'超级管理员':'管理员';
  if(key==='status'||key==='state') return '<span class="badge '+(v?'danger':'')+'">'+(v?(key==='state'?'已停用':'已封禁'):'正常')+'</span>';
  return escapeText(v==null||v===''?'—':v);
}
function action(row) {
  if(page==='reviews'&&row.reviewState===1) return '审核';
  if(page==='users') return row.status?'解除封禁':'封禁';
  if(page==='groups') return '查看';
  if(page==='sensitivewords') return '删除';
  if(page==='accounts'&&session.role_type===0&&row.account!=='admin'&&row.account!==session.account)
    return row.state?'启用':'停用';
  if(page==='apps') return '查看用户';
  return '';
}
function action_icon(name) {
  return name==='封禁'?icon('ban'):name==='解除封禁'?icon('unban'):name==='删除'?icon('trash'):name==='停用'?icon('power'):name==='启用'?icon('check'):icon('view');
}
function render() {
  const term=query.value.trim().toLowerCase();
  const data=rows.filter(r=>fields().slice(0,2).some(k=>String(r[k]).toLowerCase().includes(term)));
  if(direction) data.sort((a,b)=>direction*String(a[order]).localeCompare(String(b[order]),'zh',{numeric:true}));
  const last=Math.max(1,Math.ceil(data.length/10));
  number=Math.min(number,last);
  const slice=data.slice(10*(number-1),10*number);
  const controls=slice.some(action);
  const head=visible.map(k=>{
    const dir=k===order?direction:0;
    return '<th aria-sort="'+(dir===1?'ascending':dir?'descending':'none')+'"><button data-sort="'+k+'">'+titles[k]+(dir?(dir===1?' ↑':' ↓'):icon('sort'))+'</button></th>';
  }).join('');
  const body=slice.map((r,i)=>{
    const cells=visible.map((k,j)=>'<td>'+(j?value(r,k):'<button class="link" data-view="'+i+'">'+value(r,k)+'</button>')+'</td>').join('');
    const op=action(r);
    const danger=op==='删除'||op==='封禁'||op==='停用';
    return '<tr>'+cells+(controls?'<td class="table-actions">'+(op?'<button class="icon-action '+(danger?'action-danger':'')+'" aria-label="'+op+'" title="'+op+'" data-tooltip="'+op+'" data-op="'+i+'">'+action_icon(op)+'</button>':'—')+'</td>':'')+'</tr>';
  }).join('');
  content.innerHTML='<div class="grid"><table><thead><tr>'+head+(controls?'<th>操作</th>':'')+'</tr></thead><tbody>'+body+'</tbody></table>'+
    (data.length?'':'<div class="empty">'+icon(page)+(term?'未找到匹配记录':'暂无数据')+'</div>')+'</div>';
  content.onclick=e=>{
    const b=e.target.closest('button');
    if(!b) return;
    const {sort,view,op}=b.dataset;
    if(sort) {
      direction=sort!==order||!direction?1:direction===1?-1:0;
      order=sort; number=1; render();
    } else if(view!==undefined) details(slice[view]);
    else if(op!==undefined) operate(slice[op]);
  };
  $('footer').innerHTML=(morePath?'<button id="more">加载更多</button> 已加载 '+rows.length+' 条 · ':'')+(term?'匹配 ':'共 ')+data.length+' 条<button id="prev"></button>'+number+' / '+last+'<button id="next"></button>';
  if(morePath) {$('#more').disabled=loadingMore;$('#more').onclick=loadMore;}
  tool('prev','prev','上一页',()=>{number--;render();});
  tool('next','next','下一页',()=>{number++;render();});
  $('#prev').disabled=number===1;
  $('#next').disabled=number===last;
}
function dialog(title,html,submit,save) {
  $('#dialogTitle').textContent=title;
  $('#fields').innerHTML=html;
  $('.actions').hidden=!save;
  $('#submit').textContent=submit||'';
  $('#editor [role=alert]').textContent='';
  modal.className=save?'':'drawer';
  modal.showModal();
  $('#fields input')?.focus();
  $('#editor').onsubmit=async e=>{
    e.preventDefault();
    if(!save||$('#submit').disabled) return;
    $('#submit').disabled=$('#cancel').disabled=$('#close').disabled=true;
    try {
      const form=Object.fromEntries(new FormData(e.target));
      for(const key in form) {
        if(key!=='password') form[key]=form[key].trim();
        if(!form[key]) throw Error('请填写完整信息');
      }
      await save(form);
      modal.close();
      query.value='';number=1;
      notify('操作成功');
      await load();
    } catch(error) {$('#editor [role=alert]').textContent=error.message;}
    finally {$('#submit').disabled=$('#cancel').disabled=$('#close').disabled=false;}
  };
}
function details(row) {
  const keys=fields().concat(['phone','email','updated_time'].filter(k=>k in row));
  dialog(pages[page][0]+' · 详情','<dl>'+keys.map(k=>'<dt>'+titles[k]+'</dt><dd>'+value(row,k)+'</dd>').join('')+'</dl>');
}
function operate(row) {
  if(page==='apps') {scope.value=row.app_key;navigate('users');return;}
  if(action(row)==='查看') { details(row); return; }
  if(page==='reviews') {
    const path='apps/registration-requests/decisions?appKey='+encodeURIComponent(scope.value);
    dialog('审核注册申请','<div class="review-summary"><strong>'+escapeText(row.subject)+'</strong><br>'+value(row,'source')+' · '+value(row,'createdTime')+'</div><p>审核通过后，申请人可以使用原登录方式进入 KChat。</p>'+
      '<label>审核结果<select required name="decision"><option value="">请选择</option><option value="2">通过</option><option value="3">拒绝</option></select></label>',
      '确认审核',form=>request(path,{requestId:row.id,decision:Number(form.decision)}));
    return;
  }
  const name=action(row), app_key=scope.value;
  const target=page==='users'?row.user_id:row[fields()[0]];
  const warning=(name==='删除'||name==='封禁'||name==='停用')?'<div class="dialog-warning">此操作会立即影响线上账号或内容，请确认目标后继续。</div>':'';
  dialog(name,warning+'<p>确定要'+name+'「'+escapeText(target)+'」吗？</p>',name,async()=>{
    if(/[\r\n]/.test(target)) throw Error('目标标识包含换行，已取消操作');
    if(page==='users') await request('apps/users/'+(row.status?'unban':'ban'),{app_key,items:[{user_id:target}]});
    if(page==='accounts') await request('accounts/disable',{accounts:[target],is_disable:row.state?0:1});
    if(page==='sensitivewords') await request('apps/sensitivewords/delete',{app_key,words:[target]});
  });
}
$('#add').onclick=()=>{
  const title=pages[page][2];
  if(page==='apps') dialog(title,'<label>应用名称<input required name="app_name" maxlength="64"></label>','创建',form=>request('apps/create',form));
  if(page==='accounts') dialog(title,'<label>账号<input required name="account" aria-label="管理账号" autocomplete="off" maxlength="64" pattern="[A-Za-z0-9_.-]+"></label><label>初始密码<input type="password" required minlength="8" name="password" autocomplete="new-password"></label><label>确认密码<input type="password" required minlength="8" name="password_confirm" autocomplete="new-password"></label><small>账号仅支持字母、数字、下划线、短横线和点。</small>','新增',form=>{if(!/^[A-Za-z0-9_.-]+$/.test(form.account)) throw Error('账号格式不正确');if(form.password.length<8) throw Error('密码至少需要 8 位');if(form.password!==form.password_confirm) throw Error('两次密码输入不一致');delete form.password_confirm;return request('accounts/add',{...form,role_type:1})});
  if(page==='sensitivewords') dialog(title,'<label>敏感词<input required name="word" maxlength="128"></label>','添加',form=>request('apps/sensitivewords/add',{...form,app_key:scope.value,word_type:1}));
};
function fold(collapsed) {
  document.body.classList.toggle('fold',collapsed);
  tool('fold',collapsed?'expand':'fold',collapsed?'展开菜单':'收起菜单',()=>fold(!collapsed));
  $('#fold').className='';
  $('#fold').innerHTML+='<span>收起菜单</span>';
}
function theme(dark) {
  document.documentElement.classList.toggle('dark',dark);
  tool('theme',dark?'sun':'moon',dark?'浅色模式':'深色模式',()=>{
    try { localStorage.setItem('kchat.theme',dark?'light':'dark'); } catch {}
    theme(!dark);
  });
}
for(const key of Object.keys(pages)) {
  const section={apps:'应用',users:'通讯录',sensitivewords:'内容安全',reviews:'系统'}[key];
  if(section) $('nav').insertAdjacentHTML('beforeend','<small>'+section+'</small>');
  const b=document.createElement('button');
  b.title=pages[key][0];b.dataset.key=key;
  b.innerHTML=icon(key)+'<span>'+b.title+'</span>';
  b.setAttribute('aria-label',b.title);
  b.onclick=()=>navigate(key);
  $('nav').append(b);
}
const narrow=matchMedia('(max-width:1279px)');
scope.hidden=true;
fold(narrow.matches);
narrow.onchange=e=>fold(e.matches);
let darkMode=false;
try { darkMode=localStorage.getItem('kchat.theme')==='dark'; } catch {}
theme(darkMode);
restoreSession();
tool('logout','logout','退出登录',logout);
tool('refresh','refresh','刷新',load);
tool('settings','columns','列设置',()=>$('#columns').hidden=!$('#columns').hidden);
tool('close','close','关闭',()=>modal.close());
$('#cancel').onclick=()=>modal.close();
modal.oncancel=e=>{if($('#close').disabled)e.preventDefault();};
modal.onclose=()=>$('#fields').replaceChildren();
$('.search').insertAdjacentHTML('afterbegin',icon('search'));
query.oninput=()=>{number=1;if($('.grid'))render();};
scope.onchange=()=>{if(scoped())navigate(page);else navigate('users');};
$('#columns').onchange=()=>{
  visible=Array.from(document.querySelectorAll('#columns input:checked'),i=>i.value);
  if($('.grid'))render();
};
document.addEventListener('click',e=>{if(!e.target.closest('.anchor'))$('#columns').hidden=true;});
document.addEventListener('keydown',e=>{if(e.key==='Escape')$('#columns').hidden=true;});
const tooltip=$('#tooltip');
function showTooltip(target) {
  const label=target?.dataset?.tooltip;
  if(!label) return;
  tooltip.textContent=label;
  tooltip.hidden=false;
  const rect=target.getBoundingClientRect();
  const top=rect.top>42?rect.top-8:rect.bottom+8;
  tooltip.style.left=Math.max(8,Math.min(innerWidth-8,rect.left+rect.width/2))+'px';
  tooltip.style.top=top+'px';
  tooltip.style.transform=rect.top>42?'translate(-50%,-100%)':'translate(-50%,0)';
  requestAnimationFrame(()=>tooltip.classList.add('visible'));
}
function hideTooltip(){tooltip.classList.remove('visible');setTimeout(()=>{if(!tooltip.classList.contains('visible'))tooltip.hidden=true},140)}
document.addEventListener('pointerover',e=>{const target=e.target.closest('[data-tooltip]');if(target)showTooltip(target)});
document.addEventListener('pointerout',e=>{if(e.target.closest('[data-tooltip]'))hideTooltip()});
document.addEventListener('focusin',e=>{const target=e.target.closest('[data-tooltip]');if(target)showTooltip(target)});
document.addEventListener('focusout',e=>{if(e.target.closest('[data-tooltip]'))hideTooltip()});
""";
}
