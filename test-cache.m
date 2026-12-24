#import <Cocoa/Cocoa.h>
#import <libproc.h>
static NSString *str(const char *s){return [NSString stringWithUTF8String:s]?:@"";}
#import "Cache.h"
int main(){@autoreleasepool{
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *home=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *root=[home stringByAppendingPathComponent:catalogue()[0][1]];
    NSString *inner=[root stringByAppendingString:@"/nested"];
    NSString *file=[inner stringByAppendingString:@"/sample"];
    NSString *safe=[home stringByAppendingString:@"/keep"];
    NSString *link=[root stringByAppendingString:@"/linked"];
    assert([fm createDirectoryAtPath:inner withIntermediateDirectories:YES attributes:nil error:nil]);
    NSData *data=[@"sample" dataUsingEncoding:NSUTF8StringEncoding];
    assert([data writeToFile:file atomically:YES]&&[data writeToFile:safe atomically:YES]);
    time_t future=time(NULL)+60;
    assert([scanCaches(home,@[],time(NULL)-600)[0][@"lock"] length]);
    assert([scanCaches(home,@[@"blender"],future)[0][@"lock"] length]);
    NSDictionary *item=scanCaches(home,@[],future)[0];
    assert(!clearChoice(home,item,@[@"blender"],future));
    assert([fm createSymbolicLinkAtPath:link withDestinationPath:safe error:nil]);
    assert(!clearChoice(home,item,@[],future));
    assert([fm removeItemAtPath:link error:nil]);
    assert([data writeToFile:link atomically:YES]);
    assert(!clearChoice(home,item,@[],future));
    assert([fm fileExistsAtPath:file]);
    item=scanCaches(home,@[],future)[0];
    assert(clearChoice(home,item,@[],future));
    assert(![fm fileExistsAtPath:file]&&[fm fileExistsAtPath:safe]&&[fm fileExistsAtPath:root]);
    assert([fm removeItemAtPath:root error:nil]);
    assert([fm createSymbolicLinkAtPath:root withDestinationPath:home error:nil]);
    assert(!clearChoice(home,item,@[],future));
    assert(cacheFD(home,@"../foo")==-1);
    assert([fm removeItemAtPath:home error:nil]);
    puts("PASS fixture deletion, active tools, recent files, changed content, links, path boundaries");
}return 0;}
