#import <Cocoa/Cocoa.h>
#import "Status.h"
int main(){@autoreleasepool{
    NSMutableDictionary *s=[@{@"valid":@YES,@"cpu":@32.1,@"pressure":@1,@"free":@(22ULL<<30),@"swap":@(3ULL<<30),@"ps":@[@{@"id":@"a"},@{@"id":@"a"},@{@"id":@""}]} mutableCopy];
    NSDictionary *d=barData(s,NO,NO);
    assert([barTitle(d,barKeys()) containsString:@"對話 1"]);
    assert(!barTitle(d,@[]).length);
    assert([barTitle(d,(@[@"cpu",@"pressure",@"free"])) isEqual:@"CPU 32%  ·  記憶體正常  ·  剩 22.0G"]);
    s[@"pressure"]=@4;s[@"free"]=@(5ULL<<30);
    NSString *t=barTitle(barData(s,YES,YES),@[]);
    assert([t containsString:@"記憶體危急"]&&[t containsString:@"空間不足"]&&[t containsString:@"CPU 過高"]);
    for(NSString *text in @[barTitle(d,barKeys()),t]){
        NSAttributedString *label=barLabel(text);
        assert([[label attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:NSColor.whiteColor]);
    }
    s[@"valid"]=@NO;assert([barData(s,NO,NO)[@"cpu"] containsString:@"—"]);
    puts("PASS metric selection, visibility, thread deduplication, alerts and warm-up");
}return 0;}
