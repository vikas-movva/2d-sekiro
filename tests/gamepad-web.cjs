const {chromium} = require('playwright-core')
;(async()=>{
 const browser = await chromium.launch({args:['--enable-unsafe-swiftshader','--use-angle=swiftshader']})
 try {
  const page = await browser.newPage({viewport:{width:960,height:540}})
  const errors=[]
  let ready=false
  page.on('pageerror',e=>errors.push(String(e)))
  page.on('console',msg=>{
   console.log(msg.type(),msg.text().slice(0,240))
   if(msg.type()==='error')errors.push(msg.text())
   if(msg.text().includes('Arena ready'))ready=true
  })
  await page.addInitScript(()=>{
   const pad={id:'Xbox Wireless Controller',index:0,connected:true,mapping:'standard',axes:[0,0,0,0],
     buttons:Array.from({length:17},()=>({pressed:false,touched:false,value:0})),timestamp:1}
   navigator.getGamepads=()=>[pad]
   window.flick=value=>{pad.axes[2]=value; pad.timestamp=performance.now()}
   window.press=(index,on)=>{
    pad.buttons[index]={pressed:on,touched:on,value:Number(on)}
    pad.timestamp=performance.now()
   }
  })
  await page.goto(process.argv[2])
  console.log("Secure context", await page.evaluate(()=>isSecureContext))
  for(let i=0;!ready&&i<100;i++)await page.waitForTimeout(300)
  if(!ready)throw Error('Startup failed '+errors)
  await page.mouse.click(20,20)
  if(process.argv.includes('--lock')){
   await page.evaluate(()=>window.press(11,true))
   await page.waitForTimeout(1400)
   await page.screenshot({path:'evidence/lock.png'})
   await page.evaluate(()=>{window.press(11,false);window.flick(1)})
   await page.waitForTimeout(1200)
   await page.screenshot({path:'evidence/cycle.png'})
   await page.keyboard.press('z')
   await page.waitForTimeout(1100)
   await page.screenshot({path:'evidence/lock-keys.png'})
   if(errors.length)throw Error(errors.join('\n'))
   console.log('Captured R3 lock, right stick selection and Z cycle')
   return
  }
  await page.evaluate(()=>window.press(4,true))
  await page.waitForTimeout(1500)
  await page.screenshot({path:'evidence/pad.png'})
  await page.evaluate(()=>{window.press(4,false);window.press(2,true)})
  await page.waitForTimeout(5200)
  await page.evaluate(()=>{window.press(2,false);window.press(9,true)})
  await page.waitForTimeout(1400)
  await page.screenshot({path:'evidence/pad-pause.png'})
  if(errors.length)throw Error(errors.join('\n'))
  console.log('Captured hosted LB, X and Start using standard Gamepad API simulation')
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
