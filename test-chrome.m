#import <Cocoa/Cocoa.h>
#import "Chrome.h"
int main(void){@autoreleasepool{
    ChromeFlags flags={};
    chromeFlag(&flags,"--type=renderer");
    assert([chromeRole(flags) isEqual:@"renderer"]);
    chromeFlag(&flags,"--extension-process");
    assert([chromeRole(flags) isEqual:@"extension"]);
    chromeFlag(&flags,"--profile-directory=--headless");
    assert(!flags.automated);
    chromeFlag(&flags,"--headless=new");
    assert(flags.automated);
    ChromeFlags gpu={};
    chromeFlag(&gpu,"--type=gpu-process");
    assert([chromeRole(gpu) isEqual:@"gpu"]);
    puts("PASS Chrome process flags");
}return 0;}
