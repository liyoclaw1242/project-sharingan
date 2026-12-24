#import <sys/mount.h>
#import <sys/stat.h>
#import <dirent.h>
#import <fcntl.h>

// Only these paths relative to the current user's home can be considered.
// The web view receives numeric choices, never authority to supply a path.
static NSArray *catalogue(void) {
    return @[
        @[@"Blender · Cycles 核心",@".cache/cycles/kernels",@"blender|cycles"],
        @[@"npm · 套件下載",@".npm/_cacache",@"npm|node|npx"],
        @[@"npm · 預編譯套件",@".npm/_prebuilds",@"npm|node|npx"],
        @[@"pip · 網路下載",@"Library/Caches/pip/http-v2",@"pip|python"],
        @[@"pip · 套件建置",@"Library/Caches/pip/wheels",@"pip|python"],
        @[@"Go · 編譯",@"Library/Caches/go-build",@"go|compile|gopls"],
        @[@"Rust Cargo · 套件下載",@".cargo/registry/cache",@"cargo|rust"],
        @[@"Homebrew · 下載",@"Library/Caches/Homebrew/downloads",@"brew|ruby|curl"],
        @[@"Homebrew · 套件索引",@"Library/Caches/Homebrew/api",@"brew|ruby|curl"],
        @[@"Clang · 模組",@"Library/Developer/Xcode/DerivedData/ModuleCache.noindex",@"xcode|clang|swift|sourcekit"],
        @[@"Chrome · 網頁",@"Library/Caches/Google/Chrome/Default/Cache",@"google chrome"],
        @[@"Chrome · 程式碼",@"Library/Caches/Google/Chrome/Default/Code Cache",@"google chrome"],
        @[@"Codex 瀏覽器 · 網頁",@"Library/Caches/Codex/Default/Partitions/codex-browser-app/Cache",@"codex|chatgpt"],
        @[@"Codex 瀏覽器 · 程式碼",@"Library/Caches/Codex/Default/Partitions/codex-browser-app/Code Cache",@"codex|chatgpt"],
        @[@"Codex · 程式碼",@"Library/Caches/Codex/Default/Code Cache",@"codex|chatgpt"],
        @[@"Orca 瀏覽器 · 網頁",@"Library/Application Support/Orca/Partitions/orca-browser/Cache",@"orca"],
        @[@"Orca 瀏覽器 · 程式碼",@"Library/Application Support/Orca/Partitions/orca-browser/Code Cache",@"orca"],
        @[@"Claude · 網頁",@"Library/Application Support/Claude/Cache",@"claude"],
        @[@"Notion · 網頁",@"Library/Application Support/Notion/Cache",@"notion"]
    ];
}
static uint64_t available(void){
    struct statfs s;
    return statfs(NSHomeDirectory().fileSystemRepresentation,&s)?0:(uint64_t)s.f_bavail*s.f_bsize;
}
static NSArray *runningTools(void){
    pid_t ids[65536];int n=proc_listallpids(ids,sizeof ids);
    NSMutableArray *names=[NSMutableArray new];
    for(int i=0;i<n;i++){
        char buf[256]={};
        if(proc_name(ids[i],buf,sizeof buf)>0)[names addObject:str(buf).lowercaseString];
    }
    return names;
}
static BOOL running(NSArray *names,NSString *tools){
    for(NSString *prefix in [tools componentsSeparatedByString:@"|"])
        for(NSString *name in names)if([prefix isEqual:@"go"]?[name isEqual:@"go"]:[name hasPrefix:prefix])return YES;
    return NO;
}
typedef struct { uint64_t bytes,files,signature; BOOL recent,unsafe; } Scan;
static const int dirFlags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;
static int cacheFD(NSString *home,NSString *path){
    int fd=open(home.fileSystemRepresentation,dirFlags);
    for(NSString *part in path.pathComponents){
        if(fd<0)return -1;
        if([part isEqual:@".."]||[part isEqual:@"/"]||[part isEqual:@"."]){close(fd);return -1;}
        int next=openat(fd,part.fileSystemRepresentation,dirFlags);
        close(fd);fd=next;
    }
    return fd;
}
// Descend through owned directories on this volume. Never follow links.
// A changed tree, special file, hard link or concurrent write stops cleanup.
static void walkCache(int fd,dev_t device,int depth,time_t cutoff,Scan *s,BOOL erase){
    DIR *dir=fdopendir(fd);
    if(!dir){close(fd);s->unsafe=YES;return;}
    while(!s->unsafe){
        errno=0;struct dirent *e=readdir(dir);
        if(!e){if(errno)s->unsafe=YES;break;}
        const char *name=e->d_name;
        if(!strcmp(name,".")||!strcmp(name,".."))continue;
        struct stat st;
        if(depth>48||fstatat(fd,name,&st,AT_SYMLINK_NOFOLLOW)||st.st_dev!=device||st.st_uid!=getuid()){s->unsafe=YES;break;}
        if(st.st_mtime>cutoff||st.st_ctime>cutoff)s->recent=YES;
        if(erase&&s->recent){s->unsafe=YES;break;}
        s->signature^=(uint64_t)st.st_ino*1099511628211ULL+(uint64_t)st.st_ctimespec.tv_nsec+st.st_ctime;
        if(S_ISDIR(st.st_mode)){
            int next=openat(fd,name,dirFlags);struct stat actual;
            if(next<0||fstat(next,&actual)||actual.st_ino!=st.st_ino||actual.st_dev!=device){
                if(next>=0)close(next);s->unsafe=YES;break;
            }
            walkCache(next,device,depth+1,cutoff,s,erase);
            if(erase&&!s->unsafe&&unlinkat(fd,name,AT_REMOVEDIR))s->unsafe=YES;
        }else if(S_ISREG(st.st_mode)&&st.st_nlink==1){
            if(erase&&unlinkat(fd,name,0)){s->unsafe=YES;break;}
            s->files++;s->bytes+=(uint64_t)st.st_blocks*512;
        }else s->unsafe=YES;
    }
    closedir(dir);
}
static Scan inspectCache(int fd,time_t cutoff,BOOL erase){
    Scan s={};struct stat st;
    if(fd<0||fstat(fd,&st)||st.st_uid!=getuid()){
        if(fd>=0)close(fd);s.unsafe=YES;return s;
    }
    s.signature=st.st_ino;
    walkCache(fd,st.st_dev,0,cutoff,&s,erase);
    return s;
}
static NSArray *scanCaches(NSString *home,NSArray *tools,time_t cutoff){
    NSMutableArray *items=[NSMutableArray new];
    NSInteger i=-1;
    for(NSArray *entry in catalogue())@autoreleasepool{
        i++;int fd=cacheFD(home,entry[1]);if(fd<0)continue;
        Scan s=inspectCache(fd,cutoff,NO);
        if(!s.files&&!s.unsafe)continue;
        NSString *lock=s.unsafe?@"無法安全確認":running(tools,entry[2])?@"相關程式執行中":s.recent?@"近 10 分鐘有變動":@"";
        [items addObject:@{@"id":@(i),@"name":entry[0],@"path":entry[1],@"size":@(s.bytes),@"count":@(s.files),@"token":[NSString stringWithFormat:@"%llu",s.signature],@"lock":lock}];
    }
    return items;
}
static BOOL clearChoice(NSString *home,NSDictionary *choice,NSArray *tools,time_t cutoff){
    NSUInteger i=[choice[@"id"] unsignedIntegerValue];
    if(i>=catalogue().count||[choice[@"lock"] length])return NO;
    NSArray *entry=catalogue()[i];
    if(running(tools,entry[2]))return NO;
    int fd=cacheFD(home,entry[1]);if(fd<0)return NO;
    int readFD=openat(fd,".",dirFlags);
    Scan s=inspectCache(readFD,cutoff,NO);
    if(s.unsafe||s.recent||s.bytes!=[choice[@"size"] unsignedLongLongValue]||s.files!=[choice[@"count"] unsignedLongLongValue]||
        ![choice[@"token"] isEqual:[NSString stringWithFormat:@"%llu",s.signature]]){
        close(fd);return NO;
    }
    Scan removed=inspectCache(fd,cutoff,YES);
    return !removed.unsafe&&removed.files==s.files;
}
