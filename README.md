# MacBook Pro Server Monitor

輕量、原生 Swift 6 + AppKit + SwiftUI 的桌面常駐系統監控小視窗，專為作為常駐伺服器使用的 MacBook Pro（Apple Silicon / macOS 14+）設計。

## 設計重點

- **零干擾防搶焦點**：無邊框 `NSPanel`（`.nonactivatingPanel`、`canBecomeKey = false`、`canBecomeMain = false`、`LSUIElement = true`、`.accessory` 策略），預設位於桌面圖示之上、所有一般視窗之下（`CGWindowLevelForKey(.desktopIconWindow) + 1`），絕不遮住 Android 模擬器、Tart VM 或 LINE，也永不搶走前景輸入焦點。
- **極低資源消耗**：全原生 Mach / IOKit / sysctl / libproc API，不 spawn 子程序、不使用 WebView、不使用 `powermetrics`、無持續動畫；預設 2 秒採樣且只在顯示值變更時更新 UI。螢幕休眠、鎖定、系統睡眠或無螢幕時全面停止輪詢。
- **免 TCC 權限**：不需要輔助使用、螢幕錄製或完整磁碟取用權限，不會彈出任何權限或鑰匙圈視窗。
- **監控指標**：CPU、GPU（IOAccelerator `PerformanceStatistics`）、RAM（活動監視器公式 + 記憶體壓力 + Swap）、磁碟（`/System/Volumes/Data`）、網路上下傳（`NET_RT_IFLIST2` 64 位元計數器 + Tailscale `utun` 獨立列）、負載（Load Average）、溫度狀態（Thermal State）、常駐服務狀態（Tailscale、Android Emulator、Tart Mac-V、LiveDub、LINE AI Diary）。

## 建置與測試

```bash
# 執行單元測試
swift test

# 建置 Release 並打包 MBPServerMonitor.app（驗證版含 get-task-allow）
./Packaging/build-app.sh --profile verify

# 或建置日常常駐版（移除 get-task-allow）
./Packaging/build-app.sh --profile daily
```

## 無頭診斷模式（`--once`）

方便透過 SSH 驗證所有指標與服務偵測讀數，不建立視窗，採樣兩次（間隔約 1 秒）後印出結果並結束：

```bash
.build/arm64-apple-macosx/release/MBPServerMonitor --once
# 或透過已安裝的 App：
~/Applications/MBPServerMonitor.app/Contents/MacOS/MBPServerMonitor --once
```

## 安裝常駐（LaunchAgent）

請以一般登入使用者執行（**不要加 `sudo`**）：

```bash
./Packaging/install.sh
```

安裝後會部署到 `~/Applications/MBPServerMonitor.app` 並載入 `~/Library/LaunchAgents/com.peter.mbp-server-monitor.plist`。

## 操作方式

### 拖曳與位置記憶
- **拖曳移動**：在面板非按鈕區域按住左鍵移動超過 3 pt 即可拖曳至任意位置，放開後自動記憶該螢幕的相對錨點（支援多螢幕與解析度縮放校正，靠近邊緣自動吸附）。
- **鎖定／重設位置**：從選單列圖示或面板右鍵選單選擇「鎖定位置」或「重設位置」（重設後恢復預設左下角與自動避讓）。
- **浮動穿透模式（選用）**：從選單切換後面板會變為點擊穿透並在與模擬器／VM 視窗重疊時自動隱藏；需移動時點選「編輯位置」可於 10 秒內拖曳。

### 收合與展開
- **雙擊面板背景**：快速在「精簡模式（296 × 68 pt）」與「展開模式（328 pt 寬，高度依內容自適應）」間切換。
- **點擊右上角 `▾` / `▴` 按鈕**：點擊一次即可生效（不需要先啟用視窗）。
- **選單列圖示**：可切換精簡／展開／迷你模式、暫時置頂 5 秒、暫停／恢復採樣、開啟或重新載入設定檔。

### 設定檔
首次啟動會自動建立 `~/Library/Application Support/MBPServerMonitor/config.json`。可依實機狀態編輯服務規則（例如確認 LiveDub 實際執行檔或 Python 腳本後將 `verified` 設為 `true`），儲存後從選單點選「重新載入設定」立即生效。

## 解除安裝

```bash
# 移除 LaunchAgent 與 App（保留使用者設定與日誌）
./Packaging/uninstall.sh

# 完整移除（一併清除設定檔、日誌與偏好設定）
./Packaging/uninstall.sh --purge
```

## 資源驗證

```bash
# 預設量測 600 秒，確認平均 CPU < 1%、RSS <= 50 MB、無子程序與無 WebKit
./Packaging/verify-resources.sh
```
