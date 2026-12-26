// Use the same sample as the dashboard. No extra timers or process scans.
static NSArray *barKeys(void){
    return @[@"cpu",@"pressure",@"free",@"agents",@"swap"];
}
static NSArray *barNames(void){
    return @[@"全機 CPU",@"記憶體壓力",@"磁碟可用空間",@"有本機程序的 Codex 對話",@"交換空間用量"];
}
static NSDictionary *barData(NSDictionary *s,BOOL high,BOOL recovering){
    int pressure=[s[@"pressure"] intValue];
    double freeGiB=[s[@"free"] doubleValue]/1073741824.,swap=[s[@"swap"] doubleValue]/1073741824.;
    BOOL low=freeGiB<10;
    NSString *level=pressure==4?@"危急":pressure==2?@"偏高":pressure==1?@"正常":@"未知";
    NSString *cpu=[s[@"valid"] boolValue]?[NSString stringWithFormat:@"%.0f%%",[s[@"cpu"] doubleValue]]:@"—";
    NSMutableSet *threads=[NSMutableSet set];
    for(NSDictionary *p in s[@"ps"])if([p[@"id"] length])[threads addObject:p[@"id"]];
    NSMutableArray *alerts=[NSMutableArray new];
    if(pressure>=2)[alerts addObject:[@"記憶體" stringByAppendingString:level]];
    else if(recovering)[alerts addObject:@"回穩觀察"];
    if(high)[alerts addObject:@"CPU 過高"];
    if(low)[alerts addObject:@"空間不足"];
    return @{@"cpu":[@"CPU " stringByAppendingString:cpu],
             @"pressure":[@"記憶體" stringByAppendingString:level],
             @"free":[NSString stringWithFormat:@"剩 %.1fG",freeGiB],
             @"swap":[NSString stringWithFormat:@"Swap %.1fG",swap],
             @"agents":[NSString stringWithFormat:@"對話 %lu",(unsigned long)threads.count],
             @"alerts":alerts,@"freeGiB":@(freeGiB),@"swapGiB":@(swap),@"level":level};
}
static NSString *barTitle(NSDictionary *data,NSArray *selected){
    NSMutableArray *parts=[NSMutableArray new];
    for(NSString *key in barKeys())if([selected containsObject:key])[parts addObject:data[key]];
    for(NSString *alert in data[@"alerts"]){
        if([parts containsObject:alert])continue;
        if([alert isEqual:@"空間不足"]&&[selected containsObject:@"free"])continue;
        if([alert isEqual:@"CPU 過高"]&&[selected containsObject:@"cpu"])continue;
        [parts addObject:alert];
    }
    return [parts componentsJoinedByString:@"  ·  "];
}
static NSAttributedString *barLabel(NSString *text){
    return [[NSAttributedString alloc] initWithString:text attributes:@{
        NSForegroundColorAttributeName:NSColor.whiteColor,
        NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium]
    }];
}
