<img src="docs/icon.png" width="88" alt="鳴潮效能模式圖示">

# 鳴潮效能模式

[English](README.md)

當《鳴潮》在前景、CPU 持續忙碌時，工具會讓一個最忙的背景渲染程序暫時讓出一些運算資源。切到別的 App 就還原，退出遊戲後工具也會關閉。解析度、畫質、遊戲檔案和電源設定都維持原樣。

## 安裝與使用

需要 Apple 晶片、macOS 14.2 以上、Swift 6 和 Xcode 命令列工具。原版遊戲須位於 `/Applications/WutheringWaves.app`。若曾開啟舊版的登入啟動，更新前請先在[舊版目錄](https://github.com/4yuying/WuWaLauncher-macOS/tree/8e5d9797e75745828bab4e721e5a040947964256)執行 `./scripts/autostart.sh disable`，再退出舊啟動器。新版只供手動開啟。

```sh
git clone https://github.com/4yuying/WuWaLauncher-macOS.git
cd WuWaLauncher-macOS
app="$(./scripts/build.sh)" && open "$app"
```

1. 選單列顯示「鳴潮·待命」後，從 Dock 開原版遊戲，也可以先進遊戲再開工具。
2. 「觀察」代表尚未調整。「調整中」代表已降低一個背景程序的優先權。選單也能查看整機 GPU 使用率、熱狀態和介入次數。
3. 選「立即還原並退出」可單獨關閉工具。輸入 `echo "$app"` 查看建置位置，可將 App 複製到「應用程式」方便下次開啟。

只處理 Opera GX、Google Chrome 和嗶哩嗶哩的渲染子程序。偵測到播放或收音時會跳過整個 App，無法確認音訊狀態時也不會調整。靜音影片仍可能受到影響。工具不錄音、不錄影、不連網，不需要管理員權限。若主程式意外結束，輔助程序會嘗試還原。同時強制結束兩者可能使還原失敗。

## 前後對照

M5 MacBook Air 的 CPU 模擬測試。每個狀態測四段，取各段前景運算時間中位數的中位數，越低越好。

| 背景工作 | 調低數量 | 調整前 | 調整後 | 背景總吞吐量變化 |
|---|---|---:|---:|---:|
| 1 個 | 1 個 | 6.14 ms | 6.67 ms | −70.3% |
| 4 個 | 1 個 | 9.03 ms | 6.40 ms | −16.0% |
| 4 個，反向重測 | 1 個 | 8.99 ms | 6.43 ms | −15.4% |

輕負載時反而變慢，所以工具只在持續競爭時介入。背景工作可能變慢。這些數據只代表 CPU 運算時間，新版還沒有實測遊戲 FPS。若 GPU 已滿載，幀率可能沒有明顯提升。

[原始數據](Benchmarks/) · [排程判斷](Sources/Policy.swift) · [還原機制](Sources/Lease.swift) · [測試方法](README.md#before-and-after)

本專案由玩家獨立開發，與庫洛遊戲無隸屬關係。
