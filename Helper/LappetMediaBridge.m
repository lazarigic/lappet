// LappetMediaBridge: reads "Now Playing" info from MediaRemote.
//
// MediaRemote is a PRIVATE Apple framework. There is no public API for reading what another
// app is playing, so this is the only way to do it, and a macOS update can break it at any time.
// Since macOS 15.4 MediaRemote only answers Apple-signed processes, so this library is loaded
// into the system perl (/usr/bin/perl) by lappet-media.pl instead of into the app itself.
//
// That loading technique comes from the open-source project mediaremote-adapter by
// Jonas van den Berg and contributors (https://github.com/ungive/mediaremote-adapter,
// BSD 3-Clause). This file is a smaller implementation written for Lappet; the license notice
// of mediaremote-adapter is reproduced in THIRD_PARTY_NOTICES.md.
//
// Protocol: one JSON object per line on stdout; commands on stdin
// ("toggle", "play", "pause", "next", "prev", "seek <sec>", "refresh").
// When stdin closes (the app quit), the process exits.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

typedef void (*MRRegisterFn)(dispatch_queue_t queue);
typedef void (*MRGetInfoFn)(dispatch_queue_t queue, void (^handler)(CFDictionaryRef info));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t queue, void (^handler)(Boolean isPlaying));
typedef void (*MRGetPIDFn)(dispatch_queue_t queue, void (^handler)(int pid));
typedef Boolean (*MRSendCommandFn)(int command, CFDictionaryRef options);
typedef void (*MRSetElapsedTimeFn)(double time);

static MRRegisterFn MRRegister;
static MRGetInfoFn MRGetInfo;
static MRGetIsPlayingFn MRGetIsPlaying;
static MRGetPIDFn MRGetPID;
static MRSendCommandFn MRSendCommand;
static MRSetElapsedTimeFn MRSetElapsedTime;

static dispatch_queue_t gQueue;
static dispatch_source_t gTimer;
static uint64_t gLastArtHash = 0;
static BOOL gFetchScheduled = NO;

static uint64_t fnv1a(NSData *data) {
    const uint8_t *p = data.bytes;
    uint64_t h = 1469598103934665603ULL;
    for (NSUInteger i = 0; i < data.length; i++) {
        h ^= p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static void emit(NSDictionary *obj) {
    if (![NSJSONSerialization isValidJSONObject:obj]) return;
    NSData *json = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSString *stringValue(id v) {
    return [v isKindOfClass:NSString.class] ? v : nil;
}

static NSNumber *finiteNumber(id v) {
    if (![v isKindOfClass:NSNumber.class]) return nil;
    double d = [(NSNumber *)v doubleValue];
    return isfinite(d) ? @(d) : nil;
}

static void fetchAndEmit(void) {
    MRGetInfo(gQueue, ^(CFDictionaryRef cfInfo) {
        NSDictionary *info = cfInfo ? [(__bridge NSDictionary *)cfInfo copy] : nil;
        MRGetIsPlaying(gQueue, ^(Boolean playing) {
            void (^finish)(int) = ^(int pid) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"type"] = @"info";
                out[@"playing"] = playing ? @YES : @NO;
                out[@"pid"] = @(pid);
                if (info) {
                    NSString *s;
                    NSNumber *n;
                    if ((s = stringValue(info[@"kMRMediaRemoteNowPlayingInfoTitle"]))) out[@"title"] = s;
                    if ((s = stringValue(info[@"kMRMediaRemoteNowPlayingInfoArtist"]))) out[@"artist"] = s;
                    if ((s = stringValue(info[@"kMRMediaRemoteNowPlayingInfoAlbum"]))) out[@"album"] = s;
                    if ((n = finiteNumber(info[@"kMRMediaRemoteNowPlayingInfoDuration"]))) out[@"duration"] = n;
                    if ((n = finiteNumber(info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]))) out[@"elapsed"] = n;
                    if ((n = finiteNumber(info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]))) out[@"rate"] = n;
                    id ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                    if ([ts isKindOfClass:NSDate.class]) out[@"timestamp"] = @([(NSDate *)ts timeIntervalSince1970]);
                    id art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                    if ([art isKindOfClass:NSData.class] && [(NSData *)art length] > 0) {
                        uint64_t h = fnv1a(art);
                        out[@"artworkId"] = [NSString stringWithFormat:@"%016llx", h];
                        if (h != gLastArtHash) {
                            out[@"artwork"] = [(NSData *)art base64EncodedStringWithOptions:0];
                            gLastArtHash = h;
                        }
                    } else {
                        gLastArtHash = 0;
                    }
                } else {
                    gLastArtHash = 0;
                }
                emit(out);
            };
            if (MRGetPID) {
                MRGetPID(gQueue, finish);
            } else {
                finish(0);
            }
        });
    });
}

static void scheduleFetch(void) {
    dispatch_async(gQueue, ^{
        if (gFetchScheduled) return;
        gFetchScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), gQueue, ^{
            gFetchScheduled = NO;
            fetchAndEmit();
        });
    });
}

static void *stdinLoop(void *unused) {
    (void)unused;
    char line[512];
    while (fgets(line, sizeof line, stdin)) {
        @autoreleasepool {
            NSString *raw = [NSString stringWithUTF8String:line];
            if (!raw) continue;
            NSString *cmd = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if ([cmd isEqualToString:@"toggle"]) MRSendCommand(2, NULL);
            else if ([cmd isEqualToString:@"play"]) MRSendCommand(0, NULL);
            else if ([cmd isEqualToString:@"pause"]) MRSendCommand(1, NULL);
            else if ([cmd isEqualToString:@"next"]) MRSendCommand(4, NULL);
            else if ([cmd isEqualToString:@"prev"]) MRSendCommand(5, NULL);
            else if ([cmd hasPrefix:@"seek "] && MRSetElapsedTime) {
                double t = [[cmd substringFromIndex:5] doubleValue];
                if (isfinite(t) && t >= 0) MRSetElapsedTime(t);
            }
            scheduleFetch();
        }
    }
    exit(0);
    return NULL;
}

__attribute__((visibility("default")))
void lappet_media_stream(void) {
    @autoreleasepool {
        void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (!mr) {
            fprintf(stderr, "lappet: MediaRemote unavailable\n");
            exit(2);
        }
        MRRegister = (MRRegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
        MRGetInfo = (MRGetInfoFn)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
        MRGetIsPlaying = (MRGetIsPlayingFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        MRGetPID = (MRGetPIDFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationPID");
        MRSendCommand = (MRSendCommandFn)dlsym(mr, "MRMediaRemoteSendCommand");
        MRSetElapsedTime = (MRSetElapsedTimeFn)dlsym(mr, "MRMediaRemoteSetElapsedTime");
        if (!MRRegister || !MRGetInfo || !MRGetIsPlaying || !MRSendCommand) {
            fprintf(stderr, "lappet: MediaRemote symbols missing\n");
            exit(3);
        }

        gQueue = dispatch_queue_create("lappet.media", DISPATCH_QUEUE_SERIAL);
        MRRegister(gQueue);

        NSArray<NSString *> *names = @[
            @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
        ];
        for (NSString *symbolName in names) {
            NSString *name = symbolName;
            CFStringRef *sym = (CFStringRef *)dlsym(mr, symbolName.UTF8String);
            if (sym && *sym) name = (__bridge NSString *)*sym;
            [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                              object:nil
                                                               queue:nil
                                                          usingBlock:^(NSNotification *note) {
                (void)note;
                scheduleFetch();
            }];
        }

        // Heartbeat: some players do not post every change.
        gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
        dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(gTimer, ^{ fetchAndEmit(); });
        dispatch_resume(gTimer);

        pthread_t thread;
        pthread_create(&thread, NULL, stdinLoop, NULL);
        pthread_detach(thread);

        scheduleFetch();
    }
    CFRunLoopRun();
    exit(0);
}
