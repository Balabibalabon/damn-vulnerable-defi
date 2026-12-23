// SPDX-License-Identifier: MIT
pragma solidity =0.8.25;

// 修補後的重測：用和 Unstoppable.t.sol、UnstoppableVariants.t.sol 相同的攻擊步驟打 UnstoppableVaultFixed，
// 並確認正常功能沒有壞掉。

import {Test, console} from "forge-std/Test.sol";
import {DamnValuableToken} from "../../src/DamnValuableToken.sol";
import {UnstoppableVaultFixed} from "../../src/unstoppable/UnstoppableVaultFixed.sol";
import {UnstoppableMonitor} from "../../src/unstoppable/UnstoppableMonitor.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";

/// 借款人：在 callback 裡做指定的動作，然後還款
contract Borrower is IERC3156FlashBorrower {
    enum Action { None, Deposit, Mint, Redeem }

    UnstoppableVaultFixed immutable vault;
    DamnValuableToken immutable token;
    Action action;
    uint256 value;

    constructor(UnstoppableVaultFixed _vault, DamnValuableToken _token) {
        vault = _vault;
        token = _token;
        _token.approve(address(_vault), type(uint256).max);
    }

    function depositBefore(uint256 assets) external {
        vault.deposit(assets, address(this));
    }

    function borrow(uint256 loan, Action _action, uint256 _value) external {
        (action, value) = (_action, _value);
        vault.flashLoan(this, address(token), loan, "");
    }

    function onFlashLoan(address, address, uint256, uint256, bytes calldata) external returns (bytes32) {
        if (action == Action.Deposit) vault.deposit(value, address(this));
        else if (action == Action.Mint) vault.mint(value, address(this));
        else if (action == Action.Redeem) vault.redeem(value, address(this), address(this));
        return keccak256("IERC3156FlashBorrower.onFlashLoan");
    }

    function redeemAll() external {
        vault.redeem(vault.balanceOf(address(this)), address(this), address(this));
    }
}

abstract contract FixedBase is Test {
    uint256 constant SEED = 1_000_000e18;
    address deployer = makeAddr("deployer");
    address attacker = makeAddr("attacker");
    address victim = makeAddr("victim");
    DamnValuableToken token;
    UnstoppableVaultFixed vault;
    Borrower bot;

    function _deploy() internal {
        vm.startPrank(deployer);
        token = new DamnValuableToken();
        vault = new UnstoppableVaultFixed(token, deployer, deployer);
        bot = new Borrower(vault, token);
        vm.stopPrank();
    }

    function _seedVault() internal {
        vm.startPrank(deployer);
        token.approve(address(vault), SEED);
        vault.deposit(SEED, deployer);
        token.transfer(address(bot), 10e18);
        vm.stopPrank();
    }
}

contract UnstoppableFixedTest is FixedBase {
    function setUp() public {
        _deploy();
    }

    // ---- 攻擊應該失效 ----

    /// U1：直接轉 1 DVT，monitor 檢查仍要成功，vault 不能被暫停
    function test_U1_directTransfer_noLongerHaltsVault() public {
        _seedVault();
        vm.startPrank(deployer);
        UnstoppableMonitor monitor = new UnstoppableMonitor(address(vault));
        vault.transferOwnership(address(monitor));
        token.transfer(attacker, 1e18);
        vm.stopPrank();

        vm.prank(attacker);
        token.transfer(address(vault), 1e18);

        vm.expectEmit(address(monitor));
        emit UnstoppableMonitor.FlashLoanStatus(true);
        vm.prank(deployer);
        monitor.checkFlashLoan(100e18);
        assertFalse(vault.paused());
        assertEq(vault.owner(), address(monitor));

        // 轉進來的 1 DVT 不在帳本裡
        assertEq(vault.totalAssets(), SEED);
        assertEq(token.balanceOf(address(vault)), SEED + 1e18);
    }

    /// V1：callback 中 deposit 不再便宜
    function test_V1_depositInCallback_noProfit() public {
        _seedVault();
        bot.borrow(400_000e18, Borrower.Action.Deposit, 6e18);
        assertEq(vault.balanceOf(address(bot)), 6e18);
        bot.redeemAll();
        assertEq(token.balanceOf(address(bot)), 10e18);
        assertEq(vault.previewRedeem(vault.balanceOf(deployer)), SEED);
    }

    /// C1：callback 中 mint 不再便宜
    function test_C1_mintInCallback_noProfit() public {
        _seedVault();
        bot.borrow(400_000e18, Borrower.Action.Mint, 10e18);
        assertEq(token.balanceOf(address(bot)), 0, "10 shares cost 10 DVT");
        bot.redeemAll();
        assertEq(token.balanceOf(address(bot)), 10e18);
        assertEq(vault.previewRedeem(vault.balanceOf(deployer)), SEED);
    }

    /// C2：callback 中 redeem 拿回原價
    function test_C2_redeemInCallback_fairPrice() public {
        _seedVault();
        bot.depositBefore(10e18);
        bot.borrow(400_000e18, Borrower.Action.Redeem, 10e18);
        assertEq(token.balanceOf(address(bot)), 10e18);
        assertEq(vault.previewRedeem(vault.balanceOf(deployer)), SEED);
    }

    /// C3：空的 vault 不能再用直接轉帳推高價格
    function test_C3_inflation_attackerLoses() public {
        vm.startPrank(deployer);
        token.transfer(attacker, 100e18 + 1);
        token.transfer(victim, 199e18);
        vm.stopPrank();
        vm.startPrank(attacker);
        token.approve(address(vault), 1);
        vault.deposit(1, attacker);
        token.transfer(address(vault), 100e18);
        vm.stopPrank();
        vm.startPrank(victim);
        token.approve(address(vault), 199e18);
        vault.deposit(199e18, victim);
        vm.stopPrank();
        assertEq(vault.previewRedeem(vault.balanceOf(victim)), 199e18);
        vm.prank(attacker);
        vault.redeem(1, attacker, attacker);
        assertEq(token.balanceOf(attacker), 1, "100 DVT donated and lost");
    }

    /// 用借來的 DVT 存款後就沒錢還款，整筆 revert
    function test_depositBorrowedFunds_reverts() public {
        _seedVault();
        vm.expectRevert(bytes("TRANSFER_FROM_FAILED"));
        bot.borrow(400_000e18, Borrower.Action.Deposit, 400_000e18);
    }

    // ---- 正常功能 ----

    function test_normalLoan_free() public {
        _seedVault();
        bot.borrow(400_000e18, Borrower.Action.None, 0);
        assertEq(token.balanceOf(address(bot)), 10e18);
        assertEq(token.balanceOf(address(vault)), SEED);
    }

    /// 借走全部：要付 5% fee，fee 給 feeRecipient，不進帳本
    function test_normalLoan_maxPaysFee() public {
        _seedVault();
        vm.prank(deployer);
        token.transfer(address(bot), 50_000e18);
        uint256 before = token.balanceOf(deployer);
        bot.borrow(SEED, Borrower.Action.None, 0);
        assertEq(token.balanceOf(deployer) - before, 50_000e18);
        assertEq(vault.totalAssets(), SEED);
        assertEq(token.balanceOf(address(vault)), SEED);
    }

    /// 四個存提款函式都有更新帳本
    function test_ledgerTracksAllFourPaths() public {
        vm.startPrank(deployer);
        token.approve(address(vault), type(uint256).max);
        vault.deposit(100e18, deployer);
        assertEq(vault.ledger(), 100e18);
        vault.mint(50e18, deployer);
        assertEq(vault.ledger(), 150e18);
        vault.withdraw(30e18, deployer, deployer);
        assertEq(vault.ledger(), 120e18);
        vault.redeem(120e18, deployer, deployer);
        assertEq(vault.ledger(), 0);
        assertEq(token.balanceOf(address(vault)), 0);
        vm.stopPrank();
    }

    /// 暫停時不能存款，但能提款
    function test_paused_blocksDepositOnly() public {
        _seedVault();
        vm.startPrank(deployer);
        vault.setPause(true);
        token.approve(address(vault), 1e18);
        vm.expectRevert();
        vault.deposit(1e18, deployer);
        vault.withdraw(SEED, deployer, deployer);
        vm.stopPrank();
        assertEq(vault.ledger(), 0);
    }
}

/// fuzzer 的動作清單，包含當初弄壞原版的 DVT.transfer(vault)
contract FixedHandler is Test {
    DamnValuableToken token;
    UnstoppableVaultFixed vault;
    Borrower borrower;
    address actor = makeAddr("actor");

    constructor(DamnValuableToken _token, UnstoppableVaultFixed _vault) {
        token = _token;
        vault = _vault;
        borrower = new Borrower(_vault, _token);
    }

    function deposit(uint256 amount) external {
        uint256 max = token.balanceOf(actor);
        if (max == 0) return;
        amount = bound(amount, 1, max);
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
        borrower.borrow(bound(amount, 1, vault.totalAssets() - 1), Borrower.Action.None, 0);
    }

    function transferTokenToVault(uint256 amount) external {
        uint256 max = token.balanceOf(actor);
        if (max == 0) return;
        amount = bound(amount, 1, max);
        vm.prank(actor);
        token.transfer(address(vault), amount);
    }
}

contract InvariantFixedWithTokenTransfer is FixedBase {
    function setUp() public {
        _deploy();
        _seedVault();
        FixedHandler handler = new FixedHandler(token, vault);
        vm.prank(deployer);
        token.transfer(makeAddr("actor"), 10e18);
        targetContract(address(handler));
    }

    /// P1：守規矩的借款人永遠借得到
    function invariant_P1_flashLoanAlive() public {
        bot.borrow(100e18, Borrower.Action.None, 0);
    }

    /// P2'：shares 總數等於帳本
    function invariant_P2_supplyEqualsLedger() public view {
        assertEq(vault.totalSupply(), vault.ledger());
    }

    /// 償付能力：實際餘額至少要有帳本那麼多
    function invariant_solvent() public view {
        assertGe(token.balanceOf(address(vault)), vault.ledger());
    }
}
