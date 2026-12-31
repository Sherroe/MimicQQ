// Run with Node and Playwright. All requests are intercepted, no QQ connection.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const path=require('node:path');
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));

(async()=>{
 const browser=await chromium.launch({channel:'msedge',headless:true});
 try{
   const page=await browser.newPage();
   page.setDefaultTimeout(3500);
   const errors=[];
   page.on('pageerror',err=>errors.push(err.message));
   let current=1,sends=0,opens=0,count=0,unread=0;
   const multiline='第一行\n\n  第二行 🙂';
   const pictures=[],videos=[],attachments=[],batches=[];
   const thumbnails=[],replies=[];
   let jpeg,releasePreview,historyEnabled=false,finishPage;
   const state=id=>({
     current,selected:id,caption:'MimicQQ test',pages:historyEnabled?['older']:[],error:'',
     chats:[{id:1,name:'First',unread:0},{id:2,name:'Second'.repeat(15),unread}],
     messages:[{id,text:'cached '+id},{id:9,text:'mixed',parts:[0,'mixed',1]},
       {id:10,text:'[图片]'},{id:11,text:'',badge:'LV.12 群主',sender:'Video author',parts:[{video:0}]},{id:12,text:'[视频]'},
       {id:13,text:'[未识别消息]',preview:true},{id:14,text:'[文件] <test>.txt',preview:true},
       ...(historyEnabled?[{id:15,text:'[文件] clip.mp4 3 MB',stamp:'12:35',sender:'群昵称',
         preview:true,parts:['[文件]',{video:0},'clip.mp4','3 MB']},
         {id:16,text:'[小程序] 示例卡片',preview:true,badge:'LV.8 成员',sender:'卡片发送者'},
         {id:17,text:'[引用] Alice Hi @Bob @Alice Thanks',preview:true,quoteCount:3,
          parts:['[引用]','Alice','Hi @Bob','@Alice','Thanks']},
         {id:18,text:'[引用] Bob Hello',preview:true,mine:true,quoteCount:3,
          parts:['[引用]','Bob','Hello',0,'OK']}]:[]),
       ...Array.from({length:id===1?count:0},
       (_,i)=>({id:50+i,mine:true,text:multiline,badge:'LV.8 成员',sender:i?'长昵称'.repeat(36):'我'}))]
   });
   await page.route('**/*',async route=>{
     const url=new URL(route.request().url());
     if(url.pathname==='/window')return route.fulfill({status:403});
     if(url.pathname==='/attachment'){
       const req=route.request(),h=req.headers();
       const length=Number(h['x-text-bytes']),data=req.postDataBuffer();
       if(h['content-type']==='application/x-mimicqq-images'){
         const end=length+Number(h['x-manifest-bytes']);
         const items=JSON.parse(data.subarray(length,end).toString());
         batches.push([h['x-chat'],h['x-kind'],h['x-source'],data.subarray(0,length).toString(),items,data.subarray(end).toString()]);
         return route.fulfill({json:batches.length===1?{ok:false,problem:'图文不匹配，未点击发送。'}:{ok:true}});
       }
       assert.equal(h['content-type'],length?'application/x-mimicqq-mixed':'application/octet-stream');
       attachments.push([h['x-chat'],h['x-kind'],h['x-source'],decodeURIComponent(h['x-name']),
                         data.subarray(0,length).toString(),data.subarray(length).toString(),h.authorization]);
       return route.fulfill({json:{ok:attachments.length!==2}});
     }
     if(url.pathname==='/api'){
       const {id,op}=route.request().postDataJSON();
       if(op==='page'){
         await new Promise(resolve=>finishPage=resolve);
         return route.fulfill({json:state(id)});
       }
       if(op==='thumbnail'){
         thumbnails.push(route.request().postDataJSON());
         if(thumbnails.length===1)await new Promise(resolve=>releasePreview=resolve);
         return route.fulfill({json:thumbnails.length===3?{ok:false}:{ok:true,jpeg}});
       }
       if(op==='video'){
         videos.push(route.request().postDataJSON());
         return route.fulfill({json:{ok:true}});
       }
       if(op==='picture'){
         pictures.push(route.request().postDataJSON());
         if(pictures.length===1)return route.fulfill({json:{ok:false,problem:'图片已过期'}});
         return route.fulfill({json:{ok:true}});
       }
       if(op==='open'){
         opens++;
         await sleep(400);
         if(opens===3)return route.fulfill({json:{ok:false,problem:'blocked'}});
         current=id;
         return route.fulfill({json:{ok:true,state:state(id),refresh:true}});
       }
       if(op==='reply'){
         replies.push(route.request().postDataJSON());
         return route.fulfill({json:replies.length===1?{ok:false,problem:'原消息已变化'}:{ok:true}});
       }
       if(op==='send'){
         sends++;
         assert.equal(route.request().postDataJSON().text,sends===3?'uncertain\n草稿':multiline);
         await sleep(400);
         if(sends===3)return route.fulfill({status:409});
         count=sends-1;
         return route.fulfill({json:{ok:true}});
       }
       if(current===null)return route.fulfill({json:{...state(null),messages:[],pages:[]}});
       return route.fulfill({json:state(id??current)});
     }
     if(['/','/style.css','/app.js'].includes(url.pathname)){
       return route.fulfill({path:path.join(__dirname,'../chat',url.pathname==='/'?'index.html':url.pathname.slice(1))});
     }
     return route.abort();
   });
   await page.goto('http://localhost/#test');
   const click=id=>page.locator('.row[data-key="'+id+'"]').click();
   const ready=()=>page.waitForSelector('#input:enabled');
   const feedback=async expected=>{
     await ready();
     assert.equal(await page.locator('dialog[open],#toast').count(),0);
     assert.match(await page.textContent('#feedbackText'),expected);
   };
   await ready();
   const badge=page.locator('#chats [data-key="2"] .unread');
   assert.equal(await page.locator('#chats .unread').count(),0);
   await page.fill('#input','keep draft');
   unread=3;
   await badge.waitFor({state:'visible'});
   assert.equal(await badge.textContent(),'3');
   assert(await page.locator('#input').evaluate(el=>document.activeElement===el));
   assert.equal(await page.inputValue('#input'),'keep draft');
   await feedback(/^$/);
   unread=130;
   await page.waitForFunction(()=>document.querySelector('#chats .unread')?.textContent==='99+');
   assert(await badge.evaluate(el=>{
     const row=el.parentElement.getBoundingClientRect(),box=el.getBoundingClientRect();
     const name=el.previousElementSibling;
     return box.right<row.right&&row.right-box.right<15&&name.scrollWidth>name.clientWidth&&
       name.getBoundingClientRect().right<box.left&&el.clientWidth===el.scrollWidth;
   }));
   await page.keyboard.press('Control+k');
   assert.equal(await page.textContent('dialog[open] #heading'),'搜索聊天');
   assert.equal(await page.textContent('dialog[open] .unread'),'99+');
   await page.keyboard.press('Escape');
   unread=0;
   await badge.waitFor({state:'detached'});
   assert.equal(opens,0);
   await feedback(/^$/);
   await page.click('#logo');
   assert.equal(await page.textContent('dialog[open] #heading'),'MimicQQ · 拟态QQ');
   await page.click('#close');
   await feedback(/^$/);
   // Mock the clipboard inside the test page, including the denied case.
   await page.evaluate(()=>Object.defineProperty(navigator,'clipboard',{
     value:{writeText:async()=>{throw Error()}}
   }));
   const copy=page.locator('article[data-key="1"] .copy');
   const copyIcon=await copy.innerHTML();
   await copy.evaluate(b=>b.click());
   await feedback(/复制失败/);
   await page.waitForSelector('#feedbackText:empty',{state:'attached',timeout:5500});
   await page.evaluate(()=>navigator.clipboard.writeText=async()=>{});
   await copy.evaluate(b=>b.click());
   assert.notEqual(await copy.innerHTML(),copyIcon);
   await feedback(/^$/);
   await page.waitForFunction(html=>document.querySelector('article[data-key="1"] .copy').innerHTML===html,copyIcon);
   await page.fill('#input','draft');
   async function choose(button,name,mimeType){
     const waiting=page.waitForEvent('filechooser');
     await page.click(button);
     await (await waiting).setFiles({name,mimeType,buffer:Buffer.from('sample')});
   }
   async function paste(name,type){
     return page.locator('#input').evaluate((input,{name,type})=>{
       const data=new DataTransfer();
       data.setData('text/plain','ignore when file present');
       for(const fileName of Array.isArray(name)?name:[name]){
         if(fileName)data.items.add(new File(['data'],fileName,{type}));
       }
       return input.dispatchEvent(new ClipboardEvent('paste',{clipboardData:data,cancelable:true}));
     },{name,type});
   }
   await choose('#addImage','photo.png','image/png');
   assert.equal(await page.textContent('.attachmentName'),'[图片] photo.png');
   await page.click('.removeAttachment');
   assert(await page.isHidden('#attachment'));
   await choose('#addFile','图片.gif','image/gif');
   assert.equal(await page.textContent('.attachmentName'),'[文件] 图片.gif');
   assert.equal(attachments.length,0);
   await page.click('#send');
   await ready();
   assert.deepEqual(attachments,[['1','file','picker','图片.gif','draft','sample','Bearer test']]);
   await feedback(/^$/);
   assert.equal(await page.inputValue('#input'),'');
   assert.equal(await paste('',''),true);
   assert.equal(await paste('image.png','image/png'),false);
   assert.equal(await page.textContent('.attachmentName'),'[图片] image.png');
   await page.fill('#input','x'.repeat(201));
   assert(await page.isDisabled('#send'));
   await page.fill('#input','a\tb');
   assert(await page.isDisabled('#send'));
   await page.fill('#input','a\n'+'b'.repeat(198));
   assert(await page.isEnabled('#send'));
   await page.press('#input','Shift+Enter');
   assert(await page.isDisabled('#send'));
   const caption=' 图文 🙂\n\n + 100% ';
   await page.fill('#input',caption);
   await page.press('#input','Enter');
   await feedback(/发送结果未确认/);
   assert(await page.isVisible('#attachment'));
   assert.equal(await page.inputValue('#input'),caption);
   await page.click('#dismissFeedback');
   await feedback(/^$/);
   assert.equal(attachments.length,2);
   assert.deepEqual(attachments[1],['1','image','paste','image.png',caption,'data','Bearer test']);
   await page.click('#send');
   await ready();
   assert.deepEqual(attachments[2],attachments[1]);
   assert(await page.isHidden('#attachment'));
   assert.equal(await page.inputValue('#input'),'');
   assert.equal(sends,0);
   assert.equal(await paste('文档 1.pdf','application/pdf'),false);
   assert.equal(await page.textContent('.attachmentName'),'[文件] 文档 1.pdf');
   assert.equal(await page.locator('article[data-key="13"] .body').textContent(),'[未识别消息]');
   assert.equal(await page.locator('article[data-key="14"] .body').textContent(),'[文件] <test>.txt');
   assert.equal(await page.locator('article[data-key="14"] .body button').count(),0);
   assert.deepEqual(await page.locator('.picture').allTextContents(),['[图片]','[图片]']);
   const preview=page.locator('#mediaPreview');
   const photos=page.locator('.picture');
   jpeg=await page.evaluate(()=>{
     const c=document.createElement('canvas');
     c.width=160;c.height=320;
     const g=c.getContext('2d');
     g.fillStyle='red';g.fillRect(0,0,160,320);
     return c.toDataURL('image/jpeg').split(',')[1];
   });
   assert.equal(await page.locator('#thread canvas,#thread img').count(),0);
   assert(await preview.isHidden());
   await photos.first().hover();
   await page.mouse.move(2,2);
   await sleep(470);
   assert.equal(thumbnails.length,0);
   await photos.first().hover();
   for(let n=0;n<40&&!releasePreview;n++)await sleep(50);
   assert(releasePreview);
   await page.mouse.move(2,2);
   releasePreview();
   await sleep(150);
   assert(await preview.isHidden());
   await photos.nth(1).hover();
   await preview.waitFor({state:'visible'});
   assert.deepEqual(thumbnails,[0,1].map(index=>({op:'thumbnail',kind:'picture',id:1,message:9,index})));
   assert.equal(pictures.length,0);
   assert(await preview.evaluate(c=>{
     const r=c.getBoundingClientRect();
     return c.getContext('2d').getImageData(1,1,1,1).data[0]>240&&
       r.left>=0&&r.right<=innerWidth&&r.bottom<=innerHeight&&r.top>=0&&
       Math.abs((r.width-6)/(r.height-6)-0.5)<0.01&&getComputedStyle(c).pointerEvents==='none';
   }));
   await page.mouse.move(2,2);
   assert(await preview.isHidden());
   assert.equal(await preview.evaluate(c=>c.width),0);
   await photos.first().hover();
   await sleep(540);
   assert.equal(thumbnails.length,3);
   assert(await preview.isHidden());
   await feedback(/^$/);
   await photos.nth(1).hover();
   await preview.waitFor({state:'visible'});
   await page.locator('.picture').nth(1).click();
   assert(await preview.isHidden());
   await ready();
   assert.deepEqual(pictures,[{op:'picture',id:1,message:9,index:1}]);
   await feedback(/图片已过期/);
   await page.locator('.picture').nth(1).click();
   await ready();
   assert.equal(pictures.length,2);
   await feedback(/^$/);
   assert.deepEqual(pictures[1],pictures[0]);
   assert.deepEqual(await page.locator('button.video').allTextContents(),['[视频]']);
   assert.equal(await page.locator('article:has(button.video) .sender').textContent(),'Video author');
   const author=await page.locator('article:has(button.video)').evaluate(el=>{
     const badge=el.querySelector('.badge'),sender=el.querySelector('.sender');
     const a=badge.getBoundingClientRect(),b=sender.getBoundingClientRect();
     return {
       badge:badge.textContent,sizes:[getComputedStyle(badge).fontSize,getComputedStyle(sender).fontSize],
       sameLine:a.right<b.left&&Math.abs(a.top-b.top)<5,
       aboveBody:Math.max(a.bottom,b.bottom)<=el.querySelector('.body').getBoundingClientRect().top
     };
   });
   assert.deepEqual(author,{badge:'LV.12 群主',sizes:['12px','14px'],sameLine:true,aboveBody:true});
   assert.equal(videos.length,0);
   await page.locator('button.video').hover();
   await page.mouse.move(2,2);
   await sleep(450);
   assert.equal(thumbnails.length,4);
   await page.locator('button.video').hover();
   await preview.waitFor({state:'visible'});
   assert.deepEqual(thumbnails[4],{op:'thumbnail',kind:'video',id:1,message:11,index:0});
   assert.equal(await page.locator('button.video').textContent(),'[视频]');
   assert.equal(await page.locator('video').count(),0);
   assert.equal(pictures.length,2);
   assert.equal(videos.length,0);
   await page.mouse.move(2,2);
   assert(await preview.isHidden());
   await page.locator('button.video').hover();
   await preview.waitFor({state:'visible'});
   assert.equal(videos.length,0);
   await page.locator('button.video').click();
   assert(await preview.isHidden());
   await ready();
   assert.deepEqual(videos,[{op:'video',id:1,message:11,index:0}]);
   assert.equal(await page.inputValue('#input'),'');
   await click(2);
   await ready();
   assert(await page.isHidden('#attachment'));
   await click(1);
   assert.equal(await page.locator('.body').first().textContent(),'cached 1');
   assert(await page.locator('#input').isDisabled());
   await ready();
   assert.equal(await page.textContent('.attachmentName'),'[文件] 文档 1.pdf');
   await page.click('#send');
   await ready();
   assert.deepEqual(attachments[3],['1','file','paste','文档 1.pdf','','data','Bearer test']);
   assert.equal(attachments.length,4);
   assert(await page.isHidden('#attachment'));
   const choosing=page.waitForEvent('filechooser');
   await page.click('#addImage');
   const picker=await choosing;
   assert(picker.isMultiple());
   await picker.setFiles(['图.png','two.png'].map((name,i)=>({name,mimeType:'image/png',buffer:Buffer.from('P'+i)})));
   await paste('图.png','image/png');
   await paste('third.png','image/png');
   await paste('not-image.pdf','application/pdf');
   await feedback(/普通文件请单独发送/);
   const names=()=>page.locator('.attachmentName').allTextContents();
   assert.deepEqual(await names(),['[图片 1] 图.png','[图片 2] two.png','[图片 3] 图.png','[图片 4] third.png']);
   await page.locator('.removeAttachment').nth(1).click();
   assert.deepEqual(await names(),['[图片 1] 图.png','[图片 2] 图.png','[图片 3] third.png']);
   await page.fill('#input',caption);
   assert.equal(batches.length,0);
   await page.press('#input','Enter');
   await feedback(/图文不匹配，未点击发送/);
   assert.equal((await names()).length,3);
   assert.equal(await page.inputValue('#input'),caption);
   assert.deepEqual(batches[0],['1','image','paste',caption,[['图.png',2],['图.png',4],['third.png',4]],'P0datadata']);
   assert.equal(batches.length,1);
   await page.click('#send');
   await feedback(/^$/);
   assert.deepEqual(batches,[batches[0],batches[0]]);
   assert(await page.isHidden('#attachment'));
   assert.equal(await page.inputValue('#input'),'');
   assert.equal(sends,0);
   await paste(['a.png','b.txt'],'image/png');
   assert(await page.isHidden('#attachment'));
   await paste(['a.png','b.png'],'image/png');
   assert.deepEqual(await names(),['[图片 1] a.png','[图片 2] b.png']);
   await paste(Array(19).fill('same.png'),'image/png');
   await feedback(/20 张图片/);
   assert.equal((await names()).length,2);
   await paste(Array(18).fill('same.png'),'image/png');
   assert.equal((await names()).length,20);
   await page.press('#input','Enter');
   await ready();
   assert.equal(batches.length,3);
   assert.equal(batches[2][3],'');
   assert.equal(batches[2][4].length,20);
   assert.equal(batches[2][5],'data'.repeat(20));
   assert(await page.isHidden('#attachment'));
   for(let i=1;i<=2;i++){
     await page.fill('#input','第一行');
     const height=await page.locator('#input').evaluate(el=>el.clientHeight);
     await page.press('#input','Shift+Enter');
     await page.press('#input','Shift+Enter');
     await page.keyboard.insertText('  第二行 🙂');
     assert.equal(await page.inputValue('#input'),multiline);
     assert(await page.locator('#input').evaluate(el=>el.clientHeight)>height);
     assert.equal(sends,i-1);
     await page.press('#input','Enter');
     assert.equal(await page.locator('.delivery').count(),i);
     await ready();
   }
   await page.waitForSelector('article[data-key="50"]');
   await sleep(1450);
   assert.equal(await page.locator('.delivery').count(),1);
   count=2;
   await page.waitForSelector('article[data-key="51"]');
   assert.equal(await page.locator('.delivery').count(),0);
   assert.equal(await page.locator('.mine').count(),2);
   const mine=page.locator('.mine .author');
   assert(await mine.first().evaluate(el=>
     Math.abs(el.getBoundingClientRect().right-el.querySelector('.sender').getBoundingClientRect().right)<1));
   assert.equal(await mine.last().getAttribute('title'),'LV.8 成员 '+'长昵称'.repeat(36));
   assert(await mine.last().evaluate(el=>{
     const sender=el.querySelector('.sender');
     return el.scrollWidth===el.clientWidth&&sender.scrollWidth>sender.clientWidth;
   }));
   // Identical bodies should have equal widths even under a very long nickname.
   const [shortName,longName]=await page.locator('.mine').evaluateAll(rows=>rows.map(row=>{
     const header=row.querySelector('.author').getBoundingClientRect();
     const bubble=row.querySelector('.body').getBoundingClientRect();
     return {width:bubble.width,header:header.width,rightGap:header.right-bubble.right};
   }));
   assert(longName.width<longName.header);
   assert(Math.abs(longName.width-shortName.width)<1);
   assert(Math.abs(longName.rightGap)<1&&Math.abs(shortName.rightGap)<1);
   await page.fill('#input','uncertain\n草稿');
   await page.press('#input','Enter');
   await feedback(/发送结果未确认/);
   assert.equal(await page.inputValue('#input'),'uncertain\n草稿');
   assert.equal(await page.locator('.delivery').count(),0);
   await sleep(1450);
   await feedback(/发送结果未确认/);
   await page.locator('article[data-key="11"] .reply').click();
   assert.match(await page.locator('#replyLabel').textContent(),/Video author.*\[视频\]/);
   assert(await page.isDisabled('#addImage'));
   await click(2);
   await feedback(/^blocked$/);
   assert(await page.isHidden('#replyPreview'));
   assert(await page.locator('#send').isDisabled());
   assert(await page.isVisible('#notice .open'));
   await click(1);
   await feedback(/发送结果未确认/);
   assert.match(await page.locator('#replyLabel').textContent(),/Video author.*\[视频\]/);
   await page.click('#cancelReply');
   assert(await page.isEnabled('#addImage'));
   await page.click('#dismissFeedback');
   await feedback(/^$/);
   assert.equal(await page.inputValue('#input'),'uncertain\n草稿');
   assert.equal(sends,3);
   assert.equal(opens,3);
   historyEnabled=true;
   const fileVideo=page.locator('article[data-key="15"]');
   await fileVideo.waitFor();
   assert.equal(await fileVideo.locator('.sender').textContent(),'群昵称');
   assert.equal(await fileVideo.locator('button.video').count(),1);
   assert.equal(await fileVideo.locator('.body').textContent(),'[文件] [视频] clip.mp4 3 MB');
   const miniApp=page.locator('article[data-key="16"]');
   assert.equal(await miniApp.locator('.author .sender').textContent(),'卡片发送者');
   assert.equal(await miniApp.locator('.author .badge').textContent(),'LV.8 成员');
   assert.equal(await miniApp.locator('.body').textContent(),'[小程序] 示例卡片');
   const quoted=page.locator('article[data-key="17"]');
   assert.equal(await quoted.locator('.quote').textContent(),'[引用] Alice Hi @Bob');
   assert.equal(await quoted.locator('.replyText').textContent(),'@Alice Thanks');
   for(const key of [17,18]){
     assert.deepEqual(await page.locator('article[data-key="'+key+'"]').evaluate(el=>{
       const q=el.querySelector('.quote'),body=el.querySelector('.replyText');
       return [getComputedStyle(q).fontSize,getComputedStyle(body).fontSize,
               q.getBoundingClientRect().bottom<=body.getBoundingClientRect().top];
     }),['13px','16px',true]);
   }
   assert.equal(await page.locator('article[data-key="18"] .replyText .picture').count(),1);
   await page.click('#thread [data-page="older"]');
   await page.waitForSelector('#scroll[aria-busy="true"]');
   await photos.first().hover();
   await sleep(530);
   assert.equal(thumbnails.length,6);
   finishPage();
   await preview.waitFor({state:'visible'});
   assert.equal(thumbnails.length,7);
   await page.mouse.move(2,2);
   assert(await preview.isHidden());
   assert.equal(pictures.length,2);
   const reply=page.locator('article[data-key="1"] .reply');
   await reply.click();
   assert.equal(await page.locator('#replyLabel').textContent(),'回复 · cached 1');
   assert.equal(await page.inputValue('#input'),'uncertain\n草稿');
   await page.click('#cancelReply');
   assert(await page.isHidden('#replyPreview'));
   assert.equal(replies.length,0);
   await fileVideo.locator('.reply').click();
   assert.match(await page.locator('#replyLabel').textContent(),/群昵称.*\[视频\]/);
   await reply.click();
   await page.fill('#input',multiline);
   await page.press('#input','Enter');
   await feedback(/原消息已变化/);
   assert.equal(await page.inputValue('#input'),multiline);
   assert(await page.isVisible('#replyPreview'));
   await page.click('#send');
   await page.waitForSelector('#replyPreview',{state:'hidden'});
   assert.equal(await page.inputValue('#input'),'');
   assert.deepEqual(replies,Array(2).fill({op:'reply',id:1,message:1,text:multiline}));
   assert.equal(sends,3);
   // No QQ selection at launch. Polls and search must leave every chat unread.
   current=null;unread=5;
   const beforeOpen=opens;
   await page.reload();
   await page.waitForSelector('#thread .empty');
   assert.equal(await page.textContent('#mode'),'已连接');
   assert.equal(await page.locator('.row.selected,article').count(),0);
   assert(await page.isDisabled('#input'));
   assert(await page.isDisabled('#send'));
   assert.equal(await badge.textContent(),'5');
   unread=6;
   await page.waitForFunction(()=>document.querySelector('#chats .unread')?.textContent==='6');
   await page.click('#thread .empty button');
   await page.fill('dialog input','Second');
   assert.equal(opens,beforeOpen);
   await page.click('dialog .row');
   await ready();
   assert.equal(current,2);
   assert.equal(opens,beforeOpen+1);
   assert.equal(await page.textContent('article[data-key="2"] .body'),'cached 2');
   assert.deepEqual(errors,[]);
   console.log('PASS: dialogs, copy, replies, attachments, drafts, media, cached switch, echoes and failures');
 }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
