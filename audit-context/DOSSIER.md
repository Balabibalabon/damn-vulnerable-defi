# Audit Context Dossier — Unstoppable

> 產生方式：依 `audit-context-building` workflow（`workflows/audit-context.js`）的三個階段手動模擬。
> Orient 與 Synthesize 由主對話完成；Analyze 由 6 個 `function-analyzer` subagent 平行完成，逐函式詳細分析見 `functions/`。
> 本文件只描述結構、不變量與假設；不判定漏洞、不提修補、不評嚴重度。

## 1. 範圍與模組

| 模組 | 路徑 | 角色 |
|---|---|---|
| UnstoppableVault | `src/unstoppable/UnstoppableVault.sol` | ERC4626 金庫 + ERC-3156 閃電貸提供者 |
| UnstoppableMonitor | `src/unstoppable/UnstoppableMonitor.sol` | 閃電貸存活檢查；失敗時暫停 vault 並交還 ownership |
| solmate ERC4626 / ERC20 / Owned | `lib/solmate/src/` | 繼承：存提款、share token、owner |
| DamnValuableToken | `src/DamnValuableToken.sol` | vault 的 asset（純 solmate ERC20），範圍外但直接影響會計 |

分析的函式：

| # | 函式 | 檔案 | `nothing found` 數 |
|---|---|---|---|
| 01 | `UnstoppableVault.flashLoan` | functions/01-… | 3 |
| 02 | `UnstoppableVault.totalAssets` | functions/02-… | 5 |
| 03 | `UnstoppableVault.flashFee` (+`maxFlashLoan`) | functions/03-… | 2 |
| 04 | `ERC4626.deposit`（繼承） | functions/04-… | 4 |
| 05 | `UnstoppableMonitor.checkFlashLoan` | functions/05-… | 6 |
| 06 | `UnstoppableMonitor.onFlashLoan` | functions/06-… | 3 |

## 2. 角色與可達性

| Actor | 信任 | 可達入口 | 再往下可觸及 |
|---|---|---|---|
| 任何 EOA / player | untrusted | `flashLoan`、`deposit/mint/withdraw/redeem`、vault share 的 ERC20 函式、**DVT 的 ERC20 函式** | `receiver.onFlashLoan`（自選 receiver）；`asset.balanceOf(vault)`（經 DVT transfer） |
| flash loan receiver | untrusted（black box） | 由 vault L93 回呼 | callback 期間可重入 vault 任何入口（flashLoan 無 guard，01） |
| deployer | trusted | `Monitor.checkFlashLoan`、`Monitor.transferOwnership` | 經 Monitor → vault `setPause`、`transferOwnership` |
| UnstoppableMonitor | trusted（vault owner，test L46） | vault `setFeeRecipient`/`execute`/`setPause`/`transferOwnership` | `execute` = 任意 delegatecall（L124-L127，需 paused） |

## 3. 狀態地圖

| 狀態 | 存放位置 | 寫入者 | 讀取者 |
|---|---|---|---|
| `totalSupply`（S） | vault（solmate ERC20） | `_mint`（deposit/mint）、`_burn`（withdraw/redeem） | `convertToShares/Assets`、flashLoan L85 |
| `asset.balanceOf(vault)`（A） | **DVT 合約** | 任何 DVT transfer/transferFrom；vault 自己的 safeTransfer/From | `totalAssets()` L72 → 所有換算、`maxFlashLoan`、`flashFee`、flashLoan L84 |
| `paused` | vault（OZ Pausable） | `setPause`（owner） | `afterDeposit` 的 `whenNotPaused`、`execute` 的 `whenPaused` |
| `owner` | vault / Monitor（solmate Owned） | `transferOwnership` | `onlyOwner` |
| `feeRecipient` | vault L25 | constructor L38、`setFeeRecipient` L116 | flashLoan L101 |
| `end` | vault immutable L23 | 部署時 | `flashFee` L61 |
| reentrancy guard slot | vault（solady，slot `0x929eee149b4bd21268`） | `nonReentrant`（只包 beforeWithdraw/afterDeposit 的空 body） | `nonReadReentrant`（totalAssets、maxFlashLoan） |

**關鍵結構事實：vault 沒有任何內部資產記帳。** A 直接讀 token 合約的即時餘額（02：L72；唯一 storage 變數是 `feeRecipient`）。

## 4. 端到端流程

### 4.1 存款（deposit）
`deposit(assets)` → `previewDeposit` → `convertToShares(assets) = assets*S/A`（S==0 時 1:1）→ `safeTransferFrom(user→vault, assets)` → `_mint(shares)` → `afterDeposit`（nonReentrant + whenNotPaused）。
效果：S 與 A 依比例同時增加（04）。

### 4.2 閃電貸（flashLoan）
L82 `amount!=0` → L83 `_token==asset` → L84 `balanceBefore = A` → **L85 `floor(S*S/A) == A`** → L88 轉出 `amount` → L91 `flashFee`（此時 A 已減少 amount）→ L93 `receiver.onFlashLoan` → L94 比對 magic value → L100 拉回 `amount+fee` → L101 付 fee 給 `feeRecipient`。

### 4.3 存活檢查（checkFlashLoan）
deployer → `checkFlashLoan(100e18)` → `try vault.flashLoan(monitor, DVT, 100e18)`：
- 成功：`FlashLoanStatus(true)`
- **任何 revert**：`FlashLoanStatus(false)` → `vault.setPause(true)` → `vault.transferOwnership(deployer)`（05）

## 5. 跨函式不變量（單一紀錄無法陳述）

| # | 不變量 | 依據 | 來源 |
|---|---|---|---|
| X1 | **flashLoan L85 等價於 `S == A`（wei 精確相等）**。S==0 時只有 A==0 通過；S>0 且 A==0 時 mulDivDown 分母為 0，無 reason revert | L85；ERC4626 L127；FixedPointMathLib L44-L46 | 01、02、04、05 一致 |
| X2 | deposit/mint/withdraw/redeem 在 `S==A` 時維持 `S==A`（1:1 匯率下 shares==assets） | ERC4626 L127/L133 | 04 |
| X3 | 因此 X1 能否持續成立，取決於「A 只經由 X2 的路徑變動」——見 U1 | X1 + X2 | 綜合 |
| X4 | Monitor 把「flashLoan 任何 revert」等同於「vault 故障」，觸發 pause + 轉移 ownership；catch 不區分原因 | Monitor L43-L51 | 05 |
| X5 | Monitor 成功路徑要求 `fee == 0`（onFlashLoan L27），而 flashFee 在轉出後計算，故實際要求 `block.timestamp < end` **且** `2*amount < balanceBefore` | Vault L88、L91、L61；Monitor L27 | 01、03、05、06 一致 |
| ✅ X6 | catch 分支完整執行一次後，Monitor 不再是 vault owner，之後的 catch 會在 `setPause` 的 onlyOwner revert（整筆回滾） | Monitor L48-L51；Owned L20 | 05 |

## 6. 未被保證的假設（`nothing found`，逐字承接，不升級為 finding）

> 驗證標記：`✅` 人工驗證成立、`❌` 人工驗證不成立（附原因）、無標記 = 未驗證。

| # | 函式 | 假設 | 為何 nothing found |
|---|---|---|---|
| U1 | flashLoan / totalAssets / deposit / checkFlashLoan | **進入 flashLoan 時 `totalSupply == asset.balanceOf(vault)`；vault 的 DVT 只透過 deposit/mint/withdraw/redeem 移動** | DVT `transfer`/`transferFrom` 不限制收款方、不經過 vault 程式碼（ERC20 L76-L110） |
| U2 | totalAssets / deposit | `balanceOf[vault]` 等於屬於 share 持有者的資產 | vault 無內部記帳（L72） |
| U3 | flashLoan | 在 callback 期間（L88–L100）不會有人呼叫 ERC4626 會計函式 | flashLoan 無 nonReentrant；hook 的 guard 只包空 body |
| ✅ U4 | flashLoan | vault paused 時 flashLoan 不可用 | flashLoan / flashFee / maxFlashLoan 皆無 whenNotPaused（L45、L56、L78） |
| U5 | flashLoan | `feeRecipient != address(this)` | `setFeeRecipient` 有擋（L117），constructor（L38）沒擋 |
| U6 | flashLoan | receiver 回傳 magic value 即代表已備妥 amount+fee 並 approve | 只靠 L100 成敗判斷 |
| U7 | flashFee / checkFlashLoan / onFlashLoan | Monitor 檢查期間 `block.timestamp < end` | `end` 是 immutable（L23），無延長機制 |
| U8 | flashFee / checkFlashLoan / onFlashLoan | `2*amount < balanceBefore`（fee==0 的實際條件） | flashFee 在 L88 轉出後才於 L91 呼叫 |
| U9 | flashFee | vault 餘額可被直接 transfer 改變，且影響 L61 的免費門檻 | flashFee 讀即時餘額，無內部記帳 |
| U10 | checkFlashLoan | 任何 flashLoan revert 都代表需要人工 review | catch 無參數、不分原因（L43） |
| U11 | checkFlashLoan | Monitor 是 vault owner；進入 catch 時 vault 未 paused | 只由 test setUp L46 與 Pausable 初始值建立，合約內無保證 |
| U12 | onFlashLoan | Monitor 內部未驗證 `vault` 地址指向真正的 vault | 由部署參數決定（test L45） |
| U13 | deposit | receiver 非 0、非 vault；deposit 遵守 maxDeposit | ERC4626 L46-L58 無檢查；maxDeposit 固定回傳 max |

## 7. 紀錄之間的分歧

- **guard slot 初始值**：05 的 prose 曾把「guard slot 初始值」列為 open question；05 回傳時補充已確認 slot `0x929eee149b4bd21268` 未初始化為 0 ≠ vault 地址（solady L21）。04 也獨立得出相同結論。剩下未解的只有 `execute` delegatecall 可寫入此 slot。
- 其餘紀錄在 X1（L85 ⇔ S==A）與 X5（fee 門檻為 2*amount）上獨立得出一致結論，無矛盾。

## 8. 複雜度集中處

1. **flashLoan L84–L101**：一個函式內混合「會計檢查（L85）→ 外部轉帳 → 費用計算 → 不受信任的回呼 → 拉回」，且無任何 modifier。6 份紀錄中有 5 份的假設最後都指向這段。
2. **A 的雙重角色**：`totalAssets()` 同時是 ERC4626 匯率分母、閃電貸上限、免費門檻、以及 L85 檢查的一邊；而它的值由外部合約（DVT）決定。
3. **Monitor 的 catch**：把 vault 內部任何失敗轉成特權狀態變更（pause + ownership）。

## 9. Open questions（承接，未關閉）

1. L85 註解寫「enforce ERC4626 requirement」，但 ERC-4626 並未要求 `totalSupply == totalAssets`；把 shares 數量當 assets 參數傳入 `convertToShares` 的意圖不明。（01）
2. flashFee 在轉出後計算，使內部（2*amount < balance）與外部 view（amount < balance）的免費門檻不同；test L72-L73 只驗證外部版本。設計意圖不明。（01、03、05、06）
3. 部署 30 天後 Monitor 的檢查在結構上必定走 catch；是否有預期的維運流程？（03、05）
4. pause 之後 flashLoan 仍可用（無 whenNotPaused），是否為預期？（01、03）
5. `execute` 的 delegatecall 可改寫任意 slot（`_paused`、`owner`、guard slot），其可達性與影響未分析。（02、03、05、06）
6. callback 期間對 vault 呼叫 deposit/withdraw 時 A 被壓低 amount，對最終 S 與 A 關係的影響未展開。（04）
7. `try` 無 `returns` 子句時，0.8.25 是否仍對 flashLoan 回傳值做 ABI decode、失敗是否落在 catch 之外。（05）
8. `amount == type(uint256).max` 時 transferFrom 不扣 allowance，可達性不明。（06）
9. 未搜尋 `src/unstoppable` 與 `test` 以外是否有其他 flashLoan 呼叫者。（01）
10. ✅【已實測成立，2026-12-23，見 VARIANTS-U1.md 的 V1】【學習者提出，2026-12-20】在 flashLoan callback 期間（A 被暫時壓低 amount）呼叫 `deposit`，換算出的 shares 會不會偏多？還款後 S 與 A 是否仍相等？→ 留給第 4 階段 variant-analysis。（關聯 U3、Open Q6）
