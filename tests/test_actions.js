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
   let current=1,sends=0,opens=0,count=0;
   const state=id=>({
     current,selected:id,caption:'MimicQQ test',pages:[],error:'',
     chats:[{id:1,name:'First'},{id:2,name:'Second'}],
     messages:[{id,text:'cached '+id},...Array.from({length:id===1?count:0},
       (_,i)=>({id:50+i,mine:true,text:'repeat'}))]
   });
   await page.route('**/*',async route=>{
     const url=new URL(route.request().url());
     if(url.pathname==='/window')return route.fulfill({status:403});
     if(url.pathname==='/api'){
       const {id,op}=route.request().postDataJSON();
       if(op==='open'){
         opens++;
         await sleep(400);
         if(opens===3)return route.fulfill({json:{ok:false,problem:'blocked'}});
         current=id;
         return route.fulfill({json:{ok:true,state:state(id),refresh:true}});
       }
       if(op==='send'){
         sends++;
         await sleep(400);
         if(sends===3)return route.fulfill({status:409});
         count=sends-1;
         return route.fulfill({json:{ok:true}});
       }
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
   await ready();
   await click(2);
   await ready();
   await click(1);
   assert.equal(await page.locator('.body').first().textContent(),'cached 1');
   assert(await page.locator('#input').isDisabled());
   await ready();
   for(let i=1;i<=2;i++){
     await page.fill('#input','repeat');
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
   await page.fill('#input','uncertain');
   await page.press('#input','Enter');
   await page.waitForSelector('dialog[open]');
   assert.equal(await page.inputValue('#input'),'uncertain');
   assert.equal(await page.locator('.delivery').count(),0);
   await page.click('#close');
   await click(2);
   await page.waitForSelector('dialog[open]');
   assert(await page.locator('#send').isDisabled());
   assert.equal(sends,3);
   assert.equal(opens,3);
   assert.deepEqual(errors,[]);
   console.log('PASS: cached switch, pending bubbles, repeated echoes, failed send and failed switch');
 }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
