# HabitTracker — 未签名 IPA 打包示例

一个 SwiftUI 写的「习惯打卡」App，附带 GitHub Actions 云端打包配置，**无需 Mac、无需签名**即可产出一个未签名的 `.ipa` 文件。

## 目录结构

```
HabitTracker/
├── HabitTracker.xcodeproj/          # Xcode 工程（已含共享 scheme）
│   └── xcshareddata/xcschemes/HabitTracker.xcscheme
├── HabitTracker/                    # App 源码
│   ├── HabitTrackerApp.swift        # App 入口
│   ├── ContentView.swift            # 主界面
│   ├── Habit.swift                  # 数据模型
│   ├── HabitStore.swift             # 本地持久化
│   ├── Info.plist
│   └── Assets.xcassets/
└── .github/workflows/build-ipa.yml  # 云端打包配置
```

## 用 GitHub Actions 打出 IPA（无需 Mac）

1. 在 GitHub 新建一个仓库（公开仓库免费；私有仓库也有免费额度）。

2. 把本目录 `HabitTracker` 里的**全部内容**（含隐藏的 `.github` 目录）上传到仓库根目录：

   ```bash
   cd HabitTracker
   git init
   git add .
   git commit -m "init"
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git branch -M main
   git push -u origin main
   ```

   > 注意：`git add .` 会包含 `.github` 隐藏目录。如果没推上去，去 GitHub 网页确认 `.github/workflows/build-ipa.yml` 存在。

3. push 后进入仓库的 **Actions** 标签页，会看到 `Build Unsigned IPA` 工作流自动开始运行，等待 1–3 分钟变绿。

4. 点进这次运行，页面底部 **Artifacts** 里有 `HabitTracker-unsigned-ipa`，下载解压即得到 `HabitTracker-unsigned.ipa`。

   也可以随时在 Actions 页面点 **Run workflow** 手动触发。

## 本地打包（如果你有 Mac）

```bash
cd HabitTracker
xcodebuild \
  -project HabitTracker.xcodeproj \
  -scheme HabitTracker \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  clean build

mkdir -p build/ipa/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/HabitTracker.app build/ipa/Payload/
cd build/ipa && zip -qry ../HabitTracker-unsigned.ipa Payload
```

## 重要：未签名 IPA 能用吗？

- **不能直接装到普通 iPhone 上。** iOS 要求所有 App 必须有有效签名（开发者证书 + 描述文件）才能安装，未签名包会被系统拒绝。
- 未签名 IPA 的用途通常是：
  - 拿到后用自己的 Apple Developer 证书重新签名（`codesign` / 爱思助手 / 各类签名工具）再安装；
  - 安装到**越狱**设备；
  - 做分发/测试流程中的中间产物。
- 如果你希望**直接可安装**，需要加入签名步骤：在 Xcode 里配置 Team，并把 workflow 改成 `archive` + `exportArchive` 配好描述文件。这一步需要有效的 Apple 开发者账号（个人免费账号也可，但签名有效期 7 天）。

## 关于 App 本身

功能：习惯列表、打卡（记录连续天数）、新增/删除习惯，数据用 `UserDefaults` 本地持久化。部署目标 iOS 16+，支持 iPhone 和 iPad。代码是完整可编译的，你可以在此基础上改成任何你想要的 App。
