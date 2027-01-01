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
let lib=null,busy=false,extProvider=null,extName='KChat Wallet',onHome=false;
window.addEventListener('eip6963:announceProvider',e=>{const d=e?.detail;if(!d?.provider)return;if(d.info?.rdns==='io.kense.kchat.wallet'||!extProvider){extProvider=d.provider;extName=d.info?.name||'KChat Wallet';if(onHome&&!busy)home();}});
window.dispatchEvent(new Event('eip6963:requestProvider'));
if(!extProvider&&(window.kchatWallet||window.ethereum))extProvider=window.kchatWallet||window.ethereum;
$('summary').textContent=t('查看签名请求','Review sign-in request');
$('notice').textContent=t('仅确认你本人发起的登录。签名不发起交易，无需 Gas。','Only approve your own sign-in. No transaction or gas fee.');
function message(text='',ok=false){$('status').className=ok?'ok':'';$('status').textContent=text;}
function screen(title,description){onHome=false;$('title').textContent=title;$('intro').textContent=description;actions.replaceChildren();$('msg').textContent=MSG;document.querySelector('details').open=false;message();}
function element(type,text=''){const e=document.createElement(type);e.textContent=text;actions.append(e);return e;}
function button(id,text,handler,cls=''){const b=element('button',text);b.id=id;b.className=cls;b.onclick=async()=>{if(busy)return;busy=true;message();actions.querySelectorAll('button').forEach(x=>x.disabled=true);try{await handler();}catch(error){if(error?.code===4001)message(t('已取消授权，未完成登录。','Approval cancelled. You are not signed in.'));else message(typeof error==='string'?error:t('操作未完成，请重试。','Could not complete this action.'));}finally{busy=false;actions.querySelectorAll('button').forEach(x=>x.disabled=false);}};}
function back(){button('back',t('返回','Back'),home,'text');}
function password(id,title,creating=false){const label=element('label',title),input=document.createElement('input');input.id=id;input.type='password';input.autocomplete=creating?'new-password':'current-password';input.maxLength=256;input.required=true;input.setAttribute('aria-describedby','status');input.oninput=()=>{input.removeAttribute('aria-invalid');message();};input.onkeydown=e=>{if(e.key!=='Enter'||e.isComposing||busy)return;e.preventDefault();if(id==='newPass')$('confirmPass').focus();else actions.querySelector('button.primary')?.click();};label.append(input);return input;}
function invalid(input,text){input.setAttribute('aria-invalid','true');input.focus();throw text;}
function secure(){if(!window.isSecureContext||!crypto.subtle)throw t('请使用 HTTPS 打开钱包。','Open the wallet over HTTPS.');}
async function library(){secure();if(lib)return lib;const script=document.createElement('script');script.nonce=nonce;script.src='/kchat/v1/auth/wallet/ethers.js';script.integrity='sha384-lApM4ELRuFNT7NgNqnXB2zFWgSDdhVvmnOHov2DPJz/2zuNpZImXBeklFr18ilvi';await new Promise((resolve,reject)=>{script.onload=resolve;script.onerror=()=>reject(t('钱包组件未通过加载校验。','Wallet component could not be verified.'));document.head.append(script);});lib=window.ethers;return lib;}
function addressOf(raw){if(!raw||raw.length>32768)throw Error();const data=JSON.parse(raw),c=data.Crypto||data.crypto,k=c.kdfparams;if(data.version!==3||!/^[a-f0-9]{40}$/i.test(data.address)||c.kdf!=='scrypt'||k.n!==131072||k.r!==8||k.p!==1||k.dklen!==32||c.cipher!=='aes-128-ctr'||!/^[a-f0-9]{64}$/i.test(c.ciphertext))throw Error();return '0x'+data.address.toLowerCase();}
function save(raw,addr){if(addressOf(raw)!==addr)throw Error();try{localStorage.setItem(prefix+addr,raw);}catch{throw t('无法保存本地钱包。','Could not save the local wallet.');}}
function backup(raw,addr){const url=URL.createObjectURL(new Blob([raw],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download='KChat-'+addr+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),30000);}
async function unlock(raw,pass){const ethers=await library();message(t('正在本机解锁…','Unlocking locally…'),true);try{const addr=addressOf(raw),account=await ethers.decryptKeystoreJson(raw,pass),wallet=new ethers.Wallet(account.privateKey);if(wallet.address.toLowerCase()!==addr)throw Error();return wallet;}catch{throw t('密码错误或备份文件无效。','Incorrect password or invalid backup.');}}
async function submitSig(address,signature,savePreferred=true){message(t('正在验证签名…','Verifying signature…'),true);const response=await fetch('/kchat/v1/auth/wallet/verify',{method:'POST',headers:{'Content-Type':'application/json','x-kchat-app':APP},credentials:'omit',cache:'no-store',redirect:'error',body:JSON.stringify({challenge_id:CID,address,signature})});const data=await response.json();if(data.code===18103){screen(t('等待管理员审核','Pending approval'),t('申请已提交。审核通过后，请从 KChat 重新登录。','Your request was sent. Sign in again from KChat.'));document.querySelector('details').hidden=true;return;}if(data.code===18021)throw t('请求已失效，请返回 KChat 重新登录。','Request expired. Start again from KChat.');if(!response.ok||data.code!==0)throw data.msg||Error();if(savePreferred){try{localStorage.setItem(preferredKey,address);}catch{}}screen(t('登录已确认','Signed in'),t('请返回 KChat。现在可以关闭此页面。','Return to KChat. You may close this page.'));document.querySelector('details').hidden=true;element('code',address);}
async function send(wallet){const address=wallet.address.toLowerCase(),signature=await wallet.signMessage(MSG);return submitSig(address,signature,true);}
async function sendExternal(){if(!extProvider)throw t('未检测到浏览器钱包插件。','No browser wallet extension detected.');message(t('请在插件弹窗中确认连接与签名…','Confirm connection and signature in extension…'),true);const accts=await extProvider.request({method:'eth_requestAccounts'});const address=String(accts?.[0]||'').toLowerCase();if(!/^0x[a-f0-9]{40}$/.test(address))throw t('未获取到有效钱包地址。','No valid wallet address returned.');const signature=await extProvider.request({method:'personal_sign',params:[MSG,address]});return submitSig(address,signature,false);}
function create(){secure();screen(t('创建 KChat 钱包','Create KChat Wallet'),t('密钥仅存放在此浏览器。请妥善保管加密备份和密码。','Keys stay in this browser. Keep the encrypted backup and password safe.'));const pass=password('newPass',t('本地密码 · 至少 8 位','Local password · 8+ characters'),true),again=password('confirmPass',t('确认密码','Confirm password'),true);button('generate',t('创建并加密','Create and encrypt'),async()=>{if(pass.value.trim().length<8)invalid(pass,t('密码至少需要 8 个字符。','Use at least 8 characters.'));if(pass.value!==again.value)invalid(again,t('两次输入的密码不一致。','Passwords do not match.'));const secret=pass.value;pass.value=again.value='';const ethers=await library();message(t('正在本机生成并加密…','Creating and encrypting locally…'),true);const wallet=new ethers.Wallet(ethers.hexlify(ethers.randomBytes(32))),addr=wallet.address.toLowerCase(),raw=await ethers.encryptKeystoreJson({address:addr,privateKey:wallet.privateKey},secret,{scrypt:{N:131072,r:8,p:1}});save(raw,addr);screen(t('备份钱包','Back up wallet'),t('更换设备时需要此文件和密码。','You need this file and password on a new device.'));element('code',addr);button('download',t('下载加密备份','Download encrypted backup'),()=>backup(raw,addr),'primary');button('continue',t('继续登录','Continue sign-in'),()=>send(wallet),'primary');back();},'primary');back();}
function restore(){secure();screen(t('恢复 KChat 钱包','Restore KChat Wallet'),t('选择 KChat 导出的加密 JSON 文件。文件和密码不会上传。','Choose a KChat encrypted JSON file.'));const file=element('input');file.type='file';file.accept='.json';file.id='file';const pass=password('restorePass',t('备份密码','Backup password'));button('import',t('恢复并登录','Restore and sign in'),async()=>{const selected=file.files[0];if(!selected||selected.size>32768)throw t('请选择有效备份。','Select a valid backup.');if(!pass.value)invalid(pass,t('请输入备份密码。','Enter your backup password.'));const raw=await selected.text(),secret=pass.value;pass.value='';const wallet=await unlock(raw,secret);save(raw,wallet.address.toLowerCase());return send(wallet);},'primary');back();}
function choose(addr){const raw=localStorage.getItem(prefix+addr);if(addressOf(raw)!==addr)throw Error();screen(t('解锁 KChat 钱包','Unlock KChat Wallet'),t('密码仅用于本机解锁，签名不会发起交易。','Unlock locally. Signing does not initiate a transaction.'));element('code',addr);const pass=password('unlockPass',t('钱包密码','Wallet password'));button('sign',t('解锁并登录','Unlock and sign in'),async()=>{if(!pass.value)invalid(pass,t('请输入钱包密码。','Enter your wallet password.'));const value=pass.value;pass.value='';return send(await unlock(raw,value));},'primary');button('export',t('下载加密备份','Download encrypted backup'),()=>backup(raw,addr),'text');back();}
function home(){const addresses=[];try{for(const k of Object.keys(localStorage)){if(!k.startsWith(prefix))continue;try{const addr=addressOf(localStorage.getItem(k));if(k===prefix+addr)addresses.push(addr);}catch{}}}catch{}screen(t('KChat Wallet 登录','Sign in with KChat Wallet'),t('创建或恢复 KChat Wallet 后即可注册和登录。','Create or restore a KChat Wallet to register and sign in.'));onHome=true;if(extProvider)button('extSign',t('使用 '+extName+' 插件登录','Sign in with '+extName+' extension'),sendExternal,'primary');addresses.forEach((addr,i)=>button('local'+i,'KChat · '+addr.slice(0,8)+'…'+addr.slice(-6),()=>choose(addr),(!extProvider&&!i)?'primary':''));button('create',t('创建 KChat 钱包','Create KChat Wallet'),create,(!extProvider&&!addresses.length)?'primary':'');button('restore',t('从加密备份恢复','Restore from backup'),restore,'text');}
function start(){try{const addr=localStorage.getItem(preferredKey);if(addr&&addressOf(localStorage.getItem(prefix+addr))===addr){choose(addr);return;}}catch{}home();}
start();
""";
}
