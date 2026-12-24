#import <Cocoa/Cocoa.h>
static NSString *str(const char *s){return [NSString stringWithUTF8String:s]?:@"";}
#import "Growth.h"
static NSDictionary *lookup(NSDictionary *report,NSString *key){
    for(NSDictionary *r in report[@"rows"])if([r[@"path"] isEqual:key])return r;
    return nil;
}
int main(){@autoreleasepool{
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *home=[dir stringByAppendingPathComponent:@"home"];
    NSString *history=[dir stringByAppendingPathComponent:@"history.plist"];
    NSString *sub=[home stringByAppendingPathComponent:@"Projects/Example/research"];
    assert([fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:nil]);
    NSString *one=[sub stringByAppendingPathComponent:@"one"];
    NSData *data=[NSMutableData dataWithLength:32768];
    assert([data writeToFile:one atomically:YES]);
    assert([fm linkItemAtPath:one toPath:[sub stringByAppendingPathComponent:@"hardlink"] error:nil]);
    assert([fm createSymbolicLinkAtPath:[sub stringByAppendingPathComponent:@"link"] withDestinationPath:dir error:nil]);
    time_t now=time(NULL);
    NSString *key=@"Projects/Example";
    NSDictionary *a=lookup(growthReport(home,history,now),key);
    assert([a[@"added"] longLongValue]>0&&[a[@"count"] intValue]==1&&![a[@"known"] boolValue]);
    assert([a[@"peak"] isEqual:a[@"added"]]&&[a[@"child"] isEqual:@"research"]);
    assert([data writeToFile:[sub stringByAppendingPathComponent:@"two"] atomically:YES]);
    NSDictionary *b=lookup(growthReport(home,history,now+30),key);
    assert([b[@"delta"] longLongValue]==[a[@"added"] longLongValue]);
    assert(!lookup(growthReport(home,history,now+windowSeconds+60),key));
    assert([fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:now+windowSeconds+120]} ofItemAtPath:one error:nil]);
    NSDictionary *c=lookup(growthReport(home,history,now+windowSeconds+130),key);
    assert([c[@"added"] longLongValue]==0&&[c[@"changed"] longLongValue]>0);
    assert([fm removeItemAtPath:dir error:nil]);
    puts("PASS 72-hour expiry, modified vs new, deduplication, subtree peak, baseline delta");
}return 0;}
