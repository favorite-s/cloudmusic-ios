# 云盘音乐（iOS 自签版）

目标：iPhone 直连天翼云盘播放自己的音乐，不买 NAS、不买音乐 VIP。
v0.1 只验证三件事：云端编译、签名安装、网页登录抓会话。

## 为什么 Windows 也能做

Swift / Xcode 只能在 macOS 上跑。这里让 GitHub Actions 的 macOS 机器代劳，
产出**未签名 ipa**，再用轻松签签名安装。日常只改代码、push，不碰 Mac。

## 出包流程（配置一次，以后每次 push 自动出包）

1. GitHub 新建**私有**仓库 `cloudmusic-ios`（不要勾选任何初始化文件）
2. 本机执行：

   ```powershell
   cd D:\yds\cloudmusic-ios
   git remote add origin https://github.com/<你的用户名>/cloudmusic-ios.git
   git push -u origin main
   ```

   首次 push 会弹浏览器让你登录 GitHub，授权即可。
3. 打开仓库 → Actions → 左侧 `Build unsigned IPA` → `Run workflow`
4. 等约 4 分钟 → 运行记录底部 Artifacts → 下载 `CloudMusic-unsigned-ipa`
5. 解压得到 `CloudMusic-unsigned.ipa` → 轻松签导入 → 选证书 → 签名 → 安装

私有仓库每月约 200 分钟 macOS 构建额度（按 10 倍计费），一次 3–5 分钟，够用。
公开仓库不扣额度，代码会公开；本项目没有敏感内容，想省额度可以改成公开。

## 证书与后台播放

- 后台音频只需要 `Info.plist` 里的 `UIBackgroundModes: audio`，不需要特殊
  entitlement，轻松签签名不会删掉它。装好后在 App 首页看「后台音频」是否显示 `audio`。
- 企业证书被吊销会导致 App 打不开，必须重新签名安装；付费个人证书有效期 1 年；
  免费 Apple ID 签名 7 天过期，需要重签。
- 第一次打开自签 App 若提示"未受信任的开发者"，去 设置 → 通用 → VPN与设备管理 信任证书。

## 目录

- `project.yml`：XcodeGen 工程描述，CI 里生成 `.xcodeproj`（不提交）
- `Sources/`：SwiftUI 代码
- `.github/workflows/build.yml`：云编译流水线

## 下一步（v0.2）

- 用抓到的会话调天翼云盘文件接口：列出音乐目录、拿直链
- AVPlayer 播放 + 后台音频 + 锁屏控制 + 边播边缓存

## 说明

本 App 只读取你自己的网盘文件，不涉及任何版权破解；天翼云盘第三方接入属于
逆向接口，官方不维护、可能变动，坏了自己修。
