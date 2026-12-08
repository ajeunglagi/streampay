// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./IERC20.sol";

/// @title MilestoneVesting — tUSD8 released per completed milestone.
/// @notice An employer defines milestones (description + amount + deadline) and
///         funds the plan in full. A designated verifier marks a milestone
///         complete, which releases its funds to the beneficiary immediately.
///         A milestone that misses its deadline can be refunded to the employer.
///         Completing after the deadline but before a refund is still allowed
///         (late delivery still counts).
contract MilestoneVesting {
    IERC20 public immutable token;

    struct Milestone {
        string description;
        uint256 amount;
        uint256 deadline;
        bool completed;
        bool refunded;
        uint256 completedAt;
    }

    struct Plan {
        address employer;
        address beneficiary;
        address verifier;
        uint256 totalAmount;
        uint256 funded;
        bool fundedFlag;
        uint256 milestoneCount;
    }

    uint256 public nextPlanId;
    mapping(uint256 => Plan) public plans;
    mapping(uint256 => mapping(uint256 => Milestone)) public milestones;

    event PlanCreated(uint256 indexed planId, address indexed employer, address indexed beneficiary, address verifier);
    event MilestoneAdded(uint256 indexed planId, uint256 indexed milestoneId, uint256 amount, uint256 deadline);
    event PlanFunded(uint256 indexed planId, uint256 amount);
    event MilestoneCompleted(uint256 indexed planId, uint256 indexed milestoneId, uint256 amount);
    event MilestoneRefunded(uint256 indexed planId, uint256 indexed milestoneId, uint256 amount);

    error ZeroAddress();
    error ZeroAmount();
    error PastDeadline();
    error NotEmployer();
    error NotVerifier();
    error AlreadyFunded();
    error NotFunded();
    error AlreadyCompleted();
    error AlreadyRefunded();
    error NotExpired();
    error TransferFailed();

    constructor(IERC20 _token) {
        token = _token;
    }

    function createPlan(address beneficiary, address verifier) external returns (uint256 planId) {
        if (beneficiary == address(0) || verifier == address(0)) revert ZeroAddress();
        planId = nextPlanId++;
        plans[planId] = Plan({
            employer: msg.sender,
            beneficiary: beneficiary,
            verifier: verifier,
            totalAmount: 0,
            funded: 0,
            fundedFlag: false,
            milestoneCount: 0
        });
        emit PlanCreated(planId, msg.sender, beneficiary, verifier);
    }

    /// @notice Add a milestone before the plan is funded. Deadline must be future.
    function addMilestone(uint256 planId, string calldata description, uint256 amount, uint256 deadline)
        external
        returns (uint256 milestoneId)
    {
        Plan storage p = plans[planId];
        if (msg.sender != p.employer) revert NotEmployer();
        if (p.fundedFlag) revert AlreadyFunded();
        if (amount == 0) revert ZeroAmount();
        if (deadline <= block.timestamp) revert PastDeadline();
        milestoneId = p.milestoneCount++;
        milestones[planId][milestoneId] = Milestone({
            description: description,
            amount: amount,
            deadline: deadline,
            completed: false,
            refunded: false,
            completedAt: 0
        });
        p.totalAmount += amount;
        emit MilestoneAdded(planId, milestoneId, amount, deadline);
    }

    /// @notice Fund the plan with the exact sum of all milestone amounts.
    function fund(uint256 planId) external {
        Plan storage p = plans[planId];
        if (msg.sender != p.employer) revert NotEmployer();
        if (p.fundedFlag) revert AlreadyFunded();
        if (p.totalAmount == 0) revert ZeroAmount();
        p.fundedFlag = true;
        p.funded = p.totalAmount;
        if (!token.transferFrom(msg.sender, address(this), p.totalAmount)) revert TransferFailed();
        emit PlanFunded(planId, p.totalAmount);
    }

    /// @notice Verifier marks a milestone complete; its funds release at once.
    function completeMilestone(uint256 planId, uint256 milestoneId) external {
        Plan storage p = plans[planId];
        Milestone storage m = milestones[planId][milestoneId];
        if (msg.sender != p.verifier) revert NotVerifier();
        if (!p.fundedFlag) revert NotFunded();
        if (m.completed) revert AlreadyCompleted();
        if (m.refunded) revert AlreadyRefunded();
        m.completed = true;
        m.completedAt = block.timestamp;
        if (!token.transfer(p.beneficiary, m.amount)) revert TransferFailed();
        emit MilestoneCompleted(planId, milestoneId, m.amount);
    }

    /// @notice Employer reclaims a milestone that missed its deadline.
    function refundExpired(uint256 planId, uint256 milestoneId) external returns (uint256 amount) {
        Plan storage p = plans[planId];
        Milestone storage m = milestones[planId][milestoneId];
        if (msg.sender != p.employer) revert NotEmployer();
        if (!p.fundedFlag) revert NotFunded();
        if (m.completed) revert AlreadyCompleted();
        if (m.refunded) revert AlreadyRefunded();
        if (block.timestamp <= m.deadline) revert NotExpired();
        m.refunded = true;
        amount = m.amount;
        if (!token.transfer(p.employer, amount)) revert TransferFailed();
        emit MilestoneRefunded(planId, milestoneId, amount);
    }

    function getMilestone(uint256 planId, uint256 milestoneId)
        external
        view
        returns (string memory description, uint256 amount, uint256 deadline, bool completed, bool refunded, uint256 completedAt)
    {
        Milestone storage m = milestones[planId][milestoneId];
        return (m.description, m.amount, m.deadline, m.completed, m.refunded, m.completedAt);
    }
}
