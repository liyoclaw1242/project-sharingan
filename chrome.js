// Chrome process data stays local. No polling the browser or reading tab URLs.
let chromeSort='mem',chromeGroup='',chromeRole='',lastBrowser=null
const sourceLabel={codex:'Codex 對話',codex_shared:'Codex 程序',orca:'Orca / Claude',automated:'自動化標記',unmarked:'未見代理標記'}

// A quiet renderer may still host a call, form or download. Never discard it.
let quietRenderers=new Map(),browserTick=0
function rememberChrome(snapshot,time){
 const roots=browsers(snapshot.ps,new Map())
 if(roots.length)lastBrowser={mem:sum(roots,'mem'),time}
 const next=new Map()
 if(snapshot.valid!==false)for(const group of roots)for(const p of group.ps){
  if(chromeKind(p)!=='renderer'||p.cpu>=1)continue
  const key=identity(p)
  next.set(key,p.idleSince??(time>=browserTick&&time-browserTick<=6000?quietRenderers.get(key):null)??time)
 }
 quietRenderers=next
 browserTick=time
}
function lowActivity(p){
 const since=quietRenderers.get(identity(p))
 return since!=null&&p.mem>=256*mb&&now-since>=300000?' · CPU 低於 1% 已 '+ago(now-since):''
}

function chromePanel(groups){
 const heading='<div class="sectionHead"><div><span class="kicker">BROWSER</span><h1>Chrome 監控</h1></div>'
 if(!groups.length){
  chromeGroup=chromeRole=''
  return heading+'<span class="green">未偵測到 Chrome 主程序</span></div>'+
   '<div class="empty">'+(lastBrowser?'上次觀測　'+stamp(lastBrowser.time)+'　·　記憶體足跡 '+size(lastBrowser.mem)+'<br>':'')+
   'Chrome 啟動後會自動顯示用量。寫輪眼不會開啟瀏覽器。</div>'+
   '<p class="hint">可分別查看網頁渲染、GPU、擴充功能和主程序，或在 Chrome 內挑選要休眠的分頁。</p>'
 }
 if(!groups.some(g=>g.id===chromeGroup))chromeGroup=''
 const current=groups.filter(g=>!chromeGroup||g.id===chromeGroup)
 const summary=chromeSummary(current,d.valid!==false)
 if(!summary.roles[chromeRole]?.process_count)chromeRole=''
 const selected=current.length===1?current[0]:null
 const choice=(id,text)=>'<button class="flat" data-instance="'+id+'" aria-pressed="'+(chromeGroup===id)+'">'+text+'</button>'
 const picker=groups.length>1?'<div class="browserTabs">'+choice('','全部')+groups.map(g=>choice(g.id,sourceLabel[g.source]+' · '+g.root.pid)).join('')+'</div>':''
 const rows=current.flatMap(g=>g.ps.map(p=>({p,g}))).filter(({p})=>!chromeRole||chromeKind(p)===chromeRole)
 rows.sort((a,b)=>b.p[chromeSort]-a.p[chromeSort]||b.p.mem-a.p.mem||a.p.pid-b.p.pid)
 const cpu=value=>value==null||d.valid===false?'—':pct(value)
 const blocks=Object.entries(summary.roles).filter(([,v])=>v.process_count).sort((a,b)=>b[1].memory_bytes-a[1].memory_bytes)
 const breakdown=blocks.map(([k,v])=>'<button data-role="'+k+'" aria-pressed="'+(chromeRole===k)+'"><small>'+chromeLabels[k]+' · '+v.process_count+'</small><b>'+size(v.memory_bytes)+'</b><i style="width:'+100*v.memory_bytes/Math.max(1,summary.memory_bytes)+'%"></i></button>').join('')
 const action=(key,label)=>'<button data-browser="'+key+'" data-instance-key="'+selected.id+'">'+label+'</button>'
 const tools=selected?'<div class="flex">'+action('focus','切到 Chrome')+action('quit','正常結束…')+'</div>':'<small>選擇一個主程序後可管理</small>'
 const sources=selected?sourceLabel[selected.source]+' · 主程序 '+selected.root.pid:'共 '+groups.length+' 個實例'
 const quiet=current.flatMap(g=>g.ps).filter(lowActivity)
 const tip=quiet.length?'<p class="hint gold">'+quiet.length+' 個渲染程序占用合計 '+size(sum(quiet,'mem'))+'，已低負載至少 5 分鐘。先核對分頁與未儲存的工作。</p>':''
 const tabTools=selected?'<div class="browserTools"><div><b>找出閒置分頁</b><p>複製後在 Chrome 按 ⌘T、⌘V、Return。依最後活動時間找分頁，儲存工作後選 Discard，重訪時會重新載入。</p></div>'+action('tabs','複製休眠頁網址並切換')+'</div>':''
 const sort=(key,label)=>'<button class="flat" data-browser-sort="'+key+'">'+label+(chromeSort===key?' ↓':'')+'</button>'
 return heading+tools+'</div>'+picker+
  '<div class="bar"><h2>'+size(summary.memory_bytes)+'　·　CPU '+cpu(summary.cpu_pct)+'</h2><small>'+sources+'　·　'+summary.process_count+' 個程序</small></div>'+
  '<div class="browserBreakdown">'+breakdown+'</div>'+tip+tabTools+
  '<p class="hint">程序與分頁不一定一對一。到 Chrome「更多工具 → 工作管理員」以 PID 對照分頁用量。CPU 100% 為一核心。未見標記不代表一定由人開啟。</p>'+
  '<div class="legend browserLegend"><span>'+(chromeRole?chromeLabels[chromeRole]+'　<button class="flat" data-role="">顯示全部</button>':'程序排行')+'</span>'+sort('cpu','CPU')+sort('mem','記憶體')+'</div>'+
  rows.map(({p,g})=>'<button class="row" data-id="pid'+identity(p)+'"><span class="dot green"></span><span class="title"><b>'+chromeLabels[chromeKind(p)]+'　PID '+p.pid+'</b><small>'+sourceLabel[g.source]+' · 主程序 '+g.root.pid+lowActivity(p)+'</small></span><span class="value">'+cpu(p.cpu)+'</span><span class="value">'+size(p.mem)+'</span><em>›</em></button>').join('')
}

function browserClick(a){
 if('instance' in a){chromeGroup=a.instance;chromeRole=''}
 else if('role' in a)chromeRole=chromeRole===a.role?'':a.role
 else if(a.browserSort)chromeSort=a.browserSort
 else if(a.browser){
  const target=browsers(d.ps,diagnosis.avg).find(g=>g.id===a.instanceKey)
  if(target)send({chromePID:target.root.pid,birth:String(target.root.birth),action:a.browser})
  return
 }else return
 render()
}
