## `checkFlashLoan` in src/unstoppable/UnstoppableMonitor.sol (L36-L53)

**Purpose:** 這是 vault flash loan 功能的 liveness probe。owner（deployer）用固定的 `amount` 向 vault 借一次 flash loan，然後立刻還回去。成功時 emit `FlashLoanStatus(true)`（L42）。`vault.flashLoan` 只要因為任何原因 revert，catch 分支（L43-L52）就會 emit `FlashLoanStatus(false)`，把 vault 設為 paused（L48），再把 vault ownership 從 monitor 轉給 monitor 自己的 owner（L51）。因此 vault 內部的一個失敗，會轉換成兩個 privileged state 寫入（vault 的 `_paused` 與 vault 的 `owner`）。挑戰的過關條件正是這條 catch 路徑被走到（test/unstoppable/Unstoppable.t.sol L100-L110）。

---

**Inputs & Assumptions:**

- `amount` (uint256)：要借的 token 數量。Trust: trusted（只有 monitor owner 能呼叫，L36 `onlyOwner` → Owned.sol L19-L23）。test 中固定傳 `100e18`（Unstoppable.t.sol L51、L105）。
- Implicit — caller identity：`msg.sender == owner`（monitor 的 owner storage，Owned.sol L17、L20）。monitor constructor 設 `Owned(msg.sender)`（UnstoppableMonitor.sol L19），test 中 msg.sender 是 deployer（Unstoppable.t.sol L32、L45）。
- Implicit — `vault`：immutable，在 constructor 設定（L13、L20），之後無法改變。
- Implicit — vault 狀態：`asset.balanceOf(vault)`（UnstoppableVault.sol L72）、vault 的 `totalSupply`（solmate ERC20）、`block.timestamp` 與 `end`（UnstoppableVault.sol L23、L61）、vault 的 `owner`、vault 的 `_paused`。
- Implicit — gas：caller 提供的 gas 決定 inner call 能拿到的 gas（EVM 63/64 規則）。

Preconditions：

1. monitor 是 vault 的 owner。catch 分支的 `setPause`（UnstoppableVault.sol L130）與 `transferOwnership`（Owned.sol L39）都是 `onlyOwner`。由誰建立：test setUp 中 `vault.transferOwnership(address(monitorContract))`（Unstoppable.t.sol L46）。合約本身沒有任何地方檢查或維持這件事 —— nothing found in UnstoppableMonitor.sol。
2. 進入 catch 分支時 vault 尚未 paused。`_pause()` 帶 `whenNotPaused`（Pausable.sol L103、L54-L57、L81-L85）。由誰建立：Pausable constructor 初始化 `_paused = false`（Pausable.sol L43-L45）；之後是否仍為 false，monitor 端 nothing found。
3. success 路徑需要 vault 的 `totalAssets()` 精確等於 `totalSupply`（見下方 L85 分析）。由誰建立：只有透過 ERC4626 `deposit`/`mint` 以 1:1 比例進出時才會同步（ERC4626.sol L46-L71、L124-L128）；直接 `token.transfer(vault, x)` 會改變 `balanceOf(vault)` 而不改變 `totalSupply`（solmate ERC20.sol L76-L88）。維持這個等式的機制：nothing found。
4. success 路徑需要 vault 回傳 fee == 0（monitor 的 onFlashLoan L27 `fee != 0` 會 revert）。由誰建立：`flashFee` 只有在 `block.timestamp < end && amount < maxFlashLoan` 時回傳 0（UnstoppableVault.sol L61-L62）。時間條件由 vault 部署時間決定（L23，部署後 30 天）；monitor 端 nothing found。

---

**Outputs & Effects:**

- 無 return 值。
- Success 路徑：emit `FlashLoanStatus(true)`（L42）。token 層面：vault → monitor 轉 `amount`（UnstoppableVault.sol L88），monitor approve vault `amount`（UnstoppableMonitor.sol L31），vault 拉回 `amount + fee`（UnstoppableVault.sol L100，fee 在此路徑上必為 0，因為 L27 擋掉 fee != 0），vault 轉 `fee`（=0）給 `feeRecipient`（L101）。monitor 的 token 餘額淨變化 0；monitor 對 vault 的 allowance 從 `amount` 被扣到 0（ERC20.sol L95-L97）。
- Catch 路徑：emit `FlashLoanStatus(false)`（L45）；vault `_paused = true`（Pausable.sol L104，emit `Paused(monitor)` L105）；vault `owner = monitor.owner`（Owned.sol L40，emit `OwnershipTransferred(monitor, newOwner)` L42）。inner flashLoan 的所有 state 變化因 revert 被回滾。
- 整筆 revert 路徑：L36 非 owner、L37 `amount == 0`、L39 `vault.asset()` 失敗、catch 內的 `setPause` 或 `transferOwnership` 失敗。這些情況下 L45 的 event 也一起被回滾。
- Postcondition（catch 路徑成功完成後）：monitor 不再是 vault owner（Owned.sol L40）。

---

**Block-by-Block:**

```solidity
// L36
function checkFlashLoan(uint256 amount) external onlyOwner {
```
- **What:** 只允許 monitor 的 owner 呼叫（Owned.sol L20，失敗 revert `"UNAUTHORIZED"`）。
- **Why here:** 在任何外部呼叫前擋掉；這也是唯一能觸發 catch 分支中 privileged 寫入的入口（monitor 沒有其他函式呼叫 `setPause`/`transferOwnership`，L1-L54）。
- **Assumes:** monitor owner 是 trusted actor。
- **Establishes:** 函式其餘部分的 caller == monitor.owner。
- **Depended on by:** test L86-L87 驗證 player 無法呼叫。

```solidity
// L37
require(amount > 0);
```
- **What:** `amount == 0` 時以空 revert data 失敗。
- **Why here:** 在 try 之前檢查，所以 `amount == 0` 會讓整筆交易 revert，而不是落入 catch。若沒有這行，vault L82 `InvalidAmount(0)` 會被 L43 catch 接住並觸發 pause/轉移。
- **Assumes:** 無。
- **Establishes:** 進入 try 時 `amount > 0`，因此 vault L82 這個 revert 條件在此呼叫路徑上不可達。
- **Depended on by:** L41 的 try。

```solidity
// L39
address asset = address(vault.asset());
```
- **What:** 讀 vault 的 underlying token 地址。
- **Why here:** 放在 try 外面，這個呼叫若 revert 會讓整筆交易 revert（不會進 catch）。
- **Assumes:** `vault.asset()` 回傳 vault 自己在 L83 比對的同一個值。由誰建立：`asset` 是 ERC4626 的 `immutable` public 變數（ERC4626.sol L32、L39），getter 不會 revert，值不會變。
- **Establishes:** 傳給 flashLoan 的 `_token == address(asset)`，因此 vault L83 `UnsupportedCurrency` 在此呼叫路徑上不可達。
- **Depended on by:** L41。

```solidity
// L41-L42
try vault.flashLoan(this, asset, amount, bytes("")) {
    emit FlashLoanStatus(true);
```
- **What:** 外部呼叫 vault.flashLoan，receiver 是 monitor 自己；沒有 revert 就 emit true。
- **Why here:** 這是 probe 本體。`try` 沒有 `returns (...)` 子句，flashLoan 的 bool 回傳值沒有被讀取；flashLoan 只會回傳 `true`（UnstoppableVault.sol L103）或 revert。
- **Assumes:** 「flashLoan 沒 revert」等同「flash loan 功能正常」。
- **Establishes:** success 分支只在 inner call 完整完成時執行。
- **Depended on by:** setUp 的 `vm.expectEmit` 檢查（Unstoppable.t.sol L49-L51）。

vault.flashLoan 內所有 revert 來源（UnstoppableVault.sol L78-L104），逐條列出在本呼叫路徑上是否可達：

| 位置 | 條件 | 本路徑可達性 |
|---|---|---|
| L82 | `amount == 0` | 不可達，L37 已排除 |
| L83 | `address(asset) != _token` | 不可達，L39 從同一個 immutable 讀取 |
| L84 → L71 `nonReadReentrant` | `_REENTRANCY_GUARD_SLOT == address(vault)` | guard 只在 `nonReentrant` 修飾的 `beforeWithdraw`/`afterDeposit` 執行期間被設定（UnstoppableVault.sol L109、L114；ReentrancyGuard.sol L28-L42），結束時重設。flashLoan 本身沒有 `nonReentrant`（L78-L81）。從 checkFlashLoan 進入時，只有在某個 deposit/withdraw 進行中又重入 monitor 時才可能成立；monitor 只有 owner 能呼叫，不可達性的依據是 owner 不會在那種 context 下呼叫 —— 見 Open Questions |
| L85 → ERC4626.sol L127 `mulDivDown` | `totalSupply != 0 && totalAssets() == 0`（除以 0），或 `totalSupply * totalSupply` overflow（FixedPointMathLib L44-L46） | 可達性取決於 vault 狀態；空 revert data |
| L85 | `convertToShares(totalSupply) != balanceBefore` → `InvalidBalance()` | 可達。展開：令 S = totalSupply、A = `asset.balanceOf(vault)`。S == 0 時要求 A == 0；S > 0 時要求 `floor(S*S/A) == A`。若 A < S，`floor(S²/A) ≥ S > A`；若 A > S，`S²/A < S < A`；所以等式成立 ⇔ **A == S 完全相等**。A 可以被任何持有 token 的地址透過 `ERC20.transfer` 直接增加（ERC20.sol L76-L88），不經過 `deposit`，S 不變。沒有任何程式碼維持 A == S |
| L88 `safeTransfer` | vault 餘額 < amount（ERC20.sol L77 underflow → SafeTransferLib L94 `"TRANSFER_FAILED"`） | 取決於 vault 餘額 |
| L91 → L57 | `UnsupportedCurrency` | 不可達，同 L83 |
| L91 → L61 → L45 `maxFlashLoan` | `nonReadReentrant` | 同上 L84 |
| L91 → L64 `mulWadUp` | overflow `amount * 0.05e18` | amount > `type(uint256).max / 5e16` 時可達 |
| L93 → monitor `onFlashLoan` L27 | `fee != 0` → `UnexpectedFlashLoan()` | 可達，見下方 fee 分析 |
| L93 → monitor L27 | `initiator != address(this)` | 不可達：initiator = flashLoan 的 msg.sender = monitor（L93 傳 `msg.sender`） |
| L93 → monitor L27 | `msg.sender != address(vault)` | 不可達：呼叫者就是 vault |
| L93 → monitor L27 | `token != vault.asset()` | 不可達：L93 傳 `address(asset)` |
| L93 → monitor L31 `approve` | solmate approve 無失敗路徑（ERC20.sol L68-L74） | 不可達 |
| L94-L96 | 回傳值 != magic → `CallbackFailed()` | 不可達：monitor L33 固定回傳 `keccak256("IERC3156FlashBorrower.onFlashLoan")` |
| L100 `safeTransferFrom` | allowance < amount+fee 或 monitor 餘額不足 | fee 在此點必為 0（否則 L27 已 revert），allowance = amount（L31），monitor 剛收到 amount → 不可達，除非 token 行為不同於 solmate ERC20 |
| L101 `safeTransfer(feeRecipient, 0)` | solmate transfer 0 給任意地址都成功（ERC20.sol L76-L88，無 zero-address 檢查） | 不可達 |
| 任何位置 | out-of-gas | 取決於 caller 給的 gas |

fee 分析（L91 → L56-L66）：`flashFee` 在 L88 轉出 **之後** 呼叫，`maxFlashLoan` 讀的是 `totalAssets()`（L50 → L72），此時已是 `balanceBefore - amount`。所以 fee == 0 ⇔ `block.timestamp < end` 且 `amount < balanceBefore - amount`（即 `2 * amount < balanceBefore`）。兩個條件任一不成立 → fee > 0 → monitor L27 revert → 落入 catch。`end = deploy 時間 + 30 days`（L21、L23）。注意 test L72 呼叫的 `flashFee(token, TOKENS_IN_VAULT - 1) == 0` 是在 flash loan 之外，此時 `maxFlashLoan` 是完整餘額，和 flashLoan 內部看到的值不同。

```solidity
// L43-L45
} catch {
    // Something bad happened
    emit FlashLoanStatus(false);
```
- **What:** 無參數的 `catch` 接住 inner call 的任何 revert：custom error、`Error(string)`、`Panic`、空 revert data、以及 inner call 的 out-of-gas。
- **Why here:** 不區分失敗原因。上表中所有「可達」的 revert 都導向同一個 privileged 分支。
- **Assumes:** 任何失敗都代表「需要人工 review」。這個區分（「vault 壞掉」 vs. 「vault 狀態被外部改變」 vs. 「時間過了 grace period」 vs. 「amount 太大」 vs. 「gas 不夠」）沒有任何程式碼去做 —— nothing found。
- **Establishes:** 無。
- **Depended on by:** L48、L51；test L103-L105 的 `expectEmit(false)`。

```solidity
// L47-L48
vault.setPause(true);
```
- **What:** 呼叫 vault `setPause(true)` → `_pause()`。
- **Why here:** 在轉移 ownership 之前，因為轉移之後 monitor 就不再是 owner，`setPause` 會因 `onlyOwner` 失敗。
- **Assumes:** (a) monitor == vault.owner（Owned.sol L20）—— 由 test L46 建立，合約端 nothing found；(b) vault 目前未 paused（Pausable.sol L103 `whenNotPaused`）—— nothing found。任一不成立 → revert，**不在 try 內**，整筆 checkFlashLoan revert，L45 event 也被回滾。
- **Establishes:** vault `_paused == true`（Pausable.sol L104）。
- **Depended on by:** test L108 `assertTrue(vault.paused())`；vault `execute` 需要 `whenPaused`（UnstoppableVault.sol L124）；`afterDeposit` 帶 `whenNotPaused`（L114），所以 pause 後 `deposit`/`mint` 會 revert。`flashLoan`（L78-L81）、`withdraw`/`redeem`（`beforeWithdraw` 只有 `nonReentrant`，L109）不受 pause 影響。

```solidity
// L50-L51
vault.transferOwnership(owner);
```
- **What:** 把 vault owner 設成 monitor 自己的 `owner` storage 值（Owned.sol L17，讀的是 monitor 的 storage，不是 vault 的）。
- **Why here:** 最後一步；之後 monitor 失去對 vault 的所有 owner 權限。
- **Assumes:** monitor 仍是 vault owner（L48 剛成功，同一交易內沒有其他寫入，成立）。`owner` 非零：monitor 的 Owned 沒有 renounce 函式，只有 `transferOwnership` 可改（Owned.sol L39-L43），且該函式不檢查 zero address —— 若 monitor owner 被設為 0，L36 已不可通過，所以此處讀到 0 的路徑不可達。
- **Establishes:** vault `owner == monitor.owner`（Owned.sol L40）。之後 monitor 對 vault 的 `onlyOwner` 函式全部失敗。
- **Depended on by:** test L109 `assertEq(vault.owner(), deployer)`。後續再次呼叫 checkFlashLoan 並落入 catch 時，L48 會以 `"UNAUTHORIZED"` revert → catch 分支在一次成功執行後不可再完成（one-shot），直到 ownership 被轉回 monitor。

---

**Cross-Function Dependencies:**

- Callee `Owned.onlyOwner`（external-source-available，lib/solmate/src/auth/Owned.sol L19-L23）：唯一的 access control。
- Callee `vault.asset()`（external-source-available，ERC4626.sol L32）：依賴它回傳 immutable 值，讓 L83 與 L57 的 currency 檢查必定通過。
- Callee `vault.flashLoan`（external-source-available，UnstoppableVault.sol L78-L104）：依賴它在「功能正常」時不 revert。實際上它的成功還依賴 (a) `asset.balanceOf(vault) == totalSupply` 完全相等（L85，見上表）；(b) 時間 < `end` 且 `2*amount < balance`（L61，經由 fee==0 要求）；(c) vault 餘額 ≥ amount（L88）。這三者 monitor 都沒有檢查或控制。flashLoan 沒有 `nonReentrant`、沒有 `whenNotPaused`（L78-L81），任何人都可呼叫。
- Callee `UnstoppableMonitor.onFlashLoan`（internal 合約，經 vault 回呼，L23-L34）：依賴它在 fee == 0 時回傳 magic value 並 approve 剛好 `amount`；fee != 0 時 revert，因此 fee > 0 的任何情況都會導向 catch。
- Callee `vault.setPause`（external-source-available，UnstoppableVault.sol L130-L133 → Pausable.sol L103-L106）：依賴 monitor 是 owner 且 vault 未 paused；兩者都不由 monitor 保證。
- Callee `vault.transferOwnership`（external-source-available，Owned.sol L39-L43）：依賴 monitor 是 owner；無 zero-address 檢查。
- Callee `token.approve`/`transfer`/`transferFrom`（external-source-available，solmate ERC20.sol L68-L110，DamnValuableToken.sol L7-L11 沒有覆寫）：標準行為，無 hook、無回呼，因此 flash loan 期間沒有第三方可插入的重入點（除 monitor 自己的 onFlashLoan）。
- Callers：只有 monitor owner（deployer）。test 中兩處：setUp L51（預期 true）、`_isSolved` L105（預期 false）。
- Shared state：vault `asset.balanceOf(vault)` 可被任何 token 持有者透過 `transfer` 寫入（ERC20.sol L76-L88），也被 `deposit`/`mint`/`withdraw`/`redeem` 寫入（ERC4626.sol L46-L116）；vault `totalSupply` 只被 ERC4626 `_mint`/`_burn` 寫入（ERC4626.sol L53、L66、L88、L111）；vault `_paused` 被 `setPause` 寫入（owner only）；vault `owner` 被 `transferOwnership` 寫入（owner only）。
- Invariant couplings：vault L85 把「ERC4626 share 會計（totalSupply）」與「token 實際餘額（balanceOf）」綁成必須完全相等；monitor 的 catch 把「L85 失敗」轉換成 vault 的 privileged 狀態變化。因此 vault 的 privileged 狀態（paused、owner）間接依賴於一個任何地址都可寫的值（vault 的 token 餘額），中間經過 owner 呼叫 checkFlashLoan 這一步。

---

**Open Questions:**

- unclear；`try vault.flashLoan(...)` 沒有 `returns` 子句時，Solidity 0.8.25 是否仍對回傳資料做 ABI decode，以及 decode 失敗是否在 caller 端 revert（不被 catch 接住）。vault 是固定已知合約（L103 回傳 bool），在此系統內影響範圍需確認編譯器行為。
- unclear；ReentrancyGuard 的 `_REENTRANCY_GUARD_SLOT` 初始值：需檢查 lib/solady/src/utils/ReentrancyGuard.sol slot 常數定義，確認未初始化時（0）不等於 `address()`，即 `nonReadReentrant` 在正常 flashLoan 中不會誤觸。依 L31/L48 的比較是 `eq(sload(slot), address())`，0 ≠ vault 地址，但需要確認沒有其他地方寫入該 slot（例如 vault `execute` 的 delegatecall，UnstoppableVault.sol L124-L127，可寫入任意 slot）。
- unclear；vault `execute`（L124-L127）以 delegatecall 執行任意程式碼，可改寫 `_paused`、`owner`、guard slot 等。catch 分支轉移 ownership 後，新 owner 可在 paused 狀態下使用它；它對 checkFlashLoan 後續行為的影響需另行分析 `execute`。
- unclear；inner call out-of-gas 時 catch 分支以剩餘 1/64 gas 執行 `setPause` + `transferOwnership`；caller 是 trusted owner，此路徑是否會在實務上被觸發取決於 owner 的 gas 設定，需確認 off-chain 呼叫方式（test 中未限制 gas）。
- unclear；`feeRecipient` 可被 vault owner 經 `setFeeRecipient`（L116-L121）改變；在 fee == 0 的 success 路徑上 L101 轉 0，任意地址均成功，但若 token 換成非 solmate 實作，0 轉帳行為需另查。本系統 token 是 DamnValuableToken（solmate ERC20），目前不影響。
