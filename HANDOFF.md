# WoL Relay 交接（2026-12-27）

## 這輪範圍

- Flutter 專案：`C:\Users\mike\Documents\WolRelay_Flutter`，分支 `main`，目前公開版本為 [v1.6.2](https://github.com/ikemike10/WoL-Relay/releases/tag/v1.6.2)。v1.6.1 與 v1.6.2 均已發布。
- 使用者接續詢問 Tailscale 整合，要求「優化一下」。本輪沿用官方 Tailscale 用戶端，保留區網模式，不接管 VPN 或登入流程。舊 Android 和 Windows 原生專案保留不動。
- Windows 用本機 CLI 讀狀態、可搜尋裝置／複製 IP／選中繼，電腦清單可填入 RDP 位址及空白名稱。保留 WoL 的區網 IP 和 MAC，需手動確認儲存。選擇裝置後由使用者按「取得電腦清單」才發出請求。
- Android 查詢 `com.tailscale.ipn` 是否可開啟，讀取目前 VPN 的 IPv4，提供開啟或下載按鈕。Android 不能藉此確認帳號登入或列出其他裝置；其他使用相同位址範圍的 VPN 也可能被偵測到。
- 手動更新、回到前景時都會更新 Tailscale 狀態。移除首次啟動的固定 IP；切換中繼清空舊清單，取得有效清單後才記住位址。

## 本次續作（2026-12-27）

- 接續工作樹中未提交的遠端關機功能：控制端新增「關機」按鈕與二次確認，透過 `/shutdown?name=` 要求中繼端執行關機。
- Windows 中繼使用 `shutdown.exe /m \\<IP> /s /t 0 /f`，成功、逾時與權限錯誤會更新中繼端狀態列；Android 中繼對 `/shutdown` 回覆 HTTP 501，避免顯示成功但沒有實際關機。
- 已更新控制端說明、README 與 `/shutdown` API 文件；新增 Windows `RelayServer` 關機端點測試。
- 這輪沒有改版本號、沒有製作安裝檔／ZIP，也沒有發布 GitHub Release。既有 v1.6.2 保持不變。

## 已改檔案（相對於 Flutter 專案）

| 區域 | 檔案 |
|---|---|
| Tailscale 狀態與裝置選擇 | 新增 `lib/src/tailscale.dart`、`lib/src/tailscale_widgets.dart` |
| 狀態、網路與頁面 | `lib/src/app_state.dart`、`lib/src/models.dart`、`lib/src/net.dart`、`lib/src/native.dart`、`lib/src/pages/relay_page.dart`、`lib/src/pages/remote_page.dart` |
| Android | `android/app/src/main/AndroidManifest.xml`（套件可見性、`ACCESS_NETWORK_STATE`）、`android/app/src/main/kotlin/com/example/wolrelay/MainActivity.kt` |
| 版本、文件、安裝檔 | `pubspec.yaml`、`lib/src/theme.dart`、`installer/WoLRelay.iss`、`README.md` |
| 自動更新 | 新增 `lib/src/update.dart`、`lib/src/update_widgets.dart`；Android FileProvider 與安裝 Intent |
| 測試 | 新增 `test/tailscale_test.dart`、`test/tailscale_widgets_test.dart`、`test/update_test.dart`；本輪擴充關機端點測試 |

本輪另修改：`lib/src/app_state.dart`、`lib/src/pages/remote_page.dart`、`lib/src/relay_server.dart`、`android/app/src/main/kotlin/com/example/wolrelay/RelayService.kt`、`README.md`。

## 上一輪驗證結果（本機 1.6.2 已打包並發布）

- `flutter analyze --no-pub`、`git diff --check`、Dart 格式檢查通過；`flutter test --no-pub -r expanded` 共 17 項全數通過，包括更新版本解析、Release 資產選取、草稿／預覽版過濾、下載網址安全檢查，以及原有 Tailscale、HTTP、RDP 和窄螢幕測試。
- `flutter build windows --release --no-pub`、ISCC 與 `flutter build apk --debug --no-pub` 完成。Windows ZIP 18 個檔案 CRC 通過並逐檔比對 Release 目錄。
- Android APK 驗證版本 1.6.2（4）、minSdk 24、targetSdk 36、`REQUEST_INSTALL_PACKAGES`、FileProvider、`com.tailscale.ipn` 與三種 ABI；`apksigner` 驗證簽章。ADB 仍無已連線裝置，因此未實機按下 Android 系統安裝確認。
- 自動更新會在啟動及每 6 小時回前景時檢查 GitHub `releases/latest`；Windows 下載 `WoLRelay-Setup-<版本>.exe` 並啟動安裝程式，Android 下載 APK 後開啟系統安裝畫面。更新前由使用者確認，不會在背景直接替換程式。
- GitHub 已發布 [v1.6.1](https://github.com/ikemike10/WoL-Relay/releases/tag/v1.6.1) 與 [v1.6.2](https://github.com/ikemike10/WoL-Relay/releases/tag/v1.6.2)。v1.6.2 三個附件均為 `uploaded`，GitHub API 回報的 SHA-256 與本機建置檔一致。

本輪新增驗證：`flutter analyze --no-pub` 通過；`flutter test --no-pub -r expanded` 共 18 項全數通過；Windows release 與 Android debug APK 均重新建置成功；`git diff --check` 通過。Windows 安裝檔與 ZIP 沒有重建，Android 也沒有實機驗證；目前沒有 ADB 裝置。

交付目錄：`C:\Users\mike\Documents\`。舊 Windows 1.6.0 檔案保留，APK 依原交付約定覆蓋同名檔。

| 檔案 | bytes |
|---|---:|
| `WoLRelay-Setup-1.6.2.exe` | 11,241,067 |
| `WoLRelay-Windows-1.6.2.zip` | 13,119,839 |
| `WoLRelay-debug.apk` | 164,706,208 |

## 下一步清單

1. 新會話先讀此檔並在 `WolRelay_Flutter` 執行 `git status -sb`；HEAD 仍為 `69620b5`，目前有 6 個未提交檔案，內容是本輪遠端關機功能。
2. 若有 Windows 目標電腦與合適權限，可實機驗證「關機」流程；目前只驗證 HTTP 端點、編譯與測試，沒有對真實電腦送出關機指令。
3. 若有 Android 實機，可驗證更新提示、未知來源權限與安裝確認流程；目前沒有 ADB 裝置，尚未進行此項。
4. 決定保留功能後再提交本輪 6 個檔案。下一版更新時，先將 `pubspec.yaml`、`theme.dart`、`installer/WoLRelay.iss` 的版本同步，再建置三個附件並發布新 GitHub Release。不要覆蓋既有 Release。

## 工作节奏约定（防单会话撞顶）

1. 每个会话尽量聚焦完成一个可独立验证的子任务，将助手轮次控制在 18~80 轮内。
2. 接近 60~75 轮或上下文较大时，不要继续硬撑或触发压缩，先跑完当前验证，再在当前正在处理的项目根目录（自己的项目下）写好 `HANDOFF.md`（当前进度、已改文件、验证结果、下一步清单），提醒我新开会话接着做。`HANDOFF.md` 不要写到通用工作区根目录或其他项目目录；新会话也要从当前项目根目录读取它。

## 其他工作約定

- 回覆用繁體中文。
- 在 Flutter 專案目錄用 PowerShell；每次 Flutter/Dart 呼叫前執行 `$env:Path = ('C:\Users\mike\flutter\flutter\bin;' + $env:Path).Replace('"','')`，僅改當次程序環境。Flutter 3.50.3；SDK `C:\Android\sdk`；Inno Setup 6 位於 `%LOCALAPPDATA%\InnoSetup6`。
- 測試和建置依序跑，避免 Windows 原生編譯鎖與記憶體不足。不要自行關機、休眠、刪除舊檔、停止使用者的程式或要求系統管理員權限。

Android 低記憶體建置實測指令（PowerShell，不改系統設定）：

```powershell
$env:Path = ('C:\Users\mike\flutter\flutter\bin;' + $env:Path).Replace('"','')
$env:GRADLE_OPTS = '-Dorg.gradle.daemon=false -Dorg.gradle.workers.max=1 "-Dorg.gradle.jvmargs=-Xmx896m -XX:MaxMetaspaceSize=448m -XX:ReservedCodeCacheSize=96m -XX:ActiveProcessorCount=2 -XX:+UseSerialGC -Dfile.encoding=UTF-8"'
[Environment]::SetEnvironmentVariable('ORG_GRADLE_PROJECT_kotlin.compiler.execution.strategy','in-process','Process')
flutter build apk --debug --no-pub
```
