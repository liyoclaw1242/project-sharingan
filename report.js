const mb=1048576,mem=n=>n>=1024*mb?(n/mb/1024).toFixed(2)+' GB':(n/mb).toFixed(1)+' MB',pct=n=>n.toFixed(1)+'%',base=s=>s?.split('/').pop()||s||'未知',sum=(a,k)=>a.reduce((n,p)=>n+p[k],0)
const size=n=>n<1048576?Math.ceil(n/1024)+' KiB':mem(n).replace('GB','GiB').replace('MB','MiB')
const identity=p=>p.pid+':'+p.birth
const ago=ms=>ms<60000?Math.max(0,Math.floor(ms/1000))+' 秒':ms<3600000?Math.floor(ms/60000)+' 分':Math.floor(ms/3600000)+' 小時'
// Fable's rolling CPU approach, with a faster path for severe pressure.
function diagnose(win){
 const last=win.at(-1),n=win.length,avg=new Map()
 for(const s of win)for(const p of s.ps)avg.set(identity(p),(avg.get(identity(p))||0)+p.cpu/n)
 const top=score=>last.ps.reduce((a,p)=>!a||score(p)>score(a)?p:a,null)
 const topCPU=top(p=>avg.get(identity(p))),topMem=top(p=>p.mem)
 const cpu=last.cpuLevel??(n>=3&&win.slice(-3).every(s=>s.cpu>=90)?2:n>=5&&win.filter(s=>s.cpu>=75).length>=n*.8&&last.cpu>=75?1:0)
 const memory=last.pressure>=4?2:last.pressure>=2?1:0
 const cooling=last.cooling??(last.pressure===1&&win.slice(-6).some(s=>s.pressure>=2))
 return {avg,topCPU,topMem,cpu,memory,cooling,level:Math.max(cpu,memory)}
}
// Keep separate Chrome instances independent, even if one starts another.
// Only Chrome helpers belong to the nearest root. A renderer is not a tab.
function browsers(ps,avg){
 const roots=ps.filter(p=>p.name==='Google Chrome')
 if(!roots.length)return []
 const byPID=new Map(ps.map(p=>[p.pid,p]))
 const groups=new Map(roots.map(p=>[p.pid,[p]]))
 for(const p of ps){
  if(!p.name.startsWith('Google Chrome Helper'))continue
  let child=p
  for(let depth=0;depth<32;depth++){
   const parent=byPID.get(child.ppid)
   if(!parent||parent.birth>child.birth)break
   if(groups.has(parent.pid)){groups.get(parent.pid).push(p);break}
   if(!parent.name.startsWith('Google Chrome Helper'))break
   child=parent
  }
 }
 return roots.map(root=>{
  const members=groups.get(root.pid).sort((a,b)=>b.mem-a.mem)
  const source=root.id?'codex':root.group==='Orca / Claude'?'orca':root.group==='Codex'?'codex_shared':root.automated?'automated':'unmarked'
  return {id:'browser'+identity(root),title:root.name,browser:true,root,source,
   label:'主程序 '+root.pid+' · '+members.length+' 個程序',ps:members,mem:sum(members,'mem'),
   cpu:sum(members,'cpu'),avg:members.reduce((s,p)=>s+(avg.get(identity(p))||0),0)}
 })
}
const chromeLabels={browser:'主程序',renderer:'網頁渲染',gpu:'GPU',extension:'擴充功能',other:'其他服務'}
function chromeKind(p){
 if(p.name==='Google Chrome')return 'browser'
 return ['renderer','gpu','extension'].includes(p.chromeRole)?p.chromeRole:'other'
}
function chromeSummary(chrome,valid){
 const members=chrome.flatMap(t=>t.ps)
 const roles={}
 for(const role of Object.keys(chromeLabels)){
  const rows=members.filter(p=>chromeKind(p)===role)
  roles[role]={process_count:rows.length,memory_bytes:sum(rows,'mem'),cpu_pct:valid?Number(sum(rows,'cpu').toFixed(1)):null}
 }
 return {instance_count:chrome.length,process_count:members.length,memory_bytes:sum(chrome,'mem'),
  cpu_pct:valid?Number(sum(chrome,'cpu').toFixed(1)):null,
  automation_marked:chrome.filter(t=>t.source!=='unmarked').length,roles}
}
function analyze(d,diagnosis,now,seen=new Map()){
 const by=new Map(d.threads.map(t=>[t.id,{...t,ps:[]}]))
 const dirs=[...new Set(d.threads.map(t=>t.dir).filter(x=>x&&x!='/'))].sort((a,b)=>b.length-a.length)
 const shared=[],orca=[],amb=new Map()
 for(const p of d.ps){
  const dir=dirs.find(x=>p.cwd===x||p.cwd?.startsWith(x+'/'))
  if(p.id){
   if(!by.has(p.id))by.set(p.id,{id:p.id,title:'未收錄的對話',dir:p.cwd||'',ps:[],last:{}})
   by.get(p.id).ps.push(p)
  }else if(p.group==='Orca / Claude')orca.push(p)
  else if(dir){
   if(!amb.has(dir))amb.set(dir,{id:'dir'+dir,title:'同目錄程序 · 對話未知',dir,ps:[],amb:true,last:{}})
   amb.get(dir).ps.push(p)
  }else if(p.group==='Codex'){shared.push(p)}
 }
 const pressure=({1:'正常',2:'偏高',4:'危急'})[d.pressure]||'未知'
 const chats=[...by.values(),...amb.values()]
 for(const t of chats){
  t.key=t.projectID||t.dir;t.label=t.project||base(t.dir);t.cpu=sum(t.ps,'cpu');t.mem=sum(t.ps,'mem')
  t.prev=seen.get(t.id);t.parentName=by.get(t.parent)?.title
  t.loc=t.ps.find(p=>p.cwd)?.cwd||t.prev?.cwd||t.last.cwd||t.dir
  t.when=t.prev?.at||Date.parse(t.last.time)||0
  t.activity=Date.parse(t.last.activity)||0
  const end=({task_complete:'回合已完成',turn_aborted:'回合已中止'})[t.last.state]
  const age=now-t.activity
  t.avg=t.ps.reduce((n,p)=>n+(diagnosis.avg.get(identity(p))||0),0)
  t.fresh=!end&&t.activity&&age<120000
  t.silent=!d.error&&!end&&t.last.start&&Date.parse(t.last.start)<=t.activity&&age>=120000&&age<3600000&&t.avg<2&&t.cpu<2&&t.mem<d.ram*.25
  const step=({CommandExecution:'已執行指令',Reasoning:'推理紀錄',UserMessage:'收到訊息',AgentMessage:'代理回覆',McpToolCall:'工具回傳'})[t.last.step]||'有活動'
  t.note=t.silent?ago(age)+' 未更新':t.mem>=d.ram*.25?'占用 '+size(t.mem):t.ps.length&&t.avg>=2&&t.cpu>=2?'本機運算中':t.fresh?step+' · '+ago(age)+'前':t.ps.length?'本機有程序':end||'未定位'
  t.state=end||t.note
  t.rank=t.silent?4:t.avg>=2?3:t.fresh?2:t.ps.length?1:0
  t.ps.sort((a,b)=>diagnosis.memory?b.mem-a.mem:b.cpu-a.cpu||b.mem-a.mem)
 }
 const g=new Map()
 for(const t of chats){
  if(!g.has(t.key))g.set(t.key,{key:t.key,title:t.label,dir:t.dir,ps:[],count:0})
  let x=g.get(t.key);if(t.amb)x.unassigned=t.mem;if(!t.amb){x.ps.push(...t.ps);if(t.type!=='guardian_review')x.count++}
 }
 const groups=[...g.values()].sort((a,b)=>sum(b.ps,'cpu')-sum(a.ps,'cpu')||sum(b.ps,'mem')-sum(a.ps,'mem'))
 const visible=chats.filter(t=>!t.amb&&(t.type!=='guardian_review'||t.ps.length))
 const current=visible.filter(t=>t.rank>0).sort((a,b)=>b.rank-a.rank||b.avg-a.avg||b.activity-a.activity)
 const processes=d.ps.map(p=>({...p,id:'pid'+identity(p),title:p.name,ps:[p],loc:p.cwd,dir:p.cwd,proc:true,label:by.get(p.id)?.title||p.group||'本機',avg:diagnosis.avg.get(identity(p))||0}))
 const chrome=browsers(d.ps,diagnosis.avg)
 const grouped=new Set(chrome.flatMap(x=>x.ps.map(p=>p.pid)))
 const stalled=d.ps.filter(p=>p.still>=3&&['Google Chrome','Orca','ChatGPT','Claude','Blender'].includes(p.name))
 const candidates=[...visible.filter(t=>t.ps.length),...chrome,...processes.filter(t=>!t.ps[0].id&&!grouped.has(t.pid))]
 const top=k=>candidates.reduce((a,t)=>!a||t[k]>a[k]?t:a,null)
 const disk=d.free!=null&&d.free<10240*mb
 const quiet=current.filter(t=>t.silent)
 const reason=priority(d,diagnosis,stalled,disk,quiet,top('mem'))
 return {chats,chrome,processes,visible,current,groups,stalled,quiet,shared,orca,amb,top,disk,pressure,reason}
}

function priority(d,diagnosis,stalled,disk,quiet,largest){
 if(d.pressure>=2)return 'memory_pressure'
 if(disk)return 'low_disk'
 if(diagnosis.cpu)return 'high_cpu'
 if(stalled.length)return 'suspended'
 if(d.error||!d.pressure)return 'incomplete'
 if(d.valid===false)return 'sampling'
 if(diagnosis.cooling)return 'recovering'
 if(quiet.length)return 'quiet_thread'
 if(largest?.mem>=d.ram*.35)return 'large_job'
 return d.cpu>=75?'cpu_spike':'normal'
}

// Only fixed vocabulary and measured numbers may cross the export boundary.
const guidance={
 memory_pressure:['review_memory','記憶體吃緊，先儲存工作，暫緩新任務。'],
 low_disk:['review_storage','磁碟不足 10 GiB，先查看近三天激增的資料夾。'],
 high_cpu:['defer_work','CPU 持續偏高，先讓現有工作完成。'],
 suspended:['check_responsiveness','程式可能仍被系統暫停，請先確認能否操作。'],
 incomplete:['retry','資料不完整，稍後再檢查。'],
 sampling:['retry','仍在取樣，稍後再檢查。'],
 recovering:['wait','記憶體壓力剛回落，等負載穩定再開始。'],
 quiet_thread:['check_thread','有對話待確認，可能正在等待輸入或工具。'],
 large_job:['review_memory','有大型工作，啟動新任務前先檢查記憶體用量。'],
 cpu_spike:['wait','CPU 暫時升高，先觀察幾秒。'],
 normal:['continue','負載正常，可以繼續工作。']
}
const kinds={codex_thread:'Codex 對話',chrome:'Chrome',codex_shared:'Codex 未歸屬程序',orca_claude:'Orca / Claude',other:'其他程序'}
function summarizeJob(t,valid){
 if(!t)return null
 const kind=t.browser?'chrome':!t.proc?'codex_thread':t.group==='Codex'?'codex_shared':t.group==='Orca / Claude'?'orca_claude':'other'
 return {kind,process_count:t.ps.length,cpu_avg_pct:valid?Number(t.avg.toFixed(1)):null,memory_bytes:t.mem}
}
function makeReport(win,caller='',time=Date.now()){
 const d=win.at(-1),diag=diagnose(win)
 const {reason,top,quiet,visible,chrome}=analyze(d,diag,time)
 const active=visible.filter(t=>t.ps.length)
 const valid=d.valid!==false
 const severity=diag.level===2?'critical':reason==='normal'?'ok':
  ['sampling','incomplete'].includes(reason)?'unknown':'attention'
 return {
  schema_version:1,sampled_at:new Date(time).toISOString(),sample_count:win.length,
  severity,reason,recommended_action:guidance[reason][0],
  system:{cpu_pct:valid?Number(d.cpu.toFixed(1)):null,cores:d.cores,
   memory_pressure:({1:'normal',2:'warning',4:'critical'})[d.pressure]||'unknown',
   ram_bytes:d.ram,swap_bytes:d.swap,free_disk_bytes:d.free??null},
  codex:{index_available:!d.error,local_threads:active.length,quiet_threads:d.error?null:quiet.length,
   self:summarizeJob(active.find(t=>t.id===caller),valid)},
  chrome:chromeSummary(chrome,valid),
  top_cpu:valid?summarizeJob(top('avg'),valid):null,
  top_memory:summarizeJob(top('mem'),valid)
 }
}
function humanReport(r){
 const s=r.system,c=r.codex
 const pressure=({normal:'正常',warning:'偏高',critical:'危急',unknown:'未知'})[s.memory_pressure]
 const lines=[
  guidance[r.reason][1],
  new Date(r.sampled_at).toLocaleString('zh-TW')+'　·　最近 '+r.sample_count+' 次取樣',
  '',
  '全機 CPU '+(s.cpu_pct==null?'取樣中':pct(s.cpu_pct))+'　記憶體壓力 '+pressure,
  '交換空間 '+size(s.swap_bytes)+'　磁碟可用 '+(s.free_disk_bytes==null?'未知':size(s.free_disk_bytes)),
  'Codex 本機有程序的對話 '+c.local_threads+' 筆　'+(c.index_available?'待確認 '+c.quiet_threads+' 筆':'對話索引無法更新'),
  ''
 ]
 if(r.chrome.instance_count)lines.push('Chrome　'+r.chrome.process_count+' 個程序　'+size(r.chrome.memory_bytes)+'（網頁渲染 '+size(r.chrome.roles.renderer.memory_bytes)+'）')
 if(r.top_cpu)lines.push('平均 CPU 最高　'+kinds[r.top_cpu.kind]+' '+pct(r.top_cpu.cpu_avg_pct)+'（每核心 100%）')
 if(r.top_memory)lines.push('記憶體最高　'+kinds[r.top_memory.kind]+' '+size(r.top_memory.memory_bytes))
 if(c.self)lines.push('呼叫端對話　'+c.self.process_count+' 個程序　'+size(c.self.memory_bytes))
 return lines.join('\n')
}
function cliReport(input,caller,json){
 const r=makeReport(JSON.parse(input),caller)
 return json?JSON.stringify(r):humanReport(r)
}
