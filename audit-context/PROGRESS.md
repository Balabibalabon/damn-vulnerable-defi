# Unstoppable 審計學習進度

> 目標：學會用 Trail of Bits skill 審計合約，同時理解程式碼本身。一步一步來，每個階段先自己推理，再跑 skill 對照。
> 最後更新：2026-12-23

## 流程總覽

| 階段 | 狀態 | Skill / 工具 | 產出 |
|---|---|---|---|
| 0. 劃定範圍 | ✅ | 人工閱讀 README 與測試、`entry-point-analyzer` | （對話中） |
| 1. 建立理解 | ✅ | `audit-context-building`（workflow 不可用，手動模擬：6 個 `function-analyzer` + 人工彙整） | [DOSSIER.md](DOSSIER.md)、[functions/](functions/) |
| 2. 自動化掃描（`secure-workflow-guide`） | ✅ Step 1–5 | Slither、`slither-check-erc`、Slither printers、Foundry invariant testing（搭配 `property-based-testing` skill） | [../slither-report/](../slither-report/)、[PROPERTIES.md](PROPERTIES.md)、[../test/unstoppable/UnstoppableInvariant.t.sol](../test/unstoppable/UnstoppableInvariant.t.sol) |
| 3. 驗證假設 | ✅ U1 = TRUE POSITIVE，`test_unstoppable` 過關 | `fp-check`（Deep）、PoC | [FP-CHECK-U1.md](FP-CHECK-U1.md)、[../test/unstoppable/Unstoppable.t.sol](../test/unstoppable/Unstoppable.t.sol) |
| 4. 找同類問題 | ✅ 找到 V1（偷錢，含 `mint` 入口）與 C3（空 vault 才成立） | `variant-analysis` | [VARIANTS-U1.md](VARIANTS-U1.md)、[../test/unstoppable/UnstoppableVariants.t.sol](../test/unstoppable/UnstoppableVariants.t.sol) |
| 5. 選修 | ✅（併入 Step 4B） | `property-based-testing` | 同上 |

## 下次從這裡開始

**目前位置：Unstoppable 的 0–4 階段全部完成 🎉**

**vault 修補完成 🎉** 修補版寫在 `src/unstoppable/UnstoppableVaultFixed.sol`（從原版複製，原版保留不動），已改用內部帳本，U1、V1、C1、C3 重測都失效；`differential-review` 結果在 [DIFF-REVIEW-VAULT-FIX.md](DIFF-REVIEW-VAULT-FIX.md)。已依審查建議停用 L86 的檢查。

可以選的下一步：
1. 替分支 `audit/unstoppable-fp-check` 開 PR
2. 把 U1 和 V1 寫成正式的審計報告
3. 用同一套流程挑戰下一關

### 注意
- 每次停下來時，fp-check 的 Stop hook 都會提醒「流程未完成」。這是正常的，可以忽略，或用 `/hooks` 暫時關掉

## 漏洞現況

- **假設**：任何人直接 `DVT.transfer(vault, x)` → `totalAssets`（A）增加、`totalSupply`（S）不變 → flashLoan L85（等價於 S == A）永遠 revert → Monitor 的 catch 暫停 vault 並交還 ownership
- **證據**：手算、DOSSIER U1（4 份獨立分析）、fuzzer 最小反例只需 **1 wei**
- **PoC**：✅ `test_unstoppable()` 已過關（2026-12-23，`token.transfer(address(vault), 1e18)`）
- **判定**：✅ TRUE POSITIVE（6 道 gate 全過，2026-12-23）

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

### 階段 2（含 Step 5）
- Step 5：先問「做了這件事能讓什麼不一樣」（獲利或 griefing 都算）；寫死的公開常數不是密碼學問題，真正要查的是繼承來的 `permit`（`ecrecover`）
- `private` ≠ 看不到
- 靜態分析 = 不執行、只比對模式；**沒報告 ≠ 安全**（`incorrect-equality` 只抓 `==`，漏了 `!=`）
- Impact × Confidence；triage = 每條都要有記錄的判斷
- 合規檢查只看**簽名**，不看**語意**（`maxDeposit` 在暫停時應回傳 0）
- 繼承圖：橘色 = 覆寫，紅色 = 變數 shadowing；`totalAssets()` 的覆寫是 U1 的根源
- vars-and-auth 只看得到本合約 storage，A 在 DVT 裡 → 盲點；`[]` = 看不到，不是不會寫
- callback 的中間狀態只有借款人自己看得到（交易原子性）
- 屬性：程式碼的條件（P2）≠ 開發者真正的目標（P1）
- **fuzzer 只能找到動作清單組合得出的問題**：只有 vault 函式時 128,000 次呼叫找不到，加上 `DVT.transfer` 一步就找到

### 階段 3
- 正面 PoC 證明攻擊有效；負面 PoC 證明找對了原因
- 反駁開發者時，用實測代替形容詞；修好症狀不等於修好根因
- 呼叫鏈 ≠ 資料流；繼承的父合約不是獨立元件
- 有規格（EIP-4626 / EIP-3156）可以對照
- 路由規則用來對抗「感覺夠用」的直覺：3 個以上元件就走 Deep
- `receive()` 只對 ETH 有效；ERC20 轉帳時收款方的程式碼完全不會執行
- `execute` 既是中心化風險，也是恢復手段

### 階段 4
- 先找根因再搜尋；只修症狀（刪 L85）會讓偷錢漏洞可以重複利用
- 搜尋時一次只放寬一點
- `mint`（公開）≠ `_mint`（internal）；wei 只是最小單位，DVT 也有 wei
- 空的 vault 有自己的風險（inflation attack）

## 已驗證 / 已 triage

- DOSSIER：✅ U4、✅ X6；分類 U1 🔴、U3 🔴、U5 🟡、U7 🟡、U12 ⚪
- Slither：`arbitrary-send-erc20` → FP（見 [../slither-report/step1-checklist.md](../slither-report/step1-checklist.md)）

## 注意

- `forge test` 跑全部測試時，`InvariantWithTokenTransfer` 會**刻意失敗**（它就是用來展示 fuzzer 找到漏洞）。只想跑原題目：`forge test --mt test_unstoppable`
- Python 工具一律用 `.venv/`（見 [../CLAUDE.md](../CLAUDE.md)）
- 圖片中文字型：Linux 沒有 CJK 字型，產生圖片時借用 Windows 的微軟正黑體（`/mnt/c/Windows/Fonts`）
