//
//  FSVideoPlayerAdapter.h
//  MusicPlayer
//
//  FSPlayer 视频播放适配器：把 Objective-C 播放器包装成 Swift 友好的简单接口
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 字幕流信息（内置 + 外挂）
@interface FSStreamInfo : NSObject
@property (nonatomic, assign) int index;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *language;
@property (nonatomic, copy) NSString *type;      // video / audio / timedtext
@end

@interface FSVideoPlayerAdapter : NSObject

/// 创建播放器并把渲染视图挂到 containerView
- (instancetype)initWithContent:(NSString *)content
                  containerView:(UIView *)containerView;

/// 创建播放器（支持网络流自定义请求头，例如 WebDAV 的 Authorization）。
/// headers 格式为完整的 HTTP 头文本，如 "Authorization: Basic xxx\r\n"，每行以 \r\n 结尾。
- (instancetype)initWithContent:(NSString *)content
                  containerView:(UIView *)containerView
                        headers:(nullable NSString *)headers;

- (void)prepareAndPlay;
- (void)play;
- (void)pause;
- (void)stop;
- (void)shutdown;
- (BOOL)isPlaying;

@property (nonatomic, assign) NSTimeInterval currentTime;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) NSTimeInterval playableDuration;
@property (nonatomic, assign) float playbackRate;   // 0.5 / 1.0 / 1.5 / 2.0
@property (nonatomic, assign) float playbackVolume; // 0.0...1.0

/// 画面原始宽高（用于自动判断横竖屏）
@property (nonatomic, readonly) CGSize naturalSize;

/// 缩放模式：YES=填充全屏(aspectFill)，NO=适应(aspectFit)
- (void)setFillScreen:(BOOL)fill;

/// 画面旋转角度（手动横竖屏时旋转画面，不改变视图方向）
- (void)setRotationDegrees:(int)degrees;

// MARK: - 字幕
/// 挂载并激活字幕（本地或网络 URL）
- (BOOL)loadSubtitle:(NSURL *)url activate:(BOOL)activate;
/// 关闭当前字幕轨
- (void)closeSubtitle;
/// 选择某个流（外挂字幕加载后需通过 index 激活）
- (void)selectStream:(int)index;
/// 读取全部流信息（含内置与外挂字幕）
- (NSArray<FSStreamInfo *> *)streamsInfo;

// MARK: - 回调（Swift 侧赋值）
@property (nonatomic, copy, nullable) void (^onPrepared)(void);
@property (nonatomic, copy, nullable) void (^onFinish)(void);
@property (nonatomic, copy, nullable) void (^onStateChanged)(BOOL playing);
@property (nonatomic, copy, nullable) void (^onTimeUpdated)(NSTimeInterval current, NSTimeInterval duration);
@property (nonatomic, copy, nullable) void (^onNaturalSize)(CGSize size);
@property (nonatomic, copy, nullable) void (^onStreamsChanged)(void);
@property (nonatomic, copy, nullable) void (^onError)(NSString *message);

@end

NS_ASSUME_NONNULL_END
