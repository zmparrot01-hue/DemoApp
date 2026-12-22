//
//  FSVideoPlayerAdapter.m
//  MusicPlayer
//
//  FSPlayer 视频播放适配器实现
//

#import "FSVideoPlayerAdapter.h"
#import <FSPlayer/FSPlayer.h>

@implementation FSStreamInfo
@end

@interface FSVideoPlayerAdapter ()
@property (nonatomic, strong) FSPlayer *player;
@property (nonatomic, weak) UIView *container;
@property (nonatomic, strong) NSMutableArray<id> *observers;
@end

@implementation FSVideoPlayerAdapter

- (instancetype)initWithContent:(NSString *)content containerView:(UIView *)containerView {
    return [self initWithContent:content containerView:containerView headers:nil];
}

- (instancetype)initWithContent:(NSString *)content containerView:(UIView *)containerView headers:(NSString *)headers {
    self = [super init];
    if (self) {
        _container = containerView;
        _observers = [NSMutableArray array];

        FSOptions *options = [FSOptions optionsByDefault];
        [options setPlayerOptionIntValue:1 forKey:@"videotoolbox_hwaccel"];
        [options setPlayerOptionIntValue:1 forKey:@"framedrop"];
        [options setPlayerOptionIntValue:1 forKey:@"enable-accurate-seek"];
        [options setPlayerOptionIntValue:6 forKey:@"video-pictq-size"];
        // 网络流：开启持久连接与 TCP 无延迟，减少首帧等待与卡顿
        [options setPlayerOptionIntValue:1 forKey:@"http-persistent"];
        [options setPlayerOptionIntValue:1 forKey:@"tcp-nodelay"];
        options.currentPlaybackTimeNotificationInterval = 0.5;

        // WebDAV 等需要鉴权的网络流：通过 option 下发 HTTP headers。
        // 逐个尝试 IJK 兼容的方法名，跨 FSPlayer 版本都能生效；用字符串 selector 避免编译期依赖。
        if (headers.length > 0) {
            NSArray *selNames = @[@"setFormatOptionValue:forKey:",
                                  @"setPlayerOptionValue:forKey:",
                                  @"setOptionValue:forKey:"];
            for (NSString *name in selNames) {
                SEL sel = NSSelectorFromString(name);
                if ([options respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                    [options performSelector:sel withObject:headers withObject:@"headers"];
#pragma clang diagnostic pop
                    break;
                }
            }
        }

        FSPlayer *p = [[FSPlayer alloc] initWithContent:content options:options];
        self.player = p;

        UIView *renderView = p.view;
        renderView.frame = containerView.bounds;
        renderView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [containerView insertSubview:renderView atIndex:0];

        __weak typeof(self) weakSelf = self;
        [self observe:FSPlayerIsPreparedToPlayNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (self.onPrepared) self.onPrepared();
            CGSize s = self.player.naturalSize;
            if (s.width > 0 && s.height > 0 && self.onNaturalSize) self.onNaturalSize(s);
            if (self.onStreamsChanged) self.onStreamsChanged();
        }];
        [self observe:FSPlayerDidFinishNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            NSNumber *reason = note.userInfo[FSPlayerDidFinishReasonUserInfoKey];
            if (reason && reason.integerValue == FSFinishReasonPlaybackError) {
                if (self.onError) self.onError(@"视频播放出错，请尝试其他片源");
            }
            if (self.onFinish) self.onFinish();
        }];
        [self observe:FSPlayerPlaybackStateDidChangeNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (self.onStateChanged) self.onStateChanged([self.player isPlaying]);
        }];
        [self observe:FSPlayerCurrentPlaybackTimeDidChangeNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (self.onTimeUpdated) self.onTimeUpdated(self.player.currentPlaybackTime, self.player.duration);
        }];
        [self observe:FSPlayerSelectedStreamDidChangeNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (self.onStreamsChanged) self.onStreamsChanged();
        }];
        [self observe:FSPlayerNaturalSizeAvailableNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            CGSize s = self.player.naturalSize;
            if (s.width > 0 && s.height > 0 && self.onNaturalSize) self.onNaturalSize(s);
        }];
        [self observe:FSPlayerNoCodecFoundNotification block:^(NSNotification *note) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self && self.onError) return;
            if (self.onError) self.onError(@"视频格式不受支持，无法解码播放");
        }];
    }
    return self;
}

- (void)observe:(NSString *)name block:(void (^)(NSNotification *))block {
    id token = [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                                 object:self.player
                                                                  queue:[NSOperationQueue mainQueue]
                                                             usingBlock:block];
    [self.observers addObject:token];
}

- (void)dealloc {
    for (id token in self.observers) {
        [[NSNotificationCenter defaultCenter] removeObserver:token];
    }
    [self.observers removeAllObjects];
    if (self.player) {
        [self.player shutdown];
        self.player = nil;
    }
}

- (void)prepareAndPlay {
    self.player.shouldAutoplay = YES;
    [self.player prepareToPlay];
}
- (void)play { [self.player play]; }
- (void)pause { [self.player pause]; }
- (void)stop { [self.player stop]; }
- (void)shutdown { [self.player shutdown]; }
- (BOOL)isPlaying { return [self.player isPlaying]; }

- (NSTimeInterval)currentTime {
    return self.player.currentPlaybackTime;
}
- (void)setCurrentTime:(NSTimeInterval)currentTime {
    self.player.currentPlaybackTime = currentTime;
}
- (NSTimeInterval)duration { return self.player.duration; }
- (NSTimeInterval)playableDuration { return self.player.playableDuration; }

- (float)playbackRate {
    return self.player.playbackRate;
}
- (void)setPlaybackRate:(float)playbackRate {
    self.player.playbackRate = playbackRate;
}
- (float)playbackVolume {
    return self.player.playbackVolume;
}
- (void)setPlaybackVolume:(float)playbackVolume {
    self.player.playbackVolume = playbackVolume;
}

- (CGSize)naturalSize { return self.player.naturalSize; }

- (void)setFillScreen:(BOOL)fill {
    FSScalingMode mode = fill ? FSScalingModeAspectFill : FSScalingModeAspectFit;
    // player 与渲染视图都尝试设置，确保不同版本下生效
    if ([self.player respondsToSelector:@selector(setScalingMode:)]) {
        [self.player performSelector:@selector(setScalingMode:) withObject:@(mode)];
    }
    id renderView = self.player.view;
    if ([renderView respondsToSelector:@selector(setScalingMode:)]) {
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[renderView methodSignatureForSelector:@selector(setScalingMode:)]];
        [inv setSelector:@selector(setScalingMode:)];
        [inv setArgument:&mode atIndex:2];
        [inv invokeWithTarget:renderView];
    }
}

- (void)setRotationDegrees:(int)degrees {
    id renderView = self.player.view;
    // zRotateDegrees 是 float 属性，用 NSInvocation 传标量
    if ([renderView respondsToSelector:@selector(setZRotateDegrees:)]) {
        float d = (float)degrees;
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[renderView methodSignatureForSelector:@selector(setZRotateDegrees:)]];
        [inv setSelector:@selector(setZRotateDegrees:)];
        [inv setArgument:&d atIndex:2];
        [inv invokeWithTarget:renderView];
    }
}

#pragma mark - 字幕

- (BOOL)loadSubtitle:(NSURL *)url activate:(BOOL)activate {
    if (!self.player) return NO;
    if (activate) {
        return [self.player loadThenActiveSubtitle:url];
    } else {
        return [self.player loadSubtitleOnly:url];
    }
}

- (void)closeSubtitle {
    [self.player closeCurrentStream:FS_VAL_TYPE__SUBTITLE];
}

- (void)selectStream:(int)index {
    [self.player exchangeSelectedStream:index];
}

- (NSArray<FSStreamInfo *> *)streamsInfo {
    NSMutableArray<FSStreamInfo *> *result = [NSMutableArray array];
    NSDictionary *meta = self.player.monitor.mediaMeta;
    NSArray *streams = meta[FS_KEY_STREAMS];
    if (![streams isKindOfClass:[NSArray class]]) return result;

    for (NSDictionary *s in streams) {
        if (![s isKindOfClass:[NSDictionary class]]) continue;
        FSStreamInfo *info = [FSStreamInfo new];
        NSString *type = s[FS_KEY_STREAM_TYPE] ?: @"";
        info.type = type;
        NSNumber *idx = s[FS_KEY_STREAM_IDX];
        info.index = idx ? idx.intValue : -1;
        NSString *title = s[FS_KEY_TITLE];
        NSString *lang = s[FS_KEY_LANGUAGE];
        info.title = title.length ? title : [self defaultTitleForType:type index:info.index];
        info.language = lang.length ? lang : @"";
        [result addObject:info];
    }
    return result;
}

- (NSString *)defaultTitleForType:(NSString *)type index:(int)index {
    if ([type isEqualToString:FS_VAL_TYPE__SUBTITLE]) {
        return index >= 100 ? [NSString stringWithFormat:@"外挂字幕 %d", index - 100] : @"内置字幕";
    }
    if ([type isEqualToString:FS_VAL_TYPE__AUDIO]) return [NSString stringWithFormat:@"音轨 %d", index];
    if ([type isEqualToString:FS_VAL_TYPE__VIDEO]) return @"视频";
    return [NSString stringWithFormat:@"流 %d", index];
}

@end
