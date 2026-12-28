namespace wallet_console;

import std;
import json;

// Values inside the nonce-protected script must not terminate its HTML raw text.
fn js_string(out: u8[>..]&, value: const u8[:]) {
    var encoded: u8[>..] = [];
    json::format_string(encoded, value);
    for c in encoded {
        if c == '<' { out.append("\\u003c"); }
        else { out.push(c); }
    }
}

fn render(cid: const u8[:], app: const u8[:], message: const u8[:], valid: bool, zh: bool,
          nonce: const u8[:], out: u8[>..]&, device: const u8[:], platform: const u8[:]) {
    out.clear();
    format(out, "<!doctype html><html lang=\"", if zh { "zh-CN" } else { "en" },
           "\"><head><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>KChat Wallet</title><style nonce=\"", nonce, "\">");
    out.append("""
*{box-sizing:border-box}
body{margin:0;padding:36px 22px;min-height:100vh;min-height:100dvh;display:grid;place-items:center;background:#101116 url(/kchat/v1/auth/wallet/auth-bg.png) center/100% 100% no-repeat;color:#fff;color-scheme:dark;font:15px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{width:min(100%,352px);min-width:0;text-align:center}
img{display:block;margin:auto;filter:drop-shadow(0 9px 18px #0006)}
h1{margin:18px 0 8px;font-size:23px;line-height:1.4;letter-spacing:-.025em}
p,summary{color:#b8bdd0;font-size:14px;margin:0 0 26px;text-wrap:balance}
button,input,a{display:block;width:100%;margin-top:12px;padding:11px 16px;min-height:48px;border:1px solid #ffffff26;border-radius:16px;background:#20212bd9;color:inherit;font:inherit;overflow-wrap:anywhere}
button,a,summary{cursor:pointer;text-align:center;font-weight:550;text-decoration:none}
button,a{border-radius:99px}
button.primary,a.primary{background:radial-gradient(ellipse 46% 170% at 0 110%,#f49559,#8c3859 42%,transparent 94%),radial-gradient(ellipse 45% 170% at 100% 0,#548aff,#334779 52%,transparent 98%),#1a1c2b;border-color:#ffffff30;box-shadow:inset 0 1px 2px #ffffff20,0 7px 24px #0004}
button:hover,a:hover{filter:brightness(1.28)}
button:disabled{opacity:.62;cursor:progress}
label{display:block;text-align:left;margin:15px 0 8px;font-size:14px;color:#d3d8e6}
input{margin:6px 0 18px;font-size:16px;font-weight:400}
input[type=file]{font-size:13px;padding:10px}
input::file-selector-button{background:#343746;border:none;border-radius:10px;padding:6px 10px;color:white;margin-right:12px}
:focus-visible{outline:2px solid #89acff;outline-offset:3px}
input[aria-invalid=true]{border-color:#ff919e}
code,pre{white-space:pre-wrap;overflow-wrap:anywhere;display:block;text-align:left;padding:12px 14px;border-radius:14px;background:#20212bd9;color:#d2d9ed;font-size:13px;line-height:1.65;margin:10px 0 18px}
code{padding:12px 10px;text-align:center;font-size:clamp(10px,3.13vw,12px);font-variant-ligatures:none}
details{margin-top:18px;border-top:1px solid #ffffff18;padding-top:12px}
summary{margin:0;padding:6px;font-size:13px;font-weight:400}
#status{color:#ffadb5;margin-top:14px;font-size:14px;overflow-wrap:anywhere}
#status:empty,[hidden]{display:none}
#status.ok{color:#bbd4ff}
button.text{border:none;background:none;color:#c0cff6;font-size:14px;margin-top:4px;min-height:44px}
@media(max-aspect-ratio:1/1){body{background-size:128% 100%}}
@media(max-height:620px){body{padding-block:22px}img{width:64px;height:64px}}
</style><link rel="icon" href="/kchat/v1/auth/wallet/kchat.png" type="image/png" sizes="128x128">
<link rel="apple-touch-icon" href="/kchat/v1/auth/wallet/kchat.png"></head>
<body><main><img width="84" height="84" src="/kchat/v1/auth/wallet/kchat.png" alt="KChat">
""");
    if !valid {
        out.append(if zh { "<h1>登录请求已失效</h1><p>请返回 KChat 重新发起登录。</p>" } else { "<h1>Request expired</h1><p>Start a new sign-in from KChat.</p>" });
        out.append("</main></body></html>");
        return;
    }
    out.append("""
<h1 id="title" tabindex="-1"></h1><p id="intro"></p>
<div id="actions"></div><div id="status" role="status" aria-live="polite"></div>
<details><summary id="summary"></summary><p id="notice"></p><pre id="msg"></pre></details></main>
""");
    format(out, "<script nonce=\"", nonce, "\">");
    out.append("const CID="); js_string(out, cid);
    out.append(";const APP="); js_string(out, app);
    out.append(";const MSG="); js_string(out, message);
    out.append(";document.getElementById('msg').textContent=MSG;");
    out.append("const DEVICE="); js_string(out, device);
    out.append(";const PLATFORM="); js_string(out, platform);
    out.append(";");
    out.append(script());
    out.append("</script></body></html>");
}

fn script() -> const u8[:] {
    return """
const nonce=document.currentScript.nonce;
const $=id=>document.getElementById(id);
const t=(zh,en)=>document.documentElement.lang==='en'?en:zh;
const prefix='kchat.wallet.v1.'+encodeURIComponent(APP)+'.';
const preferredKey=prefix+'preferred';
const actions=$('actions');
const localError=t('无法使用本地存储，请检查浏览器设置。','Browser storage is unavailable.');
let provider=null,lib=null,busy=false;
$('summary').textContent=t('查看签名请求','Review sign-in request');
$('notice').textContent=t('仅确认你本人发起的登录。签名不发起交易，无需 Gas。','Only approve your own sign-in. No transaction or gas fee.');
window.addEventListener('eip6963:announceProvider',event=>{
  if(event.detail?.info?.rdns!=='io.metamask')return;
  provider=event.detail.provider;
  if(!busy && $('create') && !$('metamask'))home();
});
let requestedProviders=false;
function pickProvider(){
  const injected=window.ethereum;
  return provider||injected?.providers?.find(item=>item.isMetaMask)||(injected?.isMetaMask?injected:null);
}
function message(text='',ok=false){
  $('status').className=ok?'ok':'';
  $('status').textContent=text;
}
function screen(title,description){
  $('title').textContent=title;
  $('intro').textContent=description;
  actions.replaceChildren();
  $('msg').textContent=MSG;
  document.querySelector('details').open=false;
  if(busy)$('title').focus();
  message();
}
function element(type,text=''){
  const e=document.createElement(type);
  e.textContent=text;
  actions.append(e);
  return e;
}
function button(id,text,handler,cls=''){
  const b=element('button',text);
  b.id=id;b.className=cls;
  b.onclick=async()=>{
    if(busy)return;
    busy=true;
    message();
    actions.querySelectorAll('button').forEach(x=>x.disabled=true);
    try {await handler();}
    catch(error){
      if(error?.code===4001)message(t('已取消授权，未完成登录。','Approval cancelled. You are not signed in.'));
      else message(typeof error==='string'?error:t('操作未完成，请重试。','Could not complete this action.'));
    }
    finally {
      busy=false;
      actions.querySelectorAll('button').forEach(x=>x.disabled=false);
    }
  };
}
function back(){button('back',t('返回','Back'),home,'text');}
function password(id,title,creating=false){
  const label=element('label',title);
  const input=document.createElement('input');
  input.id=id;input.type='password';input.autocomplete=creating?'new-password':'current-password';
  input.maxLength=256;input.required=true;input.setAttribute('aria-describedby','status');
  input.oninput=()=>{input.removeAttribute('aria-invalid');message();};
  input.onkeydown=e=>{
    if(e.key!=='Enter'||e.isComposing||busy)return;
    e.preventDefault();
    if(id==='newPass')$('confirmPass').focus();
    else actions.querySelector('button.primary')?.click();
  };
  label.append(input);
  return input;
}
function invalid(input,text){
  input.setAttribute('aria-invalid','true');input.focus();throw text;
}
function secure(){
  if(!window.isSecureContext||!crypto.subtle)throw t('请使用 HTTPS 打开钱包。','Open the wallet over HTTPS.');
}
async function library(){
  secure();
  if(lib)return lib;
  const script=document.createElement('script');
  script.nonce=nonce;
  script.src='/kchat/v1/auth/wallet/ethers.js';
  script.integrity='sha384-lApM4ELRuFNT7NgNqnXB2zFWgSDdhVvmnOHov2DPJz/2zuNpZImXBeklFr18ilvi';
  await new Promise((resolve,reject)=>{
    script.onload=resolve;
    script.onerror=()=>reject(t('钱包组件未通过加载校验。','Wallet component could not be verified.'));
    document.head.append(script);
  });
  lib=window.ethers;
  return lib;
}
function addressOf(raw){
  if(!raw||raw.length>32768)throw Error();
  const data=JSON.parse(raw),c=data.Crypto||data.crypto,k=c.kdfparams;
  if(data.version!==3||!/^[a-f0-9]{40}$/i.test(data.address)||c.kdf!=='scrypt'||
    k.n!==131072||k.r!==8||k.p!==1||k.dklen!==32||c.cipher!=='aes-128-ctr'||
    !/^[a-f0-9]{64}$/i.test(c.ciphertext))throw Error();
  return '0x'+data.address.toLowerCase();
}
function save(raw,addr){
  if(addressOf(raw)!==addr)throw Error();
  try{
    if(!localStorage.getItem(prefix+addr))localStorage.setItem(prefix+addr,raw);
  }catch{throw localError;}
}
function backup(raw,addr){
  const url=URL.createObjectURL(new Blob([raw],{type:'application/json'}));
  const a=document.createElement('a');
  a.href=url;a.download='KChat-'+addr+'.json';a.click();
  setTimeout(()=>URL.revokeObjectURL(url),30000);
}
async function unlock(raw,pass){
  const ethers=await library();
  message(t('正在本机解锁…','Unlocking locally…'),true);
  try{
    const addr=addressOf(raw);
    const account=await ethers.decryptKeystoreJson(raw,pass);
    const wallet=new ethers.Wallet(account.privateKey);
    if(wallet.address.toLowerCase()!==addr)throw Error();
    return wallet;
  }catch{throw t('密码错误或备份文件无效。','Incorrect password or invalid backup.');}
}
async function firstLogin(){
  secure();
  const [eth,source]=await metamask();
  create({eth,source});
}
function create(original=null){
  secure();
  if(original){
    screen(t('启用 KChat 钱包','Set up KChat Wallet'),
      t('为本机钱包设置密码。用下方 MetaMask 地址签名一次，之后只需解锁 KChat 钱包即可登录原账号。原地址仍可登录，资产不会转移。','Set a local password, then sign once with the MetaMask address below. Next time, unlock KChat Wallet directly. The original address retains access. No assets move.'));
    element('code',original.source);
  }else screen(t('创建 KChat 钱包','Create KChat Wallet'),t('密钥仅存放在此浏览器。请妥善保管加密备份和密码，KChat 无法找回。','Keys stay in this browser. Keep the encrypted backup and password safe. KChat cannot recover them.'));
  const pass=password('newPass',t('本地密码 · 至少 12 位','Local password · 12+ characters'),true);
  const again=password('confirmPass',t('确认密码','Confirm password'),true);
  button('generate',original?t('授权并登录','Authorize and sign in'):t('创建并加密','Create encrypted wallet'),async()=>{
    if(pass.value.trim().length<12)invalid(pass,t('密码至少需要 12 个字符。','Use at least 12 characters.'));
    if(pass.value!==again.value)invalid(again,t('两次输入的密码不一致。','Passwords do not match.'));
    const secret=pass.value;
    pass.value=again.value='';
    const ethers=await library();
    message(t('正在本机生成并加密…','Creating and encrypting locally…'),true);
    const wallet=new ethers.Wallet(ethers.hexlify(ethers.randomBytes(32)));
    const addr=wallet.address.toLowerCase();
    const raw=await ethers.encryptKeystoreJson({address:addr,privateKey:wallet.privateKey},secret,{scrypt:{N:131072,r:8,p:1}});
    if(original)return authorize(wallet,original.eth,original.source,raw);
    save(raw,addr);
    screen(t('备份钱包','Back up wallet'),t('更换设备时需要此文件和密码。请勿向任何人发送备份。','You need this file and password on a new device. Keep the file private.'));
    element('code',addr);
    button('download',t('下载加密备份','Download encrypted backup'),()=>{
      backup(raw,addr);
      unlinked(addr);
    },'primary');
    back();
  },'primary');
  back();
}
function restore(){
  secure();
  screen(t('恢复 KChat 钱包','Restore KChat Wallet'),t('选择 KChat 导出的加密 JSON 文件。文件和密码不会上传。','Choose a KChat encrypted JSON backup. The file and password stay local.'));
  const file=element('input');file.type='file';file.accept='.json';file.id='file';
  const pass=password('restorePass',t('备份密码','Backup password'));
  button('import',t('恢复并登录','Restore and sign in'),async()=>{
    const selected=file.files[0];
    if(!selected||selected.size>32768)throw t('请选择有效备份。','Select a valid backup.');
    if(!pass.value)invalid(pass,t('请输入备份密码。','Enter your backup password.'));
    const raw=await selected.text(),secret=pass.value;pass.value='';
    const wallet=await unlock(raw,secret);
    const addr=wallet.address.toLowerCase();
    save(raw,addr);return signIn(wallet);
  },'primary');
  back();
}
async function metamask(){
  const eth=pickProvider();
  if(!eth)throw t('请在安装 MetaMask 的浏览器中打开。','Open in a browser with MetaMask.');
  const accounts=await eth.request({method:'eth_requestAccounts'});
  if(!/^0x[a-f0-9]{40}$/i.test(accounts?.[0]))throw Error();
  return [eth,accounts[0].toLowerCase()];
}
async function send(payload,link=false,external=false,freshBackup=null){
  message(t('正在验证签名…','Verifying signatures…'),true);
  const response=await fetch('/kchat/v1/auth/wallet/'+(link?'links':'verify'),{
    method:'POST',headers:{'Content-Type':'application/json','x-kchat-app':APP},
    credentials:'omit',cache:'no-store',redirect:'error',body:JSON.stringify({challenge_id:CID,...payload})
  });
  const data=await response.json();
  if(data.code===18110 && freshBackup){
    // Only remove this attempt's ciphertext on a definitive rejected link.
    // A lost response may mean the server already committed the link.
    const key=prefix+payload.address;
    if(localStorage.getItem(key)===freshBackup)localStorage.removeItem(key);
    screen(t('无法启用新钱包','Could not link wallet'),
      t('请确认选择了原账号地址。若已迁移，请从加密备份恢复，避免重复创建。','Check the original address. If already migrated, restore the encrypted backup.'));
    button('restore',t('从加密备份恢复','Restore backup'),restore,'primary');
    button('original',t('仅用原地址登录','Sign in with original address only'),()=>externalLogin());
    back();return;
  }
  if(data.code===18110)throw t('请使用原账号的钱包和未绑定的新地址。无法合并账号或重复绑定。','Use the original account and an unused address. Accounts cannot be merged or linked twice.');
  if(data.code===18111 && payload.existingOnly)return unlinked(payload.address,external);
  if(data.code===18103){
    screen(t('等待管理员审核','Pending approval'),t('申请已提交。审核通过后，请从 KChat 重新登录。','Your request was sent. Sign in again from KChat after approval.'));
    document.querySelector('details').hidden=true;return;
  }
  if(data.code===18021)throw t('请求已失效，请返回 KChat 重新登录。','Request expired. Start again from KChat.');
  if(!response.ok||data.code!==0)throw data.msg||Error();
  if(!external){
    try{localStorage.setItem(preferredKey,payload.address);}catch{}
  }
  screen(link?t('已启用 KChat 钱包','KChat Wallet is ready'):t('登录已确认','Signed in'),
    link?t('已登录原账号。下次在此浏览器输入钱包密码即可登录。请下载加密备份，换设备或清除浏览器数据后需要它和密码。','Signed in to your account. Next time use your wallet password here. Save the encrypted backup and password for another device or if browser data is cleared.'):
    t('请返回 KChat。现在可以关闭此页面。','Return to KChat. You may close this page.'));
  document.querySelector('details').hidden=true;
  element('code',payload.address);
  if(link){
    const addr=payload.address,raw=freshBackup||localStorage.getItem(prefix+addr);
    button('download',t('下载加密备份','Download encrypted backup'),()=>backup(raw,addr),'primary');
  }
}
async function signIn(wallet){
  return send({address:wallet.address.toLowerCase(),signature:await wallet.signMessage(MSG),existingOnly:true});
}
async function externalLogin(registerAddress=''){
  const [eth,address]=await metamask();
  if(registerAddress && address!==registerAddress)throw t('钱包地址已变更，请返回重新登录。','Wallet changed. Go back and sign in again.');
  message(t('请在 MetaMask 中确认签名。','Confirm the signature in MetaMask.'),true);
  const signature=await eth.request({method:'personal_sign',params:[MSG,address]});
  return send({address,signature,existingOnly:!registerAddress},false,true);
}
function unlinked(addr,external=false){
  screen(t('此地址尚未关联账号','No account for this address'),
    external?t('已有账号？请在 MetaMask 切换到原地址后重新登录。','Already have an account? Switch to your original address in MetaMask and retry.'):
    t('已有 MetaMask 账号？授权后会沿用原账号、好友、群组和聊天记录。','Already use MetaMask? Link it to keep your account, contacts, groups and messages.'));
  element('code',addr);
  if(external)button('retry',t('已切换，重新登录','Retry with selected account'),()=>externalLogin(),'primary');
  else if(pickProvider())button('link',t('使用原 MetaMask 账号','Use existing MetaMask account'),()=>choose(addr,'link'),'primary');
  else element('p',t('如需关联原账号，请在安装 MetaMask 的浏览器中恢复此钱包。','To link an existing account, restore this backup in a browser with MetaMask.'));
  button('register',t('注册独立新账号','Register a separate account'),async()=>{
    if(!external)return choose(addr,'register');
    screen(t('注册新账号','Create account'),t('新账号不会包含其他地址的聊天记录。','This account will not contain messages from another address.'));
    element('code',addr);
    button('confirmRegister',t('确认注册并登录','Register and sign in'),()=>externalLogin(addr),'primary');
    back();
  },external||pickProvider()?'':'primary');
  back();
}
async function authorize(wallet,eth,source,freshBackup=null){
  const addr=wallet.address.toLowerCase();
  if(source===addr)throw t('请在 MetaMask 中选择原账号地址。','Select your original address in MetaMask.');
  const proof='KChat: authorize an additional sign-in wallet\nOriginal: '+source+'\nNew: '+addr+'\nApplication: '+APP+'\nThe new wallet can access this account and its messages. No funds will move.\n\n'+MSG;
  $('msg').textContent=proof;
  message(t('请在 MetaMask 核对两个地址并签名授权。','Review both addresses and approve in MetaMask.'),true);
  const signature=await wallet.signMessage(proof);
  let originalSignature;
  try{originalSignature=await eth.request({method:'personal_sign',params:[proof,source]});}
  catch(error){$('msg').textContent=MSG;throw error;}
  if(freshBackup){
    const key=prefix+addr;
    if(localStorage.getItem(key)!==null)throw localError;
    save(freshBackup,addr);
    if(localStorage.getItem(key)!==freshBackup)throw localError;
  }
  try{
    return await send({address:addr,signature,originalAddress:source,originalSignature},true,false,freshBackup);
  }catch(error){
    if(freshBackup){
      screen(t('请确认登录结果','Check sign-in status'),
        t('加密钱包已保存在本机。请返回 KChat 重新发起登录，优先使用此钱包，避免重复创建。','Your encrypted wallet is saved. Start again from KChat with this wallet before creating another.'));
      element('code',addr);
      button('download',t('下载加密备份','Download encrypted backup'),()=>backup(freshBackup,addr),'primary');
      back();
    }
    throw error;
  }

}
function choose(addr,mode='login'){
  const raw=localStorage.getItem(prefix+addr);
  if(addressOf(raw)!==addr)throw localError;
  const link=mode==='link',register=mode==='register';
  screen(link?t('关联原账号','Link existing account'):register?t('注册新账号','Create account'):t('解锁钱包','Unlock wallet'),
    link?t('原 MetaMask 地址和此钱包都将可以访问原账号及聊天记录。不会转移资产。','Both addresses will be able to access the original account and its messages. No assets move.'):
    register?t('新账号不会包含其他地址的聊天记录。','This account will not contain messages from another address.'):
    t('密码仅用于本机解锁，签名不会发起交易。','Unlock locally. Signing does not initiate a transaction.'));
  element('code',addr);
  const pass=password('unlockPass',t('钱包密码','Wallet password'));
  button('sign',link?t('解锁并请求 MetaMask 授权','Unlock and request approval'):register?t('确认注册并登录','Register and sign in'):t('解锁并登录','Unlock and sign in'),async()=>{
    if(!pass.value)invalid(pass,t('请输入钱包密码。','Enter your wallet password.'));
    const value=pass.value;pass.value='';
    const wallet=await unlock(raw,value);
    if(register)return send({address:addr,signature:await wallet.signMessage(MSG),existingOnly:false});
    if(!link)return signIn(wallet);
    const [eth,source]=await metamask();
    return authorize(wallet,eth,source);
  },'primary');
  button('export',t('下载加密备份','Download encrypted backup'),()=>backup(raw,addr),'text');
  back();
}
function home(){
  if(!requestedProviders){
    requestedProviders=true;
    window.dispatchEvent(new Event('eip6963:requestProvider'));
  }
  const addresses=[];
  try{
    for(const k of Object.keys(localStorage)){
      if(!k.startsWith(prefix))continue;
      try{const addr=addressOf(localStorage.getItem(k));if(k===prefix+addr)addresses.push(addr);}catch{}
    }
  }catch{}
  const injected=!!pickProvider();
  screen(t('钱包授权登录','Sign in with a wallet'),t('首次授权后，使用 KChat 钱包登录，保留原账号和聊天记录。','Authorize once, then use KChat Wallet with your existing account and chats.'));
  addresses.forEach((addr,i)=>button('local'+i,'KChat · '+addr.slice(0,8)+'…'+addr.slice(-6),()=>choose(addr),i?'':'primary'));
  if(injected)button('metamask',t('使用 MetaMask 首次授权','First sign-in with MetaMask'),firstLogin,addresses.length?'':'primary');
  else if(/Android|iPhone|iPad|iPod/i.test(navigator.userAgent)){
    const a=element('a',t('在 MetaMask 中打开','Open in MetaMask'));
    if(!addresses.length)a.className='primary';
    a.href='https://link.metamask.io/dapp/'+location.host+location.pathname+location.search;
  }
  button('create',t('创建 KChat 钱包','Create KChat Wallet'),create,actions.childElementCount?'':'primary');
  button('restore',t('从加密备份恢复','Restore from backup'),restore,'text');
  if(!injected && !actions.querySelector('a'))element('p',t('使用 MetaMask 登录，请在已安装扩展的浏览器中打开此页。','To use MetaMask, open this page in a browser with the extension.'));
}
window.addEventListener('ethereum#initialized',()=>{if(!busy && $('create'))home();});
function pairDevice(){
  screen(t('授权 KChat 本机钱包','Authorize KChat on this device'),
    t('仅当你刚在自己的客户端发起登录且地址一致时签名。授权后该设备可以独立登录并访问聊天记录。','Sign only if you started this in your client and the address matches. This device will have ongoing access to your chats.'));
  element('code',PLATFORM+' · '+DEVICE);
  if(!pickProvider() && /Android|iPhone|iPad|iPod/i.test(navigator.userAgent)){
    const a=element('a',t('在 MetaMask 中打开','Open in MetaMask'));
    a.className='primary';
    a.href='https://link.metamask.io/dapp/'+location.host+location.pathname+location.search;
  }
  button('approveDevice',t('用原 MetaMask 地址授权','Approve with original MetaMask account'),async()=>{
    const [eth,source]=await metamask();
    const proof='KChat: grant this device ongoing access to my account and chats. No funds will move.\nOriginal: '+source+'\nApplication: '+APP+'\nPlatform: '+PLATFORM+'\nDevice wallet: '+DEVICE+'\n\n'+MSG;
    $('msg').textContent=proof;
    const originalSignature=await eth.request({method:'personal_sign',params:[proof,source]});
    const response=await fetch('/kchat/v1/auth/wallet/device-links',{
      method:'POST',headers:{'Content-Type':'application/json','x-kchat-app':APP},
      credentials:'omit',cache:'no-store',redirect:'error',
      body:JSON.stringify({challenge_id:CID,originalAddress:source,originalSignature})
    });
    const data=await response.json();
    if(data.code===18110)throw t('请选择最初登录该账号的 MetaMask 地址。','Select the original MetaMask address for this account.');
    if(!response.ok||data.code!==0)throw data.msg||Error();
    screen(t('本机钱包已启用','Device wallet ready'),t('请返回 KChat。下次直接在客户端解锁登录。','Return to KChat. Next time unlock in the app.'));
    document.querySelector('details').hidden=true;
  },'primary');
}
function start(){
  if(DEVICE){pairDevice();return;}
  try{
    const addr=localStorage.getItem(preferredKey);
    if(addr && addressOf(localStorage.getItem(prefix+addr))===addr){
      choose(addr);
      return;
    }
  }catch{}
  home();
}
start();
""";
}
