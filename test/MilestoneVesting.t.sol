// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/MilestoneVesting.sol";
import "./MockToken.sol";

contract MilestoneVestingTest is Test {
    MockUSD8 token;
    MilestoneVesting vesting;

    address employer = address(0xE111);
    address beneficiary = address(0xBE);
    address verifier = address(0x4567);
    address stranger = address(0x57);

    uint256 constant M0 = 100_000_000; // 100 tUSD8
    uint256 constant M1 = 200_000_000; // 200 tUSD8
    uint256 constant TOTAL = M0 + M1;

    function setUp() public {
        token = new MockUSD8();
        vesting = new MilestoneVesting(IERC20(address(token)));
        token.mint(employer, 10_000_000_000);
        vm.prank(employer);
        token.approve(address(vesting), type(uint256).max);
    }

    function _fundedPlan() internal returns (uint256 planId) {
        vm.prank(employer);
        planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vesting.addMilestone(planId, "Ship v1", M0, block.timestamp + 1 days);
        vm.prank(employer);
        vesting.addMilestone(planId, "Ship v2", M1, block.timestamp + 2 days);
        vm.prank(employer);
        vesting.fund(planId);
    }

    // --- creation ---

    function testCreatePlanZeroBeneficiaryReverts() public {
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.ZeroAddress.selector);
        vesting.createPlan(address(0), verifier);
    }

    function testCreatePlanZeroVerifierReverts() public {
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.ZeroAddress.selector);
        vesting.createPlan(beneficiary, address(0));
    }

    function testAddMilestoneZeroAmountReverts() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.ZeroAmount.selector);
        vesting.addMilestone(planId, "Nothing", 0, block.timestamp + 1 days);
    }

    function testAddMilestonePastDeadlineReverts() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.PastDeadline.selector);
        vesting.addMilestone(planId, "Too late", M0, block.timestamp);
    }

    function testAddMilestoneByNonEmployerReverts() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(stranger);
        vm.expectRevert(MilestoneVesting.NotEmployer.selector);
        vesting.addMilestone(planId, "Nope", M0, block.timestamp + 1 days);
    }

    function testAddMilestoneAfterFundingReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.AlreadyFunded.selector);
        vesting.addMilestone(planId, "Late add", M0, block.timestamp + 3 days);
    }

    // --- funding ---

    function testFundPullsExactTotal() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vesting.addMilestone(planId, "Ship v1", M0, block.timestamp + 1 days);
        vm.prank(employer);
        vesting.addMilestone(planId, "Ship v2", M1, block.timestamp + 2 days);
        uint256 before = token.balanceOf(employer);
        vm.prank(employer);
        vesting.fund(planId);
        assertEq(token.balanceOf(address(vesting)), TOTAL);
        assertEq(token.balanceOf(employer), before - TOTAL);
    }

    function testFundTwiceReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.AlreadyFunded.selector);
        vesting.fund(planId);
    }

    function testFundEmptyPlanReverts() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.ZeroAmount.selector);
        vesting.fund(planId);
    }

    // --- completion ---

    function testCompleteReleasesExactAmount() public {
        uint256 planId = _fundedPlan();
        vm.prank(verifier);
        vesting.completeMilestone(planId, 0);
        assertEq(token.balanceOf(beneficiary), M0);
        (,,, bool done, bool refunded,) = vesting.getMilestone(planId, 0);
        assertTrue(done);
        assertFalse(refunded);
    }

    function testCompleteTwiceReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(verifier);
        vesting.completeMilestone(planId, 0);
        vm.prank(verifier);
        vm.expectRevert(MilestoneVesting.AlreadyCompleted.selector);
        vesting.completeMilestone(planId, 0);
    }

    function testCompleteByNonVerifierReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(stranger);
        vm.expectRevert(MilestoneVesting.NotVerifier.selector);
        vesting.completeMilestone(planId, 0);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.NotVerifier.selector);
        vesting.completeMilestone(planId, 0);
    }

    function testCompleteBeforeFundingReverts() public {
        vm.prank(employer);
        uint256 planId = vesting.createPlan(beneficiary, verifier);
        vm.prank(employer);
        vesting.addMilestone(planId, "Ship v1", M0, block.timestamp + 1 days);
        vm.prank(verifier);
        vm.expectRevert(MilestoneVesting.NotFunded.selector);
        vesting.completeMilestone(planId, 0);
    }

    function testCompleteAfterDeadlineStillCounts() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 3 days); // past BOTH deadlines
        vm.prank(verifier);
        vesting.completeMilestone(planId, 1);
        assertEq(token.balanceOf(beneficiary), M1);
    }

    // --- refund ---

    function testRefundExpiredReturnsFunds() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 2 days + 1); // past m1 deadline, m0 still... m0 deadline was +1 day, also past
        uint256 before = token.balanceOf(employer);
        vm.prank(employer);
        uint256 refunded = vesting.refundExpired(planId, 1);
        assertEq(refunded, M1);
        assertEq(token.balanceOf(employer), before + M1);
        (,,, bool done, bool wasRefunded,) = vesting.getMilestone(planId, 1);
        assertFalse(done);
        assertTrue(wasRefunded);
    }

    function testRefundBeforeDeadlineReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.NotExpired.selector);
        vesting.refundExpired(planId, 1);
    }

    function testRefundAtExactDeadlineReverts() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 2 days); // exactly at m1 deadline
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.NotExpired.selector);
        vesting.refundExpired(planId, 1);
    }

    function testRefundCompletedReverts() public {
        uint256 planId = _fundedPlan();
        vm.prank(verifier);
        vesting.completeMilestone(planId, 0);
        vm.warp(block.timestamp + 2 days);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.AlreadyCompleted.selector);
        vesting.refundExpired(planId, 0);
    }

    function testRefundTwiceReverts() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 3 days);
        vm.prank(employer);
        vesting.refundExpired(planId, 1);
        vm.prank(employer);
        vm.expectRevert(MilestoneVesting.AlreadyRefunded.selector);
        vesting.refundExpired(planId, 1);
    }

    function testRefundByNonEmployerReverts() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 3 days);
        vm.prank(stranger);
        vm.expectRevert(MilestoneVesting.NotEmployer.selector);
        vesting.refundExpired(planId, 1);
    }

    function testCompleteRefundedReverts() public {
        uint256 planId = _fundedPlan();
        vm.warp(block.timestamp + 3 days);
        vm.prank(employer);
        vesting.refundExpired(planId, 1);
        vm.prank(verifier);
        vm.expectRevert(MilestoneVesting.AlreadyRefunded.selector);
        vesting.completeMilestone(planId, 1);
    }
}
