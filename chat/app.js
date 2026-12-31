'use strict';
const $ = id => document.getElementById(id);
const paths = {
 image:'M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Z M3 17l5-5 4 4 4-5 5 5 M10 8a1.5 1.5 0 1 1-3 0 1.5 1.5 0 0 1 3 0',
 file:'M21 11 12 20a6 6 0 0 1-8.5-8.5L13 2a4 4 0 0 1 5.7 5.7l-9.5 9.5a2 2 0 0 1-2.8-2.8L15 6',
 panel:'M5 3.5h14A2 2 0 0 1 21 5.5v13a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-13a2 2 0 0 1 2-2 M9 4v16',
 search:'M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0 M16 16l5 5',
 people:'M15 20v-1a6 5 0 0 0-12 0v1 M12.5 7.5a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0 M16 4a3.6 3.6 0 0 1 0 7 M17 14q5 1 4 6',
 more:'M5 12h.3M12 12h.3M19 12h.3', down:'M6 9l6 6 6-6',
 pin:'M14 3l7 7-2 1-5 4-1 5-9-9 5-1 4-5Z M9 15l-6 6',
 arrow:'M12 20V4m-7 7 7-7 7 7',plus:'M4 12h16M12 4v16',
 smile:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M8 14q4 5 8 0M9 9h.2M15 9h.2',
 copy:'M9 8h10q2 0 2 2v9q0 2-2 2H9q-2 0-2-2v-9q0-2 2-2M16 5q0-2-2-2H5q-2 0-2 2v9q0 2 1 2',
 reply:'M10 5 3 11l7 6v-4c6 0 9 2 11 6-1-8-5-10-11-10Z',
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
let pages=[],paging='',chats=[],selected=null,current=null,busy=false,
    problem='',filter=0,polling=false,signature='',railKey='';
const chat=()=>chats.find(c=>c.id===selected);
function details(id){
 if(!meta.has(id))meta.set(id,{type:3,pin:false});
 return meta.get(id);
}
// Keep the send warning with its draft, even across polling and chat switches.
const sendProblems=new Map();
const unconfirmed='发送结果未确认，草稿已保留。请按 Ctrl+Alt+Q 核对 QQ 输入框和聊天记录，避免重发。';
let brief='',briefTimer;
function updateFeedback(){
 const text=brief||sendProblems.get(selected)||'';
 if($('feedbackText').textContent!==text)$('feedbackText').textContent=text;
 $('dismissFeedback').hidden=!text||!!brief;
}
function briefError(text=''){
 clearTimeout(briefTimer);
 brief=text;
 updateFeedback();
 if(text)briefTimer=setTimeout(()=>briefError(),4000);
}
$('dismissFeedback').onclick=()=>{sendProblems.delete(selected);updateFeedback()};
const dialog=document.querySelector('dialog');
function modal(title,...children){
 hidePreview();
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
 if((e.ctrlKey||e.metaKey)&&e.key==='k'){e.preventDefault();search()}
});
function select(id){
 if(busy)return;
 revision++;polling=false;
 selected=id;signature='';
 briefError();
 pages=pages.filter(p=>p==='contacts'||p==='previous');
 $('input').value=drafts.get(id)||'';
 dialog.close();if(mobile.matches)collapse(true);
 if(!problem&&current!==id&&chat())return runAction('open');
 render();refresh();
}
function row(c){
 const b=button('',()=>select(c.id));
 b.className='row'+(selected===c.id?' selected':'');
 b.title=c.name;
 b.dataset.key=c.id;
 b.append(node('span',c.name));
 if(Number.isInteger(c.unread)&&c.unread>0){
   const count=c.unread>99?'99+':String(c.unread);
   b.append(node('span',count,'unread'));
   b.setAttribute('aria-label',c.name+'，'+(c.unread>99?'超过 99':count)+' 条未读消息');
 }
 if(details(c.id).type===1)b.prepend(icon('people'));
 return b;
}
function search(){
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
 q.oninput();modal('搜索聊天',q,results);q.focus();
}
$('search').onclick=search;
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
 modal('MimicQQ · 拟态QQ',node('p',
 '本机 QQ 桌面桥接\n点击 [图片] 或 [视频] 可调用 QQ 查看。QQ 可能先下载视频，播放时可能有声音。发送附件时会在本机暂存副本。QQ 标记为自己发送的消息显示在右侧，其余消息保持左侧显示。可在标题菜单手动标记群聊和联系人。'),
 node('p','置顶、分类和草稿只保留在本次页面中。切换 QQ 账号前请退出服务。'));
}
$('logo').onclick=about;
$('settings').onclick=()=>menu($('settings'),[
 [document.documentElement.classList.contains('dark')?'浅色模式':'深色模式',()=>document.documentElement.classList.toggle('dark'),'moon'],
 ['关于 MimicQQ',about,'info']
]);
async function copy(text,b){
 const id=selected;
 try{
   await navigator.clipboard.writeText(text);
   if(b){
     const check=icon('check');
     b.replaceChildren(check);
     setTimeout(()=>check.replaceWith(icon('copy')),1200);
   }
 }catch{if(selected===id)briefError('复制失败，请手动选择文本。')}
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
 if(busy||paging||problem||!pages.includes(direction))return;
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
   if(request===revision)briefError('暂时无法加载更多，请稍后再试。');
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
function editable(){return !busy&&!problem&&current===selected&&!!chat()}
const attachments=new Map();
const replies=new Map();
const textReplyOnly='引用回复暂时只支持发送文字，请先移除附件或取消回复。';
function chooseReply(m,body){
 if(!editable())return;
 if(attachments.has(selected))return briefError(textReplyOnly);
 briefError();
 const author=m.sender||(m.mine?'我':'');
 replies.set(selected,{id:m.id,label:'回复'+(author?' '+author:'')+' · '+body});
 resize();input.focus();
}
$('cancelReply').append(icon('x'));
$('cancelReply').onclick=()=>{
 if(busy)return;
 replies.delete(selected);
 briefError();resize();input.focus();
};
const imageName=/\.(png|jpe?g|gif|bmp|webp)$/i;
function attach(id,files,kind){
 if(busy||id==null||id!==selected||!files.length)return;
 if(replies.has(id))return briefError(textReplyOnly);
 const previous=attachments.get(id)||[];
 if(previous.length+files.length>20)return briefError('一次最多添加 20 张图片。');
 const added=Array.from(files,file=>({file,kind:kind||(imageName.test(file.name)?'image':'file'),
   source:kind?'picker':'paste'}));
 const items=previous.concat(added);
 if(items.length>1&&items.some(it=>it.kind!=='image'))return briefError('普通文件请单独发送，已有草稿已保留。');
 if(added.some(it=>it.kind==='image'&&!imageName.test(it.file.name)))return briefError('该格式请使用文件按钮发送。');
 if(added.some(it=>!it.file.size)||items.reduce((sum,it)=>sum+it.file.size,0)>100*1024*1024)
   return briefError('附件不能为空，合计不能超过 100 MB。');
 briefError();
 attachments.set(id,items);
 resize();input.focus();
 $('attachment').scrollTop=$('attachment').scrollHeight;
}
for(const kind of ['image','file']){
 const picker=$(kind+'Picker');
 $(kind==='image'?'addImage':'addFile').onclick=()=>{
   const id=selected;
   picker.value='';
   picker.onchange=()=>{attach(id,picker.files,kind);picker.value=''};
   picker.click();
 };
}
input.onpaste=e=>{
 const data=e.clipboardData;
 if(!data||!data.types.includes('Files')&&!data.files.length)return;
 e.preventDefault();
 if(!data.files.length)return briefError('浏览器未提供文件，请使用附件按钮。');
 attach(selected,data.files);
};
let shownAttachments;
function showAttachment(items){
 const list=$('attachment');
 list.hidden=!items;
 $('send').title=items?(input.value?'一起发送附件和文字':'发送附件'):replies.has(selected)?'发送回复':'发送消息';
 $('send').setAttribute('aria-label',$('send').title);
 if(shownAttachments!==items){
   shownAttachments=items;
   list.replaceChildren(...(items||[]).map(({file,kind},index)=>{
     const chip=node('div','','attachmentItem');
     const label=items.length>1?'[图片 '+(index+1)+'] ':kind==='image'?'[图片] ':'[文件] ';
     const name=node('span',label+file.name,'attachmentName');
     name.title=file.name;
     const size=file.size<1048576?Math.ceil(file.size/1024)+' KB':(file.size/1048576).toFixed(1)+' MB';
     const remove=button('',()=>{
       if(busy||attachments.get(selected)!==items)return;
       const rest=items.filter((_,i)=>i!==index);
       if(rest.length)attachments.set(selected,rest);else attachments.delete(selected);
       briefError();
       resize();input.focus();
     },'x');
     remove.type='button';remove.className='removeAttachment';
     remove.title='移除'+label+file.name;remove.setAttribute('aria-label',remove.title);
     chip.append(name,node('small',size),remove);
     return chip;
   }));
 }
 for(const button of list.querySelectorAll('button'))button.disabled=busy;
}
function resize(){
 const item=attachments.get(selected);
 const reply=replies.get(selected);
 $('replyPreview').hidden=!reply;
 $('replyLabel').textContent=reply?.label||'';
 $('cancelReply').disabled=busy;
 $('addImage').disabled=$('addFile').disabled=input.disabled||!!reply;
 showAttachment(item);
 input.style.height='auto';input.style.height=input.scrollHeight+'px';
 const n=[...input.value].length;
 const invalid=/[\x00-\x09\x0b-\x1f\x7f-\x9f\ufffc]/.test(input.value);
 $('count').textContent=invalid?'包含不支持的字符':n>150?n+'/200':'';
 $('send').disabled=!editable()||(!item&&!input.value.trim())||n>200||invalid;
}
input.oninput=()=>{drafts.set(selected,input.value);resize()};
function insert(t){
 input.setRangeText(t,input.selectionStart,input.selectionEnd,'end');input.focus();input.oninput();
}
$('plus').onclick=()=>menu($('plus'),['收到，谢谢！','好的，稍等一下。','我晚点回复你。'].map(t=>[t,()=>insert(t)]));
$('emoji').onclick=()=>menu($('emoji'),[...'😀😂😊🥹🤔👍👏🙌🙏👋🎉✨🔥🌿☕'].map(t=>[t,()=>insert(t)]),true);
const preview=$('mediaPreview');
let hover;
function hidePreview(){
 if(!hover)return;
 clearTimeout(hover.timer);
 hover=null;
 preview.hidden=true;
 preview.width=0;
}
function positionPreview(button){
 const r=button.getBoundingClientRect(),w=preview.offsetWidth,h=preview.offsetHeight;
 const gap=10;
 let x=r.right+gap,y=(r.top+r.bottom-h)/2;
 if(x+w>innerWidth-gap){
   x=r.left-gap-w;
   if(x<gap){
     x=(r.left+r.right-w)/2;
     y=r.top>=h+2*gap?r.top-gap-h:r.bottom+gap;
   }
 }
 preview.style.left=Math.max(gap,Math.min(x,innerWidth-w-gap))+'px';
 preview.style.top=Math.max(gap,Math.min(y,innerHeight-h-gap))+'px';
}
function schedulePreview(button,kind,message,index){
 hidePreview();
 const id=selected,request=hover={};
 const active=()=>hover===request&&selected===id&&editable()&&!dialog.open&&
   document.hasFocus()&&button.isConnected&&button.matches(':hover');
 request.timer=setTimeout(async function fetchPreview(){
   if(!active())return;
   // Don't lose a stationary hover while QQ is still fetching the previous page.
   if(paging){request.timer=setTimeout(fetchPreview,100);return}
   try{
     const result=await api({op:'thumbnail',kind,id,message,index});
     if(!active()||!result.ok)return;
     const bytes=Uint8Array.from(atob(result.jpeg),c=>c.charCodeAt(0));
     const bitmap=await createImageBitmap(new Blob([bytes],{type:'image/jpeg'}));
     try{
       if(!active())return;
       preview.width=bitmap.width;
       preview.height=bitmap.height;
       preview.getContext('2d').drawImage(bitmap,0,0);
       preview.hidden=false;
       positionPreview(button);
     }finally{bitmap.close()}
   }catch{
     // Unavailable or stale previews leave the ordinary clickable label intact.
     if(hover===request)hidePreview();
   }
 },400);
}
for(const event of ['blur','resize','pagehide'])window.addEventListener(event,hidePreview);
document.addEventListener('scroll',hidePreview,true);
document.addEventListener('pointerdown',hidePreview,true);
document.addEventListener('visibilitychange',hidePreview);
document.addEventListener('keydown',hidePreview);
async function viewMedia(op,message,index){
 hidePreview();
 if(busy||paging)return;
 if(!editable())return briefError('请先在 QQ 中打开当前会话。');
 briefError();
 revision++;polling=false;busy=true;render();
 try{
   const result=await api({op,id:selected,message,index});
   if(!result.ok)briefError(result.problem||'未确认 QQ 是否已打开该消息。');
 }catch{
   briefError('无法确认是否已打开，请检查 QQ。');
 }finally{
   busy=false;render();void refresh();
 }
}
function message(m){
 const el=node('article','','message'+(m.mine?' mine':''));
 if(m.id!=null)el.dataset.key=m.id;
 if(m.badge||m.sender){
   const author=node('div','','author');
   if(m.badge)author.append(node('small',m.badge,'badge'));
   if(m.sender)author.append(node('span',m.sender,'sender'));
   author.title=[m.badge,m.sender].filter(Boolean).join(' ');
   el.append(author);
 }
 if(m.parts){
   const body=node('div','','body');
   const split=Number.isInteger(m.quoteCount)&&m.quoteCount>0&&m.quoteCount<m.parts.length;
   let line=body;
   if(split){
     line=node('div','','quote');
     body.append(line);
   }
   for(const [i,part] of m.parts.entries()){
     if(split&&i===m.quoteCount){
       line=node('div','','replyText');
       body.append(line);
     }
     if(line.lastChild&&!line.lastChild.textContent.endsWith('\n')&&
        !(typeof part==='string'&&part.startsWith('\n')))line.append(' ');
     if(typeof part==='string'){line.append(part);continue}
     const video=typeof part==='object'&&Number.isInteger(part?.video);
     const kind=video?'video':'picture',index=video?part.video:part;
     if(!Number.isInteger(index)||index<0)continue;
     const media=button(video?'[视频]':'[图片]',()=>viewMedia(kind,m.id,index));
     media.className=kind;
     media.setAttribute('aria-label',video?'[视频] 点击用 QQ 播放，可能先下载并发出声音':'[图片] 用 QQ 图片查看器打开');
     media.onpointerenter=e=>{
       if(e.pointerType==='mouse'&&!e.buttons)schedulePreview(media,kind,m.id,index);
     };
     media.onpointerleave=hidePreview;
     line.append(media);
   }
   el.append(body);
 }else if(m.text)el.append(node('div',m.text,'body'));
 if(m.id!=null){
   const actions=node('div','','messageActions');
   if(m.text){
     const b=button('',()=>copy(m.text,b),'copy');b.title='复制正文';b.className='copy';
     b.setAttribute('aria-label',b.title);actions.append(b);
   }
   const body=el.querySelector('.body');
   if(body&&!(m.preview&&/^\[(系统提示|消息暂时无法读取|未识别消息)\]/.test(m.text))){
     const reply=button('',()=>chooseReply(m,(body.querySelector('.replyText')||body).textContent),'reply');
     reply.className='reply';reply.title='回复';reply.setAttribute('aria-label','回复');
     actions.append(reply);
   }
   if(actions.childElementCount)el.append(actions);
 }
 if(m.status)el.append(node('small',m.status,'delivery'));
 return m.stamp?[node('div',m.stamp,'stamp'),el]:[el];
}
function render(){
 rail();
 const c=chat(),d=details(selected),other=c&&current!==selected;
 $('name').textContent=c?.name||'MimicQQ';
 for(const k of ['pin','more','title'])$(k).disabled=!c;
 $('pin').classList.toggle('on',d.pin);
 $('pin').title=d.pin?'取消置顶':'置顶会话';
 $('pin').setAttribute('aria-label',$('pin').title);
 $('mode').textContent=problem?'连接异常':'已连接';
 const pending=outbox.filter(m=>m.chat===selected);
 const messages=[...(cache.get(selected)||[]),...pending];
 const key=JSON.stringify([selected,messages,problem,other,!!c,pages,busy&&!messages.length]);
 if(signature!==key||!editable())hidePreview();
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
       node('p',problem||(busy?'正在打开会话…':!c?'从会话列表选择一个聊天':other?'该会话还没有可用的本地记录。':'暂无消息。')));
     if(problem)empty.append(button('重新连接',refresh));
      else if(!c&&chats.length)empty.append(button('搜索会话',search));
     thread.append(empty);
   }
   if(bottom)toBottom();else restore();
   updateBottom();
 }
 const notice=$('notice');
 notice.replaceChildren();
 if(problem&&messages.length)notice.textContent='当前仅显示缓存。'+problem;
 else if(other&&!problem&&!busy){
   const open=button('在 QQ 中打开该会话',()=>runAction('open'));
   open.className='open';notice.append(open);
 }
 input.disabled=!c||busy;
 const canReply=editable();
 for(const b of document.querySelectorAll('.messageActions .reply'))b.disabled=!canReply;
 for(const id of ['plus','emoji'])$(id).disabled=input.disabled;
 input.placeholder=!c?'等待选择会话':'给 '+c.name+' 发送消息';
 updateFeedback();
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
 const echoes=state.messages.filter(m=>m.mine&&!m.parts&&!m.preview);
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
 if(polling||busy||paging)return;
 const request=revision;
 polling=true;
 try{
   const state=await api({op:'state',id:selected,background:current!==null});
   if(request!==revision)return;
   applyState(state);
 }catch{
   if(request!==revision)return;
   current=null;problem='本地服务连接失败。请关闭页面并重新运行启动脚本。';
 }finally{
   if(request===revision){polling=false;render()}
 }
}
async function runAction(op){
 if(busy||!chat()||problem)return;
 const id=selected,send=op==='send';
 if(send&&current!==id)return;
 const items=send&&attachments.get(id);
 const reply=send&&replies.get(id);
 if(items&&reply)return briefError(textReplyOnly);
 if(send)sendProblems.delete(id);
 briefError();
 // Ignore snapshots requested before this action.
 revision++;polling=false;busy=true;
 let state,entry,reload=true;
 // Only plain text has an optimistic bubble. QQ renders the native quote.
 if(send&&!items&&!reply){
   const rows=cache.get(id)||[];
   entry={chat:id,mine:true,text:input.value,status:'发送中…',started:Date.now(),
          after:Math.max(0,...rows.map(m=>m.id))};
   outbox.push(entry);
   if(outbox.length>30)outbox.shift();
   input.value='';
 }
 render();
 if(entry)toBottom();
 try{
   const result=reply?await api({op:'reply',id,message:reply.id,text:input.value}):
     items?await uploadAttachments(id,items):await api(entry?{op,id,text:entry.text}:{op,id});
   if(result.minimized)return;
   state=result.state;
   reload=!state||result.refresh;
   if(!result.ok&&result.problem){
     if(send)sendProblems.set(id,result.problem);
     else if(result.problem!==state?.error)briefError(result.problem);
     return;
   }
   if(!result.ok)throw Error();
   if(send)drafts.delete(id);
   if(entry)entry.status='等待 QQ 同步';
   if(items||reply){
     replies.delete(id);
     attachments.delete(id);
     input.value='';
     toBottom();
   }
 }catch{
   if(send)sendProblems.set(id,unconfirmed);
   else briefError('切换结果未确认，请核对 QQ 当前会话和草稿。');
 }finally{
   if(entry&&entry.status==='发送中…'){
     outbox.splice(outbox.indexOf(entry),1);
     input.value=entry.text;input.oninput();
   }
   busy=false;
   if(state)applyState(state);
   render();
   if(selected===id&&editable()&&!sendProblems.has(id)&&!dialog.open&&document.hasFocus())input.focus();
   if(reload)void refresh();
 }
}
async function uploadAttachments(id,items){
 const {file,kind,source}=items[0];
 const caption=new TextEncoder().encode(input.value);
 const batch=items.length>1;
 const manifest=batch?new TextEncoder().encode(JSON.stringify(items.map(({file})=>[file.name,file.size]))):null;
 const body=batch?new Blob([caption,manifest,...items.map(it=>it.file)]):caption.length?new Blob([caption,file]):file;
 const response=await fetch('/attachment',{method:'POST',body,
   headers:{Authorization:headers.Authorization,
     'Content-Type':batch?'application/x-mimicqq-images':caption.length?'application/x-mimicqq-mixed':'application/octet-stream',
     'X-Text-Bytes':String(caption.length),
     'X-Chat':String(id),'X-Kind':kind,'X-Source':batch?'paste':source,
     ...(batch?{'X-Manifest-Bytes':String(manifest.length)}:{'X-Name':encodeURIComponent(file.name)})}});
 return response.json();
}
$('composer').onsubmit=e=>{
 e.preventDefault();
 if($('send').disabled)return;
 runAction('send');
};
input.onkeydown=e=>{
 if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing&&e.keyCode!==229){
   e.preventDefault();
   if(!e.repeat)$('composer').requestSubmit();
 }
};
refresh().then(()=>{
 const poll=()=>{if(!document.hidden&&!dialog.open)refresh()};
 setInterval(poll,1300);
 document.addEventListener('visibilitychange',poll);
});
