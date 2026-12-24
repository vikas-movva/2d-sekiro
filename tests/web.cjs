// End-to-end test for a plain static server at the repository root.
const {chromium} = require('playwright-core')
;(async () => {
 const browser = await chromium.launch({args:['--enable-unsafe-swiftshader','--use-angle=swiftshader']})
 try {
  const page = await browser.newPage({viewport:{width:960,height:540}})
  let errors = [], ready = false
  page.on('pageerror',err=>errors.push(String(err)))
  page.on('console',msg=>{
   console.log(msg.type(),msg.text().slice(0,350))
   if(msg.type()==='error') errors.push(msg.text())
   if(msg.text().includes('Court ready')) ready=true
  })
  const res = await page.goto('http://127.0.0.1:8765/'+(process.argv[2]||'build/web/'))
  console.log("URL",page.url())
  console.log('status',res.status(),'crossOriginIsolated',await page.evaluate(()=>crossOriginIsolated))
  for(let i=0;!ready&&i<100;i++)await page.waitForTimeout(300)
  if(!ready) throw Error('Court did not start')
  await page.waitForTimeout(1000)
  await page.screenshot({path:'evidence/web.png'})
  await page.keyboard.down('j')
  await page.waitForTimeout(4500)
  await page.keyboard.up('j')
  await page.waitForTimeout(1100)
  await page.screenshot({path:'evidence/web-hit.png'})
  await page.keyboard.press('Escape')
  await page.waitForTimeout(900)
  await page.screenshot({path:'evidence/web-pause.png'})
  if(errors.length) throw Error(errors.join('\n'))
  console.log('Browser captured attack and pause, no page or console errors')
 } finally {await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1})
