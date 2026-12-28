#import <AppKit/AppKit.h>
#import "adapter/globals.h"
#import "adapter/now_playing.h"
#import "utility/helpers.h"
#import "BridgePacket.h"
static id path;
static int clientPID;
static BridgePacket *encoder;
static dispatch_queue_t mainQ;
static int generation;
static BOOL queued;
static void publish(NSDictionary *data){
    @autoreleasepool {
        NSData *encoded=[encoder encode:data];
        if(encoded){fwrite(encoded.bytes,1,encoded.length,stdout);putchar('\n');fflush(stdout);}
    }
}
static void refresh(void){
    int g=++generation;
    MediaRemote *mr=g_mediaRemote;
    mr.getNowPlayingClients(mainQ,^(NSArray *clients){
        if(g!=generation)return;
        id match=nil;
        for(id client in clients){
            NSString *bundle=(__bridge NSString *)mr.nowPlayingClientGetBundleIdentifier(client);
            if([bundle isEqualToString:@"ru.yandex.desktop.music"]){match=client;break;}
        }
        clientPID=match?mr.nowPlayingClientGetProcessIdentifier(match):0;
        path=match?(__bridge_transfer id)mr.nowPlayingPlayerPathCreate(mr.getLocalOrigin(),match,nil):nil;
        if(!path){publish(@{});return;}
        id currentPath=path;
        mr.getNowPlayingInfoForPlayer(currentPath,true,mainQ,^(NSDictionary *info,id artwork){
            if(g!=generation)return;
            if(!info){publish(@{});return;}
            mr.getPlaybackStateForPlayer(currentPath,mainQ,^(unsigned state){
                if(g!=generation)return;
                NSMutableDictionary *payload=[convertNowPlayingInformation(info,true,false,false) mutableCopy];
                payload[@"playing"]=@(state==1);
                publish(payload);
            });
        });
    });
}
static void schedule(void){
    if(queued)return;
    queued=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,16*NSEC_PER_MSEC),mainQ,^{queued=NO;refresh();});
}
// Do not broadcast when another application owns system transport. Route
// only player controls back to the Yandex-specific accessibility client.
static void localControl(int code){
    if(code==2||code==4||code==5){printf("{\"localControl\":%d}\n",code);}
    else puts("{\"unavailable\":true}");
    fflush(stdout);
}
static void command(NSString *line, int retries){
    if([line isEqual:@"refresh"]){schedule();return;}
    if(!path){
        // A skip can briefly tear down Yandex's player path.
        if(retries>0){
            schedule();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,45*NSEC_PER_MSEC),mainQ,^{command(line,retries-1);});
        }else{localControl(line.intValue);}
        return;
    }
    int code=line.intValue;
    if(code!=0&&code!=1&&code!=2&&code!=4&&code!=5&&code!=24)return;
    int target=clientPID;
    g_mediaRemote.getNowPlayingApplicationPID(mainQ,^(int pid){
        if((pid<=0 || clientPID==0) && retries>0){
            schedule();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,45*NSEC_PER_MSEC),mainQ,^{command(line,retries-1);});
            return;
        }
        if(pid<=0||pid!=target||pid!=clientPID){
            localControl(code);return;
        }
        if(code==24){
            if(![line hasPrefix:@"24 "])return;
            g_mediaRemote.setElapsedTime(MAX(0,[[line substringFromIndex:3] doubleValue]));
        }else g_mediaRemote.sendCommand(code,nil);
        schedule();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,500*NSEC_PER_MSEC),mainQ,^{schedule();});
    });
}
void island_main(void){
    mainQ=dispatch_get_main_queue();encoder=[BridgePacket new];
    MediaRemote *mr=g_mediaRemote;
    if(!mr.nowPlayingClientGetProcessIdentifier||!mr.getNowPlayingClients||!mr.nowPlayingClientGetBundleIdentifier||!mr.nowPlayingPlayerPathCreate||!mr.getLocalOrigin||!mr.getNowPlayingInfoForPlayer||!mr.getPlaybackStateForPlayer)exit(2);
    for(NSString *name in @[kMRMediaRemoteNowPlayingInfoDidChangeNotification,kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification]){
       [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){schedule();}];
    }
    mr.registerForNowPlayingNotifications(mainQ);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        char line[128];
        while(fgets(line,sizeof(line),stdin)){
            @autoreleasepool{
                NSString *msg=[@(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                dispatch_async(mainQ,^{command(msg,5);});
            }
        }
        exit(0);
    });
    [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *t){schedule();}].tolerance=5;
    refresh();
    CFRunLoopRun();
    exit(0);
}
