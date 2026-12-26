const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs')
const nodes={},messages=[]
const document={getElementById:id=>nodes[id]??={value:'',style:{}},querySelectorAll:()=>[]}
const window={scrollTo(){},webkit:{messageHandlers:{monitor:{postMessage:x=>messages.push(x)}}}}
const ctx=vm.createContext({document,window}),run=code=>vm.runInContext(code,ctx)
run(fs.readFileSync("report.js","utf8"))
run(fs.readFileSync('index.html','utf8').split('<script>')[1].split('</script>')[0])
const id=require('node:crypto').randomUUID()
const p={name:'Python',pid:80,birth:10,ppid:1,id,cpu:45,mem:1024,cwd:'/tmp/A',group:'Codex'}
const q={...p,pid:81,id:'',name:'App',group:'',cpu:60,mem:1600,cwd:'/'}
const d={valid:true,cpu:10,cores:10,pressure:1,ram:16e9,free:30e9,swap:8e9,threads:[{id,dir:p.cwd,title:'<demo>',last:{}},{id:'b',dir:p.cwd,title:'Other',last:{}}],ps:[p,{...p,pid:82},q,{...q,pid:83,group:'Orca / Claude'}]}
const html=()=>nodes.view.innerHTML
const click=dataset=>ctx.click({target:{closest:()=>({dataset})}})
ctx.update(d)
assert.match(html(),/目前不用處理/)
assert.match(html(),/&lt;demo&gt;/)
assert.doesNotMatch(html(),/Other/)
click({id});assert.match(nodes.details.innerHTML,/Python · 80/)
click({chat:id});assert.equal(messages.pop(),id)
ctx.update({...d,ps:[]});assert.match(nodes.details.innerHTML,/上次本機/)
ctx.go('work');ctx.update(d)
nodes.query.value='Other';ctx.render();assert.doesNotMatch(html(),/demo/)
nodes.query.value='';nodes.scope.value='orca';ctx.render();assert.match(html(),/PID 83/);assert.doesNotMatch(html(),/Python/)
ctx.go('home');ctx.update({...d,cpu:99});assert.equal(run('diagnosis.level'),0)
ctx.update({...d,cpu:95});ctx.update({...d,cpu:99})
assert.match(html(),/CPU 持續偏高/)
assert.match(html(),/--gauge:var\(--red\)/)
assert.match(html(),/全機 CPU 99.0%/)
assert.equal((html().match(/&lt;demo&gt;/g)||[]).length,1)
assert.equal(run('events.length'),1)
ctx.update({...d,pressure:4,free:1e9,error:true});assert.match(html(),/記憶體壓力危急/)
ctx.update({...d,free:1e9});assert.match(html(),/先騰出/)
ctx.update({...d,error:true});assert.match(html(),/資訊不完整/)
ctx.update({...d,ps:[{...p,birth:99,cpu:0}]})
assert.equal(run("diagnosis.avg.get('80:99')"),0)
const old=new Date(Date.now()-190000).toISOString()
const pending={...d,ps:[],threads:[{...d.threads[0],last:{start:old,activity:old,state:'task_started'}}]}
ctx.update({...d,valid:false});ctx.update(pending);assert.match(html(),/待確認/)
ctx.update({...pending,ps:[p]});assert.doesNotMatch(html(),/待確認/)
ctx.update({...pending,threads:[{...pending.threads[0],last:{start:old,activity:old,state:'task_complete'}}]})
assert.doesNotMatch(html(),/待確認/)
ctx.go('clean');assert.equal(messages.pop(),'scan')
ctx.cacheResult({items:[{id:1,lock:'',size:100,name:'A'},{id:2,lock:'busy',size:400,name:'B'}],done:0,total:0,free:1e9})
assert(nodes.clear.disabled)
const choose=i=>nodes.view.onchange({target:{dataset:{choice:String(i)},checked:true}})
choose(2);assert(nodes.clear.disabled)
choose(1);assert(!nodes.clear.disabled)
click({clear:''});assert.equal(JSON.stringify(messages.pop()),'[1]')
ctx.cancelClean();assert(!nodes.clear.disabled)
console.log('PASS home priority, deduplication, work filters, links, CPU, memory, disk, history, quiet turns, cache choices and cancel')

ctx.go('home')
const heavy={...d,ps:[{...p,cpu:0,mem:7e9}],threads:pending.threads}
ctx.update(heavy)
assert.match(html(),/留意大型工作/)
ctx.update({...heavy,pressure:2});assert.match(html(),/先別啟動/)
for(let i=0;i<5;i++){ctx.update(heavy);assert.match(html(),/先等負載穩定/)}
ctx.update(heavy);assert.doesNotMatch(html(),/先等負載穩定/)
console.log('PASS recovery window and high-memory low-CPU work')
const root={...q,pid:100,name:'Google Chrome',cpu:0,still:3}
const helper={...q,pid:101,ppid:100,name:'Google Chrome Helper',mem:4e9,cpu:80}
const browserFrame={...d,valid:false,pressure:2,ps:[root,helper,{...helper,pid:102},{...root,pid:200,still:0}]}
ctx.update(browserFrame)
assert.match(html(),/主程序 100 · 3 個程序/)
assert.match(html(),/疑似仍暫停/)
click({id:'browser100:10'});assert.match(nodes.details.innerHTML,/Google Chrome Helper/)
ctx.go('home')
ctx.update({...browserFrame,ps:[{...root,still:0},helper]})
assert.doesNotMatch(html(),/疑似仍暫停/)
console.log('PASS browser root grouping and suspension recovery')

ctx.go('clean')
ctx.growthResult({at:1000,since:900,rows:[{path:'Projects/Test<A>',total:10000,added:6000,changed:0,delta:4000,child:'research',peak:5000}]})
assert.match(html(),/Test&lt;A&gt;/);assert.match(html(),/research/)
click({metric:'changed'});assert.match(html(),/沒有觀測到/)
click({metric:'delta'});assert.match(html(),/\+4 KiB/)
click({reveal:'Projects/Test<A>'});assert.equal(messages.pop(),'reveal:Projects/Test<A>')
console.log('PASS report tabs, Finder request and escaping')

ctx.go('work');assert.equal(nodes.filter.style.display,'block')
ctx.go('clean');assert.equal(nodes.filter.style.display,'none')
ctx.go('home');assert.match(html(),/class="readings"/);assert.match(html(),/aria-label="全機 CPU/)
click({rank:'mem'});assert.equal(nodes.sort.value,'mem');assert.equal(nodes.scope.value,'mac')
click({page:'log'});assert.match(html(),/返回工作清單/)
console.log('PASS workspace filters, overview gauges and pressure navigation')

// Human and machine exports must describe the same frozen, redacted snapshot.
ctx.go('home')
const privateSample={...d,host:'private-host',ps:[p,{...p,pid:82},{...q,name:'private-tool'}]}
ctx.update({...privateSample,valid:false})
ctx.update(privateSample)
click({page:'report'})
assert.match(html(),/負載正常/)
const frozen=html()
ctx.update({...privateSample,pressure:4,free:10})
assert.equal(html(),frozen)
for(const copy of ['text','json']){
 click({copy})
 const result=messages.pop().copyReport
 for(const secret of [id,p.cwd,'private-host','private-tool','<demo>','Python'])assert(!result.includes(secret))
 if(copy==='text')assert.match(result,/負載正常/)
 else {
  const report=JSON.parse(result)
  assert.equal(report.schema_version,1)
  assert.equal(report.reason,'normal')
  assert.equal(report.codex.self,null)
  assert.equal(report.top_cpu.cpu_avg_pct,90)
 }
}
click({refresh:''})
assert.match(html(),/記憶體吃緊/)
click({copy:'json'})
assert.equal(JSON.parse(messages.pop().copyReport).reason,'memory_pressure')
click({page:'home'})
assert.match(html(),/先別啟動新任務/)
const self=ctx.makeReport([privateSample],id).codex.self
assert.equal(self.memory_bytes,2048)
assert.equal(self.process_count,2)
assert.equal(ctx.makeReport([{...d,error:true}]).codex.quiet_threads,null)
assert.equal(ctx.makeReport([{...d,valid:false}]).top_cpu,null)
assert.equal(ctx.makeReport(Array(5).fill({...d,cpu:80})).recommended_action,'defer_work')
console.log('PASS snapshot freeze, redaction, self attribution and shared priority')

ctx.update({...d,valid:false})
assert.match(html(),/全機 CPU 取樣中/)
assert.doesNotMatch(html(),/stroke="var\(--gauge\)"/)
ctx.update({...d,cpu:80})
assert.match(html(),/--gauge:var\(--amber\)/)
ctx.update({...d,cpu:50,pressure:4})
assert.match(html(),/--tone:var\(--red\);--gauge:var\(--mint\)/)
assert.match(html(),/rotate\(120\)/)
console.log('PASS plume scale, warm-up and independent CPU and memory colors')
