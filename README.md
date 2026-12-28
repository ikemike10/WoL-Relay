# WoL Relay

以 Flutter 重寫的 **Wake-on-LAN 中繼站 ＋ 遠端桌面控制端**，Android 與 Windows 共用同一套 Material Design 3 介面與邏輯。

在手機或外網透過 Tailscale／區網呼叫家中電腦的中繼端（HTTP 8080），由中繼端在區網內送出 WoL 魔術封包喚醒電腦，再一鍵開啟 RDP 遠端桌面。

![Windows 版介面](docs/screenshot-windows.png)

## 功能

| 分類 | 功能 |
|---|---|
| 中繼端 | HTTP 伺服器（預設 8080）：`/computers`、`/check?name=`、`/wol?name=`、Windows 的 `/shutdown?name=` |
| WoL | 多輪多目標魔術封包（255.255.255.255:9、網段廣播 `.255:9`、目標 IP:9；封包測試另含 port 7） |
| 網路 | Tailscale 狀態與裝置選擇、本機區網 IP 偵測、LAN 掃描（TCP 445/3389/139/80＋ARP 讀 MAC）、記住上次成功取得清單的中繼位址 |
| 控制端 | 一鍵喚醒並開啟遠端桌面、每台可綁定 `.rdp` 檔、檢查、喚醒、遠端關機、手動開啟 RDP（Android `rdp://`、Windows `mstsc`） |
| 關於 | 查看版本與平台、檢查更新、開啟 GitHub 專案與版本紀錄、回報問題、查看開源授權 |
| Android | 前景服務常駐通知、懸浮窗、開機自動啟動、開啟或下載 Tailscale |
| Windows | 系統匣圖示、關閉視窗可選「直接退出／最小化到系統匣」、`--relay` 自動啟動中繼、開機自啟 `.cmd`、`.rdp` 檔參數自動帶入、防火牆提示 |

## 下載

至 [Releases](../../releases) 下載：

| 檔案 | 說明 |
|---|---|
| `WoLRelay-Setup-<版本>.exe` | Windows 安裝檔（免管理員，安裝到 `%LOCALAPPDATA%\Programs\WoL Relay Flutter`，支援升級） |
| `WoLRelay-Windows-<版本>.zip` | Windows 可攜版（解壓後直接執行 `wolrelay.exe`） |
| `WoLRelay-debug.apk` | Android 測試版 APK（Android 7.0+，`minSdk 24`） |

> 本 Fork 的 APK 為 debug 簽章，適合個人安裝測試。

## 使用方式

1. **中繼端**：在和目標電腦同一區網的常開裝置上，填寫目標電腦的名稱、實體網卡 MAC 和區網 IP，按「儲存」，再按「啟動中繼服務」。名稱和位址不能包含 `|` 或換行。
2. **控制端**：輸入中繼端的區網 IP、Tailscale IPv4 或 MagicDNS 名稱，按「取得電腦清單」。預設埠為 `8080`。
3. 選擇電腦後按「一鍵連線」。也可以單獨按「開機」或「遠端桌面」。需要關閉目標電腦時，確認工作已儲存後按「關機」；此功能要求中繼端是 Windows。

重新取得同一中繼端的清單時，若原本選擇的電腦仍在清單中，會保留選擇。單獨按「開機」後，控制端會確認中繼端回報的封包數，再等候電腦上線，最多等 60 秒。

### 一鍵連線（1.6.5 起）

控制端先嘗試連到所選電腦的 RDP 埠。若可連線，立即開啟遠端桌面用戶端；若無法連線，向中繼端查詢目標狀態，僅在明確回報離線時送出一次喚醒請求。中繼端回報在線時，控制端仍會等待 RDP 埠可連線。

- **位址**：填入控制端可直接連到的 RDP 位址，例如 `desktop.example.ts.net` 或 `100.64.0.8:3390`。預設埠為 `3389`，留空使用目標區網 IP。中繼端不轉送 RDP 流量。
- **Windows**：`.rdp` 檔依中繼端位址和電腦名稱分開記住。舊版綁定沿用於上次成功取得清單的中繼端，其他中繼端請重新指定。若已指定檔案，優先使用其中的 `full address` 與 `server port`，並以原檔開啟。只能透過遠端桌面閘道連線時，請用「遠端桌面」直接開啟檔案。
- **Android**：請安裝支援 `rdp://` 的遠端桌面用戶端。等待時請讓 WoL Relay 留在前景，切至背景會取消自動連線。
- **進度與重試**：每次檢查未就緒後等待 3 秒再試，全程最多等 120 秒。按「取消連線」會停止等待，已送出的開機指令仍會生效。逾時可按「重試連線」。

TCP 連線成功表示該埠可達。登入、憑證確認及實際桌面連線由遠端桌面用戶端處理。

### 使用 Tailscale（1.6.1 起）

同一區網可直接使用。從外網連線時，請在中繼端和控制端分別安裝 [Tailscale](https://tailscale.com/download)，確認兩端能透過 Tailscale 互通。WoL Relay 不會代管帳號或自動修改 VPN 設定。

- **Windows 控制端**：按「選擇中繼裝置」，搜尋名稱或 IP，選擇正在執行中繼服務的裝置，再按「取得電腦清單」。裝置列表取自本機 `tailscale status --json`，「在線」只表示 Tailscale 連線狀態。
- **Windows 中繼端**：在「電腦清單」按「從 Tailscale 帶入 RDP」，選取目標電腦。只填入 RDP 位址及空白的名稱，保留區網 IP 和 MAC。確認後按「儲存」。
- **Android**：可直接開啟或下載 Tailscale。回到 WoL Relay 會重新偵測 VPN 位址；系統提供的位址無法確認帳號狀態或列出其他裝置。可在中繼端按「複製 IP」，將位址傳到控制端貼上。

> 中繼服務使用 HTTP，沒有內建身分驗證。請透過防火牆或 Tailscale 存取規則限制可連線的裝置，避免將 8080 埠公開至網際網路。

### 自動更新（1.6.2 起）

App 啟動時會從本專案的 GitHub Releases 檢查新版本；有新版時會在畫面上顯示下載提示。按「下載更新」後：

- Windows 下載免管理員安裝檔並啟動安裝程式。
- Android 下載 APK 並開啟系統安裝畫面，首次使用可能需要允許 WoL Relay 安裝未知來源的應用程式。
- 更新只會使用 HTTPS 的 GitHub Release 檔案；若檢查失敗，仍可照常使用原本的 WoL Relay 功能。
- 按「中繼端」或「控制端」標題列的更新圖示，或到「關於」按「檢查更新」。更新前仍由使用者確認安裝。

### 中繼端 HTTP API

| 端點 | 說明 |
|---|---|
| `GET /computers` | 取得電腦清單，每行 `name\|mac\|ip\|rdp` |
| `GET /check?name=<名稱>` | 檢查目標電腦是否在線 |
| `GET /wol?name=<名稱>` | 送出 WoL 封包，回應 `name=… /mac=… /sent= N packets /packet= N bytes /preview=… /targets=… /errors=…` |
| `GET /shutdown?name=<名稱>` | 由 Windows 中繼端執行立即關機；Android 中繼端回覆 `501`（不支援） |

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
    net.dart                MAC 解析、魔術封包、IP 評分、LAN 掃描
    quick_connect.dart      一鍵連線、按需喚醒、取消與逾時
    rdp.dart                RDP 位址與檔案解析、連接埠可達性檢查
    tailscale.dart          Tailscale 狀態解析與啟動
    tailscale_widgets.dart  連線狀態與可搜尋的裝置清單
    relay_server.dart       Windows Dart HTTP 中繼伺服器
    native.dart             Android MethodChannel 橋接（wolrelay/native）
    theme.dart / widgets.dart / dialogs.dart   Material 3 主題與共用元件
    pages/relay_page.dart   中繼端頁面
    pages/remote_page.dart  控制端頁面
    pages/about_page.dart   關於、更新與專案支援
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
