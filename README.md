# 慕音 · 本地音乐播放器

iOS 本地音乐播放器（SwiftUI），附 GitHub Actions 自动打包未签名 IPA 配置。App 图标为用户提供的水蓝音符图标，名称「慕音」。

## 界面（4 个标签 + 2 个子页）

**底部标签栏**：正在播放 / 播放队列 / 音乐分类 / 音乐导入

1. **正在播放**：真实封面（遮盖层只露出圆形光盘，封面在光盘内部缓慢旋转，无封面用默认唱片）、标题/歌手、音质信息、进度条（真实播放进度）、播放控制（上下曲 / 播放暂停 / 右侧合并模式按钮：顺序→随机→列表循环→单曲循环）、音量滑块、自动停止入口（含实时倒计时）
2. **播放队列**：默认显示全部音乐，点击歌曲即播放，含底部迷你播放器
3. **自动停止**（子页）：当前设定卡片（停止时刻 + 实时倒计时）、1/2 小时快捷（标注停止时刻）、自定义时长（减号/＋ 1 小时递增）、应用按钮、已设定提示
4. **音乐分类**：支持两种分类类型——本地分类 与 **WebDAV 分类库**。点击分类名称查看音乐列表（可多选/全选删除歌曲）、点击「修改」按钮可修改名称或 WebDAV 配置（主机/端口/路径/账号密码/HTTPS）、新建分类、删除分类（仅空分类可删）。WebDAV 分类连接测试成功后自动加载目录下音频文件（PROPFIND 列目录），播放时按需下载到本地缓存。
5. **音乐导入**：必须先新建并进入分类才允许开启上传服务与导入文件；当前分类可点击切换（深色列表）、动态获取手机局域网 IP、开启/关闭 HTTP 上传服务（即时反馈）、实时上传进度条、本机文件导入

## 目录结构

```
MusicPlayer/
├── MusicPlayer.xcodeproj/          # Xcode 工程（含共享 scheme）
├── MusicPlayer/
│   ├── MusicPlayerApp.swift        # App 入口
│   ├── ContentView.swift           # 四标签栏 + 自动停止页 + 全局提示
│   ├── Models.swift                # Song / Category / AutoStop / RepeatMode
│   ├── AppState.swift              # 全局状态、真实播放引擎、封面提取、自动停止、持久化
│   ├── LANServer.swift             # 局域网 HTTP 上传服务（NWListener）
│   ├── WebDAVService.swift         # WebDAV 分类库（PROPFIND/认证/下载）
│   ├── Theme.swift                 # 深色主题、封面（真实封面+旋转）、通用组件
│   ├── NowPlayingView.swift        # 正在播放
│   ├── QueueView.swift             # 播放队列
│   ├── AutoStopView.swift          # 自动停止
│   ├── CategoriesView.swift        # 音乐分类 + 分类歌曲列表（多选删除）
│   ├── UploadView.swift            # 音乐导入 + 文件选择器
│   └── Info.plist / Assets.xcassets
└── .github/workflows/build-ipa.yml  # 云端打包配置
```

## 打包未签名 IPA

push 到 `music-player` 分支后，GitHub Actions 自动编译并产出 IPA，在 Actions 运行详情页底部 Artifacts 下载 `MusicPlayer-unsigned-ipa`。

> 工程使用 `macos-15-intel`（Intel 架构 macOS runner，14GB 内存），避开 arm64 免费额度容量不足导致的排队/取消。

## 功能说明

- **播放**：导入的真实音频文件用 `AVAudioPlayer` 播放；进度、时长取自真实文件；随机与循环合并为右侧单一模式按钮，点击在「顺序 / 随机 / 列表循环 / 单曲循环」间切换；音量使用系统 `MPVolumeView` 滑块 + KVO 监听 `AVAudioSession.outputVolume`，与手机物理音量键双向实时同步，拖动滑块直接改变系统音量（播放器音量固定 1.0，避免二次衰减）。
- **封面**：从音频文件读取内嵌封面并缓存到 Documents；无封面时用默认唱片图；外层遮盖层只露出圆形光盘，封面在光盘内部缓慢旋转，唱片纹路与中心轴孔静止叠加。
- **自动停止**：从点击「应用」起计时，界面实时显示剩余倒计时；到点只暂停播放、不关闭应用。
- **音乐分类**：初始无任何虚假分类/歌曲；点击分类名称查看列表，可多选/全选删除歌曲；点击「修改」按钮编辑分类名称或 WebDAV 配置（修改 WebDAV 配置会先测试连接，成功后保存并重新加载目录音频）；仅当分类为空时才允许删除分类。
- **WebDAV 分类库**：新建时选「WebDAV 分类库」，填写主机、端口（默认 80）、路径（默认 /）、用户名、密码，可选 HTTPS；点「连接并创建分类库」先测连接，成功后自动用 PROPFIND Depth:1 列出目录中的音频（mp3/m4a/aac/wav/flac/mp4/ogg/aiff），进入分类可下拉刷新；播放网络音频时先下载到本地缓存再播，缓存路径本地持久化。Info.plist 已放开 ATS 以允许 http 明文连接。
- **音乐导入**：未创建/未进入分类时锁定上传服务与本机导入，服务端对 POST 返回 403，避免「上传成功但无内容」；通过 `getifaddrs` + `NWPathMonitor` 实时获取本机 Wi-Fi IP（进入页面/开启服务均刷新，不显示假 IP）；默认优先绑定 80 端口，地址形如 `http://<手机IP>` 不带端口号（若 iOS 禁止普通 App 绑定 80，自动回退 8080 并明确提示）；服务启停采用会话令牌 + 5 秒看门狗 + 即时状态反馈，按钮立刻响应且无旧回调竞态；上传网页选择文件后即显示待上传列表与每个文件的独立进度条及总进度，App 内也显示实时上传进度；支持从本机文件选择器导入。
- **持久化**：分类、歌曲、导入文件、封面、设置均本地保存。

## 权限

Info.plist 已声明：本地网络（`NSLocalNetworkUsageDescription`）、后台音频（`UIBackgroundModes/audio`）、文件共享（iTunes 文件共享）。

## 重要提醒

未签名 IPA 不能直接安装到普通 iPhone（iOS 要求有效签名）。用途：后续自行重签名安装、越狱设备、或作为分发中间产物。若需可直接安装的版本，需接入 Apple 开发者账号签名。
