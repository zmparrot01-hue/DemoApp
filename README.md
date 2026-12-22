# 慕音 · 本地媒体播放器

iOS 本地音视频播放器（SwiftUI），附 GitHub Actions 自动打包未签名 IPA 配置。App 图标为用户提供的水蓝音符图标，名称「慕音」。

## 界面（3 个标签 + 子页 / 全屏视频页）

**底部标签栏**：正在播放 / 媒体分类 / 音乐导入

1. **正在播放**：音频显示真实封面旋转唱片、标题/歌手、音质、进度、播放控制（上下曲/播放暂停/合并模式按钮）、系统音量、自动停止入口（含倒计时）；若当前为视频，显示「视频正在播放」提示并可一键返回全屏播放页
2. **媒体分类**：分类列表即播放队列。支持三种分类类型——本地分类 / **WebDAV 分类库** / **SMB 资源库**。点击分类查看媒体文件列表（音视频混合，点任一文件即播放；可多选/全选删除），「修改」编辑配置，仅空分类可删。网络分类支持服务器文件夹逐级进入/返回上一级、下拉刷新、连接状态可见
3. **音乐导入**：必须先新建并进入本地分类才允许上传；动态局域网 IP、即时启停 HTTP 上传服务、实时进度、本机文件导入（音频+视频）
4. **自动停止**（子页）：倒计时、1/2 小时快捷、自定义时长
5. **视频播放**（全屏）：FSPlayer 内核渲染，播放/暂停、±10 秒、进度拖动、下一媒体；在线字幕（迅雷接口自动匹配、候选列表选择、隐藏）；横竖屏自动（按视频原始宽高比）+ 手动切换

## 目录结构

```
MusicPlayer/
├── MusicPlayer.xcodeproj/          # Xcode 工程（含 SPM 依赖与共享 scheme）
├── MusicPlayer/
│   ├── MusicPlayerApp.swift        # App 入口
│   ├── ContentView.swift           # 三标签栏 + 全屏视频 + 自动停止页
│   ├── Models.swift                # Song / Category / SMBConfig / RemoteConfig 等
│   ├── AppState.swift              # 全局状态、音视频播放调度、自动停止、持久化
│   ├── Theme.swift                 # 深色主题、封面、通用组件
│   ├── NowPlayingView.swift        # 正在播放（音频界面 + 视频提示）
│   ├── VideoPlayerView.swift       # 全屏视频播放界面（控制/字幕/横竖屏）
│   ├── VideoPlayerEngine.swift     # Swift 视频引擎（包装 FSPlayer 适配器）
│   ├── FSVideoPlayerAdapter.h/.m   # ObjC 适配器（隔离 FSPlayer 框架 API）
│   ├── VideoPlayerBridge.h         # Swift/ObjC 桥接头
│   ├── SubtitleService.swift       # 迅雷字幕接口匹配 + 下载 + GBK 转码
│   ├── SMBApiService.swift         # SMB 资源库（SMBClient：列目录/下载）
│   ├── WebDAVService.swift         # WebDAV（PROPFIND/认证/下载）
│   ├── LANServer.swift             # 局域网 HTTP 上传服务
│   ├── QueueView.swift             # 历史播放队列（已不在标签栏）
│   ├── AutoStopView.swift          # 自动停止
│   ├── CategoriesView.swift        # 媒体分类 + 新建（本地/WebDAV/SMB）
│   ├── UploadView.swift            # 音乐导入
│   └── Info.plist / Assets.xcassets
└── .github/workflows/build-ipa.yml  # 云端打包配置
```

## 依赖（Swift Package Manager）

- **FSPlayer** `1.2.0-beta-1`（`debugly/fsplayer-spm`）：基于 ijkplayer / FFmpeg 8 的视频内核，支持硬解、4K、外挂字幕、smb 等；Objective-C 框架，静态链接 FFmpeg
- **SMBClient** `0.1.x`（`kishikawakatsumi/SMBClient`）：纯 Swift SMB2 客户端，用于 SMB 资源库列目录与下载

## 打包未签名 IPA

push 到 `music-player` 分支后，GitHub Actions 自动解析 SPM 依赖、编译并产出 IPA，在 Actions 运行详情页底部 Artifacts 下载 `MusicPlayer-unsigned-ipa`。

> 工程使用 `macos-15-intel`（Intel 架构 macOS runner，14GB 内存），避开 arm64 免费额度容量不足导致的排队/取消。

## 功能说明

- **视频播放**：由 FSPlayer 内核解码，本地/网络视频均可播放。网络视频（WebDAV/SMB）先下载到本地缓存再交给播放器。系统媒体信息（锁屏/灵动岛）与远程控制在音频播放时生效。
- **在线字幕**：播放视频时按媒体标题自动请求迅雷字幕接口（`api-shoulei-ssl.xunlei.com/oracle/subtitle?name=`），返回 JSON 中的字幕直链下载到本地（自动 GBK→UTF-8 转码），通过 FSPlayer `loadThenActiveSubtitle` 挂载激活；字幕面板可手动按片名搜索、点选候选切换、一键隐藏字幕。
- **横竖屏**：进入视频按视频原始宽高比自动选择横屏/竖屏；右下角按钮在「自动 → 横屏 → 竖屏」间循环，可手动切换（Info.plist 已声明横竖屏方向）。
- **SMB 资源库**：新建分类选「SMB」，填写主机、端口（默认 445）、共享名、目录路径、用户名/密码；连接测试成功后逐级列出共享内文件夹与音视频文件，点击进入/返回上一级，播放时下载到本地缓存。
- **WebDAV 分类库**：PROPFIND Depth:1 列目录（含命名空间前缀兼容），逐级浏览文件夹，播放时下载缓存。
- **音频播放**：`AVAudioPlayer`；系统 `MPVolumeView` 滑块 + KVO 监听 `AVAudioSession.outputVolume`，与物理音量键双向同步；随机/循环合并为单一模式按钮。
- **自动停止 / 后台播放**：到点暂停；切后台/锁屏保持音频播放并写入 Now Playing 信息，来电中断结束自动恢复。
- **音乐导入**：未创建/未进入本地分类时锁定上传；动态 IP、80→8080 端口回退、即时启停、逐文件进度；上传完成后先响应浏览器再后台解析元数据。
- **持久化**：分类（含 SMB/WebDAV 配置）、媒体、导入文件、封面、设置均本地保存。

## 权限

Info.plist 已声明：本地网络、后台音频、文件共享、ATS 允许 http（WebDAV/SMB 明文），并支持横竖屏。

## 重要提醒

未签名 IPA 不能直接安装到普通 iPhone（iOS 要求有效签名）。用途：后续自行重签名安装、越狱设备、或作为分发中间产物。若需可直接安装的版本，需接入 Apple 开发者账号签名。
