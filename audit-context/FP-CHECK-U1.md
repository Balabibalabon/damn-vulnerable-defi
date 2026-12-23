# fp-check — DOSSIER U1

> Trail of Bits `fp-check` skill。學習者先作答，再修正後記錄於此。
> 狀態：Step 0 ✅ ｜ 路線 ✅ Deep ｜ Phase 1 ✅ ｜ Phase 2 ✅ ｜ Phase 3 ✅ ｜ Phase 4 ✅ ｜ Phase 5 ✅ ｜ Gate Review ✅ ｜ Verdict：**TRUE POSITIVE**

## Step 0：理解主張與情境

| 項目 | 內容 |
|---|---|
| **漏洞主張** | 任何人在任何時候直接把 ≥ 1 wei 的 DVT `transfer` 給 vault，之後**任何人**呼叫 `UnstoppableVault.flashLoan` 都會在 L85 以 `InvalidBalance` revert |
| **根本原因** | 兩個設計決定同時存在：(A) `totalAssets()` 直接讀 `asset.balanceOf(address(this))`，沒有內部記帳（L72）；(B) L85 要求 `convertToShares(totalSupply) == totalAssets()`，等價於 S == A（X1）。單獨存在任一項都不會 DoS |
| **觸發方式** | 攻擊者只需 `DVT.transfer(vault, 1)`。之後 deployer 例行呼叫 `checkFlashLoan`（`onlyOwner`，攻擊者無法呼叫）時，就會觸發 Monitor 的 catch |
| **影響** | `flashLoan` 對所有人失效；Monitor catch 會把 vault 暫停，並將 ownership 轉回 deployer（Monitor L45–L51） |
| **威脅模型** | 無權限的 EOA，持有 ≥ 1 wei DVT（player 有 10 DVT）。不需要任何角色、簽章或時間條件 |
| **執行情境** | `flashLoan` 是 external、無 modifier（L78–L81），一般借款人與 Monitor 的健康檢查都會呼叫 |
| **架構情境** | **沒有任何機制能防止**。事後恢復：catch 之後 vault 處於 paused 且 owner = deployer，deployer 可透過 `execute`（`onlyOwner` + `whenPaused`，L124）的 delegatecall 把多餘的 DVT 轉走。不會自動恢復，需要人工介入。~~`deposit` / `redeem` 無法修復（全部 redeem 後仍是 S = 0、A > 0）~~ **【2026-12-21 更正，見 Phase 2】** 單一持有人 redeem 全部 shares 會得到 `floor(S·A/S) = A`，結果是 S = A = 0，之後重新 deposit 即可恢復；但只要攻擊者自己也持有 ≥ 1 share，這條路就失效，只剩 `execute` |
| **漏洞類別** | Denial of Service + Logic Bug（見 `references/bug-class-verification.md`） |

### 學習者的修正紀錄
- 檢查位置是 `flashLoan` L85，不是 `checkFlashLoan`
- player 無法呼叫 `checkFlashLoan`（`onlyOwner`）
- 原本回答「沒有其他機制」→ 實際上 `execute` 是恢復手段

## 路線：Deep

資料流經過 3 個合約（DVT → Vault → Monitor），符合 Deep 條件「cross-component bug path（3+ modules）」。有規格可對照（EIP-4626、EIP-3156），所以不適用「沒有明確規格的邏輯錯誤」這一條。

## Phase 1：資料流分析（`fp-check:data-flow-analyzer`，2026-12-21）

| 子任務 | 結論 | 重點證據 |
|---|---|---|
| 1.1 信任邊界與資料流 | 支持主張 | A = `balanceOf[vault]` 由任何持有 DVT 的人寫入（`ERC20.sol:82`，無 hook）→ `UnstoppableVault.sol:72` → `:84` → `:85`。L85 前的檢查（`:82` amount、`:83` token、`:71` nonReadReentrant）對 Monitor 的呼叫都會通過，L85 可達。S > 0、A > 0 時 `floor(S²/A) == A` ⇔ S == A；S = 1e24 不會溢位 |
| 1.2 API 契約 | 支持主張 | solmate `transfer` 不限制收款方、不通知收款方；`mulDivDown` 只在分母為 0 或溢位時 revert；`convertToShares` 依 EIP-4626 是匯率換算，vault 在 L85 誤用；`totalAssets()` 在 solmate 是 abstract，vault 選擇用即時餘額 |
| 1.3 環境保護 | 支持主張 | 0.8 checked arithmetic 只防止轉超過餘額；EVM 上 ERC20 收款方不會被呼叫，無法拒收；路徑上沒有 `nonReentrant` / `whenNotPaused`；`checkFlashLoan` 的 `onlyOwner` 只決定**何時**觸發 Monitor catch，不阻止 L85 revert |
| 1.4 交叉比對 | 支持主張 | 同一 vault 的 `maxFlashLoan`、`flashFee` 也讀即時餘額（U9，只改數值不 revert）；同一 repo 的 `TrusterLenderPool.sol:30` 用 `balanceOf < balanceBefore`（不等式，有人轉入只會更容易通過）作為對照；`InvariantWithTokenTransfer` 涵蓋直接轉帳 |

**補充修正**：vault 自己的函式**大多**無法修復（deposit / mint 只會讓差距變大或不變；withdraw / redeem 只有「單一持有人全部提領」能讓差距歸零，見 Phase 2）；DoS 會一直持續，直到 owner 透過 `execute` 人工修復。Monitor catch 之後 vault 被暫停，`deposit` / `mint` 也會 revert（`afterDeposit` 的 `whenNotPaused`），這是額外的影響。

**協調者另外核對（2026-12-21）**
- `ERC20.sol:76-88` 原始碼：確認 `balanceOf[to] += amount` 位於 unchecked 區塊、沒有收款方 hook
- `TrusterLenderPool.sol:30`：確認是 `<` 不等式
- `git log -- src/unstoppable`：最後修改於 `8eb38ef`（Add v4），之後沒有變動（agent 推測是 `64fddf9`，已更正）
- 重新執行 `forge test --match-contract InvariantWithTokenTransfer`：P1、P2 仍然失敗，與 PROPERTIES.md 一致

**留給後續 phase**：`execute` 修復的具體做法未驗證（Phase 3）；攻擊者無法自行觸發暫停、必須等 deployer 例行檢查，是否影響嚴重度（Phase 3）

## Phase 2：可利用性驗證（`fp-check:exploitability-verifier`，2026-12-21）

> 學習者預測已於 2026-12-23 對照完成，見本節末。

| 子任務 | 結論 | 重點證據 |
|---|---|---|
| 2.1 攻擊者控制 | **攻擊者控制已確認** | 能控制：轉帳金額 x ∈ [1 wei, 10e18]（上限是自己的餘額，`ERC20.sol:77`）、交易時機（任何時候，狀態永久存在）。不能控制：S、Monitor 何時檢查、`amount = 100e18`、`end`。對 Monitor 的呼叫而言，L84–85 在轉出任何 token 前就 revert，所以 amount 和 fee 無關。最小 x = 1 wei。沒有任何需要特權的前提 |
| 2.2 數學邊界 | **已證明** | 引理：正整數 S、A，`floor(S²/A) = A` ⇔ A² ≤ S² < A² + A ⇔ S = A（若 S ≥ A+1，則 S² ≥ A² + 2A + 1 > A² + A，矛盾）。S = 1e24、A = 1e24 + x 時必定 revert；x = 1 時左邊 = 1e24 − 1。沒有溢位（S 遠小於 2^128）。差距 g = A − S：deposit / mint 讓 g 不減；withdraw / redeem 只有全部提領才能讓 g = 0 |
| 2.3 競態條件 | **不適用（N/A）** | EVM 依序執行，donation 是永久狀態，沒有需要搶贏的時間窗。vault 無法拒收，也無法事先 pause（owner 是 Monitor，只有兩個函式）。抵銷路徑：deployer 持有 100% shares 時，可在檢查前 redeem 全部 → 重新 deposit；**攻擊者先 deposit 取得 1 share 就能讓這條路失效** |
| 2.4 對抗分析 | 主路徑可行且最簡單 | 其他路徑：`transferFrom`（可行，等價）；在 flash-loan callback 中 deposit（可行，造成 S > A，但需部署合約，與 DOSSIER Open Q#10 相關，未實測）；selfdestruct（不適用，只能強制轉入 ETH）；零資產鑄造 shares（不可行，`ERC4626.sol:48`）；rounding 累積漂移（不可行，S = A 時換算是恆等的）。抵銷路徑：單一持有人 redeem 全部（見 2.3）、owner 用 `execute` 事後修復 |

**協調者核對**：`ERC4626.sol:95-108、130-134、150-154` 確認 `redeem` → `previewRedeem` → `convertToAssets` = `shares.mulDivDown(totalAssets(), supply)`，s = S 時結果正好是 A。據此更正 Step 0 與 Phase 1 的說法。

**交給 Phase 3**
1. 「永久 DoS」的嚴重度：要等人工介入；攻擊者若也持有 shares，則只能用 `execute`
2. 經濟面：用 redeem 全部恢復時，deployer 會連同攻擊者 donation 的 x 一起拿走，攻擊者付出 x（≥ 1 wei）的成本
3. callback 中 deposit 的替代路徑可在 Phase 4 補 PoC（或交給第 4 階段 variant-analysis）
4. 未核對：vault 已 pause 時，Monitor catch 第二次觸發，`setPause(true)` 會不會讓 `checkFlashLoan` 整筆 revert（不影響本題判定）

### 學習者預測對照（2026-12-23）
- 2.1 ✅ 金額、最少 1 wei 正確；漏了「交易時機」也能控制，以及哪些值控制不了
- 2.2 ✅ 兩個例子都不相等；原因補上：A 變大時 `S²/A` 反而變小（反之亦然），兩邊往相反方向走
- 2.3 ✅
- 2.4 (a) 🟡 直接轉帳正確；漏了 `transferFrom` 和 callback 中 deposit
- 2.4 (b) 🟡 「能抵銷」正確，但 Monitor 做不到：它只會呼叫 vault 的 `setPause`、`transferOwnership`（Monitor L48、L51）。能轉出多餘 DVT 的是接手 ownership 的 deployer（經 `execute`）

## Phase 3：影響評估（主對話直接處理，2026-12-23）

| 子任務 | 結論 |
|---|---|
| 3.1 真正的影響 | **真正的安全影響（可用性）**，不只是穩健性問題：無權限的人用 1 wei 就能讓核心功能停擺，而且不會自動恢復。**資金沒有損失**：暫停後仍可 `redeem`。連帶影響：Monitor 觸發後 `deposit` / `mint` 也被擋住 |
| 3.2 主要控制 vs 額外防護 | 收回借款的主要控制是 **L100** 的 `safeTransferFrom`；借款上限由 **L88** 的 `safeTransfer` 把關（餘額不足就 revert）。L85 對這兩件事都不是必要的。這裡的問題不是「額外防護失效」，而是**檢查本身造成了 DoS** |

**實測**（暫時的 forge 測試，6 項全過，跑完已刪除）
- 攻擊並暫停後：deployer `redeem` 全部 shares，拿回 1,000,000 DVT + 1 wei，結果 S = A = 0；`deposit` 會 revert
- 攻擊後：deployer 用 `execute` 轉走 1 wei 再解除暫停，閃電貸恢復
- 刪掉 L85 的 vault 副本：收到 1 wei 後閃電貸仍成功、餘額不變；不還款會 revert（`TRANSFER_FROM_FAILED`）；借超過餘額會 revert（`TRANSFER_FAILED`）

**限制**：L85 會順帶擋住巢狀閃電貸；刪掉它只解決 U1，不代表解決了 DOSSIER Open Q#10（callback 中 deposit）。

**對嚴重度的影響**：Monitor 的暫停要等 deployer 檢查才會發生，但閃電貸從轉帳那一刻起就失效，所以「要等 deployer」不會降低 DoS 本身的嚴重度。

### 學習者預測對照
- 3.1 ✅ 錢拿得回來、屬於安全問題
- 3.2 🟡 L100 正確；L85 並不負責「可借金額等於持有數量」，那是 L88 的工作

## Phase 4：PoC

**4.2 / 4.3 可執行 PoC ✅**（學習者自己撰寫，2026-12-23）：`test/unstoppable/Unstoppable.t.sol` 的 `test_unstoppable()`，內容為 `token.transfer(address(vault), 1e18);`。`forge test --match-path test/unstoppable/Unstoppable.t.sol` 結果 2 passed、0 failed。

**4.5 驗證 ✅**：`-vvvv` trace 確認失敗原因就是 L85，不是其他 revert：`transfer(vault, 1e18)` → `checkFlashLoan(100e18)` → `flashLoan` 以 `InvalidBalance()` revert → `FlashLoanStatus(false)` → `Paused` → `OwnershipTransferred`（Monitor → deployer）。

**4.4 負面 PoC ✅**（學習者預測正確，2026-12-23）：把直接轉帳換成 `approve` + `vault.deposit(1e18, player)`，測試失敗，訊息為 `FlashLoanStatus param mismatch at success: expected=false, got=true`。存款後 S = A = 1,000,001e18，閃電貸正常，Monitor 不會暫停 vault。兩個版本的 vault 都多了 1 DVT，差別只在 S 有沒有跟著增加，所以根因是「繞過 vault 直接轉帳」。（以暫時的測試副本執行，跑完已刪除）

**4.1 虛擬碼 ✅**（應學習者要求，由 Claude 代寫）

> 攻擊者直接把至少 1 wei 的 DVT 轉給 vault，不經過 `vault.deposit`。這讓 A（vault 的 DVT 餘額）增加，但 S（shares 總量）不變。之後任何人呼叫 `flashLoan`，都會在 L85 因為 S ≠ A 而以 `InvalidBalance` revert。deployer 做健康檢查時，Monitor 會暫停 vault，並把 ownership 交還給 deployer。

```
player:   DVT.transfer(vault, x)            // x >= 1 wei；A += x，S 不變
任何人:   vault.flashLoan(...)              // L85：floor(S*S/A) != A -> revert InvalidBalance
deployer: monitor.checkFlashLoan(100e18)    // catch -> setPause(true)、transferOwnership(deployer)
```

## Phase 5：反方論證（2026-12-23）

| # | 質疑 | 回答 |
|---|---|---|
| 1 | 有沒有不是漏洞的解釋？ | 沒有。如果本意是「S ≠ A 就停止服務」，等於允許任何人關掉服務，和 README 提供閃電貸的目的矛盾 |
| 2 | 開發者會怎麼辯護？（「L85 是保守的安全檢查」） | 學習者：它可以被利用。補充：L85 沒有保護資金（收款靠 L100、上限靠 L88，Phase 3 實測），卻讓任何人都能觸發停機 |
| 3 | 是否漏看架構情境？（「Monitor 暫停後用 `execute` 修好就行」） | 學習者：可以一直重複攻擊。實測：連續 3 輪「修復 → 再轉 1 wei」，每輪閃電貸都再次失效，攻擊者總共只花 3 wei（不含 gas）。`execute` 只清除症狀，沒有修正根因 |
| 4 | 只是「看起來危險」嗎？ | 不是。已追完資料流（Phase 1），並有可執行 PoC |
| 5 | 現有驗證其實擋得住嗎？ | 擋不住。L85 之前沒有任何檢查能阻止 A 被外部改變；L85 本身就是出問題的地方 |
| 6 | 誤以為攻擊者能控制受信任的資料？ | 沒有。A 存在 DVT 合約，任何持有者都能用 `transfer` 增加（`ERC20.sol:76-88`） |
| 7 | 數學條件嚴格證明了嗎？ | 是。S、A > 0 時 `floor(S²/A) = A` ⇔ S = A（Phase 2.2） |
| 8 | 實務上真的會被利用嗎？（「攻擊者賺不到錢」） | 學習者：好玩就會有人做（griefing）。補充：成本只有 1 wei 加 gas；而且不需要惡意，任何人誤轉 DVT 到 vault 地址也會觸發 |
| 9 | 把額外防護失效當成漏洞？ | 不是。問題不是 L85 失效，而是 L85 正常執行卻造成 DoS（Phase 3.2） |
| 10 | 編譯器或執行環境會擋嗎？ | 不會。checked arithmetic 只防止轉超過餘額；ERC20 收款方不會被呼叫，無法拒收 |
| 11 | 是幻覺嗎？ | 不是。`test_unstoppable()` 通過，trace 顯示 `InvalidBalance()`；負面 PoC 也符合預期 |
| 12 | 因為攻擊複雜就輕忽？ | 不適用。只要一筆交易 |
| 13 | 捏造了不存在的保護？ | 已重讀 Vault L71–L100 與 Monitor L36–L53：`flashLoan` 沒有 modifier，也沒有內部記帳。過程中曾寫錯一次恢復路徑（redeem 全部），已更正 |

## Gate Review（2026-12-23）

| Gate | 結果 | 證據 |
|---|---|---|
| 1. Process | ✅ PASS | Step 0、Phase 1–5 都有記錄 |
| 2. Reachability | ✅ PASS | 任何人可經 `DVT.transfer` 改變 A；PoC 證實 |
| 3. Real Impact | ✅ PASS（含判斷） | 規則字面只列 RCE、privesc、info disclosure，沒有列 DoS；但 skill 的 `bug-class-verification.md` 把 DoS 列為正式類別。本案由無權限者觸發、不會自動恢復、可低成本重複，且停擺的是核心功能，因此判定為安全影響，而非單純穩健性問題 |
| 4. PoC Validation | ✅ PASS | `test_unstoppable()` 通過，trace 為 `InvalidBalance()`；負面 PoC 符合預期 |
| 5. Math Bounds | ✅ PASS | `floor(S²/A) = A` ⇔ S = A |
| 6. Environment | ✅ PASS | 沒有任何保護能阻止直接轉帳 |

## Verdict

```
BUG #1 TRUE POSITIVE — 任何人直接轉 >= 1 wei DVT 給 UnstoppableVault，
就能讓 flashLoan 在 L85 永遠 revert（InvalidBalance），直到 owner 人工修復；修復後可立即再次攻擊。
```

統計：1 TRUE POSITIVE、0 FALSE POSITIVE
