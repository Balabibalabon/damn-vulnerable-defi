# Security Properties — Unstoppable

> secure-workflow-guide Step 4A 產出（2026-12-20）。描述「系統應該保證什麼」，作為 4B fuzzing 的規格。
> 狀態欄：⏳ 未測試、✅ fuzzer 找不到反例、❌ fuzzer 找到反例。

## 屬性

| # | 類別 | 屬性 | 依據 | 狀態 |
|---|---|---|---|---|
| P1 | 存活性（核心） | 在 `block.timestamp < end` 時，守規矩的借款人借 `0 < amount` 且 `2*amount < totalAssets()`，`flashLoan` 一定成功 | README「offering flash loans」；Monitor `checkFlashLoan` 檢查的正是這件事；X5（fee==0 條件） | ❌ 加入 DVT.transfer 後被打破 |
| P2 | 實作不變量 | `vault.totalSupply() == token.balanceOf(vault)` | flashLoan L85 的前提（X1、U1）。**這是程式碼的條件，不是開發者真正的目標**；打破 P2 會連帶打破 P1 | ❌ 反例：`transferTokenToVault(1 wei)` |
| P3 | 權限控管 | 只有 vault owner 能讓 `paused` 從 false 變成 true | `setPause` 的 `onlyOwner`（L130）；過關條件要求 vault 被暫停 | ✅ 128,000 次呼叫找不到反例 |
| P4 | 外部互動 | `flashLoan` 成功後，`token.balanceOf(vault)` ≥ 借款前 | 閃電貸的基本保證；L100 拉回 amount+fee，L101 付出 fee | ✅ 在 handler 內每次檢查 |
| P5 | 標準合規 | vault paused 時 `maxDeposit(any) == 0` | EIP-4626 規格；Step 2 已確認現況違反（`maxDeposit` 固定回傳 max） | ❌（人工確認） |

## Fuzzer 動作清單（攻擊者能呼叫的一切）

攻擊者 = 任何沒有權限的 EOA。動作必須涵蓋**所有**它能碰到的合約，不只是 vault：

| 合約 | 動作 |
|---|---|
| UnstoppableVault | `deposit`、`mint`、`withdraw`、`redeem`、`flashLoan`（receiver 由攻擊者控制）、share token 的 `transfer` / `approve` |
| **DamnValuableToken** | **`transfer`（包括轉給 vault）**、`approve` |
| 時間 | 前進時間（但 `vm.warp` 超過 `end` 會因 U7 讓 P1 的前提不成立，需分開討論） |

> 教訓：若動作清單只有 vault 的函式，fuzzer 永遠不會產生 `DVT.transfer(vault, x)`，也就找不到 U1。見 entry-point-analyzer 報告的 Coverage Gaps。

## 4B 結果（`test/unstoppable/UnstoppableInvariant.t.sol`）

| 測試合約 | 動作清單 | P1 | P2 | P3 |
|---|---|---|---|---|
| `InvariantVaultOnly` | 只有 vault | ✅ | ✅ | ✅ |
| `InvariantWithTokenTransfer` | vault + `DVT.transfer(vault)` | ❌ | ❌ | ✅ |

各 256 runs × 500 calls。shrink 後的最小反例只有一步：轉 1 wei DVT 給 vault。
