// Native status panel. Keep only small summaries while the dashboard is closed.
static NSArray *leaders(NSArray *rows,BOOL cpu){
    NSMutableArray *best=[NSMutableArray array];
    NSString *key=cpu?@"cpu":@"mem";
    for(NSDictionary *row in rows){
        NSUInteger pos=0;
        while(pos<best.count&&[best[pos][key] doubleValue]>=[row[key] doubleValue])pos++;
        if(pos>=3)continue;
        [best insertObject:row atIndex:pos];
        if(best.count>3)[best removeLastObject];
    }
    NSMutableArray *result=[NSMutableArray array];
    for(NSDictionary *p in best){
        NSString *name=[NSString stringWithFormat:@"%@  ·  %@",p[@"name"],p[@"pid"]];
        NSString *value=cpu?[NSString stringWithFormat:@"%.1f%%",[p[@"cpu"] doubleValue]]:
            [NSString stringWithFormat:@"%.0f MiB",[p[@"mem"] doubleValue]/1048576.];
        [result addObject:@[name,value]];
    }
    return result;
}

@interface BarHistory : NSObject
@property(strong) NSMutableArray *series,*events;
@property(copy) NSString *prior;
@property int cooling,high;
-(NSDictionary *)record:(NSDictionary *)snap;
@end
@implementation BarHistory
-(instancetype)init{
    if((self=[super init])){_series=[NSMutableArray new];_events=[NSMutableArray new];}
    return self;
}
-(NSDictionary *)record:(NSDictionary *)snap{
    BOOL valid=[snap[@"valid"] boolValue];
    if(!valid){[self.series removeAllObjects];self.high=self.cooling=0;self.prior=nil;}
    [self.series addObject:snap[@"cpu"]];
    if(self.series.count>60)[self.series removeObjectAtIndex:0];
    int pressure=[snap[@"pressure"] intValue];
    self.cooling=pressure>=2?6:MAX(0,self.cooling-1);
    double cpu=[snap[@"cpu"] doubleValue];
    self.high=valid&&cpu>=90?self.high+1:0;
    NSUInteger n=MIN(15,self.series.count),busy=0;
    for(NSUInteger i=self.series.count-n;i<self.series.count;i++)
        if([self.series[i] doubleValue]>=75)busy++;
    BOOL high=self.high>=3||(n>=5&&busy>=n*.8&&cpu>=75);
    BOOL low=[snap[@"free"] doubleValue]<10.*1073741824;
    NSMutableDictionary *m=[barData(snap,high,self.cooling>0) mutableCopy];
    m[@"cpuLevel"]=@(self.high>=3?2:high?1:0);
    m[@"cooling"]=@(pressure==1&&self.cooling>0);
    m[@"advice"]=pressure>=4?@"記憶體危急，先儲存工作":pressure>=2?@"記憶體吃緊，暫緩新任務":
        low?@"磁碟空間不足，先檢查用量":high?@"CPU 持續偏高，先讓任務完成":
        !pressure?@"記憶體壓力未知":!valid?@"正在取樣…":self.cooling?@"壓力剛回落，再觀察一下":
        cpu>=75?@"CPU 暫時升高":@"負載正常，可以繼續工作";
    BOOL rankCPU=high&&pressure<2;
    m[@"ranking"]=rankCPU?@"CPU 最高的程序":@"記憶體最高的程序";
    m[@"leaders"]=leaders(snap[@"ps"],rankCPU);
    NSString *key=[NSString stringWithFormat:@"%d/%d/%d",pressure,high,low];
    BOOL warning=pressure>=2||high||low;
    if(warning&&![key isEqual:self.prior]){
        NSString *stamp=[NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
        NSArray *top=[m[@"leaders"] firstObject];
        NSString *source=top?[NSString stringWithFormat:@"　%@　%@",m[@"ranking"],[top componentsJoinedByString:@"  "]]:@"";
        [self.events insertObject:[NSString stringWithFormat:@"%@　%@　%@　%@%@",stamp,[m[@"alerts"] componentsJoinedByString:@"、"],m[@"cpu"],m[@"swap"],source] atIndex:0];
        if(self.events.count>20)[self.events removeLastObject];
    }
    if(warning||!self.cooling)self.prior=key;
    return m;
}
@end

@interface QuickView : NSViewController
@property(strong) NSMutableArray<NSTextField *> *fields;
-(instancetype)initWithTarget:(id)target;
-(void)refresh:(NSDictionary *)metrics;
@end
@implementation QuickView
-(NSTextField *)label:(NSString *)title x:(CGFloat)x top:(CGFloat)y width:(CGFloat)width size:(CGFloat)size{
    NSTextField *field=[NSTextField labelWithString:title];
    field.frame=NSMakeRect(x,NSHeight(self.view.bounds)-y-24,width,24);
    field.font=[NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    field.lineBreakMode=NSLineBreakByTruncatingTail;
    field.textColor=NSColor.secondaryLabelColor;
    [self.view addSubview:field];
    return field;
}
-(instancetype)initWithTarget:(id)target{
    if(!(self=[super init]))return nil;
    self.view=[[NSView alloc]initWithFrame:NSMakeRect(0,0,372,374)];
    self.view.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.fields=[NSMutableArray new];
    NSColor *gold=[NSColor colorWithRed:1 green:.79 blue:.48 alpha:1];
    NSImageView *bird=[[NSImageView alloc]initWithFrame:NSMakeRect(241,302,120,60)];
    bird.image=[NSImage imageNamed:@"Preview"];
    bird.imageScaling=NSImageScaleProportionallyUpOrDown;
    bird.wantsLayer=YES;
    bird.layer.cornerRadius=10;bird.layer.masksToBounds=YES;
    [self.view addSubview:bird];
    [self label:@"寫輪眼   /   SHARINGAN" x:20 top:15 width:215 size:12].textColor=gold;
    [self.fields addObject:[self label:@"正在取樣…" x:20 top:39 width:221 size:16]];
    NSArray *names=@[@"全機 CPU",@"記憶體壓力",@"磁碟可用"];
    for(int i=0;i<3;i++){
        [self label:names[i] x:20+113*i top:84 width:108 size:12];
        NSTextField *field=[self label:@"—" x:20+113*i top:104 width:109 size:19];
        field.font=[NSFont monospacedDigitSystemFontOfSize:18 weight:NSFontWeightSemibold];
        field.textColor=NSColor.labelColor;
        [self.fields addObject:field];
    }
    [self.fields addObject:[self label:@"" x:20 top:137 width:340 size:12]];
    NSTextField *ranking=[self label:@"記憶體最高的程序" x:20 top:176 width:330 size:12];
    ranking.textColor=gold;
    [self.fields addObject:ranking];
    for(int i=0;i<3;i++){
        NSTextField *name=[self label:@"" x:20 top:201+i*27 width:231 size:13];
        name.textColor=NSColor.labelColor;
        [self.fields addObject:name];
        NSTextField *value=[self label:@"" x:250 top:201+i*27 width:100 size:13];
        value.alignment=NSTextAlignmentRight;
        value.font=[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
        [self.fields addObject:value];
    }
    for(NSNumber *y in @[@74,@166,@288]){
        NSBox *line=[[NSBox alloc]initWithFrame:NSMakeRect(20,374-y.doubleValue,332,1)];
        line.boxType=NSBoxSeparator;[self.view addSubview:line];
    }
    NSArray *labels=@[@"展開總覽",@"工作清單",@"Chrome",@"清理空間"];
    for(int i=0;i<4;i++){
        NSButton *button=[NSButton buttonWithTitle:labels[i] target:target action:@selector(openPage:)];
        button.tag=i;button.frame=NSMakeRect(15+87*i,45,81,32);
        button.font=[NSFont systemFontOfSize:12];
        if(!i)button.bezelColor=[NSColor colorWithRed:.64 green:.30 blue:.09 alpha:1];
        [self.view addSubview:button];
    }
    [self label:@"右鍵選單列圖示可調整顯示項目或結束寫輪眼" x:20 top:335 width:340 size:11];
    return self;
}
-(void)refresh:(NSDictionary *)m{
    if(!m)return;
    NSArray *f=self.fields;
    [f[0] setStringValue:m[@"advice"]];
    [f[0] setTextColor:[m[@"alerts"] count]?NSColor.systemOrangeColor:NSColor.systemCyanColor];
    [f[1] setStringValue:[m[@"cpu"] substringFromIndex:4]];
    [f[2] setStringValue:m[@"level"]];
    [f[3] setStringValue:[NSString stringWithFormat:@"%.1f GiB",[m[@"freeGiB"] doubleValue]]];
    [f[4] setStringValue:[NSString stringWithFormat:@"交換空間 %.2f GiB   ·   Codex 本機%@",
                         [m[@"swapGiB"] doubleValue],m[@"agents"]]];
    [f[5] setStringValue:m[@"ranking"]];
    for(int i=0;i<3;i++){
        NSArray *row=i<[m[@"leaders"] count]?m[@"leaders"][i]:@[@"",@""];
        [f[6+2*i] setStringValue:row[0]];
        [f[7+2*i] setStringValue:row[1]];
    }
}
@end
