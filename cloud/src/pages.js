// Web pages served by ZDM Cloud. Plain HTML + JS, no outside files, so
// they work on any phone or PC browser. Colours follow ZDM 1.1 "Hara Bazaar".

const css = `
:root{--g:#1B7F3B;--g2:#E8F5EC;--o:#F57C00;--o2:#FFF3E0;--t:#1C2B22;--m:#5F6F66;--b:#E3E8E5;--bg:#F6F8F7;--r:#C62828}
*{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,"Segoe UI",Roboto,"Noto Nastaliq Urdu",sans-serif;background:var(--bg);color:var(--t);font-size:16px}
header{background:var(--g);color:#fff;padding:14px 18px;display:flex;align-items:center;gap:12px;position:sticky;top:0;z-index:2}
header .logo{width:36px;height:36px;border-radius:10px;background:var(--o);display:grid;place-items:center;font-weight:800}
header h1{font-size:18px;margin:0;flex:1}header small{opacity:.85;font-size:12px;display:block;font-weight:400}
main{max-width:1180px;margin:0 auto;padding:16px}
.card{background:#fff;border:1px solid var(--b);border-radius:16px;padding:16px;margin-bottom:14px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:12px}
.kpi{background:#fff;border:1px solid var(--b);border-radius:16px;padding:14px}
.kpi b{display:block;font-size:22px;margin-top:4px}.kpi span{color:var(--m);font-size:13px}
.kpi.o{background:var(--o2);border-color:#FFD8A8}.kpi.g{background:var(--g2);border-color:#BFE3CB}
h2{font-size:16px;margin:4px 0 10px}
table{width:100%;border-collapse:collapse;font-size:14px}th,td{text-align:left;padding:8px 6px;border-bottom:1px solid var(--b)}
th{color:var(--m);font-weight:600;font-size:12px;text-transform:uppercase}td.n,th.n{text-align:right}
.scroll{overflow-x:auto}
input,textarea,select{width:100%;padding:12px;border:1px solid var(--b);border-radius:12px;font-size:16px;background:#fff}
label{font-size:13px;color:var(--m);display:block;margin:10px 0 4px}
button{background:var(--g);color:#fff;border:0;border-radius:12px;padding:12px 18px;font-size:16px;font-weight:600;cursor:pointer}
button.o{background:var(--o)}button.l{background:var(--g2);color:var(--g)}button:disabled{opacity:.5}
.err{color:var(--r);margin-top:10px}.muted{color:var(--m);font-size:13px}
.pill{display:inline-block;padding:2px 10px;border-radius:99px;font-size:12px;background:var(--g2);color:var(--g)}
.pill.o{background:var(--o2);color:var(--o)}.pill.r{background:#FDECEA;color:var(--r)}
.login{max-width:420px;margin:40px auto}
.row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}.sp{flex:1}
.bar{height:8px;background:var(--b);border-radius:9px;overflow:hidden;min-width:60px}.bar i{display:block;height:100%;background:var(--o)}
.prod{display:flex;gap:12px;align-items:center;padding:10px 0;border-bottom:1px solid var(--b)}
.prod .q{display:flex;align-items:center;gap:6px}.prod .q button{padding:6px 12px}.prod .q input{width:64px;text-align:center;padding:8px}
.cart{position:sticky;bottom:0;background:#fff;border-top:1px solid var(--b);padding:12px 16px;display:flex;gap:10px;align-items:center}
@media (max-width:600px){main{padding:10px}.kpi b{font-size:18px}th,td{padding:7px 4px;font-size:13px}}
`;

const common = `
const $=(s)=>document.querySelector(s);
const esc=(v)=>String(v==null?'':v).replace(/[&<>"']/g,(c)=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const rs=(p)=>'Rs '+(Math.round((p||0)/100)).toLocaleString('en-PK');
const ago=(t)=>{if(!t)return '-';const s=(Date.now()-new Date(t))/1000;if(s<90)return 'abhi';if(s<3600)return Math.round(s/60)+' min pehle';if(s<86400)return Math.round(s/3600)+' ghante pehle';return new Date(t).toLocaleString();};
async function api(path,opt={}){const r=await fetch(path,{...opt,headers:{'content-type':'application/json',...(opt.headers||{})}});const j=await r.json().catch(()=>({}));if(!r.ok)throw new Error(j.message||('Error '+r.status));return j;}
`;

export function ownerPage() {
  return `<!doctype html><html lang="ur"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>ZDM Cloud — Owner</title><style>${css}</style></head><body>
<header><div class="logo">Z</div><h1 id="title">ZDM Cloud<small>Zahi Distribution Manager — owner live view</small></h1><button class="l" id="out" style="display:none">Logout</button></header>
<main>
<div id="login" class="card login">
  <h2>Owner / Admin login</h2>
  <p class="muted">Wohi email aur password jo aap ne office PC par ZDM Cloud ke liye rakha.</p>
  <form id="f"><label>Email</label><input id="em" type="email" autocomplete="username" required>
  <label>Password</label><input id="pw" type="password" autocomplete="current-password" required>
  <div style="margin-top:16px"><button id="go" type="submit">Login</button></div><div id="le" class="err"></div></form>
</div>
<div id="dash" style="display:none"></div>
</main>
<script>
${common}
const enc=new TextEncoder();
function b64d(s){s=s.replace(/-/g,'+').replace(/_/g,'/');while(s.length%4)s+='=';return Uint8Array.from(atob(s),c=>c.charCodeAt(0));}
function b64e(b){let s='';for(const x of new Uint8Array(b))s+=String.fromCharCode(x);return btoa(s);}
async function pbkdf2(pw,salt,n){const k=await crypto.subtle.importKey('raw',enc.encode(pw),'PBKDF2',false,['deriveBits']);return new Uint8Array(await crypto.subtle.deriveBits({name:'PBKDF2',hash:'SHA-256',salt:enc.encode(salt),iterations:n},k,256));}
async function open(keyBytes,b64,aad){const all=b64d(b64);const k=await crypto.subtle.importKey('raw',keyBytes,'AES-GCM',false,['decrypt']);
  return new Uint8Array(await crypto.subtle.decrypt({name:'AES-GCM',iv:all.slice(0,12),additionalData:enc.encode(aad)},k,all.slice(12)));}
let S=null,DK=null,timer=null;
$('#f').onsubmit=async(e)=>{e.preventDefault();$('#le').textContent='';$('#go').disabled=true;$('#go').textContent='Check ho raha hai...';
  try{const email=$('#em').value.trim().toLowerCase(),pw=$('#pw').value;
    const auth=b64e(await pbkdf2(pw,'zdm-auth|'+email,100000));
    const r=await api('/v1/owner/login',{method:'POST',body:JSON.stringify({email,auth})});
    const kek=await pbkdf2(pw,'zdm-kek|'+email,100000);
    DK=await open(kek,r.wrapped_key,'zdm-wrap');S=r.session;
    sessionStorage.setItem('zdm',JSON.stringify({s:S,k:b64e(DK)}));show(r.company);
  }catch(x){$('#le').textContent=x.message;}finally{$('#go').disabled=false;$('#go').textContent='Login';}};
$('#out').onclick=async()=>{try{await api('/v1/owner/logout',{method:'POST',headers:{authorization:'Bearer '+S}});}catch(e){}
  sessionStorage.removeItem('zdm');location.reload();};
async function refresh(){try{const r=await api('/v1/owner/summary',{headers:{authorization:'Bearer '+S}});show(r.company);}
  catch(x){if(/sign in/i.test(x.message)){sessionStorage.removeItem('zdm');location.reload();}}}
async function show(c){$('#login').style.display='none';$('#out').style.display='';$('#dash').style.display='';
  $('#title').innerHTML=esc(c.name)+'<small>Company code '+esc(c.code)+' · Office PC online: '+esc(ago(c.office_seen))+'</small>';
  clearTimeout(timer);timer=setTimeout(refresh,60000);
  if(!c.summary){$('#dash').innerHTML='<div class="card">Office PC ne abhi tak summary nahi bheji. ZDM Cloud on hone ke baad har kuch minute mein yahan aa jayegi.</div>';return;}
  let s;try{s=JSON.parse(new TextDecoder().decode(await open(DK,c.summary,'zdm-summary')));}catch(e){$('#dash').innerHTML='<div class="card err">Summary khul nahi saki. Dobara login karein.</div>';return;}
  const d=s.dash||{},t=s.team||[],b=s.board||{};
  const k=(lbl,v,cls='')=>'<div class="kpi '+cls+'"><span>'+esc(lbl)+'</span><b>'+esc(v)+'</b></div>';
  let h='<div class="row" style="margin-bottom:10px"><span class="pill">Live</span><span class="muted">Data: '+esc(ago(c.summary_at))+' · '+esc(s.date)+' · har minute refresh</span></div>';
  h+='<div class="grid">'+k('Aaj ki sale',rs(d.sales_today),'g')+k('Aaj recovery',rs(d.recovery_today),'g')+k('Orders aaj',d.orders_today||0,'o')+k('Pending orders',d.orders_pending||0,'o')
   +k('Kharche aaj',rs(d.expenses_today))+k('Mahina sale',rs(d.sales_month))
   +(d.cash_in_hand!=null?k('Cash in hand',rs(d.cash_in_hand)):'')+(d.receivables!=null?k('Udhaar (receivable)',rs(d.receivables)):'')
   +(d.net_profit_month!=null?k('Mahina net profit',rs(d.net_profit_month),'g'):'')+k('Gaariyan bahar',d.vehicles_out||0)+k('Kam stock items',d.low_stock_items||0)
   +(s.web_orders_today!=null?k('Online orders aaj',s.web_orders_today,'o'):'')+'</div>';
  h+='<div class="card" style="margin-top:14px"><h2>Delivery board</h2><div class="grid">'+k('Approve hone wale',b.pending_approval||0)+k('Load ke liye tayyar',b.ready||0)+k('Raste mein',b.on_road||0,'o')
   +k('Partial',b.partial||0)+k('Deliver ho gaye',b.delivered||0,'g')+k('Aaj fail',b.failed_today||0)+'</div></div>';
  h+='<div class="card"><h2>Team aaj</h2><div class="scroll"><table><tr><th>Naam</th><th>Role</th><th class="n">Visits</th><th class="n">Orders</th><th class="n">Sale/Order</th><th class="n">Recovery</th><th>Target</th><th>Last seen</th></tr>';
  for(const u of t){const pct=u.target?Math.min(100,Math.round(u.achieved*100/u.target)):0;
    h+='<tr><td>'+esc(u.name)+'</td><td><span class="pill">'+esc(u.role)+'</span></td><td class="n">'+u.productive+'/'+u.visits+'</td><td class="n">'+u.orders+'</td><td class="n">'+rs(u.achieved)+'</td><td class="n">'+rs(u.recovery)
     +'</td><td>'+(u.target?'<div class="bar"><i style="width:'+pct+'%"></i></div><span class="muted">'+pct+'%</span>':'-')+'</td><td class="muted">'+esc(ago(u.last_seen))+(u.lat!=null?' · <a target="_blank" rel="noopener" href="https://www.google.com/maps/search/?api=1&query='+Number(u.lat)+','+Number(u.lng)+'">map</a>':'')+'</td></tr>';}
  if(!t.length)h+='<tr><td colspan="8" class="muted">Abhi koi field user nahi.</td></tr>';
  h+='</table></div></div>';
  const lst=(title,rows,f)=>'<div class="card"><h2>'+title+'</h2><div class="scroll"><table>'+(rows&&rows.length?rows.map(f).join(''):'<tr><td class="muted">Kuch nahi</td></tr>')+'</table></div></div>';
  h+='<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(300px,1fr))">';
  h+=lst('Sab se zyada udhaar',s.receivables_top,(r)=>'<tr><td>'+esc(r.name)+'</td><td class="n">'+rs(r.balance)+'</td></tr>');
  h+=lst('Aaj ke top products',d.top_products_today,(r)=>'<tr><td>'+esc(r.name)+'</td><td class="n">'+rs(r.amount)+'</td></tr>');
  h+=lst('Kam stock',s.low_stock,(r)=>'<tr><td>'+esc(r.name)+'</td><td class="n">'+esc(r.qty_text)+'</td></tr>');
  h+='</div>';
  $('#dash').innerHTML=h;}
(async()=>{const x=sessionStorage.getItem('zdm');if(x){const o=JSON.parse(x);S=o.s;DK=b64d(o.k);refresh();}})();
</script></body></html>`;
}

export function shopPage() {
  return `<!doctype html><html lang="ur"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Online order — ZDM</title><style>${css}</style></head><body>
<header><div class="logo">Z</div><h1 id="title">Online order<small id="sub">...</small></h1></header>
<main><div id="msg"></div>
<div class="card"><div class="row"><input id="q" placeholder="Product dhoondein..." style="flex:1"><select id="cat" style="width:auto"></select></div><div id="list"></div></div>
<div class="card"><h2>Mere orders</h2><div id="orders" class="muted">...</div></div>
</main>
<div class="cart"><div class="sp"><b id="cnt">0 items</b><div class="muted" id="tot"></div></div><input id="note" placeholder="Note (optional)" style="max-width:260px"><button class="o" id="send">Order bhejein</button></div>
<script>
${common}
const parts=location.pathname.split('/');const base='/v1/shop/'+parts[2]+'/'+parts[3];
let C={products:[]},cart={},timer=null;
const key=(p)=>p.id+'|'+(p.unit_id||'');
function draw(){const q=$('#q').value.toLowerCase(),cat=$('#cat').value;let h='';
  for(const p of C.products||[]){if(q&&!(p.name+' '+(p.name_ur||'')+' '+(p.sku||'')).toLowerCase().includes(q))continue;if(cat&&p.category!==cat)continue;
    const k=key(p),n=cart[k]||0;
    h+='<div class="prod"><div class="sp"><b>'+esc(p.name)+'</b>'+(p.name_ur?' <span class="muted">'+esc(p.name_ur)+'</span>':'')+'<div class="muted">'+esc(p.unit||'')+(p.price!=null?' · '+rs(p.price):'')+(p.in_stock===false?' · <span class="pill r">Stock khatam</span>':'')+'</div></div>'
     +'<div class="q"><button class="l" data-k="'+esc(k)+'" data-d="-1">−</button><input inputmode="numeric" data-k="'+esc(k)+'" value="'+n+'"><button data-k="'+esc(k)+'" data-d="1">+</button></div></div>';}
  $('#list').innerHTML=h||'<p class="muted">Koi product nahi mila.</p>';sum();}
function sum(){let n=0,t=0;for(const p of C.products||[]){const q=cart[key(p)]||0;if(q>0){n++;t+=q*(p.price||0);}}
  $('#cnt').textContent=n+' items';$('#tot').textContent=t?'Andaza: '+rs(t)+' (final rate distributor lagayega)':'';}
$('#list').onclick=(e)=>{const b=e.target.closest('button[data-k]');if(!b)return;const k=b.dataset.k;cart[k]=Math.max(0,(cart[k]||0)+Number(b.dataset.d));draw();};
$('#list').onchange=(e)=>{const i=e.target.closest('input[data-k]');if(!i)return;const v=Math.max(0,Math.floor(Number(i.value)||0));cart[i.dataset.k]=v;sum();};
$('#q').oninput=draw;$('#cat').onchange=draw;
$('#send').onclick=async()=>{const lines=[];for(const p of C.products||[]){const q=cart[key(p)]||0;if(q>0)lines.push({product_id:p.id,unit_id:p.unit_id||null,qty:q});}
  if(!lines.length){$('#msg').innerHTML='<div class="card err">Pehle koi item add karein.</div>';return;}
  $('#send').disabled=true;try{const id=crypto.randomUUID();await api(base+'/order',{method:'POST',body:JSON.stringify({id,lines,note:$('#note').value})});
    cart={};$('#note').value='';draw();$('#msg').innerHTML='<div class="card"><span class="pill">Bhej diya</span> Aap ka order distributor ko chala gaya. Status neeche dekhein.</div>';orders();}
  catch(x){$('#msg').innerHTML='<div class="card err">'+esc(x.message)+'</div>';}finally{$('#send').disabled=false;}};
const st={sent:['Bheja gaya','o'],received:['Mil gaya',''],approved:['Approve',''],loaded:['Gaari mein',''],delivered:['Deliver',''],cancelled:['Cancel','r'],rejected:['Rad','r']};
async function orders(){try{const r=await api(base+'/orders');const names={};for(const p of C.products||[])names[key(p)]=p.name;
  $('#orders').innerHTML=r.orders.length?'<div class="scroll"><table>'+r.orders.map(o=>{const s=st[o.status]||[o.status,''];return '<tr><td>'+esc(new Date(o.at).toLocaleString())+'<div class="muted">'+o.body.lines.map(l=>esc(names[l.product_id+'|'+(l.unit_id||'')]||'Item')+' × '+l.qty).join(', ')+'</div>'+(o.status_note?'<div class="muted">'+esc(o.status_note)+'</div>':'')+'</td><td class="n"><span class="pill '+s[1]+'">'+esc(s[0])+'</span></td></tr>';}).join('')+'</table></div>':'Abhi koi order nahi.';}catch(e){}
  clearTimeout(timer);timer=setTimeout(orders,20000);}
(async()=>{try{const r=await api(base);C=r.catalog||{products:[]};$('#title').innerHTML=esc(r.company)+'<small id="sub">'+esc(r.shop)+' · rates updated '+esc(ago(r.updated_at))+'</small>';
  const cats=[...new Set((C.products||[]).map(p=>p.category).filter(Boolean))].sort();$('#cat').innerHTML='<option value="">Sab</option>'+cats.map(c=>'<option>'+esc(c)+'</option>').join('');
  draw();orders();}catch(x){$('#list').innerHTML='<p class="err">'+esc(x.message)+'</p>';}})();
</script></body></html>`;
}
