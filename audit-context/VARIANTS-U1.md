# variant-analysis — U1 的同類問題

> Trail of Bits `variant-analysis` skill。範圍小，直接照五個步驟做，不使用 workflow。
> 狀態：Step 1 根因 ✅ ｜ Step 2 精確比對 ✅ ｜ Step 3–4 逐步放寬 ✅ ｜ Step 5 判定 ✅

## V1：在 flash-loan callback 中 deposit（DOSSIER Open Q#10，學習者提出）✅ 已實測

**過程**：`flashLoan` 轉出 `amount`（L88）後，A 被暫時壓低、S 不變，share 價格因此變低。攻擊者在 `onFlashLoan`（L93）裡用低價 `deposit`，還款後價格回升，再 `redeem` 獲利。`flashLoan` 沒有重入保護，所以 callback 中可以呼叫 `deposit`。

**影響**：直接偷走其他存款人的 DVT，比 U1 的 DoS 嚴重。完成後 S ≠ A，閃電貸也會跟著失效（L85）。

**實測**（2026-12-23，暫時的 forge 測試，跑完已刪除；vault 原有 1,000,000 DVT，單位 DVT，約數）

| 情境 | 借款 | 存入 | 拿到 shares | 手續費 | 攻擊者本金 → 結束 | 存款人剩下可領 |
|---|---|---|---|---|---|---|
| 手算的例子 | 400,000 | 6 | 10 | 0 | 6 → 9.99996 | 999,996 |
| 只有 10 DVT（player） | 499,999 | 10 | 19.99996 | 0 | 10 → 19.99976 | 999,990 |
| 本金 50,010 | 999,999 | 10 | 10,000,000 | 49,999.95 | 50,010 → 909,100 | 90,910 |

第三種情境：借走幾乎全部，A 只剩 1 DVT，存 10 DVT 就拿到 1,000 萬 shares。門檻是要先有約 5 萬 DVT 付 5% 手續費，因此 player（10 DVT）做不到。

## Step 1：共同根因（2026-12-23）

> **`totalAssets()` 直接讀 `asset.balanceOf(address(this))`，把「別人能改變、借款時也會變動」的即時餘額當成帳本。**
> U1 是外人把餘額變多；V1 是借款期間餘額暫時變少。

各自只修一處的實測（暫時的 vault 副本，跑完已刪除）：

| 只修 | 正常借款 | U1 | V1 |
|---|---|---|---|
| A. `flashLoan` 加 `nonReentrant`（直接加） | ❌ 壞掉 | ❌ 仍在 | ✅ 擋住 |
| A. 同上，並調整內部讀餘額的方式 | ✅ | ❌ 仍在 | ✅ 擋住 |
| **B. 改用內部帳本** | ✅ | ✅ 修好 | ✅ 修好（存 6 拿回 6） |
| C. 刪掉 L85 | ✅ | ✅ 修好 | ❌ 仍在，而且**可以重複偷**（第 1 次 6 → 9.99996，第 2 次 → 13.99995） |

- A 直接加會壞掉，是因為 `totalAssets()` 帶有 `nonReadReentrant`，在鎖住期間呼叫會 revert，而 `flashLoan` 自己就會呼叫它
- 更正 FP-CHECK Phase 3 的延伸解讀：L85 對「收回借款」不必要，但它會在 V1 發生一次後讓閃電貸停擺，意外限制了重複攻擊。**只刪 L85 會讓情況更糟**

學習者作答：B ✅；A 🟡（對 U1 沒用，但擋得住 V1）；C 🟡（對 V1 沒用，但修得好 U1）

## Step 2–4：搜尋（2026-12-23）

範圍：`src/unstoppable` + `lib/solmate/src`（學習者決定，避免劇透其他關卡；**其他資料夾沒有搜尋**）。工具：grep。

| 層級 | 樣式 | 結果（不含 solmate 的測試檔） |
|---|---|---|
| 精確 | `return asset.balanceOf(address(this))` | 1 處：Vault L72，就是原本的漏洞 |
| 放寬 1 | 任何 `balanceOf(address(this))` | 同一處 |
| 放寬 2 | 任何對外的 `.balanceOf(` | 同一處 |
| 放寬 3 | 誰讀了 `totalAssets()` | 直接 6 個函式 |
| 放寬 4 | 誰呼叫了上面那些函式 | 間接 8 個函式 |

- 直接（6）：Vault `maxFlashLoan` L50、`flashLoan` L84；ERC4626 `convertToShares` L127、`convertToAssets` L133、`previewMint` L143、`previewWithdraw` L149
- 間接（8）：Vault `flashFee` L61；ERC4626 `deposit` L48、`mint` L61、`withdraw` L78、`redeem` L107、`previewDeposit` L137、`previewRedeem` L153、`maxWithdraw` L169
- 其中會改變狀態的只有 5 個：`flashLoan`、`deposit`、`mint`、`withdraw`、`redeem`
- 沒有讀取：`maxDeposit`、`maxMint`、`maxRedeem`

候選（待 Step 5 判定）
- C1：callback 中 `mint`
- C2：callback 中 `redeem` / `withdraw`
- C3：vault 還沒有人存款（S = 0）時，搶先存入極少量再直接轉帳
- C4：直接轉帳影響 `flashFee` 的免費門檻

## Step 5：判定（2026-12-23）

PoC：`test/unstoppable/UnstoppableVariants.t.sol`（6 項全過）。嚴重度是我們的判斷，不是 skill 自動給的分數。

| 候選 | 判定 | 嚴重度 | 信心 | 依據 |
|---|---|---|---|---|
| V1 callback 中 `deposit` | ✅ 真的 | 高：直接偷存款人的錢，無需權限 | 高 | 攻擊者 10 → 13.99996 DVT |
| C1 callback 中 `mint` | ✅ 真的，和 V1 是同一個漏洞的另一個入口 | 高 | 高 | 攻擊者 10 → 13.99996 DVT。`mint` 是公開函式，和 internal 的 `_mint` 不同 |
| C2 callback 中 `redeem` | ❌ 不成立 | 資訊 | 高 | 用低價賣出，攻擊者 10 → 6.00004 DVT。`withdraw` 用同一個價格，推論相同但沒有另外測 |
| C3 空 vault 時推高價格（inflation attack） | ✅ 真的，但目前的部署碰不到 | 低 | 高 | 空 vault：攻擊者 100 → 149.5，受害者 199 → 149.5。deployer 已存入 100 萬時攻擊者只會賠錢。存款全部領完後會再次變得可行 |
| C4 直接轉帳影響 `flashFee` 門檻 | ❌ 不成立 | 資訊 | 中（只有推論） | 轉帳後 S ≠ A，`flashLoan` 會先在 L85 revert，門檻變高也用不到 |

**C3 的限制**：受害者存入金額低於推高後的單價時，shares 捨去為 0，solmate 以 `ZERO_SHARES` revert，錢不會被偷。

**建議修補**：`totalAssets()` 改用內部帳本（Step 1 已實測可同時解決 U1 和 V1；C1 和 C3 沒有在修補後重測）。

**沒有做的事**：V1 沒有另外跑完整的 fp-check；沒有搜尋其他關卡的資料夾；沒有寫 CI 規則（未安裝 semgrep）。

學習者作答：C1 ❌（把公開的 `mint` 當成需要權限）；C2 ✅；C3 🟡（結論對，但把 1 wei DVT 誤認為 ETH 的 wei）
