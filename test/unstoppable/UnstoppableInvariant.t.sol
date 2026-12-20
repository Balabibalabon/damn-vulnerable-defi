// SPDX-License-Identifier: MIT
pragma solidity =0.8.25;

// Step 4B 學習用：Foundry invariant testing（對應 audit-context/PROPERTIES.md）
// 兩個測試合約只差一件事：handler 的動作清單有沒有 DVT.transfer(vault)。

import {Test} from "forge-std/Test.sol";
import {DamnValuableToken} from "../../src/DamnValuableToken.sol";
import {UnstoppableVault} from "../../src/unstoppable/UnstoppableVault.sol";
import {UnstoppableMonitor} from "../../src/unstoppable/UnstoppableMonitor.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";

/// 守規矩的借款人：借多少還多少（加 fee）
contract HonestBorrower is IERC3156FlashBorrower {
    function onFlashLoan(address, address token, uint256 amount, uint256 fee, bytes calldata)
        external
        returns (bytes32)
    {
        DamnValuableToken(token).approve(msg.sender, amount + fee);
        return keccak256("IERC3156FlashBorrower.onFlashLoan");
    }
}

/// Handler = fuzzer 的「動作清單」。fuzzer 只會隨機呼叫這裡的 public 函式。
contract Handler is Test {
    DamnValuableToken token;
    UnstoppableVault vault;
    HonestBorrower borrower;
    bool immutable allowDonate;
    address actor = makeAddr("actor"); // 沒有任何權限的使用者

    constructor(DamnValuableToken _token, UnstoppableVault _vault, bool _allowDonate) {
        token = _token;
        vault = _vault;
        allowDonate = _allowDonate;
        borrower = new HonestBorrower();
    }

    // ---- vault 的動作 ----
    function deposit(uint256 amount) external {
        amount = bound(amount, 1, token.balanceOf(actor));
        vm.startPrank(actor);
        token.approve(address(vault), amount);
        vault.deposit(amount, actor);
        vm.stopPrank();
    }

    function redeem(uint256 shares) external {
        uint256 max = vault.balanceOf(actor);
        if (max == 0) return;
        shares = bound(shares, 1, max);
        vm.prank(actor);
        vault.redeem(shares, actor, actor);
    }

    function flashLoan(uint256 amount) external {
        // P1 的前提：2*amount < totalAssets()，fee == 0
        uint256 maxFree = (vault.totalAssets() - 1) / 2;
        if (maxFree == 0) return;
        amount = bound(amount, 1, maxFree);
        uint256 before = token.balanceOf(address(vault));
        vm.prank(actor);
        vault.flashLoan(borrower, address(token), amount, "");
        // P4：閃電貸成功後，vault 的 DVT 不會變少
        assertGe(token.balanceOf(address(vault)), before, "P4 broken");
    }

    // ---- DVT 的動作（只有 allowDonate 時才真的做）----
    function transferTokenToVault(uint256 amount) external {
        if (!allowDonate) return;
        amount = bound(amount, 1, token.balanceOf(actor));
        vm.prank(actor);
        token.transfer(address(vault), amount);
    }
}

abstract contract UnstoppableInvariantBase is Test {
    DamnValuableToken token;
    UnstoppableVault vault;
    UnstoppableMonitor monitor;
    Handler handler;
    HonestBorrower probe;
    address deployer = makeAddr("deployer");

    function _allowDonate() internal pure virtual returns (bool);

    function setUp() public {
        // 與 Unstoppable.t.sol 相同的部署
        vm.startPrank(deployer);
        token = new DamnValuableToken();
        vault = new UnstoppableVault(token, deployer, deployer);
        token.approve(address(vault), 1_000_000e18);
        vault.deposit(1_000_000e18, deployer);
        monitor = new UnstoppableMonitor(address(vault));
        vault.transferOwnership(address(monitor));
        vm.stopPrank();

        handler = new Handler(token, vault, _allowDonate());
        vm.prank(deployer);
        token.transfer(makeAddr("actor"), 10e18); // 和 player 一樣只有 10 DVT
        probe = new HonestBorrower();

        targetContract(address(handler)); // fuzzer 只呼叫 handler
    }

    /// P2：實作不變量
    function invariant_P2_supplyEqualsBalance() public view {
        assertEq(vault.totalSupply(), token.balanceOf(address(vault)), "P2 broken");
    }

    /// P1：存活性。守規矩的借款人借 100 DVT 必須成功
    function invariant_P1_flashLoanAlive() public {
        try vault.flashLoan(probe, address(token), 100e18, "") {}
        catch {
            assertTrue(false, "P1 broken: flashLoan reverted");
        }
    }

    /// P3：player 不能讓 vault 暫停
    function invariant_P3_notPaused() public view {
        assertFalse(vault.paused(), "P3 broken");
    }
}

/// 版本 1：動作清單只有 vault 的函式
contract InvariantVaultOnly is UnstoppableInvariantBase {
    function _allowDonate() internal pure override returns (bool) { return false; }
}

/// 版本 2：動作清單加上 DVT.transfer(vault)
contract InvariantWithTokenTransfer is UnstoppableInvariantBase {
    function _allowDonate() internal pure override returns (bool) { return true; }
}
