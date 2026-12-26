// Parse only argv flags, never URLs, profile paths or arbitrary switch values.
typedef struct {
    BOOL renderer, extension, gpu, automated;
} ChromeFlags;

static void chromeFlag(ChromeFlags *flags,const char *arg){
    if(!strcmp(arg,"--type=renderer"))flags->renderer=YES;
    if(!strcmp(arg,"--extension-process"))flags->extension=YES;
    if(!strcmp(arg,"--type=gpu-process"))flags->gpu=YES;
    if(!strcmp(arg,"--enable-automation")||!strcmp(arg,"--headless")||
       !strncmp(arg,"--headless=",11)||!strcmp(arg,"--remote-debugging-pipe"))
        flags->automated=YES;
}

static NSString *chromeRole(ChromeFlags flags){
    if(flags.extension)return @"extension";
    if(flags.gpu)return @"gpu";
    if(flags.renderer)return @"renderer";
    return @"other";
}
