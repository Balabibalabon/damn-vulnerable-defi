## `totalAssets` in src/unstoppable/UnstoppableVault.sol (L71-L73)

```solidity
// L71-L73
function totalAssets() public view override nonReadReentrant returns (uint256) {
    return asset.balanceOf(address(this));
}
```

**Purpose:**
覆寫 solmate `ERC4626.totalAssets()`（lib/solmate/src/tokens/ERC4626.sol L122，abstract、無實作）。它是 vault 唯一的「資產總量」來源：所有 share/asset 換算（`convertToShares` L127、`convertToAssets` L133、`previewMint` L143、`previewWithdraw` L149）、閃電貸上限（`maxFlashLoan` L50）以及 `flashLoan` 的餘額檢查（L84-L85）都讀它。少了它，vault 無法編譯（abstract），而它回傳的定義直接決定上述所有換算的結果。

---

**Inputs & Assumptions:**

- 無參數。
- Implicit state read：
  - `asset`：`ERC20 public immutable`，宣告於 ERC4626.sol L32，在 ERC4626 constructor L39 由 vault constructor 參數 `_token`（UnstoppableVault.sol L34-L35）寫入。vault 原始碼本身不檢查 `_token` 是哪一個合約（L34-L40 無任何檢查）。在 test setup 中，它是 `DamnValuableToken`（test/unstoppable/Unstoppable.t.sol L34-L35）。Trust：部署時決定，部署者 trusted。
  - `asset.balanceOf(address(this))`：外部合約的 storage。Trust：其值可由任何持有 DVT 的人增加（見下方 Cross-Function Dependencies）。
  - Reentrancy guard slot `_REENTRANCY_GUARD_SLOT = 0x929eee149b4bd21268`（lib/solady/src/utils/ReentrancyGuard.sol L21），由 modifier 讀取。
- Caller identity：不檢查（public view，L71）。
- Preconditions：
  - P1：guard slot 不等於 `address(this)`，否則 revert（ReentrancyGuard.sol L48-L51）。由誰確立：見 Block-by-Block 第 1 段。
  - P2：`asset` 是一個實作 `balanceOf(address) returns (uint256)` 且回傳 32 bytes 的合約。由誰確立：vault 原始碼中 nothing found；部署時由 test L34-L35 傳入 DVT 確立。
  - P3（呼叫者層級的語意前提）：`asset.balanceOf(vault)` 等於「屬於 share 持有者的資產」。由誰確立：nothing found。函式只讀原始餘額，不存在任何內部記帳變數（UnstoppableVault.sol 全檔無 asset 記帳 state；唯一 storage 變數為 `feeRecipient` L25）。

---

**Outputs & Effects:**

- 回傳 `asset.balanceOf(address(this))` 的原值（L72），不做任何調整、不扣除、不加總其他來源。
- 無 state 寫入（`view`，L71）。
- 無 event。
- 一次外部呼叫：`asset.balanceOf(address(this))`。因為 `balanceOf` 在 `ERC20` 型別中是 public mapping 自動產生的 getter（lib/solmate/src/tokens/ERC20.sol L33），其型別為 view，所以 Solidity 以 STATICCALL 發出此呼叫；被呼叫者在這次呼叫內無法改變任何 state。
- Postcondition：回傳值 == 呼叫當下 vault 在 `asset` 上的餘額。與 `totalSupply`（vault share，ERC20.sol L31）沒有任何結構上的連結。

---

**Block-by-Block:**

```solidity
// lib/solady/src/utils/ReentrancyGuard.sol L45-L54（modifier nonReadReentrant）
modifier nonReadReentrant() virtual {
    assembly {
        if eq(sload(_REENTRANCY_GUARD_SLOT), address()) {
            mstore(0x00, 0xab143c06) // `Reentrancy()`.
            revert(0x1c, 0x04)
        }
    }
    _;
}
```
- **What:** 讀 guard slot；若等於本合約地址就以 `Reentrancy()` revert，否則執行函式本體。它只讀、不寫 slot（L45-L54 沒有 sstore）。
- **Why here:** 放在本體之前，讓「處於 nonReentrant 區段中」的狀態下無法讀到 totalAssets。
- **Assumes:** guard slot 只有在某個 `nonReentrant` 函式執行中才等於 `address()`。`nonReentrant`（L28-L42）在進入時寫 `address()`（L35），結束時寫 `codesize()`（L40）。slot 初始值為 0（未曾寫入的 storage），不等於 `address()`。
- **Establishes:** 只有一個事實：呼叫當下不在 `nonReentrant` 區段內。
- **這個 guard 在本 vault 中實際覆蓋的範圍：**
  - vault 中使用 `nonReentrant` 的只有 `beforeWithdraw`（UnstoppableVault.sol L109）與 `afterDeposit`（L114），兩者本體皆為空 `{}`。因此 slot == `address()` 的時間窗口只存在於這兩個空本體之間，窗口內沒有任何外部呼叫，也沒有對 `totalAssets` 的呼叫。
  - 在 ERC4626 中，`totalAssets` 的讀取都發生在 hook 之前或之後、不在 hook 內：`deposit` 在 L48 讀（previewDeposit→convertToShares），hook 在 L57；`mint` 在 L61 讀，hook 在 L70；`withdraw` 在 L78 讀，hook 在 L86；`redeem` 在 L107 讀，hook 在 L109。
  - `flashLoan`（UnstoppableVault.sol L78-L81）沒有 `nonReentrant`。因此在 `receiver.onFlashLoan` 回呼期間（L93），guard slot 不是 `address()`，`totalAssets` / `maxFlashLoan` 可被正常讀取，且回傳的是 L88 轉出 `amount` 之後的餘額。
  - 結論（結構事實）：在 vault 現有程式碼下，`nonReadReentrant` 於任何可達路徑上都不會觸發 revert，唯一例外是 `execute`（L124-L127）以 `delegatecall` 改寫該 slot（需 owner + paused）。
- **Depended on by:** 沒有任何呼叫者的正確性依賴這個 revert 會發生；它是防禦性的。
- **補充：** `totalAssets` 是 `public`，被 ERC4626 內部函式呼叫時是內部 JUMP，modifier 同樣會執行；所以內部或外部呼叫路徑的行為一致。`maxFlashLoan`（L45）也帶同一個 modifier，經由它呼叫 `totalAssets` 時檢查跑兩次，結果相同。

```solidity
// UnstoppableVault.sol L72
return asset.balanceOf(address(this));
```
- **What:** 以 STATICCALL 讀取 vault 在 `asset` 上的餘額並原樣回傳。
- **Why here:** 這是本體唯一的動作。
- **Assumes:**
  - `asset` 的 `balanceOf` 反映真實可轉出的資產數量。對 DVT 而言：DVT（src/DamnValuableToken.sol L7-L11）只繼承 solmate ERC20，未覆寫任何函式；`balanceOf` 是純 mapping（ERC20.sol L33），沒有 rebasing、沒有 hook。
  - 「vault 的餘額」等於「share 持有者的資產」。nothing found 確立這點，原因見下。
- **Establishes:** 回傳值 = 當下 `balanceOf[vault]`。
- **Depended on by:** 所有 ERC4626 換算函式與 `flashLoan` L84-L85（見 Cross-Function Dependencies）。

**`balanceOf[vault]` 的所有寫入路徑（DVT = solmate ERC20）：**

| 方向 | 路徑 | 誰能觸發 | 行號 |
|---|---|---|---|
| 增加 | `transfer(vault, x)` | 任何有 DVT 餘額的地址，無需 vault 同意 | ERC20.sol L76-L88（L82 寫入） |
| 增加 | `transferFrom(from, vault, x)` | 任何持有 `from` 授權的人；包含 ERC4626 `deposit`/`mint` 的 `safeTransferFrom`（ERC4626.sol L51、L64）與 `flashLoan` 還款（UnstoppableVault.sol L100） | ERC20.sol L90-L110（L104 寫入） |
| 增加 | `_mint` | 只在 DVT constructor 呼叫一次，接收者為 `msg.sender`（部署者） | DamnValuableToken.sol L9；ERC20.sol L183-L193 |
| 減少 | `transfer` 且 `msg.sender == vault` | 只有 vault 自己：`withdraw` L92、`redeem` L115、`flashLoan` L88、L101（皆 ERC4626.sol / UnstoppableVault.sol） | ERC20.sol L77 |
| 減少 | `transferFrom(vault, ...)` | 需 `allowance[vault][spender]`（ERC20.sol L95-L97）。vault 原始碼中無 `approve` 呼叫（UnstoppableVault.sol 全檔），唯一可能來源是 `execute` delegatecall（L124-L127）；`permit`（ERC20.sol L116-L160）需要 vault 地址的 ECDSA 簽章，合約地址沒有對應私鑰 | ERC20.sol L99 |

結構事實：`balanceOf[vault]` 可由任何人經 `transfer`（ERC20.sol L76-L88）單方面增加，而此路徑不會經過 vault 的任何程式碼，因此 `totalSupply`（vault share）不會隨之改變。`totalAssets` 會反映這筆增加（L72）。

---

**Cross-Function Dependencies:**

- Callee `nonReadReentrant`（external-source-available，solady ReentrancyGuard.sol L45-L54）：只依賴它「在 slot == address() 時 revert」。所有路徑：(a) slot == address() → revert `Reentrancy()`（L48-L51）；(b) 其他 → 執行本體（L53）。沒有寫入，沒有其他分支。
- Callee `asset.balanceOf`（external-source-available，DVT → solmate ERC20.sol L33）：依賴它回傳 vault 真實餘額。路徑：mapping getter 只有一條路徑，不會 revert（除非 `asset` 地址無程式碼或回傳格式錯誤；DVT 不屬於此情況）。STATICCALL 排除被呼叫者在此呼叫內改 state 或重入寫入。注意：vault 原始碼並未把 `asset` 限定為 DVT（L34-L35），若部署成其他 token，此 callee 就要視為 black box；本次部署（test L34-L35）為 DVT。
- Callers（皆以 `totalAssets` 為「屬於 share 持有者的資產總量」）：
  - `ERC4626.convertToShares`（ERC4626.sol L124-L128）：`supply != 0` 時以 `totalAssets()` 為分母 `assets.mulDivDown(supply, totalAssets())`。`mulDivDown`（lib/solmate/src/utils/FixedPointMathLib.sol L36-L51）在分母為 0 或乘法溢位時 `revert(0,0)`（L44-L46）。所以 `supply != 0 && totalAssets() == 0` 時 revert。
  - `ERC4626.convertToAssets`（L130-L134）：`totalAssets()` 為乘數，`supply` 為分母。
  - `ERC4626.previewMint`（L140-L144）、`previewWithdraw`（L146-L150，分母）。
  - 經上述函式間接：`deposit` L48、`mint` L61、`withdraw` L78、`redeem` L107、`maxWithdraw` L169。
  - `UnstoppableVault.maxFlashLoan`（L45-L51）：`_token == asset` 時直接回傳 `totalAssets()`（L50）。
  - `UnstoppableVault.flashFee`（L56-L66）：經 `maxFlashLoan` 在 L61 判斷 `_amount < maxFlashLoan(_token)`。在 `flashLoan` 中 `flashFee` 於 L91 呼叫，此時 L88 已轉出 `amount`，所以此處讀到的是「轉出後」的 totalAssets。
  - `UnstoppableVault.flashLoan`（L78-L104）：
    - L84 `balanceBefore = totalAssets()`。
    - L85 `convertToShares(totalSupply) != balanceBefore` 則 revert。`convertToShares` 內部再呼叫一次 `totalAssets()`（ERC4626.sol L127）；L84 到 L85 之間沒有 state 變化，兩次讀值相同。
    - L85 的代數含義（設 s = totalSupply、a = totalAssets()）：
      - s == 0：`convertToShares(0)` 回傳 0（ERC4626.sol L127 的 `supply == 0` 分支），條件變成 `a == 0`。
      - s != 0：條件是 `floor(s*s / a) == a`。若 a < s，則 s ≥ a+1，s² ≥ a²+2a+1 > a²+a，floor(s²/a) ≥ a+1 ≠ a；若 a > s，s²/a < s < a。故當且僅當 `a == s` 時通過。另外 `s*s` 溢位（s > 2^128 左右）或 a == 0 時 `mulDivDown` revert（FixedPointMathLib.sol L44-L46）。
      - 結論：L85 等價於要求 `totalAssets() == totalSupply`（以 raw 數值比較，asset 與 share 同為 18 decimals：ERC4626.sol L38 以 `_asset.decimals()` 設定 share decimals，DVT 為 18，DamnValuableToken.sol L8）。
    - `balanceBefore` 在 L85 之後沒有再被使用（L86-L104 無引用），還款後不與它比較。
- Shared state：
  - `asset.balanceOf[vault]`：寫入者見上表。
  - guard slot：`nonReentrant`（ReentrancyGuard.sol L35、L40）經 `beforeWithdraw` L109 / `afterDeposit` L114 寫入；`execute` L125 的 delegatecall 可任意寫入。
- Invariant couplings：
  - vault 的設計中，`flashLoan` L85 把「`totalAssets() == totalSupply`」當作進入條件。`totalAssets` 由外部 token 餘額決定（L72），`totalSupply` 由 vault 的 `_mint`/`_burn` 決定（ERC20.sol L183-L205，經 ERC4626 deposit/mint/withdraw/redeem）。這兩個數字之間不存在任何強制同步機制：前者有一條不經 vault 的寫入路徑（DVT `transfer`，ERC20.sol L76-L88），後者沒有。
  - 在初始狀態（test L38-L39，第一次 deposit 時 supply == 0，`convertToShares` 回傳 `assets` 本身，ERC4626.sol L127），share 以 1:1 鑄造，所以部署後 `totalAssets == totalSupply` 成立；之後只要所有資產變動都經過 ERC4626 路徑，換算比例維持 1:1（因為 a == s 時 `mulDivDown(x, s, a) == x`）。這個 1:1 狀態的維持依賴「沒有人直接 transfer DVT 給 vault」，此前提 nothing found 強制。
  - 使用者提供的前提「沒有人會把 DVT 直接存進 vault，vault 的 DVT 數量固定」：在程式碼中 nothing found 確立；DVT `transfer` 對接收者沒有任何限制（ERC20.sol L76-L88）。

---

**Open Questions:**

- unclear; need to inspect src/unstoppable/UnstoppableMonitor.sol：monitor 是否除了 `flashLoan` 外也直接讀 `totalAssets` / `maxFlashLoan`，以及 `flashLoan` revert 後它對 vault 做的動作（pause、轉移 ownership）對 `totalAssets` 的呼叫者有何影響。本次未讀該檔。
- unclear; need to inspect test/unstoppable/Unstoppable.t.sol `_isSolved`：成功條件依賴哪一個 view（`flashLoan` 是否 revert，或 `totalAssets` 數值），以確認 L85 的等式是挑戰的核心耦合點。本次只讀了 setUp（L31-L49）。
- `execute`（L124-L127）以 delegatecall 執行任意程式碼時，可改寫 guard slot 或對 `asset` 呼叫 `approve`，兩者都會改變本函式的行為或 `balanceOf[vault]` 的減少路徑；其可達性取決於 owner（monitor）與 pause 狀態，屬於其他函式的分析範圍。
- vault 不驗證 `asset` 身分（L34-L35）。若未來部署成帶 hook 或 rebasing 的 token，`balanceOf` 應視為 black box；本分析僅對 DVT 成立。
