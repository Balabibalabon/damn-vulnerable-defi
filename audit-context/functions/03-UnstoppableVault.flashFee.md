## `flashFee`（含其呼叫的 `maxFlashLoan`、`totalAssets`、`mulWadUp`）in src/unstoppable/UnstoppableVault.sol (L56-L66；callees L45-L51、L71-L73)

**Purpose:** 決定 flash loan 要收多少手續費（fee）。`flashLoan` 在 L91 呼叫它，結果同時用於 (a) 傳給 receiver 的 `onFlashLoan` 參數（L93），(b) 從 receiver 拉回 `amount + fee`（L100），(c) 轉給 `feeRecipient`（L101）。`UnstoppableMonitor.onFlashLoan` 在 `fee != 0` 時 revert（UnstoppableMonitor.sol L27），因此本函式回傳值直接決定 monitor 的 `checkFlashLoan` 走 try 成功路徑（L42）還是 catch 路徑（L43-L51：pause + 轉移 ownership）。

---

**Inputs & Assumptions:**
- `_token` (address)：要借的 token。Trust：untrusted（public view，任何人可呼叫；在 `flashLoan` 內部呼叫時已由 L83 檢查過）。
- `_amount` (uint256)：借款數量。Trust：untrusted。外部直接呼叫時無任何範圍限制；經由 `flashLoan` 呼叫時已保證 `!= 0`（L82），且 L88 的 `safeTransfer` 已成功（代表 `amount <= 轉出前的 vault 餘額`，前提是 asset 為標準 ERC20）。
- Implicit：
  - `asset`：ERC4626 的 `immutable` 變數（lib/solmate/src/tokens/ERC4626.sol L32、L39），部署時設定為 DVT（test L35）。
  - `end`：`immutable`，= 部署時 `block.timestamp + 30 days`（L21、L23）。
  - `block.timestamp`：時鐘，由區塊產生者決定。
  - `asset.balanceOf(address(this))`：經由 `maxFlashLoan` → `totalAssets` 讀取（L50、L72），是 vault 持有的 token 實際餘額，**不是**內部記帳。
  - reentrancy guard slot `0x929eee...`（solady ReentrancyGuard.sol L21）：`maxFlashLoan` 與 `totalAssets` 都帶 `nonReadReentrant`（L45、L71）。
- Preconditions：
  - `_token == address(asset)`：由 L57-L59 強制（否則 revert `UnsupportedCurrency`）。
  - `_amount * FEE_FACTOR` 不溢位：由 `mulDivUp` L61-L63 強制（溢位時 `revert(0,0)`，無錯誤訊息）。
  - reentrancy guard slot 不等於 `address(this)`：由 `nonReadReentrant`（ReentrancyGuard.sol L48-L51）強制，否則 revert `Reentrancy()`。

---

**Outputs & Effects:**
- 回傳 `fee`：
  - `0`，當 `block.timestamp < end` **且** `_amount < totalAssets()`（L61-L62）。
  - `ceil(_amount * 0.05e18 / 1e18)`，即 `_amount` 的 5% 無條件進位，其他所有情況（L63-L64）。
- 無 state 寫入（`view`，L56）。`maxFlashLoan`、`totalAssets` 也是 `view`（L45、L71）。
- 外部互動：一次 `STATICCALL` 到 `asset.balanceOf(address(this))`（L72），只在 L61 的第一個條件 `block.timestamp < end` 為真時才會發生（`&&` short-circuit）。
- 無 event。

---

**Block-by-Block:**

```solidity
// L57-L59
if (address(asset) != _token) {
    revert UnsupportedCurrency();
}
```
- **What:** token 不是 vault 的 asset 就 revert。
- **Why here:** 放在最前面，讓後續 `maxFlashLoan(_token)` 必定走 L50 的分支。
- **Assumes:** `asset` 不會改變——由 ERC4626.sol L32 的 `immutable` 保證。
- **Establishes:** 之後 `_token == address(asset)`。
- **Depended on by:** L61 呼叫 `maxFlashLoan(_token)` 時，`maxFlashLoan` 的 L46-L48（回傳 0）分支從 `flashFee` 進入時不可達。注意：在 `flashLoan` 路徑中，L83 已做過同一檢查，此處是重複檢查。

```solidity
// L61-L62
if (block.timestamp < end && _amount < maxFlashLoan(_token)) {
    return 0;
```
- **What:** 在寬限期內且借款量**嚴格小於**目前 vault 餘額時免手續費。
- **Why here:** 免費分支先判斷；`&&` short-circuit 使得 `block.timestamp >= end` 時不會呼叫 `maxFlashLoan`，也就不會觸發 `nonReadReentrant` 檢查與外部 `balanceOf` 呼叫。
- **Assumes:**
  1. `maxFlashLoan(_token)` 回傳的是「可借上限」。實際回傳的是**呼叫當下**的 `asset.balanceOf(vault)`（L50 → L72）。在 `flashLoan` 中，L91 的呼叫發生在 L88 `safeTransfer(receiver, amount)` **之後**，所以此時讀到的是 `balanceBefore - amount`，而非 `balanceBefore`。因此在 `flashLoan` 路徑上，免費條件實際上是 `amount < balanceBefore - amount`，也就是 `amount < balanceBefore / 2`（嚴格）。外部直接呼叫 `flashFee`（例如 test L72-L73）時，比較對象則是完整餘額。兩種語意不同；程式碼中沒有任何註解或檢查處理這個差異（nothing found）。
  2. `block.timestamp` 與 `end`（uint64）比較：`end` 隱式擴展為 uint256，無截斷問題。`end` 本身在 L23 計算 `uint64(block.timestamp) + GRACE_PERIOD`，在 0.8.25 有 checked arithmetic，會在溢位時 revert（只影響部署）。
- **Establishes:** 回傳 0 ⇒ `block.timestamp < end` 且 `_amount < 當下 vault 的 token 餘額`。
- **Depended on by:** `UnstoppableMonitor.onFlashLoan` L27 的 `fee != 0` 檢查；monitor 的 `checkFlashLoan(100e18)`（UnstoppableMonitor.sol L36-L53；test L51、L105）只有在這個分支成立時才能走成功路徑。

```solidity
// L63-L65
} else {
    return _amount.mulWadUp(FEE_FACTOR);
}
```
- **What:** 收 5% 手續費，無條件進位。
- **Why here:** 涵蓋三種情況：(a) `block.timestamp >= end`（不論金額）；(b) `_amount >= maxFlashLoan`；(c) 兩者皆是。
- **Assumes:** `_amount * 0.05e18` 不超過 `type(uint256).max`；由 `mulDivUp`（FixedPointMathLib.sol L61-L63）強制，溢位即 `revert(0,0)`。
- **Establishes:** 當 `_amount > 0` 時 fee ≥ 1（因為 L67 的進位：`x*y mod 1e18 > 0` 則 +1；若整除則 `x*5e16/1e18 = x/20 ≥ 1`... 當 `x*5e16` 是 1e18 的倍數時 x ≥ 20，結果 ≥ 1）。當 `_amount == 0` 時 fee = 0；但 `flashLoan` 在 L82 已排除 0。
- **Depended on by:** L100 `safeTransferFrom(receiver, vault, amount + fee)` 與 L101 `safeTransfer(feeRecipient, fee)`。L100 的 `amount + fee` 在 0.8.25 有 checked arithmetic。

---

**Callees 詳細走訪：**

`maxFlashLoan(address _token)`（L45-L51）
- 修飾子 `nonReadReentrant`（ReentrancyGuard.sol L45-L54）：若 guard slot 等於 `address()` 則 revert `Reentrancy()`；不寫入 slot。
- 路徑 1（L46-L48）：`address(asset) != _token` → 回傳 0。從 `flashFee` 進入時不可達（L57 已排除）。
- 路徑 2（L50）：回傳 `totalAssets()`。
- 路徑 3：`nonReadReentrant` revert。
- 路徑 4：`totalAssets()` 內部 revert（見下）。

`totalAssets()`（L71-L73）
- 修飾子 `nonReadReentrant`（再檢查一次同一 slot）。
- 唯一路徑：`return asset.balanceOf(address(this))`。`asset` 是 DVT（test L34-L35），DVT 繼承 solmate ERC20（src/DamnValuableToken.sol L5-L7），`balanceOf` 是 public mapping，無自訂邏輯。
- 這個值是**實際 token 餘額**；任何直接 `transfer` 到 vault 的 token（不經過 `deposit`/`mint`）都會讓此值增加，而不改變 `totalSupply`。`flashFee` 這邊只把它當成上限比較，不做任何一致性檢查（一致性檢查只在 `flashLoan` L85）。

Reentrancy guard slot 何時等於 `address()`：
- 只有 `nonReentrant`（ReentrancyGuard.sol L28-L42）會寫入：進入時寫 `address()`（L35），離開時寫 `codesize()`（L40）。初始值為 0。
- vault 中套用 `nonReentrant` 的只有 `beforeWithdraw`（L109）與 `afterDeposit`（L114），兩者皆為空函式體，所以 slot 在函式體執行期間等於 `address()`，但那段期間沒有任何外部呼叫。結論：在 `flashLoan` 呼叫 `flashFee`（L91）時，slot 不等於 `address()`，`nonReadReentrant` 不會 revert。`flashLoan` 本身沒有 `nonReentrant`（L78-L81）。
- 若 `nonReentrant` 的函式體 revert，整個交易回滾，slot 也回滾，不會殘留 `address()`。

`mulWadUp(x, y)`（FixedPointMathLib.sol L20-L22）→ `mulDivUp(x, y, 1e18)`（L53-L69）
- 路徑 1（L61-L63）：`denominator == 0` 或 `x*y` 溢位 → `revert(0,0)`。這裡 denominator 恆為 `WAD = 1e18`（L14），所以只剩溢位條件：`_amount > type(uint256).max / 5e16`。
- 路徑 2（L67）：`z = (x*y)/1e18 + (x*y mod 1e18 > 0 ? 1 : 0)`。

---

**Cross-Function Dependencies:**
- Callee `maxFlashLoan`（internal，同合約）：`flashFee` 依賴它回傳「目前可借上限」作為免費門檻；實際上是呼叫當下的 token 餘額（L50）。
- Callee `totalAssets`（internal，同合約）：依賴它回傳 vault 的 token 餘額（L72）。
- Callee `asset.balanceOf`（external-source-available，solmate ERC20 via DVT）：依賴它回傳誠實的餘額。DVT 無 hook、無自訂 `balanceOf`。
- Callee `mulWadUp`/`mulDivUp`（internal library，source available）：依賴它計算 5% 並進位；溢位時 revert。
- Callers：
  - `UnstoppableVault.flashLoan` L91：在 L88 轉出之後、L93 callback 之前呼叫。fee 在 callback 之前就固定，callback 期間對 vault 餘額的任何改變都不會影響這次的 fee。
  - 任何外部帳戶（public view）：例如 test L72-L73，預期 `flashFee(token, 1_000_000e18 - 1) == 0`、`flashFee(token, 1_000_000e18) == 50000e18`。
  - `UnstoppableMonitor.onFlashLoan`（間接）：只接收 `fee` 參數，假設 `fee == 0`（L27）。
- Shared state：
  - `asset.balanceOf(vault)`：被 `deposit`/`mint`/`withdraw`/`redeem`（ERC4626）、`flashLoan` L88/L100/L101、以及任何直接 token transfer 改變。
  - `end`、`FEE_FACTOR`、`GRACE_PERIOD`：immutable/constant，無其他寫入者。
- Invariant couplings：
  - Monitor 成功路徑（UnstoppableMonitor.sol L42）需要 `fee == 0`，也就需要 `block.timestamp < end` 且 `100e18 < balanceBefore - 100e18`。這兩個條件由 `flashFee` 的 L61 決定；monitor 本身不檢查時間或餘額。
  - 時間耦合：`block.timestamp >= end`（部署後 30 天）之後，所有 `amount > 0` 的 flash loan 的 fee 都 > 0，monitor 的 `onFlashLoan` 必定 revert（L27）→ `checkFlashLoan` 走 catch 路徑。程式碼中沒有任何機制延長 `end`（`end` 為 immutable，L23）。
  - 餘額耦合：增加 vault 餘額（例如直接 transfer）只會讓 L61 的第二個條件更容易成立；減少餘額讓它更難成立。`flashFee` 的結果不受 `totalSupply` 影響；`totalSupply` 與餘額的一致性只在 `flashLoan` L85 檢查，且那個檢查在 `flashFee` 之前。

---

**Open Questions:**
- `flashLoan` 在 L88 轉出後才呼叫 `flashFee`（L91），使得免費門檻在 loan 路徑上變成 `amount < balanceBefore - amount`，與外部 view 呼叫的語意（`amount < balance`）不同。這是否為設計意圖？程式碼與註解中都找不到說明（nothing found）。需要確認 ERC-3156 規格對 `flashFee` 呼叫時機的要求（OpenZeppelin IERC3156FlashLender 介面）。
- `flashFee` 在 L61 只有 `block.timestamp < end` 為真時才呼叫 `maxFlashLoan`；在 `end` 之後，`nonReadReentrant` 與 `balanceOf` 都不會被執行。下一階段需要確認這個差異對 reentrancy 推理是否有影響（目前分析顯示 guard slot 在 `flashLoan` 期間不會等於 `address()`）。
- `Pausable` 狀態不影響 `flashFee`/`maxFlashLoan`/`flashLoan`（三者都沒有 `whenNotPaused`，L45、L56、L78）。需要確認 `paused` 後 flash loan 是否仍被預期可用。
- 若 owner 透過 `execute`（L124-L127，delegatecall）改變 storage，guard slot 或其他狀態可能被改寫；`end`/`asset` 是 immutable 不受影響。未進一步分析 delegatecall 目標。
