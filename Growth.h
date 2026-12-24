#import <fts.h>
#import <sys/stat.h>

@interface FolderUsage : NSObject
@property long long total, added, changed, count, latest;
@property BOOL partial;
@property int depth;
@property long long peak;
@property(copy) NSString *child;
@end
@implementation FolderUsage
@end

static const long windowSeconds=72*3600;
static NSString *usageHistoryPath(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Sharingan/folder-sizes.plist"];
}
// Only local data. Do not descend through links or cross mount points.
static NSDictionary *folderScan(NSString *home, time_t now, int *missed) {
    NSSet *skip=[NSSet setWithArray:@[@"Google Drive",@"OrbStack",@".Trash",@".ssh",@".gnupg"]];
    NSSet *library=[NSSet setWithArray:@[@"Application Support",@"Caches",@"Developer",@"Logs",@"Android",@"Containers",@"Group Containers",@"pnpm"]];
    NSSet *split=[NSSet setWithArray:@[@"Documents/ChatGPT",@".claude/projects",@".codex/sessions",@"Library/Application Support",@"Library/Developer",@"Library/Caches",@"Library/Containers",@"Library/Group Containers",@"Library/Logs"]];
    NSMutableDictionary *folders=[NSMutableDictionary new];
    CFMutableSetRef linked=CFSetCreateMutable(NULL,0,NULL);
    char *path=strdup(home.fileSystemRepresentation);
    char *roots[]={path,NULL};
    FTS *tree=fts_open(roots,FTS_PHYSICAL|FTS_NOCHDIR|FTS_XDEV,NULL);
    size_t prefix=strlen(path)+1;
    if(!tree){free(path);CFRelease(linked);return nil;}
    FTSENT *e;
    long visits=0;
    while((e=fts_read(tree))) @autoreleasepool {
        if(++visits%4096==0)usleep(3000);
        int level=e->fts_level;
        if(e->fts_info==FTS_DP){
            FolderUsage *u=(__bridge FolderUsage *)e->fts_pointer;
            if(u&&level==u.depth+1&&u.added-e->fts_number>u.peak){
                u.peak=u.added-e->fts_number;u.child=str(e->fts_name);
            }
            continue;
        }
        if(e->fts_info==FTS_SL||e->fts_info==FTS_SLNONE)continue;
        if(!level){if(e->fts_info!=FTS_D)(*missed)++;continue;}
        if(e->fts_info==FTS_D && level<=3){
            NSString *name=str(e->fts_name), *rel=str(e->fts_path+prefix);
            if((level==1&&([skip containsObject:name]||[name hasPrefix:@"OneDrive"]))||
               (level==2&&[rel hasPrefix:@"Library/"]&&![library containsObject:name])||
               [rel isEqual:@"Library/Application Support/Sharingan"]){
                fts_set(tree,e,FTS_SKIP);continue;
            }
        }
        // Associate each file with a single bucket, including its subdirectories.
        FolderUsage *bucket=(__bridge FolderUsage *)e->fts_parent->fts_pointer;
        if(e->fts_info==FTS_D){
            if(level<=2|| (level==3&&[split containsObject:[str(e->fts_path+prefix) stringByDeletingLastPathComponent]])){
                NSString *rel=str(e->fts_path+prefix);
                if(!rel.length){fts_set(tree,e,FTS_SKIP);(*missed)++;continue;}
                bucket=[FolderUsage new];bucket.depth=level;folders[rel]=bucket;
            }
            e->fts_number=bucket.added;e->fts_pointer=(__bridge void *)bucket;continue;
        }
        if(e->fts_info==FTS_ERR||e->fts_info==FTS_NS||e->fts_info==FTS_DNR){
            (*missed)++;bucket.partial=YES;continue;
        }
        if(e->fts_info!=FTS_F)continue;
        struct stat *s=e->fts_statp;
        if(s->st_nlink>1){
            const void *key=(const void *)(uintptr_t)s->st_ino;
            if(CFSetContainsValue(linked,key))continue;
            CFSetAddValue(linked,key);
        }
        if(!bucket){bucket=folders[@"."];if(!bucket)folders[@"."]=bucket=[FolderUsage new];}
        long long bytes=s->st_blocks*512LL;
        bucket.total+=bytes;
        time_t born=s->st_birthtimespec.tv_sec, modified=s->st_mtime;
        if(born>=now-windowSeconds&&born<=now)bucket.added+=bytes;
        else if(modified>=now-windowSeconds&&modified<=now)bucket.changed+=bytes;
        else continue;
        bucket.count++;
        bucket.latest=MAX(bucket.latest,modified<=now?MAX(born,modified):born);
    }
    fts_close(tree);free(path);CFRelease(linked);
    return folders;
}
static NSDictionary *growthReport(NSString *home,NSString *file,time_t now){
    int missed=0;
    NSDictionary *folders=folderScan(home,now,&missed);
    if(!folders.count)return @{@"error":@YES,@"rows":@[]};
    NSMutableArray *history=[NSMutableArray new],*rows=[NSMutableArray new];
    for(NSDictionary *snap in [NSArray arrayWithContentsOfFile:file]){
        long age=now-[snap[@"at"] longValue];
        if(age>=0&&age<=windowSeconds)[history addObject:snap];
    }
    NSDictionary *base=history.firstObject;
    NSMutableDictionary *sizes=[NSMutableDictionary new];
    for(NSString *key in folders){
        FolderUsage *u=folders[key];
        if(!u.partial)sizes[key]=@(u.total);
        NSNumber *old=base[@"sizes"][key];
        BOOL known=old!=nil&&!u.partial;
        long long delta=known?u.total-old.longLongValue:0;
        if(!u.added&&!u.changed&&delta<=0)continue;
        [rows addObject:@{@"path":key,@"child":u.child?:@"",@"peak":@(u.peak),@"added":@(u.added),@"changed":@(u.changed),@"total":@(u.total),@"count":@(u.count),@"latest":@(u.latest),@"known":@(known),@"delta":@(delta),@"partial":@(u.partial)}];
    }
    BOOL saved=YES;
    if(!history.count||now-[history.lastObject[@"at"] longValue]>=4*3600){
        [history addObject:@{@"at":@(now),@"sizes":sizes}];
        [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
        NSData *data=[NSPropertyListSerialization dataWithPropertyList:history format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        saved=[data writeToFile:file atomically:YES];
    }
    NSMutableSet *leaders=[NSMutableSet new];
    for(NSString *metric in @[@"added",@"changed",@"delta"]){
        [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[metric] compare:a[metric]];}];
        for(int i=0;i<MIN(30,rows.count);i++)if([rows[i][metric] longLongValue]>0)[leaders addObject:rows[i]];
    }
    return @{@"at":@(now),@"since":base[@"at"]?:@0,@"rows":leaders.allObjects,@"missed":@(missed),@"saved":@(saved)};
}
