#import <JavaScriptCore/JavaScriptCore.h>
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <sqlite3.h>
#import <libproc.h>
#import <sys/sysctl.h>
#import <mach/mach.h>
#import <mach/mach_time.h>

static NSString *str(const char *s){ return s ? [NSString stringWithUTF8String:s] ?: @"" : @""; }
#import "Cache.h"
#import "Growth.h"
#import "Status.h"
#import "Overview.h"
#import "Chrome.h"
static NSString *tag(int pid,ChromeFlags *flags){
    int mib[]={CTL_KERN,KERN_PROCARGS2,pid},argc;
    static char buf[1024*1024];
    size_t n=sizeof buf;
    if(sysctl(mib,3,buf,&n,NULL,0)||n<=sizeof argc)return @"";
    memcpy(&argc,buf,sizeof argc);
    char *p=buf+sizeof argc,*end=buf+n;
    while(p<end && *p)p++;
    while(p<end && !*p)p++;
    if(argc<1)return @"";
    while(p<end){
        char *q=memchr(p,0,end-p);
        if(!q)break;
        if(argc>0){if(flags)chromeFlag(flags,p);argc--;}
        else if(q-p==52 && !memcmp(p,"CODEX_THREAD_ID=",16)){
            NSString *s=str(p+16);
            if([[NSUUID alloc]initWithUUIDString:s])return s.lowercaseString;
        }
        p=q+1;
    }
    return @"";
}
static NSString *directory(int pid){
    struct proc_vnodepathinfo v={};
    if(proc_pidinfo(pid,PROC_PIDVNODEPATHINFO,0,&v,sizeof v)==sizeof v)return str(v.pvi_cdir.vip_path);
    return @"";
}
static NSMutableDictionary *records;
static NSDictionary *lastCommand(NSString *path){
    if(![path hasPrefix:[NSHomeDirectory() stringByAppendingString:@"/.codex/sessions/"]])return @{};
    NSDictionary *attr=[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if(!attr)return @{};
    unsigned long long size=attr.fileSize,prev=[records[path][@"size"] unsignedLongLongValue];
    if(prev>size){[records removeObjectForKey:path];prev=0;}
    if(prev==size)return records[path]?:@{};
    NSMutableDictionary *res=[records[path] mutableCopy]?:[NSMutableDictionary new];
    NSFileHandle *h=[NSFileHandle fileHandleForReadingAtPath:path];
    if(!h)return res;
    unsigned long long off=size>524288?size-524288:0;
    if(prev<size && prev>off)off=prev;
    if(![h seekToOffset:off error:nil])return res;
    NSData *d=[h readDataUpToLength:size-off error:nil];
    [h closeFile];
    const char *p=d.bytes;
    NSUInteger start=0;
    for(NSUInteger i=0;i<d.length;i++){
        if(p[i]!='\n')continue;
        NSUInteger len=i-start;
        const char *line=p+start;
        start=i+1;
        if(!memmem(line,MIN(len,160),"event_msg",9))continue;
        if(!memmem(line,MIN(len,240),"item_completed",14) && !memmem(line,MIN(len,240),"task_",5) && !memmem(line,MIN(len,240),"turn_aborted",12))continue;
        NSDictionary *j=[NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:line length:len] options:0 error:nil];
        if(![j isKindOfClass:NSDictionary.class]||![j[@"type"] isEqual:@"event_msg"])continue;
        NSDictionary *payload=j[@"payload"];
        if(![payload isKindOfClass:NSDictionary.class])continue;
        NSString *kind=payload[@"type"];
        if([kind isEqual:@"task_complete"]||[kind isEqual:@"turn_aborted"]||[kind isEqual:@"task_started"]||[kind isEqual:@"item_completed"]){
            res[@"activity"]=j[@"timestamp"]?:@"";
            res[@"state"]=kind;
            if([kind isEqual:@"task_started"])res[@"start"]=res[@"activity"];
            if(![kind isEqual:@"item_completed"])[res removeObjectForKey:@"step"];
            if([kind isEqual:@"task_complete"]||[kind isEqual:@"turn_aborted"])[res removeObjectForKey:@"start"];
        }
        NSDictionary *item=payload[@"item"];
        if(![item isKindOfClass:NSDictionary.class])continue;
        if([item[@"type"] isKindOfClass:NSString.class])res[@"step"]=item[@"type"];
        if([item[@"type"] isEqual:@"CommandExecution"] && [item[@"cwd"] isKindOfClass:NSString.class]){
            NSString *cwd=item[@"cwd"];
            NSURL *url=[NSURL URLWithString:cwd];
            if(url.isFileURL && !url.host.length)cwd=url.path?:cwd;
            res[@"cwd"]=cwd;res[@"time"]=j[@"timestamp"]?:@"";
        }
    }
    res[@"size"]=@(off+start);records[path]=res;
    return res;
}
static NSArray *threads(void){
    sqlite3 *db=NULL;sqlite3_stmt *q=NULL;
    NSString *path=[NSHomeDirectory() stringByAppendingString:@"/.codex/state_5.sqlite"];
    NSMutableArray *rows=[NSMutableArray new];
    const char *sql="SELECT t.id,t.cwd,coalesce(nullif(t.name,''),t.agent_nickname,substr(t.title,1,90)),t.thread_source,t.updated_at,t.rollout_path,e.parent_thread_id,t.model,p.name,t.project_id FROM threads t LEFT JOIN thread_spawn_edges e ON e.child_thread_id=t.id LEFT JOIN projects p ON t.project_id=p.id WHERE t.archived=0 ORDER BY t.updated_at DESC";
    BOOL ok=NO;
    if(sqlite3_open_v2(path.fileSystemRepresentation,&db,SQLITE_OPEN_READONLY,NULL)==SQLITE_OK && sqlite3_prepare_v2(db,sql,-1,&q,NULL)==SQLITE_OK){
        int rc;
        while((rc=sqlite3_step(q))==SQLITE_ROW){
#define COL(i) str((const char*)sqlite3_column_text(q,i))
            [rows addObject:@{@"id":COL(0),@"dir":COL(1),@"title":COL(2),@"type":COL(3),@"updated":@(sqlite3_column_int64(q,4)),@"file":COL(5),@"parent":COL(6),@"model":COL(7),@"project":COL(8),@"projectID":COL(9)}];
        }
        ok=rc==SQLITE_DONE;
    }
    sqlite3_finalize(q);sqlite3_close(db);
    if(!ok)return nil;
    NSMutableArray *out=[NSMutableArray new];
    for(NSDictionary *r in rows)@autoreleasepool{
        NSMutableDictionary *m=[r mutableCopy];
        m[@"last"]=[lastCommand(r[@"file"]) copy];[m removeObjectForKey:@"file"];[out addObject:m];
    }
    return out;
}
static NSDictionary *previous;
static double lastTime;
static NSDictionary *sample(BOOL detailed){
    static mach_timebase_info_data_t tb;
    if(!tb.denom)mach_timebase_info(&tb);
    double now=NSProcessInfo.processInfo.systemUptime,delta=now-lastTime;
    lastTime=now;
    static host_cpu_load_info_data_t old;
    host_cpu_load_info_data_t load={};mach_msg_type_number_t count=HOST_CPU_LOAD_INFO_COUNT;
    host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,(host_info_t)&load,&count);
    BOOL valid=previous && delta>0 && delta<6;
    double total=0,idle=load.cpu_ticks[CPU_STATE_IDLE]-old.cpu_ticks[CPU_STATE_IDLE];
    for(int i=0;i<CPU_STATE_MAX;i++)total+=load.cpu_ticks[i]-old.cpu_ticks[i];
    old=load;
    int pressure=0;size_t len=sizeof pressure;
    sysctlbyname("kern.memorystatus_vm_pressure_level",&pressure,&len,NULL,0);
    struct xsw_usage swap={};len=sizeof swap;sysctlbyname("vm.swapusage",&swap,&len,NULL,0);
    static pid_t ids[65536];
    int n=proc_listallpids(ids,sizeof ids);
    NSMutableDictionary *all=[NSMutableDictionary new];
    for(int i=0;i<n;i++){
        int pid=ids[i];if(pid<=1||pid==getpid())continue;
        struct proc_bsdinfo b={};struct rusage_info_v4 r={};
        if(proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,sizeof b)!=sizeof b || proc_pid_rusage(pid,RUSAGE_INFO_V4,(void*)&r))continue;
        NSString *name=str(b.pbi_name[0]?b.pbi_name:b.pbi_comm);
        BOOL mine=b.pbi_uid==getuid();
        if(mine && [name rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location==0){
            char path[PROC_PIDPATHINFO_MAXSIZE]={};
            if(proc_pidpath(pid,path,sizeof path)>0 && [str(path) containsString:@"/claude/versions/"])name=@"claude";
        }
        NSDictionary *prior=previous[@(pid)];
        if([prior[@"birth"] unsignedLongLongValue]!=r.ri_proc_start_abstime || ![name isEqual:prior[@"name"]])prior=nil;
        uint64_t ticks=r.ri_user_time+r.ri_system_time,base=[prior[@"ticks"] unsignedLongLongValue];
        double cpu=prior&&ticks>=base&&delta>0&&delta<6?(ticks-base)*100.0*tb.numer/tb.denom/1e9/delta:0;
        // PA_SUSP can remain set after SIGCONT. Require a stalled CPU clock as well.
        BOOL flagged=mine && (b.pbi_flags & PROC_FLAG_PA_SUSP);
        int still=flagged && prior && valid && ticks==base ? [prior[@"still"] intValue]+1 : 0;
        BOOL chrome=[name hasPrefix:@"Google Chrome"];
        ChromeFlags flags={0};
        NSString *own=prior[@"own"]?: (mine?tag(pid,chrome?&flags:NULL):@"");
        NSString *group=@"";
        if([name.lowercaseString hasPrefix:@"codex"])group=@"Codex";
        if([name hasPrefix:@"Orca"]||[name.lowercaseString hasPrefix:@"claude"])group=@"Orca / Claude";
        all[@(pid)]=[@{@"still":@(still),@"pid":@(pid),@"ppid":@(b.pbi_ppid),@"name":name,@"birth":@(r.ri_proc_start_abstime),@"ticks":@(ticks),@"cpu":@(cpu),@"mem":@(r.ri_phys_footprint),@"own":own,@"id":own.length?own:prior[@"id"]?:@"",@"group":group,@"mine":@(mine)} mutableCopy];
        if(chrome){
            NSMutableDictionary *entry=all[@(pid)];
            entry[@"chromeRole"]=prior[@"chromeRole"]?:chromeRole(flags);
            entry[@"automated"]=prior[@"automated"]?:@(flags.automated);
            if(valid&&cpu<1&&[entry[@"chromeRole"] isEqual:@"renderer"])
                entry[@"idleSince"]=prior[@"idleSince"]?:@(NSDate.date.timeIntervalSince1970*1000);
        }
    }
    NSMutableArray *rows=[NSMutableArray new];
    for(NSMutableDictionary *m in all.allValues){
        NSDictionary *p=m;
        for(int i=0;i<48;i++){
            NSDictionary *a=all[p[@"ppid"]];
            if(!a||[a[@"birth"] compare:p[@"birth"]]==NSOrderedDescending)break;
            if([a[@"own"] length]){if(![m[@"own"] length])m[@"id"]=a[@"own"];break;}
            if(![m[@"group"] length] && [a[@"group"] length])m[@"group"]=a[@"group"];
            p=a;
        }
        if([m[@"id"] length])m[@"group"]=@"Codex";
        NSMutableDictionary *row=[m mutableCopy];
        if(detailed&&[m[@"mine"] boolValue])row[@"cwd"]=directory([m[@"pid"] intValue]);
        row[@"direct"]=@([m[@"own"] length]>0);
        [row removeObjectsForKeys:@[@"ticks",@"own",@"mine"]];
        [rows addObject:row];
    }
    previous=all;
    static NSArray *catalog;static double refresh;
    static BOOL error;
    if(!detailed){
        if(catalog){catalog=nil;[records removeAllObjects];}
        error=NO;
    }else if(!catalog||now-refresh>=1.8){
        NSArray *list=threads();error=!list;if(list)catalog=list;refresh=now;
    }
    return @{@"free":@(available()),@"threads":catalog?:@[],@"error":@(error),@"ps":rows,@"pressure":@(pressure),@"swap":@(swap.xsu_used),@"valid":@(valid),@"cpu":@(total&&valid?100*(1-idle/total):0),@"cores":@(NSProcessInfo.processInfo.activeProcessorCount),@"ram":@(NSProcessInfo.processInfo.physicalMemory),@"host":detailed?(NSHost.currentHost.localizedName?:@"Mac"):@"Mac"};
}
@interface Monitor : NSObject<NSApplicationDelegate,WKNavigationDelegate,WKScriptMessageHandler,NSMenuDelegate,NSWindowDelegate,NSPopoverDelegate>
@property(copy) NSDictionary *metrics;
@property(strong) NSImage *normalIcon;
@property(strong) NSImage *alertIcon;
@property BOOL restarting;
@property BOOL scanning;
@property BOOL measuring;
@property(copy) NSDictionary *report;
@property(copy) NSArray *options;
@property(strong) NSWindow *window;
@property(strong) WKWebView *web;
@property(strong) NSStatusItem *status;
@property BOOL busy;
@property(strong) BarHistory *history;
@property(strong) NSPopover *popover;
@property(copy) NSString *destination;
@property BOOL ready;
@property BOOL refreshPending;
@end
@implementation Monitor
-(NSRunningApplication *)orcaApp {
    for(NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.stablyai.orca"])
        if([app.executableURL.path isEqual:@"/Applications/Orca.app/Contents/MacOS/Orca"]&&!app.terminated)return app;
    return nil;
}
-(void)monitorNotice:(NSString *)text {
    [self show];
    NSAlert *alert=[NSAlert new];alert.messageText=text;
    [alert beginSheetModalForWindow:self.window completionHandler:nil];
}
-(void)openOrca {
    NSURL *url=[NSURL fileURLWithPath:@"/Applications/Orca.app"];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:^(NSRunningApplication *app,NSError *error){
        if(error)dispatch_async(dispatch_get_main_queue(),^{[self monitorNotice:@"無法開啟 Orca，請確認應用程式仍在「應用程式」資料夾。"];});
    }];
}
-(BOOL)resumeIfPaused:(NSRunningApplication *)app {
    pid_t pid=app.processIdentifier;
    if(pid<=1||app.terminated)return NO;
    struct proc_bsdinfo info={};
    if(proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,sizeof info)!=sizeof info||info.pbi_uid!=getuid())return NO;
    if(!(info.pbi_flags & PROC_FLAG_PA_SUSP))return YES;
    return !app.terminated && [self orcaApp].processIdentifier==pid && kill(pid,SIGCONT)==0;
}
-(void)resumeOrca {
    if(self.restarting)return;
    NSRunningApplication *app=[self orcaApp];
    if(app&&![self resumeIfPaused:app]){[self monitorNotice:@"無法確認 Orca 程序，未執行恢復。"];return;}
    [self openOrca];
}
-(void)restartOrca {
    if(self.restarting||self.window.attachedSheet)return;
    NSRunningApplication *app=[self orcaApp];
    if(!app){[self openOrca];return;}
    [self show];
    NSAlert *a=[NSAlert new];
    a.messageText=@"重新啟動 Orca？";
    a.informativeText=@"可能中斷 Claude Code、終端機任務或未儲存的工作。若只是暫停，請先使用「恢復 Orca」。寫輪眼只會要求正常結束，等 Orca 退出後再開啟。";
    [a addButtonWithTitle:@"取消"];[a addButtonWithTitle:@"重新啟動"].hasDestructiveAction=YES;
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r){
        if(r!=NSAlertSecondButtonReturn)return;
        if(app.terminated){[self openOrca];return;}
        if(![self resumeIfPaused:app]||![app terminate]){[self monitorNotice:@"Orca 未接受結束要求。已保留現有工作階段。"];return;}
        self.restarting=YES;
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:30];
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){
            if(!app.terminated&&deadline.timeIntervalSinceNow>0)return;
            [timer invalidate];self.restarting=NO;
            if(app.terminated)[self openOrca];
            else [self monitorNotice:@"Orca 仍未退出。請查看是否有待確認的視窗，寫輪眼未強制結束程序。"];
        }];
    }];
}

-(void)pushGrowth {
    if(!self.report||!self.ready)return;
    NSData *data=[NSJSONSerialization dataWithJSONObject:self.report options:0 error:nil];
    NSString *json=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"growthResult(%@)",json] completionHandler:nil];
}
-(void)scanGrowth:(BOOL)manual {
    if(self.measuring)return;
    if(!manual&&self.report&&time(NULL)-[self.report[@"at"] longValue]<300){[self pushGrowth];return;}
    self.measuring=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND,0),^{
        NSDictionary *r=growthReport(NSHomeDirectory(),usageHistoryPath(),time(NULL));
        dispatch_async(dispatch_get_main_queue(),^{
            self.report=r;self.measuring=NO;[self pushGrowth];
        });
    });
}
-(void)revealGrowth:(NSString *)relative {
    for(NSDictionary *row in self.report[@"rows"]){
        if(![row[@"path"] isEqual:relative])continue;
        NSString *home=NSHomeDirectory();
        NSString *path=[[home stringByAppendingPathComponent:relative] stringByStandardizingPath];
        if(![path isEqual:home]&&![path hasPrefix:[home stringByAppendingString:@"/"]])return;
        if(![path.stringByResolvingSymlinksInPath isEqual:path])return;
        BOOL dir=NO;
        if([NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&dir]&&dir)
            [NSWorkspace.sharedWorkspace selectFile:nil inFileViewerRootedAtPath:path];
        return;
    }
}

-(void)manageCaches:(NSArray *)chosen {
    self.scanning=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSString *home=NSHomeDirectory();
        int done=0;
        for(NSDictionary *item in chosen)if(clearChoice(home,item,runningTools(),time(NULL)-600))done++;
        NSArray *items=scanCaches(home,runningTools(),time(NULL)-600);
        NSDictionary *response=@{@"items":items,@"done":@(done),@"total":@(chosen.count),@"free":@(available())};
        NSData *data=[NSJSONSerialization dataWithJSONObject:response options:0 error:nil];
        NSString *json=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(),^{
            self.options=items;self.scanning=NO;
            [self.web evaluateJavaScript:[NSString stringWithFormat:@"cacheResult(%@)",json] completionHandler:nil];
        });
    });
}
// Never start a browser or terminate a helper. Match the same live app again
// after confirmation so a replacement process cannot receive a stale request.
-(void)chromeAction:(NSDictionary *)request {
    NSNumber *pid=request[@"chromePID"];
    NSString *action=request[@"action"];
    if(![pid isKindOfClass:NSNumber.class]||![action isKindOfClass:NSString.class])return;
    struct rusage_info_v4 usage={};
    if(pid.intValue<=1||proc_pid_rusage(pid.intValue,RUSAGE_INFO_V4,(void *)&usage)||
       ![request[@"birth"] isEqual:@(usage.ri_proc_start_abstime).stringValue])return;
    NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
    if(![app.bundleIdentifier isEqual:@"com.google.Chrome"]||app.terminated||
       ![app.executableURL.lastPathComponent isEqual:@"Google Chrome"])return;
    if([action isEqual:@"focus"]||[action isEqual:@"tabs"]){
        if([action isEqual:@"tabs"]){
            NSPasteboard *board=NSPasteboard.generalPasteboard;
            [board clearContents];
            [board setString:@"chrome://discards/" forType:NSPasteboardTypeString];
        }
        [app activateWithOptions:0];
        return;
    }
    if(![action isEqual:@"quit"]||self.window.attachedSheet)return;
    NSAlert *alert=[NSAlert new];
    alert.messageText=@"結束這個 Chrome 實例？";
    alert.informativeText=[NSString stringWithFormat:@"主程序 PID %d 的所有視窗都會關閉，代理工作、表單和下載可能中斷。請先儲存。只會要求正常結束，不會強制終止或清除資料。",pid.intValue];
    [alert addButtonWithTitle:@"取消"];
    [alert addButtonWithTitle:@"結束 Chrome"];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse choice){
        if(choice==NSAlertSecondButtonReturn&&!app.terminated&&![app terminate])
            [self monitorNotice:@"Chrome 沒有接受結束要求，請切到 Chrome 確認。"];
    }];
}
-(void)userContentController:(WKUserContentController*)controller didReceiveScriptMessage:(WKScriptMessage*)message {
    if(!message.frameInfo.isMainFrame||!message.frameInfo.request.URL.isFileURL)return;
    id body=message.body;
    if([body isKindOfClass:NSDictionary.class]){
        if(body[@"chromePID"]){[self chromeAction:body];return;}
        NSString *text=body[@"copyReport"];
        if(![text isKindOfClass:NSString.class]||!text.length||text.length>64000)return;
        NSPasteboard *board=NSPasteboard.generalPasteboard;
        [board clearContents];
        BOOL ok=[board setString:text forType:NSPasteboardTypeString];
        [self.web evaluateJavaScript:ok?@"copyResult(true)":@"copyResult(false)" completionHandler:nil];
        return;
    }
    if([body isKindOfClass:NSString.class]){
        if([body isEqual:@"growth"]||[body isEqual:@"refreshGrowth"]){[self scanGrowth:[body isEqual:@"refreshGrowth"]];return;}
        if([body hasPrefix:@"reveal:"]){[self revealGrowth:[body substringFromIndex:7]];return;}
        if([body isEqual:@"scan"]){if(!self.scanning)[self manageCaches:@[]];return;}
        NSUUID *thread=[[NSUUID alloc]initWithUUIDString:body];
        if(thread)[NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:[@"codex://threads/" stringByAppendingString:thread.UUIDString.lowercaseString]]];
        return;
    }
    if(self.scanning||![body isKindOfClass:NSArray.class])return;
    NSMutableArray *chosen=[NSMutableArray new],*lines=[NSMutableArray new];
    uint64_t total=0;
    for(NSDictionary *item in self.options){
        if([item[@"lock"] length]||![body containsObject:item[@"id"]])continue;
        [chosen addObject:item];total+=[item[@"size"] unsignedLongLongValue];
        [lines addObject:[NSString stringWithFormat:@"%@\n~/%@",item[@"name"],item[@"path"]]];
    }
    if(!chosen.count){[self manageCaches:@[]];return;}
    self.scanning=YES;
    NSAlert *a=[NSAlert new];
    a.messageText=[NSString stringWithFormat:@"永久清除 %lu 項快取？",(unsigned long)chosen.count];
    a.informativeText=[NSString stringWithFormat:@"約 %.1f MiB，不會移到垃圾桶。下次使用可能需重新下載或編譯。\n\n%@",total/1048576.,[lines componentsJoinedByString:@"\n"]];
    [a addButtonWithTitle:@"取消"];[a addButtonWithTitle:@"永久清除"].hasDestructiveAction=YES;
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r){
        if(r==NSAlertSecondButtonReturn)[self manageCaches:chosen];
        else {self.scanning=NO;[self.web evaluateJavaScript:@"cancelClean()" completionHandler:nil];}
    }];
}

-(void)createDashboard{
    self.window=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,930,680) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed=NO;self.window.minSize=NSMakeSize(740,550);
    self.window.title=@"寫輪眼   ·   Project Sharingan";
    self.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.delegate=self;
    [self.window center];
    [self.window setFrameAutosaveName:@"SharinganDashboard"];
    self.web=[[WKWebView alloc]initWithFrame:self.window.contentView.bounds];self.web.navigationDelegate=self;
    [self.web.configuration.userContentController addScriptMessageHandler:self name:@"monitor"];
    self.window.contentView=self.web;
    NSURL *url=[NSBundle.mainBundle URLForResource:@"index" withExtension:@"html"];
    [self.web loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
}
-(void)windowWillClose:(NSNotification *)note{
    if(note.object!=self.window)return;
    self.ready=NO;self.destination=nil;
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"monitor"];
    self.web.navigationDelegate=nil;
    [self.web stopLoading];
    self.window.delegate=nil;
    [self.web removeFromSuperview];
    self.web=nil;self.window=nil;self.options=nil;
}
-(void)openPage:(NSButton *)button{
    self.destination=@[@"home",@"work",@"chrome",@"clean"][button.tag];
    [self show];
}
-(void)show{
    [self.popover close];
    if(!self.window)[self createDashboard];
    if(self.window.miniaturized)[self.window deminiaturize:nil];
    [NSApp activateIgnoringOtherApps:YES];[self.window makeKeyAndOrderFront:nil];
    if(self.ready)[self requestSnapshot];
}
-(void)popoverDidClose:(NSNotification *)note{
    if(note.object==self.popover)self.popover=nil;
}
-(void)toggleOverview{
    if(self.popover.shown){[self.popover close];return;}
    if(!self.popover){
        self.popover=[NSPopover new];
        self.popover.delegate=self;
        self.popover.animates=NO;
        self.popover.behavior=NSPopoverBehaviorTransient;
        self.popover.contentViewController=[[QuickView alloc]initWithTarget:self];
        self.popover.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    }
    [(QuickView *)self.popover.contentViewController refresh:self.metrics];
    NSStatusBarButton *button=self.status.button;
    [self.popover showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMinY];
}
-(NSArray *)barSelection {
    return [NSUserDefaults.standardUserDefaults stringArrayForKey:@"menuMetrics"]?:@[@"cpu",@"pressure",@"free"];
}
-(void)updateBar {
    NSDictionary *d=self.metrics;
    if(!d)return;
    BOOL warning=[d[@"alerts"] count]>0;
    NSStatusBarButton *button=self.status.button;
    NSString *text=barTitle(d,self.barSelection);
    button.image=barImage(text,warning?self.alertIcon:self.normalIcon);
    NSString *info=[NSString stringWithFormat:@"%@　%@\n磁碟可用 %.2f GiB　交換空間 %.2f GiB\n有本機程序的 Codex %@",
                    d[@"cpu"],d[@"pressure"],[d[@"freeGiB"] doubleValue],[d[@"swapGiB"] doubleValue],d[@"agents"]];
    button.toolTip=[NSString stringWithFormat:@"寫輪眼\n%@\n點一下展開快速總覽，按右鍵調整顯示項目。",info];
    [button setAccessibilityLabel:[@"寫輪眼 " stringByAppendingString:info]];
}
-(void)toggleMetric:(NSMenuItem *)sender {
    NSMutableArray *chosen=[self.barSelection mutableCopy];
    if([chosen containsObject:sender.representedObject])[chosen removeObject:sender.representedObject];
    else [chosen addObject:sender.representedObject];
    [NSUserDefaults.standardUserDefaults setObject:chosen forKey:@"menuMetrics"];
    sender.state=[chosen containsObject:sender.representedObject]?NSControlStateValueOn:NSControlStateValueOff;
    [self updateBar];
}
-(NSMenu *)metricMenu {
    NSMenu *menu=[[NSMenu alloc]initWithTitle:@"選單列顯示"];
    for(NSUInteger i=0;i<barKeys().count;i++){
        NSMenuItem *item=[menu addItemWithTitle:barNames()[i] action:@selector(toggleMetric:) keyEquivalent:@""];
        item.target=self;item.representedObject=barKeys()[i];
        item.state=[self.barSelection containsObject:item.representedObject]?NSControlStateValueOn:NSControlStateValueOff;
    }
    return menu;
}
-(void)menuNeedsUpdate:(NSMenu *)menu {
    for(NSMenuItem *item in menu.itemArray)if(item.representedObject)
        item.state=[self.barSelection containsObject:item.representedObject]?NSControlStateValueOn:NSControlStateValueOff;
}
-(void)barClick:(id)sender {
    NSEvent *event=NSApp.currentEvent;
    if(event.type!=NSEventTypeRightMouseUp&&!(event.modifierFlags & NSEventModifierFlagControl)){[self toggleOverview];return;}
    [self.popover close];
    NSMenu *menu=[NSMenu new];
    [menu addItemWithTitle:@"展開完整面板" action:@selector(show) keyEquivalent:@""].target=self;
    if(self.metrics){
        [menu addItem:NSMenuItem.separatorItem];
        for(NSString *line in [self.status.button.toolTip componentsSeparatedByString:@"\n"])
            if(![line isEqual:@"寫輪眼"]&&![line hasPrefix:@"點一下"])[menu addItemWithTitle:line action:nil keyEquivalent:@""];
    }
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"選單列顯示" action:nil keyEquivalent:@""].submenu=self.metricMenu;
    [menu addItemWithTitle:@"恢復 Orca" action:@selector(resumeOrca) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"重新啟動 Orca…" action:@selector(restartOrca) keyEquivalent:@""].target=self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"結束寫輪眼" action:@selector(terminate:) keyEquivalent:@""].target=NSApp;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSHeight(self.status.button.bounds)) inView:self.status.button];
}

-(void)applicationDidFinishLaunching:(NSNotification*)note{
    self.history=[BarHistory new];
    self.status=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.normalIcon=[NSImage imageWithSystemSymbolName:@"eye.fill" accessibilityDescription:@"寫輪眼"];
    self.alertIcon=[NSImage imageWithSystemSymbolName:@"exclamationmark.triangle.fill" accessibilityDescription:@"資源警示"];
    self.status.button.imagePosition=NSImageOnly;
    self.status.button.image=barImage(@"",self.normalIcon);
    self.status.button.target=self;self.status.button.action=@selector(barClick:);
    [self.status.button sendActionOn:NSEventMaskLeftMouseUp|NSEventMaskRightMouseUp];
    NSMenu *main=[NSMenu new],*menu=[NSMenu new];NSMenuItem *root=[NSMenuItem new];[main addItem:root];root.submenu=menu;
    [menu addItemWithTitle:@"顯示寫輪眼" action:@selector(show) keyEquivalent:@"0"].target=self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenu *settings=self.metricMenu;settings.delegate=self;
    [menu addItemWithTitle:@"選單列顯示" action:nil keyEquivalent:@""].submenu=settings;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"恢復 Orca" action:@selector(resumeOrca) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"重新啟動 Orca…" action:@selector(restartOrca) keyEquivalent:@""].target=self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"複製" action:@selector(copy:) keyEquivalent:@"c"];
    [menu addItemWithTitle:@"貼上" action:@selector(paste:) keyEquivalent:@"v"];
    [menu addItemWithTitle:@"全選" action:@selector(selectAll:) keyEquivalent:@"a"];
    [menu addItemWithTitle:@"關閉視窗" action:@selector(performClose:) keyEquivalent:@"w"];
    [menu addItemWithTitle:@"結束寫輪眼" action:@selector(terminate:) keyEquivalent:@"q"];NSApp.mainMenu=main;
    // One native timer for the whole app lifetime, independent of WebKit.
    [self tick];
    NSTimer *timer=[NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer){[self tick];}];
    timer.tolerance=.2;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    [self scanGrowth:NO];
    [NSTimer scheduledTimerWithTimeInterval:4*3600 repeats:YES block:^(NSTimer *timer){[self scanGrowth:NO];}];
}
-(BOOL)applicationShouldHandleReopen:(NSApplication*)sender hasVisibleWindows:(BOOL)visible{
    [self show];return YES;
}
-(void)webView:(WKWebView*)web didFinishNavigation:(WKNavigation*)navigation{
    if(web!=self.web)return;
    self.ready=YES;[self requestSnapshot];
}
-(void)webViewWebContentProcessDidTerminate:(WKWebView *)web{
    if(web==self.web){self.ready=NO;[web reload];}
}
-(void)requestSnapshot{
    if(self.busy)self.refreshPending=YES;
    else [self tick];
}
-(void)tick{
    if(self.busy)return;
    self.busy=YES;
    BOOL detailed=self.ready&&self.window.visible&&!self.window.miniaturized;
    __weak WKWebView *target=detailed?self.web:nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{@autoreleasepool{
        NSDictionary *snap=sample(detailed);
        NSDictionary *metrics=[self.history record:snap];
        NSString *json=nil;
        if(detailed){
            NSMutableDictionary *payload=[snap mutableCopy];
            payload[@"cpuLevel"]=metrics[@"cpuLevel"];
            payload[@"cooling"]=metrics[@"cooling"];
            payload[@"barEvents"]=self.history.events;
            payload[@"barHistory"]=self.history.series;
            NSData *data=[NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
            json=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
        }
        dispatch_async(dispatch_get_main_queue(),^{
            self.busy=NO;
            self.metrics=metrics;
            [self updateBar];
            if(self.popover.shown)[(QuickView *)self.popover.contentViewController refresh:metrics];
            if(json&&self.ready&&target==self.web){
                NSString *go=self.destination?[NSString stringWithFormat:@";go('%@')",self.destination]:@"";
                self.destination=nil;
                [self.web evaluateJavaScript:[NSString stringWithFormat:@"update(%@,true)%@",json,go] completionHandler:nil];
            }
            if(self.refreshPending){self.refreshPending=NO;[self tick];}
        });
    }});
}
@end
// Run the dashboard's diagnostic rules without starting NSApplication.
static int printReport(BOOL json) {
    NSURL *url=[NSBundle.mainBundle URLForResource:@"report" withExtension:@"js"];
    NSString *source=url?[NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil]:nil;
    JSContext *context=[JSContext new];
    if(source)[context evaluateScript:source];
    if(!source||context.exception||context[@"cliReport"].isUndefined)return 1;

    NSMutableArray *window=[NSMutableArray array];
    sample(YES);
    for(int i=0;i<5;i++){@autoreleasepool{
        sleep(1);
        NSDictionary *snapshot=sample(YES);
        if(![snapshot[@"valid"] boolValue])[window removeAllObjects];
        [window addObject:snapshot];
    }}
    NSData *data=[NSJSONSerialization dataWithJSONObject:window options:0 error:nil];
    if(!data)return 1;
    NSString *input=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
    JSValue *output=[context[@"cliReport"] callWithArguments:@[input,str(getenv("CODEX_THREAD_ID")).lowercaseString,@(json)]];
    if(context.exception||!output.isString)return 1;
    puts(output.toString.UTF8String);
    return 0;
}

int main(int argc,char **argv){@autoreleasepool{
    records=[NSMutableDictionary new];
    if(argc>1&&(!strncmp(argv[1],"--",2)||!strcmp(argv[1],"-h"))){
        if(argc==2&&(!strcmp(argv[1],"--json")||!strcmp(argv[1],"--status"))){
            int rc=printReport(!strcmp(argv[1],"--json"));
            if(rc)fputs("Unable to generate report. Check the app bundle.\n",stderr);
            return rc;
        }
        if(argc!=2||strcmp(argv[1],"--sample")){
            BOOL help=argc==2&&(!strcmp(argv[1],"--help")||!strcmp(argv[1],"-h"));
            fputs("Sharingan [--status | --json | --help]\n"
                  "  --status  本機診斷摘要（約 5 秒）\n"
                  "  --json    Read-only redacted JSON v1 (about 5 seconds)\n"
                  "  --sample  Private raw diagnostics. Contains sensitive data. Do not share.\n",help?stdout:stderr);
            return help?0:64;
        }
        sample(YES);sleep(1);NSData *d=[NSJSONSerialization dataWithJSONObject:sample(YES) options:0 error:nil];
        fwrite(d.bytes,1,d.length,stdout);return 0;
    }
    NSApplication *app=NSApplication.sharedApplication;
    Monitor *delegate=[Monitor new];app.delegate=delegate;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];[app run];
}return 0;}
