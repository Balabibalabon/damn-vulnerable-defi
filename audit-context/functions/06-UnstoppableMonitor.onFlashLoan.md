## `onFlashLoan` in src/unstoppable/UnstoppableMonitor.sol (L23-L34)

**Purpose:** 這是 UnstoppableMonitor 作為 ERC-3156 borrower 的 callback。`UnstoppableVault.flashLoan` 先把 `amount` 個 DVT 轉給 receiver（Vault L88），然後呼叫 `receiver.onFlashLoan(...)`（Vault L93），再比對回傳值是否等於 `keccak256("IERC3156FlashBorrower.onFlashLoan")`（Vault L94）。接著以 `safeTransferFrom` 從 receiver 拉回 `amount + fee`（Vault L100）。沒有這個 function，Monitor 無法成為合法的 receiver：回傳值不符時 Vault 會 revert `CallbackFailed`（Vault L96），而沒有 approve 的話 Vault L100 的 `transferFrom` 會因 allowance 不足而失敗（solmate ERC20 L95-L97 的減法 underflow）。它的成功或失敗會往上傳到 `checkFlashLoan` 的 `try/catch`（Monitor L41-L52），決定是否 emit `FlashLoanStatus(true)`，或者 pause Vault 並把 ownership 轉走。

---

**Inputs & Assumptions:**
- `initiator` (address)：由 Vault 填入，值為呼叫 `flashLoan` 的 `msg.sender`（Vault L93）。Trust：對 Monitor 來說它只是 calldata；只有在 `msg.sender == vault` 成立時，它的值才由受信任的 Vault 程式碼決定。
- `token` (address)：Vault 傳入 `address(asset)`（Vault L93）。Trust：同上。
- `amount` (uint256)：Vault 傳入 flashLoan 的 `amount` 參數（Vault L93），也就是 Monitor 自己在 L41 傳給 `vault.flashLoan` 的 `amount`。Monitor 對 `amount` 不做任何檢查（L27 沒有涉及 `amount`）。
- `fee` (uint256)：Vault 在 L91 以 `flashFee(_token, amount)` 計算後傳入。
- 第五個參數 `bytes calldata`（L23）：沒有命名，function 內未使用。Vault 把 `flashLoan` 的 `data` 原樣轉傳（Vault L93）；Monitor 在 L41 傳的是 `bytes("")`。
- Implicit：
  - `vault`：`immutable`，在 constructor 設定（L13、L20），之後無法更改。
  - `msg.sender`：L27 要求等於 `address(vault)`。
  - 時間：`fee` 是否為 0 取決於 `block.timestamp < end`（Vault L61），`end = deploy 時間 + 30 days`（Vault L21、L23）。
- Preconditions：
  - Monitor 在 L31 執行時持有至少 `amount` 個 DVT，才能讓 Vault L100 成功。建立者：Vault L88 在呼叫 callback 之前已把 `amount` 轉給 receiver。Monitor 本身未檢查餘額（nothing found 於 Monitor 中）。
  - Vault 傳入的 `initiator` 真實反映 `flashLoan` 的呼叫者。建立者：Vault L93 傳入 `msg.sender`。這個保證只在 `msg.sender == vault` 時成立，而 L27 正是檢查此條件。
  - `vault` 地址指向真正的 UnstoppableVault。建立者：constructor 參數 `_vault`（L19-L20）由 deployer 提供（test L45）；Monitor 內沒有任何驗證（nothing found）。

---

**Outputs & Effects:**
- Returns：成功路徑一定回傳 `keccak256("IERC3156FlashBorrower.onFlashLoan")`（L33），與 Vault L94 比對的常數相同。
- State writes（不在 Monitor 本身，而是在 DVT token 裡）：`allowance[monitor][vault] = amount`（L31 → solmate ERC20 L69）。這是覆寫，不是累加。
- Events：DVT 的 `Approval(monitor, vault, amount)`（solmate ERC20 L71）。Monitor 本身在這個 function 中不 emit event。
- 外部互動：`vault.asset()`（L27，只在前兩個條件都通過時才執行，見下方 short-circuit 說明）；`ERC20(token).approve(...)`（L31）。
- Revert：任何一個檢查失敗就 revert `UnexpectedFlashLoan()`（L28）。這個 revert 會讓 Vault L93 的呼叫 revert，進而讓整個 `flashLoan` revert（Vault 未對此呼叫使用 try/catch，L92-L97）。
- Postcondition（在整個 `flashLoan` 交易成功時）：Vault L100 的 `transferFrom` 消耗 `amount + fee`；因 L27 要求 `fee == 0`，消耗量等於 `amount`，allowance 回到 0（solmate ERC20 L97），例外是 `amount == type(uint256).max` 時 allowance 不會被扣減（ERC20 L97 的條件）。

---

**Block-by-Block:**

```solidity
// L27-L29
if (initiator != address(this) || msg.sender != address(vault) || token != address(vault.asset()) || fee != 0) {
    revert UnexpectedFlashLoan();
}
```
- **What:** 四個條件以 `||` 串接，任一為真就 revert。
- **Why here:** 放在 approve（L31）之前，確保只有在符合條件時才會授權 Vault 拉 token。
- **Short-circuit 順序：** Solidity 的 `||` 是 short-circuit。順序是 `initiator` → `msg.sender` → `token`（含外部呼叫 `vault.asset()`）→ `fee`。因此 `vault.asset()` 只在 `initiator == address(this)` 且 `msg.sender == address(vault)` 時才會被呼叫；任意外部呼叫者直接呼叫 `onFlashLoan` 時，若 `initiator` 不是 Monitor 或 `msg.sender` 不是 Vault，就不會觸發任何外部呼叫。
- **逐一條件：**
  1. `initiator != address(this)`：Vault 在 L93 傳入 `msg.sender`（flashLoan 的呼叫者）。所以此條件通過代表「是 Monitor 自己呼叫了 `vault.flashLoan`」。在 Monitor 原始碼中，唯一呼叫 `vault.flashLoan` 的地方是 `checkFlashLoan` L41，而 `checkFlashLoan` 有 `onlyOwner`（L36）。因此在 Vault 誠實的前提下，成功的 callback 只能源自 owner 觸發的 `checkFlashLoan`。任何其他人以 Monitor 為 receiver 呼叫 `vault.flashLoan`（Vault L78 無存取控制）時，`initiator` 會是那個呼叫者，這裡會 revert，整個 flashLoan 也跟著 revert。
  2. `msg.sender != address(vault)`：限制只有 Vault 能成功呼叫。這是條件 1 有意義的前提：如果沒有這個條件，任何人都能直接呼叫 `onFlashLoan` 並自行填入 `initiator = monitor`。
  3. `token != address(vault.asset())`：`asset` 是 solmate ERC4626 的 `public immutable` 變數（ERC4626 L32、L39）。Vault 在 L93 傳的正是 `address(asset)`，所以在條件 2 成立時，條件 3 對誠實的 Vault 而言恆為假（必然通過）。它在結構上是冗餘的，但確保 L31 的 `ERC20(token)` 指向 Vault 的 asset（DVT），而不是 calldata 指定的任意地址。
  4. `fee != 0`：Monitor 只接受零手續費的 loan。`fee` 來自 Vault L91 的 `flashFee`：
     - `address(asset) != _token` 時 revert（Vault L57-L59）；在 flashLoan 路徑中 L83 已先檢查過相同條件，所以這裡不會觸發。
     - `block.timestamp < end && _amount < maxFlashLoan(_token)` 時回傳 0（Vault L61-L62）。
     - 否則回傳 `_amount.mulWadUp(0.05 ether)`（Vault L64、L20），即 5% 向上取整；`_amount > 0`（Vault L82）時結果 > 0。
     - `maxFlashLoan` 回傳 `totalAssets()` = `asset.balanceOf(vault)`（Vault L50、L72）。關鍵順序：`flashFee` 在 Vault L91 被呼叫，這是在 L88 `safeTransfer` 把 `amount` 轉出之後。所以此時 `totalAssets()` = `balanceBefore - amount`（receiver 不是 Vault 本身時）。零手續費的條件因此實際上是 `amount < balanceBefore - amount`，也就是 `2 * amount < balanceBefore`，而不是 `amount < balanceBefore`。
     - 所以這個 Monitor 檢查讓 callback 的成功取決於 (a) 現在是否還在 Vault deploy 後 30 天內，以及 (b) `amount` 是否小於轉出後 Vault 的餘額。超過 `end` 之後，任何 `amount` 都會讓 `fee > 0`，L27 就會 revert。
- **Assumes:**
  - Vault 傳入的 `initiator` 是真實的 flashLoan 呼叫者（Vault L93 建立，前提是 `msg.sender == vault`）。
  - `vault.asset()` 回傳 Vault 實際轉出的 token（Vault L32/L39 的 immutable 建立；Vault L88 使用 `_token`，而 L83 已確保 `_token == address(asset)`）。
- **Establishes:** 從 L30 起：`msg.sender == vault`、`initiator == address(this)`、`token == vault.asset()`、`fee == 0`。
- **Depended on by:** L31 的 approve 對象與 token；以及 Vault L100 要拉的總量 `amount + fee` 等於 `amount`，剛好等於 L31 approve 的值。

```solidity
// L31
ERC20(token).approve(address(vault), amount);
```
- **What:** 授權 Vault 從 Monitor 拉 `amount` 個 DVT。
- **Callee 實作：** DVT 繼承 solmate ERC20 且未覆寫 `approve`（DamnValuableToken.sol L5-L11）。solmate `approve`（ERC20 L68-L74）只有一條路徑：設定 `allowance[msg.sender][spender] = amount`、emit `Approval`、回傳 `true`。沒有 revert 路徑、沒有外部呼叫、沒有 hook。
- **回傳值：** L31 忽略 `approve` 的 bool 回傳值。對 solmate 實作而言回傳值恆為 `true`（ERC20 L73），所以忽略它沒有遺漏任何失敗路徑；但 Monitor 本身並未驗證這點（nothing found）。
- **覆寫語意：** allowance 被設為 `amount`，不是在原值上累加（ERC20 L69）。Monitor 沒有其他地方會修改這個 allowance（Monitor 原始碼中 `approve` 只出現在 L31）。
- **Why here:** 在檢查之後、回傳 magic value 之前。Vault 在 L94 驗證回傳值之後才在 L100 執行 `transferFrom`，所以 approve 必須在 callback 內完成。
- **Assumes:** approve 金額 `amount` 足以涵蓋 Vault 要拉的 `amount + fee`。建立者：L27 的 `fee != 0` 檢查保證 `fee == 0`。
- **Establishes:** `allowance[monitor][vault] == amount`。
- **Depended on by:** Vault L100 `safeTransferFrom(receiver, vault, amount + fee)`；solmate `transferFrom` 在 ERC20 L97 做 `allowed - amount`，不足時 underflow revert。

```solidity
// L33
return keccak256("IERC3156FlashBorrower.onFlashLoan");
```
- **What:** 回傳 ERC-3156 規定的 magic value。
- **Establishes:** Vault L92-L97 的比對通過。
- **Depended on by:** Vault L94。這個常數與 Vault L94 的字串字面完全相同。

---

**Cross-Function Dependencies:**
- Callee `vault.asset()`（external-source-available）：solmate ERC4626 的 `ERC20 public immutable asset`（ERC4626 L32），在 constructor 中設定（ERC4626 L39），之後無法修改。這是 public 變數的 getter，只有一條路徑：回傳該值，不會 revert。Monitor 依賴它提供「Vault 實際借出的 token 地址」，以驗證 calldata 中的 `token`。這個呼叫只在 L27 的前兩個條件通過後才會執行。呼叫的對象是 `vault`，而因為 `msg.sender == vault` 已成立，此時 Vault 正在執行 `flashLoan`（Vault L93 之內）；`asset()` 是 public 變數 getter，沒有 `nonReadReentrant` modifier（ERC4626 L32 沒有 modifier），所以 re-entry 回到 Vault 讀取它不受 Vault 的 reentrancy guard 影響。
- Callee `ERC20.approve`（external-source-available；DVT = solmate ERC20，DamnValuableToken.sol L7）：Monitor 依賴它把 allowance 設為 `amount`（ERC20 L69）。唯一路徑，無 revert，無外部呼叫，回傳 `true`。
- Caller `UnstoppableVault.flashLoan`（Vault L78-L104）：
  - 呼叫順序：L82 `amount == 0` 檢查 → L83 token 檢查 → L84-L85 `convertToShares(totalSupply) == totalAssets()` 檢查 → L88 轉出 `amount` → L91 計算 `fee` → L93 呼叫 `onFlashLoan` → L94 比對 magic value → L100 拉回 `amount + fee` → L101 把 `fee` 轉給 `feeRecipient`。
  - Vault 依賴 `onFlashLoan`：(a) 回傳 magic value，(b) 授權至少 `amount + fee`。
  - `flashLoan` 沒有 `nonReentrant` modifier（Vault L78-L80），只有 `maxFlashLoan`/`totalAssets` 有 `nonReadReentrant`（Vault L45、L71）。
  - Vault 傳給 callback 的 `initiator` 是 `msg.sender`，即 flashLoan 的呼叫者，而不是 receiver。
- Caller（間接）`UnstoppableMonitor.checkFlashLoan`（L36-L53）：`onlyOwner`（L36），`amount > 0`（L37），以 `this` 為 receiver、`vault.asset()` 為 token、`bytes("")` 為 data 呼叫 `vault.flashLoan`（L41）。任何從 `onFlashLoan`（含 L28 的 revert）或從 Vault 內部（例如 Vault L85 的 `InvalidBalance`）冒出的 revert 都會被 L43 的 `catch` 接住，然後 emit `FlashLoanStatus(false)`（L45）、`vault.setPause(true)`（L48）、`vault.transferOwnership(owner)`（L51）。因此 `onFlashLoan` 的四個檢查之一失敗，與 Vault 內部檢查失敗，在 `checkFlashLoan` 看來是同一個結果。
- Shared state：DVT `allowance[monitor][vault]`：只由 L31 寫入（Monitor 端），由 Vault L100 的 `transferFrom` 消耗（ERC20 L97）。在同一筆交易內寫入並消耗；若 L100 失敗，整個交易 revert，L31 的寫入也一併回滾。
- Invariant couplings：
  - `fee == 0` 檢查（L27）與 Vault 的 `flashFee`（Vault L56-L66）耦合：它把 Monitor 的成功綁定到時間（`end`，Vault L23）與「`amount` 小於轉出後的 Vault 餘額」（Vault L61 在 L88 之後被呼叫）。
  - 測試設定中 Vault 有 1,000,000 DVT（test L38-L39 存入 `TOKENS_IN_VAULT`），`checkFlashLoan(100e18)`（test L51、L105），所以在 30 天內 `fee == 0` 條件成立。
  - Monitor 的 callback 不檢查 Vault 的 ERC4626 帳本狀態；Vault L85 的 `convertToShares(totalSupply) != balanceBefore` 檢查發生在 callback 之前，且失敗時也會走到 `checkFlashLoan` 的 catch 路徑。

---

**Open Questions:**
- `vault.asset()` 呼叫在編譯後是 STATICCALL 還是 CALL：unclear；Monitor 透過 `UnstoppableVault` 型別呼叫 public 變數 getter（view），需檢查編譯後 bytecode 確認。不影響上述路徑分析。
- Vault 的 `execute`（Vault L124-L127）以 `delegatecall` 在 Vault context 執行任意程式碼，`msg.sender` 會是 Vault，因此可以以任意 `initiator` 呼叫 Monitor 的 `onFlashLoan`。目前 Vault owner 是 Monitor（test L46、L76），而 Monitor 沒有任何呼叫 `vault.execute` 的程式碼；在 `checkFlashLoan` catch 路徑之後 owner 變成 deployer（L51）。需由後續階段確認在哪些 owner 狀態下這條路徑可達。
- `amount == type(uint256).max` 時 solmate `transferFrom` 不扣 allowance（ERC20 L97），allowance 會留存為 max。unclear 是否可達：Vault L88 必須先成功轉出這麼多 DVT，需確認 Vault 能否持有該數量（DVT 總供給為 `type(uint256).max`，DamnValuableToken.sol L9）。`checkFlashLoan` 的 `amount` 由 owner 決定（L36）。
- L27 與 Vault L61 的組合意味著 `2 * amount >= balanceBefore` 時 `fee > 0` 而 callback revert。這是否為設計意圖：unclear；需參考 challenge 說明或其他文件。
