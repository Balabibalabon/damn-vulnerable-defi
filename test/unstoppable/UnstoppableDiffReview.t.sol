// SPDX-License-Identifier: MIT
pragma solidity =0.8.25;

// differential-review 的證據：同一組操作分別打原版與修補版，記錄行為差異。
// 說明見 audit-context/DIFF-REVIEW-VAULT-FIX.md

import {Test} from "forge-std/Test.sol";
import {DamnValuableToken} from "../../src/DamnValuableToken.sol";
import {UnstoppableVault} from "../../src/unstoppable/UnstoppableVault.sol";
import {UnstoppableVaultFixed} from "../../src/unstoppable/UnstoppableVaultFixed.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";

/// 兩個版本的對外介面相同，所以都用 UnstoppableVault 型別呼叫
contract NestedBorrower is IERC3156FlashBorrower {
    UnstoppableVault immutable vault;
    DamnValuableToken immutable token;
    uint256 inner;
    uint256 public peak;
    uint256 public feesCharged;

    constructor(UnstoppableVault _vault, DamnValuableToken _token) {
        vault = _vault;
        token = _token;
        _token.approve(address(_vault), type(uint256).max);
    }

    function borrow(uint256 outer, uint256 _inner) external {
        inner = _inner;
        vault.flashLoan(this, address(token), outer, "");
    }

    function onFlashLoan(address, address, uint256, uint256 fee, bytes calldata) external returns (bytes32) {
        feesCharged += fee;
        if (token.balanceOf(address(this)) > peak) peak = token.balanceOf(address(this));
        if (inner != 0) {
            uint256 next = inner;
            inner = 0;
            vault.flashLoan(this, address(token), next, "");
        }
        return keccak256("IERC3156FlashBorrower.onFlashLoan");
    }
}

/// 透過 execute() 以 delegatecall 執行：把 vault 持有的 DVT 轉出去
contract Rescue {
    function sweep(DamnValuableToken token, address to, uint256 amount) external {
        token.transfer(to, amount);
    }
}

contract UnstoppableDiffReview is Test {
    uint256 constant SEED = 1_000_000e18;
    address deployer = makeAddr("deployer");
    address user = makeAddr("user");
    DamnValuableToken token;
    UnstoppableVault original;
    UnstoppableVault fixed_;

    function setUp() public {
        vm.startPrank(deployer);
        token = new DamnValuableToken();
        original = new UnstoppableVault(token, deployer, deployer);
        fixed_ = UnstoppableVault(address(new UnstoppableVaultFixed(token, deployer, deployer)));
        token.approve(address(original), type(uint256).max);
        token.approve(address(fixed_), type(uint256).max);
        original.deposit(SEED, deployer);
        fixed_.deposit(SEED, deployer);
        vm.stopPrank();
    }

    function _borrower(UnstoppableVault v) internal returns (NestedBorrower b) {
        b = new NestedBorrower(v, token);
        vm.prank(deployer);
        token.transfer(address(b), 50_000e18); // 夠付 fee
    }

    /// D1：借 60% 時，原版報價 0 卻收 5%；修補版報價和實收都是 0
    function test_D1_feeThresholdMoved() public {
        uint256 loan = 600_000e18;
        assertEq(original.flashFee(address(token), loan), 0, "original quote");
        assertEq(fixed_.flashFee(address(token), loan), 0, "fixed quote");

        NestedBorrower a = _borrower(original);
        a.borrow(loan, 0);
        assertEq(a.feesCharged(), 30_000e18, "original charges 5% despite quoting 0");

        NestedBorrower b = _borrower(fixed_);
        b.borrow(loan, 0);
        assertEq(b.feesCharged(), 0, "fixed charges what it quoted");
    }

    /// D2：原版的 L85 順便擋掉巢狀借款；修補版允許，但錢仍然全數歸還
    function test_D2_nestedLoansNowAllowed() public {
        NestedBorrower a = _borrower(original);
        vm.expectRevert(UnstoppableVault.InvalidBalance.selector);
        a.borrow(400_000e18, 400_000e18);

        NestedBorrower b = _borrower(fixed_);
        b.borrow(500_000e18, 500_000e18);
        assertEq(b.peak(), 1_050_000e18, "held the whole pool at once");
        assertEq(b.feesCharged(), 0, "whole pool borrowed in two halves for free");
        assertEq(token.balanceOf(address(fixed_)), SEED);
        assertEq(token.balanceOf(address(b)), 50_000e18, "no profit");
    }

    /// D3：DVT 被 owner 轉走後，原版停止放款；修補版看不出來，照常放款
    function test_D3_shortfallNoLongerDetected() public {
        _sweep(original, 1_000e18);
        _sweep(fixed_, 1_000e18);

        NestedBorrower a = _borrower(original);
        vm.expectRevert(UnstoppableVault.InvalidBalance.selector);
        a.borrow(100e18, 0);

        _borrower(fixed_).borrow(100e18, 0);
        assertLt(token.balanceOf(address(fixed_)), fixed_.totalAssets(), "ledger overstates");

        // 帳面說可以全額贖回，實際上錢不夠
        vm.prank(deployer);
        vm.expectRevert(bytes("TRANSFER_FAILED"));
        fixed_.redeem(SEED, deployer, deployer);
    }

    /// D4：誤轉進來的 DVT 只有 owner 透過 execute 才救得回來，存款不受影響
    function test_D4_donationRecoverableByOwnerOnly() public {
        vm.prank(deployer);
        token.transfer(address(fixed_), 1e18);
        Rescue rescue = new Rescue();
        bytes memory data = abi.encodeCall(Rescue.sweep, (token, user, 1e18));
        vm.prank(user);
        vm.expectRevert(bytes("UNAUTHORIZED"));
        fixed_.execute(address(rescue), data);
        _sweep(fixed_, 1e18);
        assertEq(token.balanceOf(user), 1e18);
        assertEq(token.balanceOf(address(fixed_)), fixed_.totalAssets());
    }

    /// D5：原版 L85 的 supply * supply 在存款達 2^128 wei 時溢位；修補版已移除該檢查，借款正常
    function test_D5_hugeDeposit_loanStillWorks() public {
        vm.startPrank(deployer);
        original.deposit(2 ** 128, deployer);
        fixed_.deposit(2 ** 128, deployer);
        vm.stopPrank();
        assertEq(original.totalSupply(), original.totalAssets(), "accounting is healthy");

        NestedBorrower a = _borrower(original);
        vm.expectRevert(bytes(""));
        a.borrow(100e18, 0);

        _borrower(fixed_).borrow(100e18, 0);
    }

    function _sweep(UnstoppableVault v, uint256 amount) internal {
        Rescue rescue = new Rescue();
        vm.startPrank(deployer);
        v.setPause(true);
        v.execute(address(rescue), abi.encodeCall(Rescue.sweep, (token, user, amount)));
        v.setPause(false);
        vm.stopPrank();
    }
}
