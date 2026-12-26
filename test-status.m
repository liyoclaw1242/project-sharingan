#import <Cocoa/Cocoa.h>
#import "Status.h"
#import "Overview.h"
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
    for(NSString *name in @[@"eye.fill",@"exclamationmark.triangle.fill"]){
        NSImage *icon=[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
        NSImage *image=barImage(t,icon);
        assert(!image.isTemplate && image.size.width>barImage(@"",icon).size.width);
        NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
        int whiteIcon=0,whiteText=0;
        for(int x=0;x<rep.pixelsWide;x++)for(int y=0;y<rep.pixelsHigh;y++){
            NSColor *c=[[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            if(c.alphaComponent>.75 && c.redComponent>.95 && c.greenComponent>.95 && c.blueComponent>.95){
                if(x<22*rep.pixelsWide/image.size.width)whiteIcon++;else whiteText++;
            }
        }
        assert(whiteIcon>10 && whiteText>30);
    }
    puts("PASS rendered white status icons and labels");
    s[@"valid"]=@NO;assert([barData(s,NO,NO)[@"cpu"] containsString:@"—"]);
    BarHistory *history=[BarHistory new];
    s[@"pressure"]=@1;s[@"valid"]=@YES;s[@"cpu"]=@95;s[@"free"]=@(16ULL<<30);
    s[@"ps"]=@[@{@"pid":@5,@"name":@"a",@"cpu":@1,@"mem":@2048},
               @{@"pid":@6,@"name":@"b",@"cpu":@90,@"mem":@1024}];
    assert([[[history record:s][@"leaders"] firstObject][0] hasPrefix:@"a"]);
    [history record:s];
    NSDictionary *busy=[history record:s];
    assert([busy[@"cpuLevel"] intValue]==2&&[busy[@"leaders"][0][0] hasPrefix:@"b"]);
    assert(history.events.count==1);
    for(int i=0;i<70;i++)[history record:s];
    assert(history.series.count==60&&history.events.count==1);
    s[@"valid"]=@NO;s[@"cpu"]=@0;
    assert([[history record:s][@"cpuLevel"] intValue]==0);
    assert(history.series.count==1);
    s[@"valid"]=@YES;
    for(int i=0;i<50;i++){s[@"pressure"]=i%2?@2:@4;[history record:s];}
    assert(history.events.count==20);
    puts("PASS native history limits, ranking and wake reset");
    puts("PASS metric selection, visibility, thread deduplication, alerts and warm-up");
}return 0;}
