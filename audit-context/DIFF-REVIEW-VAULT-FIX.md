# Differential Review：vault 內部帳本修補

> 工具：`differential-review` skill。基準 `src/unstoppable/UnstoppableVault.sol`（`main`），修補版 `src/unstoppable/UnstoppableVaultFixed.sol`（審查時尚未 commit）。
> 證據：`test/unstoppable/UnstoppableDiffReview.t.sol`（D1–D5）、`test/unstoppable/UnstoppableFixed.t.sol`

> **更新（2026-12-23）**：建議 1 已採用，L85–L86 已註解停用，D5 解決，重測通過。以下行號與 D5 的描述是審查當時的版本。

## 摘要

| 嚴重度 | 數量 |
|---|---|
| Critical / High / Medium | 0 |
| Low | 2（D3、D5） |
| Info | 3（D1、D2、D4） |

**結論：CONDITIONAL APPROVE。** U1、V1、C1、C3 都已修好，沒有找到新的偷錢路徑。合併前要決定 D1 的手續費行為是否符合預期，並建議移除 L86。

## 改了什麼

| 位置（修補版） | 改動 | 風險 |
|---|---|---|
| L26 | 新增 `uint256 public ledger`（slot 8，接在最後，既有變數的 slot 都沒變） | LOW |
| L73 | `totalAssets()` 由 `asset.balanceOf(this)` 改回傳 `ledger` | HIGH |
| L111 | `beforeWithdraw`：`ledger -= assets` | HIGH |
| L118 | `afterDeposit`：`ledger += assets` | HIGH |

所有 modifier 都保留。

**歷史**：被取代的 `balanceOf` 寫法與 L85 檢查都來自 `33120e9`（2023-01-13，"v3"），不是安全修補，所以沒有把舊修補改掉的問題。

**影響範圍**：直接讀 `totalAssets()` 的有 `maxFlashLoan`、`flashLoan` 與 solmate 的 `convertToShares`、`convertToAssets`、`previewMint`、`previewWithdraw`；`flashFee` 與四個存提款函式間接受影響。

## 發現

### D1（Info，要確認設計意圖）：免手續費的門檻變了
`flashFee` 在 DVT 轉出之後才計算。原版這時 `balanceOf` 已變小，所以借超過一半就要付 5%，即使事先查 `flashFee` 報價是 0。修補版的帳本不變，報價與實收一致，只要少於全部就免費。
- 實測借 600,000：原版報價 0、實收 30,000；修補版報價 0、實收 0。
- 只影響前 30 天（`GRACE_PERIOD`），之後兩版都收 5%。
- 修補版比較符合程式碼字面與 ERC-3156 的報價用途，但 feeRecipient 的收入會減少，應由專案方確認。

### D2（Info）：現在允許巢狀借款
原版 L85 在借款期間會因餘額變小而 revert，順便擋掉「callback 裡再借一次」。修補版不擋。
- 實測 callback 中再借，500,000 + 500,000 同時持有整個池子，手續費 0，最後全數歸還，攻擊者沒有獲利。
- 影響：可用兩次借款避開「借全部要付費」。但單筆借「全部減 1 wei」本來就免費，所以沒有多出實質好處。

### D3（Low）：看不出 DVT 短少
若 owner 透過 `execute()` 把存款轉走，原版會因 S≠A 停止放款；修補版的 `ledger` 不知道，照常放款，且帳面高於實際餘額，最後提款的人領不到錢。
- 前提是 owner 動用特權，一般使用者做不到。
- 同理，不能換成會自動改變餘額或轉帳扣稅的 token。DVT 沒有這些行為。

### D4（Info）：誤轉的 DVT 卡在 vault
`ledger` 不計入直接轉帳，存款人贖不回這筆錢。只有 owner 在暫停後用 `execute()`（delegatecall）能救出。不是漏洞：損失的是轉錯的人自己，也沒有人能藉此影響他人。

### D5（Low，原版就有）：L86 自己可能讓閃電貸停擺
修補後 `totalSupply == ledger` 恆成立（證明見下），所以比較永遠相等，`InvalidBalance` 不會觸發。但 `convertToShares(totalSupply)` 要先算 `supply * supply`，存款達 2^128 wei（約 3.4e20 DVT）時溢位 revert。
- 實測：存入 2^128 wei 後帳目正常，閃電貸卻 revert；移除 L86 後恢復正常（`test_D5_hugeDeposit_loanStillWorks`）。
- 需要極大量 DVT，現實中很難發生。

**為什麼 supply == ledger 恆成立**：一開始兩者都是 0，首次存款 1:1。之後只要兩者相等，`assets * supply / ledger == assets`，每次存提款都加減同樣的數字，所以繼續相等。Fuzzing 128,000 次呼叫也沒有反例。唯一例外是 owner 用 `execute()` 直接改 storage。

## 建議

1. ✅ 已採用：移除 L85–L86。它已經擋不到任何東西，只剩 D5 的風險。在暫存副本移除後，`UnstoppableFixed.t.sol` 的 10 個測試與 3 個 invariant 仍全過。
2. 確認 D1 的手續費行為。
3. 如果想保留 D3 的偵測能力，可改成 `if (asset.balanceOf(address(this)) < ledger) revert InvalidBalance();`。用 `<` 而不是 `!=`，直接轉帳就無法觸發；同時也會重新擋掉巢狀借款。**這個寫法尚未測試。**

## 測試覆蓋

`UnstoppableFixed.t.sol` 涵蓋攻擊失效、四條存提款路徑、暫停與手續費。原本沒測到 D1、D2（借款測試只借 40% 或 100%），已由 `UnstoppableDiffReview.t.sol` 補上。

## 方法與限制

- 逐行比對、git blame、storage layout、呼叫者清點、兩版對照測試。基準背景沿用 `DOSSIER.md`。
- 沒有派出 adversarial-modeler agent，攻擊者分析由人工完成。
- Fuzzing 沒有包含巢狀借款與 owner 的 `execute()`，前者只有單一情境測試。
