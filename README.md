# 慕音 · 本地音乐播放器

按设计稿还原的 iOS 本地音乐播放器（SwiftUI），附 GitHub Actions 自动打包未签名 IPA 配置。

## 界面（6 个）

1. **正在播放**：黑胶唱片封面、歌曲/歌手/专辑、音质信息、进度条、播放控制（随机/上下曲/播放暂停/循环）、音量、自动停止状态入口
2. **播放队列**：当前分类歌曲列表、随机播放入口、自动停止快捷条、底部迷你播放器
3. **自动停止**：当前设定卡片、1/2 小时快捷按钮（含停止时刻）、自定义时长（减号/＋，1 小时递增）、应用按钮、已设定提示、计时说明
4. **音乐分类**：当前已进入分类、分类列表（点击切换进入、逐个删除）、新建分类、删除所选分类
5. **局域网上传（未进入分类）**：三步进度（新建分类已完成/进入分类待完成/上传音乐未解锁）、上传区锁定、地址 `http://192.168.1.24`
6. **局域网上传（已进入分类）**：三步全部完成、上传到当前分类、拖放/选择文件区可用、地址同上

底部四项标签栏：正在播放 / 播放队列 / 音乐分类 / 局域网上传。

## 目录结构

```
MusicPlayer/
├── MusicPlayer.xcodeproj/          # Xcode 工程（含共享 scheme）
├── MusicPlayer/
│   ├── MusicPlayerApp.swift        # App 入口
│   ├── ContentView.swift           # 四标签栏 + 自动停止页
│   ├── Models.swift                # Song / Category / AutoStop 模型
│   ├── AppState.swift              # 全局状态、播放、自动停止计时、持久化
│   ├── Theme.swift                 # 深色主题、封面、通用组件
│   ├── NowPlayingView.swift        # 正在播放
│   ├── QueueView.swift             # 播放队列
│   ├── AutoStopView.swift          # 自动停止
│   ├── CategoriesView.swift        # 音乐分类
│   ├── UploadView.swift            # 局域网上传（两态）+ 文件选择器
│   └── Info.plist / Assets.xcassets
└── .github/workflows/build-ipa.yml  # 云端打包配置
```

## 打包未签名 IPA

push 到 main 后，GitHub Actions（`macos-latest`）自动编译并产出 IPA，在 Actions 运行详情页底部 Artifacts 下载 `MusicPlayer-unsigned-ipa`。

> 说明：本工程使用 `macos-15-intel`（Intel 架构 macOS runner，14GB 内存）。`macos-latest` 指向 arm64（M1）机器，免费额度容易因容量不足长时间排队或被取消；Intel runner 是独立容量池，分配成功率更高。

## 功能说明

- **播放**：内置演示歌曲（分类数量与设计稿一致：12/8/5/3）。有真实音频文件时用 `AVAudioPlayer` 播放，否则用计时器模拟进度。
- **音乐分类**：分类与设置用 `UserDefaults` 持久化；点击分类卡片进入后才能上传。
- **自动停止**：从点击「应用」起计时，到点只暂停播放、不关闭应用；可随时重设或取消。
- **局域网上传**：`http://192.168.1.24`（无端口）为设计稿指定地址。未进入分类时上传区锁定；进入后可通过文件选择器导入本地音乐，自动归入当前分类。

## 重要提醒

未签名 IPA 不能直接安装到普通 iPhone（iOS 要求有效签名）。用途：后续自行重签名安装、越狱设备、或作为分发中间产物。若需可直接安装的版本，需接入 Apple 开发者账号签名。
