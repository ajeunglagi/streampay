// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/StreamPayroll.sol";
import "../src/PayeeRegistry.sol";
import "./MockToken.sol";

contract StreamPayrollTest is Test {
    MockUSD8 token;
    PayeeRegistry registry;
    StreamPayroll payroll;

    address employer = address(0xE111);
    address payee = address(0x1234);
    address stranger = address(0x57);

    // 1 tUSD8 per second (6 decimals)
    uint256 constant RATE = 1_000_000;
    uint256 constant DURATION = 3600; // 1 hour
    uint256 constant DEPOSIT = RATE * DURATION; // 3_600_000_000

    function setUp() public {
        token = new MockUSD8();
        registry = new PayeeRegistry();
        payroll = new StreamPayroll(IERC20(address(token)), registry);
        token.mint(employer, 100_000_000_000); // 100,000 tUSD8
        vm.prank(employer);
        registry.confirmPayee(payee, "Nisa Agent");
        vm.prank(employer);
        token.approve(address(payroll), type(uint256).max);
    }

    function _createStream() internal returns (uint256 id) {
        vm.prank(employer);
        id = payroll.createStream(payee, RATE, DURATION);
    }

    // --- creation ---

    function testCreateStreamFundsDeposit() public {
        uint256 id = _createStream();
        assertEq(token.balanceOf(address(payroll)), DEPOSIT);
        assertEq(token.balanceOf(employer), 100_000_000_000 - DEPOSIT);
        (address e, address p, uint256 r, uint256 start, uint256 dep,,,) = payroll.getStream(id);
        assertEq(e, employer);
        assertEq(p, payee);
        assertEq(r, RATE);
        assertEq(start, block.timestamp);
        assertEq(dep, DEPOSIT);
    }

    function testCreateUnconfirmedPayeeReverts() public {
        address ghost = address(0x69057);
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.PayeeNotConfirmed.selector);
        payroll.createStream(ghost, RATE, DURATION);
    }

    function testCreateZeroRateReverts() public {
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.ZeroRate.selector);
        payroll.createStream(payee, 0, DURATION);
    }

    function testCreateZeroDurationReverts() public {
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.ZeroDuration.selector);
        payroll.createStream(payee, RATE, 0);
    }

    // --- accrual math ---

    function testAccrualMathExact() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 1800); // half the stream
        assertEq(payroll.accruedTotal(id), 1_800_000_000);
        assertEq(payroll.claimable(id), 1_800_000_000);
        vm.warp(block.timestamp + 1800); // end of stream
        assertEq(payroll.accruedTotal(id), DEPOSIT);
        vm.warp(block.timestamp + 99999); // long past the end: capped
        assertEq(payroll.accruedTotal(id), DEPOSIT);
        assertEq(payroll.claimable(id), DEPOSIT);
    }

    function testAccrualOneSecond() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 1);
        assertEq(payroll.claimable(id), RATE);
    }

    // --- claim ---

    function testClaimPaysExact() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 1800);
        vm.prank(payee);
        uint256 got = payroll.claim(id);
        assertEq(got, 1_800_000_000);
        assertEq(token.balanceOf(payee), 1_800_000_000);
        assertEq(payroll.claimable(id), 0);
    }

    function testClaimTwiceSecondReverts() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 100);
        vm.prank(payee);
        payroll.claim(id);
        vm.prank(payee);
        vm.expectRevert(StreamPayroll.NothingToClaim.selector);
        payroll.claim(id);
    }

    function testClaimByNonPayeeReverts() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 100);
        vm.prank(stranger);
        vm.expectRevert(StreamPayroll.NotPayee.selector);
        payroll.claim(id);
    }

    function testClaimZeroReverts() public {
        uint256 id = _createStream();
        vm.prank(payee);
        vm.expectRevert(StreamPayroll.NothingToClaim.selector);
        payroll.claim(id);
    }

    function testClaimAfterFullAccrual() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 10_000);
        vm.prank(payee);
        uint256 got = payroll.claim(id);
        assertEq(got, DEPOSIT);
        assertEq(token.balanceOf(payee), DEPOSIT);
    }

    // --- top-up ---

    function testTopUpExtendsStream() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 1800); // half accrued
        vm.prank(employer);
        payroll.topUp(id, 1_800_000_000); // +1800 seconds
        vm.warp(block.timestamp + 1800); // t=3600: original end
        assertEq(payroll.claimable(id), 3_600_000_000);
        vm.warp(block.timestamp + 1800); // t=5400: extended end
        assertEq(payroll.claimable(id), 5_400_000_000);
    }

    function testTopUpByNonEmployerReverts() public {
        uint256 id = _createStream();
        vm.prank(stranger);
        vm.expectRevert(StreamPayroll.NotEmployer.selector);
        payroll.topUp(id, RATE);
    }

    function testTopUpZeroReverts() public {
        uint256 id = _createStream();
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.ZeroAmount.selector);
        payroll.topUp(id, 0);
    }

    function testTopUpNonMultipleReverts() public {
        uint256 id = _createStream();
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.NotMultipleOfRate.selector);
        payroll.topUp(id, RATE + 1);
    }

    // --- cancel ---

    function testCancelRefundsUnaccrued() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 900); // 900 tUSD8 accrued
        uint256 employerBefore = token.balanceOf(employer);
        vm.prank(employer);
        uint256 refunded = payroll.cancel(id);
        assertEq(refunded, DEPOSIT - 900_000_000);
        assertEq(token.balanceOf(employer), employerBefore + refunded);
        // payee can still claim the accrued 900
        vm.prank(payee);
        uint256 got = payroll.claim(id);
        assertEq(got, 900_000_000);
    }

    function testCancelAfterFullAccrualRefundsZero() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 3600); // fully accrued
        vm.prank(employer);
        uint256 refunded = payroll.cancel(id);
        assertEq(refunded, 0);
        vm.prank(payee);
        assertEq(payroll.claim(id), DEPOSIT);
    }

    function testCancelTwiceReverts() public {
        uint256 id = _createStream();
        vm.prank(employer);
        payroll.cancel(id);
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.AlreadyCancelled.selector);
        payroll.cancel(id);
    }

    function testCancelByNonEmployerReverts() public {
        uint256 id = _createStream();
        vm.prank(stranger);
        vm.expectRevert(StreamPayroll.NotEmployer.selector);
        payroll.cancel(id);
    }

    function testAccrualFrozenAtCancel() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 100);
        vm.prank(employer);
        payroll.cancel(id);
        vm.warp(block.timestamp + 10_000);
        assertEq(payroll.accruedTotal(id), 100_000_000);
    }

    function testTopUpAfterCancelReverts() public {
        uint256 id = _createStream();
        vm.prank(employer);
        payroll.cancel(id);
        vm.prank(employer);
        vm.expectRevert(StreamPayroll.AlreadyCancelled.selector);
        payroll.topUp(id, RATE);
    }

    function testClaimAfterCancelPaysAccruedOnly() public {
        uint256 id = _createStream();
        vm.warp(block.timestamp + 100);
        vm.prank(employer);
        payroll.cancel(id);
        vm.prank(payee);
        payroll.claim(id);
        // second claim after cancel: nothing left
        vm.prank(payee);
        vm.expectRevert(StreamPayroll.NothingToClaim.selector);
        payroll.claim(id);
    }
}
