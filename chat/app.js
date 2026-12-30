'use strict';
const $ = id => document.getElementById(id);
const paths = {
 panel:'M5 3.5h14A2 2 0 0 1 21 5.5v13a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-13a2 2 0 0 1 2-2 M9 4v16',
 edit:'M12 4H6a3 3 0 0 0-3 3v11a3 3 0 0 0 3 3h11a3 3 0 0 0 3-3v-6M18 3a2.1 2.1 0 0 1 3 3l-9 9-4 1 1-4Z',
 search:'M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0 M16 16l5 5',
 people:'M15 20v-1a6 5 0 0 0-12 0v1 M12.5 7.5a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0 M16 4a3.6 3.6 0 0 1 0 7 M17 14q5 1 4 6',
 more:'M5 12h.3M12 12h.3M19 12h.3', down:'M6 9l6 6 6-6',
 pin:'M14 3l7 7-2 1-5 4-1 5-9-9 5-1 4-5Z M9 15l-6 6',
 arrow:'M12 20V4m-7 7 7-7 7 7',plus:'M4 12h16M12 4v16',
 smile:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M8 14q4 5 8 0M9 9h.2M15 9h.2',
 copy:'M9 8h10q2 0 2 2v9q0 2-2 2H9q-2 0-2-2v-9q0-2 2-2M16 5q0-2-2-2H5q-2 0-2 2v9q0 2 1 2',
 x:'M6 6l12 12M18 6 6 18',moon:'M20 15A9 9 0 0 1 9 3a9 9 0 1 0 11 12Z',
 check:'M4 12l5 5 11-11', info:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M12 11v6M12 7v.3'
};
function icon(key){
 const el=document.createElementNS('http://www.w3.org/2000/svg','svg');
 el.setAttribute('viewBox','0 0 24 24');
 el.setAttribute('aria-hidden','true');
 el.setAttribute('fill','none');
 el.setAttribute('stroke','currentColor');
 el.setAttribute('stroke-width',key==='more'?3:1.75);
 el.setAttribute('stroke-linecap','round');
 el.setAttribute('stroke-linejoin','round');
 for(let i=0;i<(key==='logo'?6:1);i++){
   const p=document.createElementNS(el.namespaceURI,'path');
   p.setAttribute('d',paths[key]||'M12 8.3V4.8C12 .4 20 1.8 20 7.4L15.2 10.2');
   p.setAttribute('transform','rotate('+i*60+' 12 12)');
   el.append(p);
 }
 return el;
}
function node(tag,text='',cls=''){
 const el=document.createElement(tag);
 el.textContent=text; el.className=cls;
 return el;
}
function button(text,fn,i){
 const b=node('button',text);
 b.onclick=fn;
 if(i)b.prepend(icon(i));
 return b;
}
for(const el of document.querySelectorAll('[data-i]')){
 el.prepend(icon(el.dataset.i));
 if(el.title)el.setAttribute('aria-label',el.title);
}
$('logo').append(icon('logo'));
const mobile=matchMedia('(max-width:760px)');
const collapse=closed=>document.body.classList.toggle('closed',closed);
collapse(mobile.matches);
mobile.onchange=()=>collapse(mobile.matches);
$('shade').onclick=$('collapse').onclick=()=>collapse(true);
$('expand').onclick=()=>collapse(false);

const token=location.hash.slice(1)||sessionStorage.getItem('capability');
if(token)sessionStorage.setItem('capability',token);
history.replaceState(null,'','/');
const headers={'Content-Type':'application/json',Authorization:'Bearer '+token};
let windowConnection;
async function connectWindow(){
 const controller=windowConnection=new AbortController();
 try{
   const response=await fetch('/window',{method:'POST',headers,body:'{}',signal:controller.signal});
   if(!response.ok)return;
   await response.arrayBuffer();
 }catch{}
 if(!controller.signal.aborted)setTimeout(()=>{if(!controller.signal.aborted)connectWindow()},200);
}
window.addEventListener('pagehide',()=>windowConnection.abort());
window.addEventListener('pageshow',e=>{if(e.persisted)connectWindow()});
connectWindow();
async function api(payload){
 const res=await fetch('/api',{method:'POST',headers,body:JSON.stringify(payload),signal:AbortSignal.timeout(12000)});
 if(!res.ok)throw Error();
 return res.json();
}
const types=['全部会话','群聊','联系人','未分类'];
const drafts=new Map(), cache=new Map(), meta=new Map();
const outbox=[];
let pages=[],paging='',chats=[],selected=null,current=null,demo=false,busy=false,
    problem='',filter=0,polling=false,signature='',railKey='',toastTimer;
const chat=()=>chats.find(c=>c.id===selected);
function details(id){
 if(!meta.has(id))meta.set(id,{type:3,pin:false});
 return meta.get(id);
}
function demoData(){
 const data=[
 ['周末徒步小队',1,[
   ['这周六要不要去走一下龙脊？看了下天气，晴天，温度也刚刚好。','林一','09:32','LV.12  群主'],
   ['可以！上次说的那条路线，全程大概要走多久？'],
   ['从土地湾出发，沿着山脊一路走到大浪湾，全程大约 8 公里。慢慢走，算上拍照和休息，预留 4 个小时就够了。','陈屿'],
   ['那我们几点集合？我想留点时间去海边坐坐。'],
   ['早上 9 点，筲箕湾地铁站 A3 出口见。出站一起坐巴士到起点，下午两点左右就能到海边了。','林一'],
   ['好，我带相机和野餐垫。'],
   ['我来带三明治和水果。山脊上没什么树荫，大家记得带帽子，多装一点水。🌿','许知夏']
 ]],
 ['陈屿',2,[['昨天那卷胶片洗出来了，海边那几张特别好看。',true],['发给我看看！'],['晚上整理好发你。',true]]],
 ['产品设计讨论组',1,[['新版交互稿放在共享文件夹了。','小北'],['收到，我下午看一下。']]],
 ['许知夏',2,[['周末的展览还有票，要一起去吗？',true]]],
 ['摄影与后期交流',1,[['这周的摄影主题是「光影」。','小川']]],
 ['文件传输助手',2,[['记得整理本周的会议笔记。']]],
 ['林一',2,[['下次试试日落时分去拍照吧。',true]]],
 ['游戏开发交流群',1,[['有人试过新的渲染管线吗？','阿泽']]],
 ['小北',2,[['中午见！',true]]],
 ['咖啡研究所',1,[['今天试了新豆子，果香很明显。','鹿鸣']]],
 ['家人群',1,[['周日回来吃饭。','妈妈']]],
 ['阿泽',2,[['文档已经更新了。',true]]]
 ];
 chats=data.map(([name,type,lines],id)=>{
   meta.set(id,{type,pin:id<2});
   cache.set(id,lines.map(([text,from,stamp,badge])=>({text,mine:!from,sender:typeof from==='string'?from:'',stamp,badge})));
   return {name,id};
 });
 selected=0;
}
function toast(msg){
 clearTimeout(toastTimer);
 $('toast').textContent=msg;$('toast').hidden=false;
 toastTimer=setTimeout(()=>$('toast').hidden=true,3600);
}
const dialog=document.querySelector('dialog');
function modal(title,...children){
 $('heading').textContent=title;
 $('content').replaceChildren(...children);
 if(!dialog.open)dialog.showModal();
}
$('close').onclick=()=>dialog.close();
dialog.onclick=e=>{if(e.target===dialog)dialog.close()};
const pop=$('pop');
function menu(anchor,actions,faces=false){
 pop.className=faces?'faces':'';
 pop.replaceChildren(...actions.map(([label,fn,i])=>button(label,()=>{pop.hidden=true;fn()},i)));
 pop.hidden=false;
 const r=anchor.getBoundingClientRect();
 pop.style.left=Math.max(6,Math.min(r.left,innerWidth-pop.offsetWidth-8))+'px';
 pop.style.top=(r.bottom+pop.offsetHeight+10>innerHeight?r.top-pop.offsetHeight-6:r.bottom+6)+'px';
}
document.addEventListener('pointerdown',e=>{if(!pop.contains(e.target))pop.hidden=true});
window.onresize=()=>pop.hidden=true;
document.addEventListener('keydown',e=>{
 if(e.key==='Escape')pop.hidden=true;
 if((e.ctrlKey||e.metaKey)&&e.key==='k'){e.preventDefault();search(false)}
});
function select(id){
 if(busy)return;
 revision++;polling=false;
 selected=id;signature='';
 pages=pages.filter(p=>p==='contacts'||p==='previous');
 $('input').value=drafts.get(id)||'';
 dialog.close();if(mobile.matches)collapse(true);
 if(!demo&&!problem&&current!==id&&chat())return runAction('open');
 render();refresh();
}
function row(c){
 const b=button('',()=>select(c.id));
 b.className='row'+(selected===c.id?' selected':'');
 b.title=c.name;
 b.dataset.key=c.id;
 b.append(node('span',c.name));
 if(details(c.id).type===1)b.prepend(icon('people'));
 return b;
}
function search(start){
 const q=node('input'),results=node('div','','results');
 q.placeholder='按会话名称搜索';
 q.oninput=()=>{
   const query=q.value.trim().toLowerCase();
   const found=chats.filter(c=>c.name.toLowerCase().includes(query));
   results.replaceChildren(...found.map(row));
   if(!found.length)results.append(node('p','没有匹配的最近会话'));
 };
 q.onkeydown=e=>{
   if(e.key==='Enter'&&!e.isComposing&&e.keyCode!==229){
     e.preventDefault();results.querySelector('button')?.click();
   }
 };
 q.oninput();modal(start?'选择最近会话':'搜索聊天',q,results);q.focus();
}
$('new').onclick=()=>search(true);
$('search').onclick=()=>search(false);
$('filter').onclick=()=>menu($('filter'),types.map((t,i)=>[t,()=>{filter=i;render()},filter===i?'check':null]));
function rail(){
 const key=JSON.stringify([chats,selected,filter,[...meta],pages]);
 if(key===railKey)return;
 railKey=key;
 $('filter').replaceChildren(icon('people'),types[filter]);
 const list=chats.filter(c=>!filter||details(c.id).type===filter);
 const rail=$('chats'),top=rail.scrollTop;rail.replaceChildren();
 if(pages.includes('previous'))rail.append(pageButton('previous','加载上方会话'));
 for(const pinned of [true,false]){
   const items=list.filter(c=>details(c.id).pin===pinned);
   if(items.length)rail.append(node('h3',pinned?'已置顶':'最近聊天'),...items.map(row));
 }
 if(!list.length)rail.append(node('h3',filter?'暂无此类会话':'暂无会话'));
 if(pages.includes('contacts'))rail.append(pageButton('contacts','加载更多会话'));
 rail.scrollTop=top;
}
function pin(){
 const d=details(selected);d.pin=!d.pin;render();
}
$('pin').onclick=pin;
function more(e){
 const d=details(selected);
 menu(e.currentTarget,[[d.pin?'取消置顶':'置顶会话',pin,'pin'],
 ...types.slice(1).map((t,i)=>['标记为'+t,()=>{d.type=i+1;filter=0;render()},d.type===i+1?'check':null]),
 ['复制会话名称',()=>copy(chat().name),'copy']]);
}
$('title').onclick=$('more').onclick=more;
function about(){
 modal('MimicQQ · 拟态QQ',node('p',demo?'演示模式使用虚构会话。所有操作只在本页生效。':
 '本机 QQ 桌面桥接\n仅采集当前会话已渲染的文字。QQ 标记为自己发送的消息显示在右侧，其余消息保持左侧显示。可在标题菜单手动标记群聊和联系人。'),
 node('p','置顶、分类和草稿只保留在本次页面中。切换 QQ 账号前请退出服务。'));
}
$('logo').onclick=about;
$('settings').onclick=()=>menu($('settings'),[
 [document.documentElement.classList.contains('dark')?'浅色模式':'深色模式',()=>document.documentElement.classList.toggle('dark'),'moon'],
 ['关于 MimicQQ',about,'info']
]);
async function copy(text){
 try{await navigator.clipboard.writeText(text);toast('已复制')}catch{toast('复制失败，请手动选择文本')}
}
const input=$('input'),scrollBox=$('scroll');
const toBottom=()=>{scrollBox.scrollTop=scrollBox.scrollHeight};
$('bottom').onclick=()=>pages.includes('latest')?loadPage('latest'):toBottom();
const nearBottom=()=>scrollBox.scrollHeight-scrollBox.scrollTop-scrollBox.clientHeight<80;
function updateBottom(){$('bottom').hidden=nearBottom()&&!pages.includes('latest')}
function pageButton(direction,label){
 const b=button(label,()=>loadPage(direction));
 b.className='page';b.dataset.page=direction;
 return b;
}
function anchor(box,selector){
 const top=box.getBoundingClientRect().top;
 const el=[...box.querySelectorAll(selector)].find(e=>e.getBoundingClientRect().bottom>top);
 if(!el)return ()=>{};
 const y=el.getBoundingClientRect().top;
 return ()=>{
   const same=box.querySelector('[data-key="'+el.dataset.key+'"]');
   if(same)box.scrollTop+=same.getBoundingClientRect().top-y;
 };
}
async function loadPage(direction){
 if(demo||busy||paging||problem||!pages.includes(direction))return;
 const id=selected,request=++revision;
 paging=direction;polling=false;
 const rail=$('chats'),contacts=['contacts','previous'].includes(direction);
 const box=contacts?rail:scrollBox;
 box.setAttribute('aria-busy','true');
 try{
   const state=await api({op:'page',direction,id});
   if(request!==revision||id!==selected)return;
   const restore=anchor(box,'[data-key]');
   applyState(state);render();
   if(direction==='latest')toBottom();else restore();
   updateBottom();
 }catch{
   if(request===revision)toast('暂时无法加载更多，请稍后再试。');
 }finally{
   paging='';box.removeAttribute('aria-busy');
 }
}
function watchEdges(box,up,down){
 let last=0;
 const check=delta=>{
   if(delta<0&&box.scrollTop<48)loadPage(up);
   if(delta>0&&box.scrollHeight-box.clientHeight-box.scrollTop<48)loadPage(down);
 };
 box.addEventListener('wheel',e=>check(e.deltaY),{passive:true});
 box.onscroll=()=>{
   if(box===scrollBox)updateBottom();
   const delta=box.scrollTop-last;
   last=box.scrollTop;
   if(box.scrollHeight>box.clientHeight+96)check(delta);
 };
}
watchEdges($('chats'),'previous','contacts');
watchEdges(scrollBox,'older','newer');
function editable(){return !!chat()&&!busy&&(demo||(!problem&&current===selected))}
function resize(){
 input.style.height='auto';input.style.height=input.scrollHeight+'px';
 const n=[...input.value].length;
 $('count').textContent=n>150?n+'/200':'';
 $('send').disabled=!editable()||!input.value.trim()||(!demo&&(n>200||/[\r\n\t]/.test(input.value)));
}
input.oninput=()=>{drafts.set(selected,input.value);resize()};
function insert(t){
 input.setRangeText(t,input.selectionStart,input.selectionEnd,'end');input.focus();input.oninput();
}
$('plus').onclick=()=>menu($('plus'),['收到，谢谢！','好的，稍等一下。','我晚点回复你。'].map(t=>[t,()=>insert(t)]));
$('emoji').onclick=()=>menu($('emoji'),[...'😀😂😊🥹🤔👍👏🙌🙏👋🎉✨🔥🌿☕'].map(t=>[t,()=>insert(t)]),true);
function message(m){
 const el=node('article','','message'+(m.mine?' mine':''));
 if(m.id!=null)el.dataset.key=m.id;
 if(m.badge)el.append(node('small',m.badge,'badge'));
 if(m.sender)el.append(node('div',m.sender,'sender'));
 if(m.text){
   const b=button('',()=>copy(m.text),'copy');b.title='复制正文';b.className='copy';
   el.append(node('div',m.text,'body'),b);
 }
 if(m.status)el.append(node('small',m.status,'delivery'));
 return m.stamp?[node('div',m.stamp,'stamp'),el]:[el];
}
function render(){
 rail();
 const c=chat(),d=details(selected),other=c&&!demo&&current!==selected;
 $('name').textContent=c?.name||'MimicQQ';
 for(const k of ['pin','more','title'])$(k).disabled=!c;
 $('pin').classList.toggle('on',d.pin);
 $('pin').title=d.pin?'取消置顶':'置顶会话';
 $('pin').setAttribute('aria-label',$('pin').title);
 $('mode').textContent=demo?'本地演示':problem?'连接异常':'已连接';
 const pending=outbox.filter(m=>m.chat===selected);
 const messages=[...(cache.get(selected)||[]),...pending];
 const key=JSON.stringify([selected,messages,problem,other,!!c,pages]);
 if(signature!==key){
   const bottom=!signature||(!paging&&nearBottom());
   const restore=anchor(scrollBox,'article');
   signature=key;
   const thread=$('thread');
   thread.replaceChildren(...messages.flatMap(message));
   if(pages.includes('older'))thread.prepend(pageButton('older','加载更早的消息'));
   if(pages.includes('newer'))thread.append(pageButton('newer','加载较新的消息'));
   if(!messages.length){
     const empty=node('div','','empty');
     empty.append(icon('logo'),node('h2',!c?'MimicQQ':c.name),
       node('p',problem||(busy?'正在打开会话…':!c?'从左侧选择一个会话':other?'该会话还没有可用的本地记录。':'暂无可显示的文字消息。')));
     if(problem)empty.append(button('重新连接',refresh));
     thread.append(empty);
   }
   if(bottom)toBottom();else restore();
   updateBottom();
 }
 const notice=$('notice');
 notice.replaceChildren();
 if(busy)notice.textContent='正在操作 QQ，请暂时不要打字或切换窗口。';
 else if(problem&&messages.length)notice.textContent='当前仅显示缓存。'+problem;
 else if(other&&!problem){
   notice.textContent=messages.length?'当前显示上次读取的记录。':'';
   const open=button('在 QQ 中打开该会话',()=>runAction('open'));
   open.className='open';notice.append(open);
 }
 input.disabled=!c||busy;
 for(const id of ['plus','emoji'])$(id).disabled=input.disabled;
 input.placeholder=!c?'等待选择会话':'给 '+c.name+' 发送消息';
 $('hint').textContent=demo?'演示模式 · 消息仅保留在当前页面':'仅支持单行纯文本，最多 200 字。发送前请核对会话。';
 resize();
}
function applyState(state){
 document.title=state.caption;
 chats=state.chats;current=state.current;problem=state.error;
 pages=state.pages;
 const known=new Set(chats.map(c=>c.id));
 for(const id of meta.keys())if(!known.has(id))meta.delete(id);
 if(selected===null)selected=current;
 // Keep small previews for recent conversations; full history stays on the server.
 for(const [id,rows] of cache){
   if(!known.has(id)||id===state.selected)cache.delete(id);
   else if(rows.length>40)cache.set(id,rows.slice(-40));
 }
 if(state.selected!==null)cache.set(state.selected,state.messages);
 while(cache.size>8)cache.delete(cache.keys().next().value);
 const echoes=state.messages.filter(m=>m.mine);
 const consumed=new Map();
 for(const entry of [...outbox]){
   if(entry.chat!==state.selected||entry.status==='发送中…')continue;
   entry.after=Math.max(entry.after,consumed.get(entry.text)||0);
   const match=echoes.findIndex(m=>m.id>entry.after&&m.text===entry.text);
   if(match>=0){
     consumed.set(entry.text,echoes[match].id);
     echoes.splice(match,1);
     outbox.splice(outbox.indexOf(entry),1);
   }else if(Date.now()-entry.started>10000)entry.status='未确认，请核对 QQ';
 }
}
let revision=0;
async function refresh(){
 if(demo||polling||busy||paging)return;
 const request=revision;
 polling=true;
 try{
   const state=await api({op:'state',id:selected,background:current!==null});
   if(request!==revision)return;
   if(state.demo){demo=true;demoData()}
   else applyState(state);
 }catch{
   if(request!==revision)return;
   current=null;problem='本地服务连接失败。请关闭页面并重新运行启动脚本。';
 }finally{
   if(request===revision){polling=false;render()}
 }
}
async function runAction(op){
 if(busy||!chat()||demo||problem)return;
 const id=selected,send=op==='send';
 if(send&&!editable())return;
 // Ignore snapshots requested before this action.
 revision++;polling=false;busy=true;
 let state,entry,reload=true;
 if(send){
   const rows=cache.get(id)||[];
   entry={chat:id,mine:true,text:input.value,status:'发送中…',started:Date.now(),
          after:Math.max(0,...rows.map(m=>m.id))};
   outbox.push(entry);
   if(outbox.length>30)outbox.shift();
   input.value='';resize();
 }
 render();
 if(send)toBottom();
 try{
   const result=await api(send?{op,id,text:entry.text}:{op,id});
   if(result.minimized)return;
   state=result.state;
   reload=!state||result.refresh;
   if(!result.ok&&result.problem){
     modal(send?'未发送':'未能切换会话',node('p',result.problem));
     return;
   }
   if(!result.ok)throw Error();
   if(send){
     entry.status='等待 QQ 同步';
     drafts.delete(id);
   }
 }catch{
   modal('请检查官方 QQ',node('p',send?'发送结果未确认，草稿已保留。请核对 QQ 聊天记录和草稿后再操作，避免重复发送。':'未能确认切换结果。请检查 QQ 窗口、会话标题和草稿。'));
 }finally{
   if(entry&&entry.status==='发送中…'){
     outbox.splice(outbox.indexOf(entry),1);
     input.value=entry.text;input.oninput();
   }
   busy=false;
   if(state)applyState(state);
   render();
   if(selected===id&&editable()&&!dialog.open&&document.hasFocus())input.focus();
   if(reload)void refresh();
 }
}
$('composer').onsubmit=e=>{
 e.preventDefault();
 if($('send').disabled)return;
 if(!demo)return runAction('send');
 cache.get(selected).push({mine:true,text:input.value});
 input.value='';input.oninput();render();toBottom();input.focus();
};
input.onkeydown=e=>{
 if(e.key==='Enter'&&!e.isComposing&&e.keyCode!==229&&(!demo||!e.shiftKey)){
   e.preventDefault();
   if(!e.repeat&&!e.shiftKey)$('composer').requestSubmit();
 }
};
refresh().then(()=>{
 if(!demo)setInterval(()=>{if(!document.hidden&&!dialog.open)refresh()},1300);
});
