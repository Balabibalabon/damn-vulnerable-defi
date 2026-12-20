# Unstoppable 審計學習進度

> 目標：學會用 Trail of Bits skill 審計合約，同時理解程式碼本身。一步一步來，每個階段先自己推理，再跑 skill 對照。
> 最後更新：2026-12-20

## 流程總覽

| 階段 | 狀態 | Skill / 工具 | 產出 |
|---|---|---|---|
| 0. 劃定範圍 | ✅ | 人工閱讀 README 與測試、`entry-point-analyzer` | （對話中） |
| 1. 建立理解 | ✅ | `audit-context-building`（workflow 不可用，手動模擬：6 個 `function-analyzer` + 人工彙整） | [DOSSIER.md](DOSSIER.md)、[functions/](functions/) |
| 2. 自動化掃描（`secure-workflow-guide`） | 🟡 Step 1–4 ✅、Step 5 ⏳ | Slither、`slither-check-erc`、Slither printers、Foundry invariant testing（搭配 `property-based-testing` skill） | [../slither-report/](../slither-report/)、[PROPERTIES.md](PROPERTIES.md)、[../test/unstoppable/UnstoppableInvariant.t.sol](../test/unstoppable/UnstoppableInvariant.t.sol) |
| 3. 驗證假設 | ⏳ | `fp-check`、寫 PoC（`test_unstoppable`） | — |
| 4. 找同類問題 | ⏳ | `variant-analysis` | — |
| 5. 選修 | ✅（併入 Step 4B） | `property-based-testing` | 同上 |

## 下次從這裡開始

1. **Step 5：人工審查區域**（隱私、front-running、密碼學、DeFi 互動）→ 完成第 2 階段
2. **第 3 階段**：用 `fp-check` 正式驗證 U1，並在 `test/unstoppable/Unstoppable.t.sol` 的 `test_unstoppable()` 寫解答
3. **第 4 階段**：`variant-analysis`，包含 DOSSIER Open question #10（callback 中 deposit）

## 漏洞現況

- **假設**：任何人直接 `DVT.transfer(vault, x)` → `totalAssets`（A）增加、`totalSupply`（S）不變 → flashLoan L85（等價於 S == A）永遠 revert → Monitor 的 catch 暫停 vault 並交還 ownership
- **證據**：手算、DOSSIER U1（4 份獨立分析）、fuzzer 最小反例只需 **1 wei**
- **尚未**：`fp-check` 正式判定、`test_unstoppable` PoC

## 每個階段學到的重點

### 階段 0
- Foundry cheatcode：`prank`、`startHoax`、`expectEmit`
- 過關條件 = Monitor 的 `checkFlashLoan` 失敗
- **繼承來的函式最容易漏**：vault 檔案只看得到 1 個公開寫入函式，實際上有 9 個
- 範圍外的合約（DVT）也是攻擊面

### 階段 1
- ERC4626：assets（DVT）與 shares（tDVT）、`convertToShares`
- L85 化簡後等價於 **S == A**；註解說的「ERC4626 requirement」是錯的
- Skill（給 AI 的說明書）與 Workflow（指揮 agent 的程式）的差別
- `nothing found` = 程式碼相信、但沒有任何地方保證的事
- **AI 的每條主張都要能用行號驗證**；正確性最終靠可執行的測試
- 分類方法：Q1 打破假設需要什麼動作？Q2 untrusted actor 做得到嗎？

### 階段 2
- 靜態分析 = 不執行、只比對模式；**沒報告 ≠ 安全**（`incorrect-equality` 只抓 `==`，漏了 `!=`）
- Impact × Confidence；triage = 每條都要有記錄的判斷
- 合規檢查只看**簽名**，不看**語意**（`maxDeposit` 在暫停時應回傳 0）
- 繼承圖：橘色 = 覆寫，紅色 = 變數 shadowing；`totalAssets()` 的覆寫是 U1 的根源
- vars-and-auth 只看得到本合約 storage，A 在 DVT 裡 → 盲點；`[]` = 看不到，不是不會寫
- callback 的中間狀態只有借款人自己看得到（交易原子性）
- 屬性：程式碼的條件（P2）≠ 開發者真正的目標（P1）
- **fuzzer 只能找到動作清單組合得出的問題**：只有 vault 函式時 128,000 次呼叫找不到，加上 `DVT.transfer` 一步就找到

## 已驗證 / 已 triage

- DOSSIER：✅ U4、✅ X6；分類 U1 🔴、U3 🔴、U5 🟡、U7 🟡、U12 ⚪
- Slither：`arbitrary-send-erc20` → FP（見 [../slither-report/step1-checklist.md](../slither-report/step1-checklist.md)）

## 注意

- `forge test` 跑全部測試時，`InvariantWithTokenTransfer` 會**刻意失敗**（它就是用來展示 fuzzer 找到漏洞）。只想跑原題目：`forge test --mt test_unstoppable`
- Python 工具一律用 `.venv/`（見 [../CLAUDE.md](../CLAUDE.md)）
- 圖片中文字型：Linux 沒有 CJK 字型，產生圖片時借用 Windows 的微軟正黑體（`/mnt/c/Windows/Fonts`）
