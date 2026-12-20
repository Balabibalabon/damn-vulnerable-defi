## `flashLoan` in src/unstoppable/UnstoppableVault.sol (L78-L104)

**Purpose:** UnstoppableVault 唯一的 vault 專屬 state-changing entrypoint（ERC-3156 flash lender）。把 vault 持有的 DVT 借給呼叫者指定的 `receiver`，呼叫 `receiver.onFlashLoan` callback，再把 `amount + fee` 拉回來，最後把 `fee` 轉給 `feeRecipient`。`UnstoppableMonitor.checkFlashLoan`（UnstoppableMonitor.sol L36-L53）用它當作 liveness 探針：只要這個函式 revert，monitor 就會在 catch 分支 pause vault 並把 ownership 轉回 deployer（UnstoppableMonitor.sol L43-L52）。

---

**Inputs & Assumptions:**
- `receiver` (IERC3156FlashBorrower)：接收借款並被 callback 的合約。Trust: untrusted（由呼叫者任意指定，不需等於 `msg.sender`）。
- `_token` (address)：要借的 token。Trust: untrusted；L83 檢查必須等於 `asset`。
- `amount` (uint256)：借款數量。Trust: untrusted；L82 只排除 0，上限沒有明確檢查，實際上限來自 L88 的 transfer（vault 餘額不足時 solmate ERC20.transfer L77 underflow revert）。
- `data` (bytes calldata)：原封不動轉給 receiver（L93）。Trust: untrusted，vault 不解讀。
- Implicit：
  - `msg.sender`：沒有任何身分檢查；作為 `initiator` 參數傳給 receiver（L93）。
  - `asset`：immutable，constructor 設定（ERC4626.sol L32, L39）。
  - `totalSupply`：vault shares 總量（solmate ERC20 storage）。
  - `asset.balanceOf(address(this))`：透過 `totalAssets()`（L71-L73）讀取，是 live balance，不是內部記帳。
  - `feeRecipient`：storage（L25），constructor L38 / `setFeeRecipient` L116-L121 寫入。
  - `block.timestamp` 與 immutable `end`（L23）：透過 `flashFee` 影響 fee。
- Modifiers：flashLoan 本身沒有任何 modifier（L78-L81）——沒有 `nonReentrant`、沒有 `whenNotPaused`。

**Preconditions（進入時須成立的條件，以及誰建立它）:**
- `totalSupply == asset.balanceOf(vault)`（嚴格相等，見下方 L85 推導）。由 L85 在執行期檢查；但「這個等式在進入 flashLoan 之前一直維持」這件事，沒有任何程式碼強制——nothing found。ERC4626 deposit/mint/withdraw/redeem 在等式成立時會保持等式（見 Cross-Function），但直接對 vault 做 DVT `transfer`（solmate ERC20.sol L76-L88，任何人可呼叫）會只改變 balance 而不改變 totalSupply。
- vault 沒有在 reentrancy guard 內：`totalAssets()` 與 `maxFlashLoan()` 帶 `nonReadReentrant`（L71, L45），guard slot 等於 `address()` 時會 revert（solady ReentrancyGuard.sol L45-L54）。guard 只在 `beforeWithdraw`/`afterDeposit` 的空 body 期間被設定（L109, L114；solady L28-L42），因此一般進入 flashLoan 時 guard 不會是 set 狀態。

---

**Outputs & Effects:**
- Returns：所有成功路徑都回傳 `true`（L103）；所有失敗都是 revert，沒有回傳 `false` 的路徑。
- State writes（全部在 DVT token 合約內，vault 自身 storage 沒有任何寫入）：
  - L88：`balanceOf[vault] -= amount; balanceOf[receiver] += amount`。
  - L100：`allowance[receiver][vault] -= amount+fee`（除非是 max），`balanceOf[receiver] -= amount+fee; balanceOf[vault] += amount+fee`。
  - L101：`balanceOf[vault] -= fee; balanceOf[feeRecipient] += fee`。
- Events：vault 本身不 emit；DVT 的 `Transfer` event 由 token 發出。
- External interactions：DVT `transfer`（L88, L101）、DVT `transferFrom`（L100）、`receiver.onFlashLoan`（L93，任意外部程式碼）。
- Postcondition（成功時）：若 `feeRecipient != address(this)`，DVT `balanceOf[vault]` 相對於 callback 期間 vault 自身以外的變化而言，淨變化為 0（-amount +amount+fee -fee）。flashLoan 不在結尾重新讀 `totalAssets()` 或重新檢查 L85 的等式——沒有 post-check。

---

**Block-by-Block:**

```solidity
// L82
if (amount == 0) revert InvalidAmount(0); // fail early
```
- **What:** 拒絕 0 數量。
- **Why here:** 在任何外部呼叫前終止。
- **Assumes:** 無。
- **Establishes:** `amount >= 1`。
- **Depended on by:** 下方沒有任何邏輯依賴 `amount > 0` 的正確性；L85 在 `totalAssets()==0 && totalSupply==0` 時會通過（見 L85），此時 L88 transfer `amount>=1` 會因 vault 餘額為 0 而 revert。

```solidity
// L83
if (address(asset) != _token) revert UnsupportedCurrency(); // enforce ERC3156 requirement
```
- **What:** `_token` 必須是 vault 的 `asset`。
- **Why here:** 確保後面 `ERC20(_token)`（L88, L100, L101）與 `asset`（L93）、`totalAssets()`（讀 `asset`）指向同一個合約。
- **Establishes:** `_token == address(asset)`，因此 L88/L100/L101 實際上呼叫的是 `asset`（DVT）。
- **Depended on by:** L84-L85 的會計檢查、L91 `flashFee`（它自己在 L57 再檢查一次）。

```solidity
// L84-L85
uint256 balanceBefore = totalAssets();
if (convertToShares(totalSupply) != balanceBefore) revert InvalidBalance(); // enforce ERC4626 requirement
```
- **What:** 讀取 vault 目前的 DVT 餘額 `a`，並要求 `convertToShares(totalSupply) == a`。
- **展開 callee：**
  - `totalAssets()`（L71-L73）＝ `asset.balanceOf(address(this))`，帶 `nonReadReentrant`。
  - `convertToShares(x)`（ERC4626.sol L124-L128）＝ `totalSupply == 0 ? x : x.mulDivDown(totalSupply, totalAssets())`。
  - 這裡傳入的 `x` 是 `totalSupply`（單位是 shares），但 `convertToShares` 的參數語意是 assets（ERC4626.sol L124 參數名 `assets`）。所以此行計算的是 `floor(s * s / a)`，其中 `s = totalSupply`、`a = totalAssets()`（`convertToShares` 內部第二次呼叫 `totalAssets()`，與 L84 同一個 transaction 內同一時點，值相同）。
- **路徑分析（walk every path）:**
  1. `s == 0`：回傳 `x = s = 0`（ERC4626.sol L127 三元第一支）。檢查變成 `0 != a`，只有 `a == 0` 能通過；之後 L88 轉出 `amount >= 1` 時 DVT `transfer` underflow revert（ERC20.sol L77）。`s == 0 && a > 0`（例如尚無存款但有人直接轉入 DVT）時在此 revert `InvalidBalance`。
  2. `s > 0 && a == 0`：`mulDivDown(s, s, 0)` 的 denominator 為 0，FixedPointMathLib.sol L44-L46 `revert(0,0)`（無 reason 的 revert，不是 `InvalidBalance`）。
  3. `s > 0 && s*s` overflow（`s > type(uint256).max / s`，約 `s > 2^128`）：FixedPointMathLib.sol L44-L46 `revert(0,0)`。DVT 的 total supply 是 `type(uint256).max`（DamnValuableToken.sol L9），所以有足夠 DVT 的地址能讓 `s` 超過 2^128。
  4. `s > 0 && a > 0` 且無 overflow：檢查 `floor(s^2 / a) == a`。
     - 若 `s < a`：`s^2 < a^2`，所以 `floor(s^2/a) < a`，失敗。
     - 若 `s == a`：`floor(a^2/a) = a`，通過。
     - 若 `s >= a+1`：`s^2 >= a^2 + 2a + 1`，`floor(s^2/a) >= a + 2`（a ≥ 1），失敗。
     - **結論：在 `a > 0` 時，L85 通過 ⇔ `totalSupply == totalAssets()` 嚴格相等（以 wei 為單位）。** 任何 1 wei 的偏差都會 revert。
- **Why here:** 在把 token 轉出（L88）之前檢查，因為轉出後 `totalAssets()` 會減少 `amount`。
- **Assumes:** vault 的 share/asset 匯率永遠是 1:1，且 `asset.balanceOf(vault)` 只會透過 ERC4626 的 deposit/mint/withdraw/redeem 以及 flashLoan 自身改變。這個假設沒有任何程式碼強制——nothing found。具體可改變 `a` 而不改變 `s` 的途徑（皆為結構事實）：
  - DVT `transfer`/`transferFrom` 直接把 token 送到 vault 地址（solmate ERC20.sol L76-L110 對收款地址沒有限制；DVT 沒有覆寫，DamnValuableToken.sol L7-L11）。
  - `feeRecipient == address(this)`：constructor L38 沒有排除此情況；`setFeeRecipient` L117 有排除。若成立，L101 會把 fee 轉給自己，使 `a` 淨增加 `fee`。
  - owner 透過 `execute`（L124-L127）delegatecall 任意程式碼（需 paused）。
  - flashLoan callback 期間（L88 之後、L100 之前）呼叫 deposit/mint/withdraw/redeem，此時 `totalAssets()` 少了 `amount`，換算出的 shares/assets 不是 1:1（見「callback 視窗」）。
- **Establishes:** 進入 L88 時 `totalSupply == balanceBefore`（或兩者皆 0）。
- **Depended on by:** 沒有後續程式碼使用 `balanceBefore`（L84 宣告後只在 L85 使用一次）。這個檢查的真正依賴者是外部：`UnstoppableMonitor.checkFlashLoan` 把任何 revert 都當作故障（UnstoppableMonitor.sol L41-L52）。
- **附帶效果:** 由於 callback 期間 `a` 減少 `amount` 而 `s` 不變，巢狀呼叫 flashLoan（從 callback 內再次呼叫）時 L85 必定失敗（`s > a'` ⇒ 路徑 4 第三支）。這是 L85 在結構上阻擋巢狀 flashLoan 的唯一機制；flashLoan 本身沒有 `nonReentrant`（L78-L81）。

```solidity
// L88
ERC20(_token).safeTransfer(address(receiver), amount);
```
- **What:** 把 `amount` DVT 從 vault 轉給 receiver。
- **Callee 路徑（SafeTransferLib.sol L65-L95）:** 低階 `call` `transfer(to, amount)`；成功條件＝call 未 revert 且（回傳恰為 32+ bytes 且第一個 word == 1，或回傳資料長度為 0）。否則 `require(success, "TRANSFER_FAILED")`（L94）。SafeTransferLib 不檢查 token 是否有 code（SafeTransferLib.sol L9）；此處 `_token == asset` 是 constructor 時給定的 DVT 合約，所以有 code。
- **DVT transfer 路徑（ERC20.sol L76-L88）:** `balanceOf[vault] -= amount` 在 0.8 checked arithmetic 下 underflow 會 revert，因此 `amount <= balanceBefore` 由這裡強制，不是由 vault 強制。DVT 沒有 hook，transfer 不會回呼 receiver。
- **Why here:** ERC-3156 規定先轉出再 callback。在 L91 `flashFee` 之前——這個順序會影響 fee（見下一個 block）。
- **Establishes:** `asset.balanceOf(vault) == balanceBefore - amount`，持續到 L100。

```solidity
// L91
uint256 fee = flashFee(_token, amount);
```
- **What:** 計算 fee。
- **Callee 路徑（L56-L66）:**
  - L57-L59：`_token != asset` revert——已由 L83 排除。
  - L61：`block.timestamp < end && _amount < maxFlashLoan(_token)` 時 fee = 0。
    - `maxFlashLoan`（L45-L51）帶 `nonReadReentrant`，回傳 `totalAssets()`。
    - **因為 L91 在 L88 之後執行，此時 `totalAssets() == balanceBefore - amount`。** 因此在 flashLoan 內部，fee 為 0 的條件是 `amount < balanceBefore - amount`，即 `2*amount < balanceBefore`。這與從外部直接呼叫 `flashFee`（transfer 前，條件為 `amount < balanceBefore`，test L72-L73 驗證的是這個版本）不同。
  - L64：否則 fee = `amount.mulWadUp(0.05e18)` ＝ `ceil(amount * 0.05e18 / 1e18)`（FixedPointMathLib.sol L20-L22, L53-L69），即 5% 向上取整。overflow 需要 `amount > max/0.05e18`，而 `amount <= balanceBefore` 由 L88 限制。
  - `end`（L23）是 deploy 時間 + 30 天；之後所有 flash loan 都收 5%。
- **Why here:** 放在 transfer 之後、callback 之前，使 fee 能傳給 receiver（L93）。
- **Assumes:** `flashFee` 回傳的 fee 與 receiver 在 L100 前能提供的 allowance/餘額一致——由 receiver 負責，vault 不保證。
- **Depended on by:** L93（告知 receiver）、L100（拉回 `amount + fee`）、L101（付給 feeRecipient）。

```solidity
// L92-L97
if (
    receiver.onFlashLoan(msg.sender, address(asset), amount, fee, data)
        != keccak256("IERC3156FlashBorrower.onFlashLoan")
) {
    revert CallbackFailed();
}
```
- **What:** 呼叫 receiver 的 callback，要求回傳 ERC-3156 magic value。
- **Callee:** external-black-box（receiver 由呼叫者任意指定）。Vault 傳送的內容：`initiator = msg.sender`、`token = asset`、`amount`、`fee`、`data`。
- **Adversarial outcomes（未被排除者）:**
  - receiver revert → 整個 flashLoan revert。
  - receiver 沒有 code：Solidity 0.8.25 的 high-level call 預期有回傳值；回傳資料為空時 ABI decode 失敗而 revert。（unclear 細節見 Open Questions。）
  - receiver 回傳錯誤值 → `CallbackFailed` revert（L96）。
  - receiver 在 callback 中重入 vault：flashLoan 沒有 `nonReentrant`（L78-L81），reentrancy guard slot 此時沒有被設定（flashLoan 未設定它），所以：
    - 重入 `flashLoan`：L85 失敗（見上）。
    - 重入 `deposit`/`mint`（ERC4626.sol L46-L71）：`afterDeposit` 的 `nonReentrant` 只包住空 body（L114；solady L28-L42），不會因 flashLoan 正在執行而 revert；`whenNotPaused` 只在 paused 時 revert。換算基準 `totalAssets()` 為 `balanceBefore - amount`。
    - 重入 `withdraw`/`redeem`（ERC4626.sol L73-L116）：`beforeWithdraw` 同理（L109），換算基準同樣是被壓低的 `totalAssets()`。
    - 重入 view `totalAssets`/`maxFlashLoan`/`convertTo*`/`preview*`：`nonReadReentrant` 不觸發（guard 未設），回傳被壓低的值。
  - receiver 在 callback 中把 DVT 直接轉給 vault：改變 `a` 不改變 `s`；flashLoan 不重新檢查。
- **Why here:** 在拉回 token 之前，讓 receiver 有機會使用資金並 approve vault。
- **Assumes:** receiver 回傳 magic value 代表它已準備好 `amount + fee` 並 approve vault——vault 不驗證這點，只靠 L100 的 transferFrom 成功與否。
- **Establishes:** 只確立「receiver 回傳了 magic value」。
- **注意:** `initiator` 是 `msg.sender`，與 `receiver` 無關；vault 不要求兩者相同。任何人都能以任意 receiver 發起 flash loan。receiver 是否檢查 initiator 由 receiver 自己決定（Monitor 有檢查，UnstoppableMonitor.sol L27）。

```solidity
// L100
ERC20(_token).safeTransferFrom(address(receiver), address(this), amount + fee);
```
- **What:** 從 receiver 拉回 `amount + fee`。
- **Callee 路徑（SafeTransferLib.sol L31-L63；ERC20.sol L90-L110）:** 需要 `allowance[receiver][vault] >= amount + fee`（否則 L97 underflow revert，除非 allowance 為 max）且 `balanceOf[receiver] >= amount + fee`（否則 L99 revert）。`amount + fee` 在 0.8 checked arithmetic 下 overflow revert（但受限於 amount ≤ balance）。
- **Why here:** callback 之後。
- **Assumes:** 從 receiver 而不是從 initiator 拉款；receiver 必須事先 approve vault（Monitor 在 UnstoppableMonitor.sol L31 approve 的是 `amount`，其 fee 檢查 L27 要求 `fee == 0`）。
- **Establishes:** vault 收到 `amount + fee`。沒有檢查 `totalAssets()` 回到 `>= balanceBefore` 或等式 `s == a` 重新成立——nothing found。

```solidity
// L101
ERC20(_token).safeTransfer(feeRecipient, fee);
```
- **What:** 把 fee 轉給 `feeRecipient`。
- **Callee 路徑:** 同 L88。`fee == 0` 時 solmate transfer 0 成功。`feeRecipient == address(0)` 時 solmate ERC20 不 revert（ERC20.sol L76-L88 沒有零地址檢查）。`feeRecipient == address(this)` 時 vault 轉給自己，`a` 淨增 `fee`（constructor L38 允許；`setFeeRecipient` L117 阻止）。
- **Establishes:** 若 `feeRecipient != vault`，vault 餘額相對於 callback 前回到原值（不計 callback 中的其他變動）。

```solidity
// L103
return true;
```
- 唯一回傳路徑。

---

**Cross-Function Dependencies:**
- Callee `totalAssets` (internal, L71-L73)：caller 依賴它回傳 vault 的真實 DVT 餘額；它讀 live `balanceOf`，因此任何外部對 vault 的 DVT 轉帳都會反映出來。`nonReadReentrant` 只在 guard 被設時 revert（solady L45-L54）。
- Callee `convertToShares` (external-source-available, solmate ERC4626.sol L124-L128)：caller 依賴它（配合傳入 `totalSupply`）判斷 `s == a`。實際語意：`s==0` 時回傳 0；`s>0,a==0` 或 `s^2` overflow 時無 reason revert；其他情況 `floor(s^2/a)`。
- Callee `FixedPointMathLib.mulDivDown` / `mulWadUp` / `mulDivUp` (external-source-available, L20-L22, L36-L69)：denominator 0 或乘法 overflow 時 `revert(0,0)`。
- Callee `flashFee` (internal, L56-L66) → `maxFlashLoan` (L45-L51) → `totalAssets`：在 flashLoan 內被呼叫時讀到的是轉出後的餘額。
- Callee `SafeTransferLib.safeTransfer`/`safeTransferFrom` (external-source-available)：依賴它在 token revert 或回傳 false 時 revert；不檢查 code 存在（L9）。
- Callee DVT `transfer`/`transferFrom` (external-source-available, solmate ERC20.sol L76-L110)：依賴其 checked arithmetic 強制餘額/allowance 上限；DVT 沒有 hook（DamnValuableToken.sol L7-L11）。
- Callee `receiver.onFlashLoan` (external-black-box)：任意程式碼，可重入。
- Callers：
  - 任何 EOA/合約（無存取控制）。
  - `UnstoppableMonitor.checkFlashLoan`（UnstoppableMonitor.sol L36-L53），以 `receiver = monitor`、`amount = 100e18`（test L51, L105）呼叫；用 `try/catch` 捕捉所有 revert（包含 L85 的 `InvalidBalance` 與 FixedPointMathLib 的無 reason revert），catch 分支呼叫 `setPause(true)` 與 `transferOwnership(owner)`。Monitor 假設 flashLoan revert ⇔ vault 故障。
- Shared state：
  - `totalSupply`：被 ERC4626 deposit/mint/withdraw/redeem 透過 `_mint`/`_burn` 改變。
  - `asset.balanceOf(vault)`：被 ERC4626 四個函式、flashLoan 自身、以及任何人的 DVT `transfer`/`transferFrom` 改變。
  - `feeRecipient`：constructor L38、`setFeeRecipient` L116-L121。
  - `paused`：`setPause` L130-L133；flashLoan 不讀它（沒有 `whenNotPaused`），所以 paused 狀態下 flashLoan 仍可執行。
  - Reentrancy guard slot：只被 `beforeWithdraw`/`afterDeposit` 的空 body 短暫寫入（L109, L114）。
- Invariant couplings：
  - L85 把 vault 的可用性綁定在 `totalSupply == asset.balanceOf(vault)`。ERC4626 四個函式在等式成立時保持等式：`deposit(x)` → shares = `x*s/a = x`（ERC4626.sol L48, L127）；`mint(sh)` → assets = `ceil(sh*a/s) = sh`（L61, L143）；`withdraw(x)` → shares = `ceil(x*s/a) = x`（L78, L149）；`redeem(sh)` → assets = `floor(sh*a/s) = sh`（L107, L133）。第一筆存款（`s == 0`）時 shares = assets（L127），只有在當時 `a == 0` 才會建立等式。
  - 系統中沒有任何程式碼阻止 `a` 在 ERC4626 路徑之外被改變（見 L85 Assumes 列表）。
  - Monitor 的 pause+ownership 轉移邏輯（UnstoppableMonitor.sol L43-L52）是 L85 之外唯一回應等式被破壞的機制。

---

**Open Questions:**
- unclear; need to inspect Solidity 0.8.25 的 codegen：對無 code 的 `receiver` 做 high-level call（L93）時，是 extcodesize 檢查 revert 還是 ABI decode revert——兩者結果都是 revert，但需確認沒有其他行為。
- unclear; need to inspect OZ `Pausable.sol` 與 `IERC3156.sol` 的實際版本內容（lib/openzeppelin-contracts），確認 `whenNotPaused` 的實作以及 IERC3156FlashLender 介面沒有加入其他預設行為。本分析只依賴 flashLoan 沒有使用 `whenNotPaused`（L78-L81）。
- L85 的註解寫「enforce ERC4626 requirement」，但 ERC-4626 並沒有要求 `totalSupply == totalAssets`；設計意圖（為何把 shares 數量當成 assets 傳入 `convertToShares`）無法從程式碼確定。
- flashFee 在 flashLoan 內部與外部呼叫時條件不同（L91 位於 L88 之後）：設計意圖不明；test L72-L73 只驗證外部呼叫版本。
- 是否有其他合約（repo 其他 challenge 或 script）也呼叫此 vault 的 flashLoan：未搜尋 src/ 以外的呼叫者。
