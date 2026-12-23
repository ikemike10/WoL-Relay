# WoL Relay

以 Flutter 重寫的 **Wake-on-LAN 中繼站 ＋ 遠端桌面控制端**，Android 與 Windows 共用同一套 Material Design 3 介面與邏輯。

在手機或外網透過 Tailscale／區網呼叫家中電腦的中繼端（HTTP 8080），由中繼端在區網內送出 WoL 魔術封包喚醒電腦，再一鍵開啟 RDP 遠端桌面。

![Windows 版介面](docs/screenshot-windows.png)

## 功能

| 分類 | 功能 |
|---|---|
| 中繼端 | HTTP 伺服器（預設 8080）：`/computers`、`/check?name=`、`/wol?name=` |
| WoL | 多輪多目標魔術封包（255.255.255.255:9、網段廣播 `.255:9`、目標 IP:9；封包測試另含 port 7） |
| 網路 | Tailscale IP（100.64.0.0/10）偵測、本機區網 IP 選擇、LAN 掃描（TCP 445/3389/139/80＋ARP 讀 MAC）、記住上次中繼 IP |
| 控制端 | 多台電腦清單、每台可綁定 `.rdp` 檔、TCP 檢查、喚醒、開啟 RDP（Android `rdp://`、Windows `mstsc`） |
| Android | 前景服務常駐通知、懸浮窗（防被系統殺）、開機自動啟動、下載 Tailscale 按鈕 |
| Windows | 系統匣圖示、關閉視窗可選「直接退出／最小化到系統匣」、`--relay` 自動啟動中繼、開機自啟 `.cmd`、`.rdp` 檔參數自動帶入、防火牆提示 |

## 下載

至 [Releases](../../releases) 下載：

| 檔案 | 說明 |
|---|---|
| `WoLRelay-Setup-1.6.0.exe` | Windows 安裝檔（免管理員，安裝到 `%LOCALAPPDATA%\Programs\WoL Relay Flutter`，支援升級） |
| `WoLRelay-Windows-1.6.0.zip` | Windows 可攜版（解壓後直接執行 `wolrelay.exe`） |
| `WoLRelay-debug.apk` | Android 測試版 APK（Android 7.0+，`minSdk 24`） |

> 本 Fork 的 APK 為 debug 簽章，適合個人安裝測試。

## 使用方式

1. **中繼端**（家中 Windows 電腦或 Android 舊手機）：於「中繼端」頁面按「啟動中繼服務」，並允許防火牆存取。
2. **控制端**（手機／外接電腦）：於「控制端」頁面輸入中繼端 IP（區網 IP 或 Tailscale IP，例如 `100.x.x.x`）與埠號 `8080`，按「測試連線」。
3. 新增電腦（名稱、MAC、IP、可選 `.rdp` 檔），之後即可從清單一鍵「喚醒」或「遠端桌面」。
4. Android App 保持前景服務常駐，並可開啟懸浮窗與開機自啟。

### 中繼端 HTTP API

| 端點 | 說明 |
|---|---|
| `GET /computers` | 取得電腦清單，每行 `name\|mac\|ip\|rdp` |
| `GET /check?name=<名稱>` | 檢查目標電腦是否在線 |
| `GET /wol?name=<名稱>` | 送出 WoL 封包，回應 `name=… /mac=… /sent= N packets /packet= N bytes /preview=… /targets=… /errors=…` |

## 從原始碼建置

需求：Flutter 3.50.3（Dart 3.14+）、Android SDK（API 36、NDK 28.2、CMake 3.22）、Visual Studio C++ 桌面開發元件、Inno Setup 6（製作安裝檔）。

```powershell
flutter pub get

# 執行（Android 裝置 / Windows 桌面）
flutter run
flutter run -d windows

# Android APK
flutter build apk --release
flutter build apk --debug

# Windows 可攜版
flutter build windows --release
# 輸出：build\windows\x64\runner\Release\

# Windows 安裝檔
& "$env:LOCALAPPDATA\InnoSetup6\ISCC.exe" installer\WoLRelay.iss

# 檢查
flutter analyze
flutter test
```

> 專案 `pubspec.yaml` 內設定 `hooks.user_defines.cnativeapi.skip_platforms: [android]`：`cnativeapi` 僅 Windows 桌面（`window_manager`、`tray_manager`）需要，Android 略過可避免編譯整包 C++ 原生函式庫。

## 專案結構

```
lib/
  main.dart                 入口、HomeShell（頁首／NavigationBar／Windows 系統匣與關閉攔截）
  src/
    app_state.dart          應用狀態與邏輯（中繼、掃描、封包測試、控制端輪詢、RDP）
    models.dart             設定／電腦資料模型
    store.dart              儲存（Windows config.json / Android shared_preferences）
    net.dart                MAC 解析、魔術封包、IP 評分、Tailscale 偵測、LAN 掃描
    relay_server.dart       Windows Dart HTTP 中繼伺服器
    native.dart             Android MethodChannel 橋接（wolrelay/native）
    theme.dart / widgets.dart / dialogs.dart   Material 3 主題與共用元件
    pages/relay_page.dart   中繼端頁面
    pages/remote_page.dart  控制端頁面
android/app/src/main/kotlin/...  Android 原生：前景服務 RelayService、懸浮窗、開機啟動
windows/runner/             Windows 進入點（AppUserModelID 設定）、圖示資源
installer/WoLRelay.iss      Inno Setup 安裝腳本
assets/tray_icon.ico        Windows 系統匣圖示
test/widget_test.dart       單元測試與窄螢幕排版測試
```

## 注意事項

- Windows 中繼端若 8080 埠被其他程式佔用（例如 Steam `steamwebhelper` 佔用 `127.0.0.1:8080`），會自動改綁其他本機網卡 IP，狀態列會顯示實際監聽位址。
- Android 15+ 對 `dataSync` 前景服務有 6 小時上限，屬平台限制。
- 設定儲存位置：Windows `%APPDATA%\WolRelay\config.json`；Android `shared_preferences`（`wolrelay_config_v1`）。
- Windows 關閉視窗時可選擇「最小化到系統匣」或「直接退出程式」；左鍵點系統匣圖示可還原視窗。
