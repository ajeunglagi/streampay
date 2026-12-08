// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./IERC20.sol";
import "./PayeeRegistry.sol";

/// @title StreamPayroll — per-second tUSD8 salary streaming for human–agent teams.
/// @notice An employer funds a stream up front (rate * duration). Salary accrues
///         per second; the payee claims accrued funds anytime. The employer can
///         top up (extends the stream) or cancel (unaccrued funds return).
///         A stream can only start for a payee confirmed in PayeeRegistry.
contract StreamPayroll {
    IERC20 public immutable token;
    PayeeRegistry public immutable registry;

    struct Stream {
        address employer;
        address payee;
        uint256 ratePerSecond; // tUSD8 base units (6 decimals) per second
        uint256 startTime;
        uint256 deposit; // total tUSD8 funded
        uint256 claimed; // total claimed by the payee
        bool cancelled;
        uint256 cancelTime;
    }

    uint256 public nextStreamId;
    mapping(uint256 => Stream) public streams;

    event StreamCreated(
        uint256 indexed streamId, address indexed employer, address indexed payee, uint256 ratePerSecond, uint256 deposit
    );
    event Claimed(uint256 indexed streamId, address indexed payee, uint256 amount);
    event ToppedUp(uint256 indexed streamId, uint256 amount, uint256 newDeposit);
    event Cancelled(uint256 indexed streamId, uint256 refunded);

    error PayeeNotConfirmed();
    error ZeroRate();
    error ZeroDuration();
    error ZeroAmount();
    error NotEmployer();
    error NotPayee();
    error NothingToClaim();
    error AlreadyCancelled();
    error NotMultipleOfRate();
    error TransferFailed();

    constructor(IERC20 _token, PayeeRegistry _registry) {
        token = _token;
        registry = _registry;
    }

    /// @notice Create a stream. Caller is the employer; funds rate*duration now.
    function createStream(address payee, uint256 ratePerSecond, uint256 durationSeconds)
        external
        returns (uint256 streamId)
    {
        if (!registry.isConfirmed(payee)) revert PayeeNotConfirmed();
        if (ratePerSecond == 0) revert ZeroRate();
        if (durationSeconds == 0) revert ZeroDuration();
        uint256 deposit = ratePerSecond * durationSeconds;
        streamId = nextStreamId++;
        streams[streamId] = Stream({
            employer: msg.sender,
            payee: payee,
            ratePerSecond: ratePerSecond,
            startTime: block.timestamp,
            deposit: deposit,
            claimed: 0,
            cancelled: false,
            cancelTime: 0
        });
        if (!token.transferFrom(msg.sender, address(this), deposit)) revert TransferFailed();
        emit StreamCreated(streamId, msg.sender, payee, ratePerSecond, deposit);
    }

    /// @notice Total accrued (claimed + claimable) up to now, frozen at cancel.
    function accruedTotal(uint256 streamId) public view returns (uint256) {
        Stream storage s = streams[streamId];
        uint256 end = s.startTime + s.deposit / s.ratePerSecond;
        uint256 effectiveNow = block.timestamp;
        if (s.cancelled && s.cancelTime < effectiveNow) effectiveNow = s.cancelTime;
        if (effectiveNow > end) effectiveNow = end;
        if (effectiveNow <= s.startTime) return 0;
        return (effectiveNow - s.startTime) * s.ratePerSecond;
    }

    /// @notice Amount the payee can claim right now.
    function claimable(uint256 streamId) public view returns (uint256) {
        Stream storage s = streams[streamId];
        uint256 total = accruedTotal(streamId);
        return total > s.claimed ? total - s.claimed : 0;
    }

    /// @notice Payee claims everything accrued so far. Reverts when zero.
    function claim(uint256 streamId) external returns (uint256 amount) {
        Stream storage s = streams[streamId];
        if (msg.sender != s.payee) revert NotPayee();
        amount = claimable(streamId);
        if (amount == 0) revert NothingToClaim();
        s.claimed += amount;
        if (!token.transfer(s.payee, amount)) revert TransferFailed();
        emit Claimed(streamId, s.payee, amount);
    }

    /// @notice Employer adds funds. Amount must be a whole multiple of the rate
    ///         so the stream end stays exact (no dust is ever stranded).
    function topUp(uint256 streamId, uint256 amount) external {
        Stream storage s = streams[streamId];
        if (msg.sender != s.employer) revert NotEmployer();
        if (s.cancelled) revert AlreadyCancelled();
        if (amount == 0) revert ZeroAmount();
        if (amount % s.ratePerSecond != 0) revert NotMultipleOfRate();
        s.deposit += amount;
        if (!token.transferFrom(msg.sender, address(this), amount)) revert TransferFailed();
        emit ToppedUp(streamId, amount, s.deposit);
    }

    /// @notice Employer cancels. Accrued salary stays claimable by the payee;
    ///         the unaccrued remainder returns to the employer (0 if fully accrued).
    function cancel(uint256 streamId) external returns (uint256 refunded) {
        Stream storage s = streams[streamId];
        if (msg.sender != s.employer) revert NotEmployer();
        if (s.cancelled) revert AlreadyCancelled();
        s.cancelled = true;
        s.cancelTime = block.timestamp;
        uint256 accrued = accruedTotal(streamId);
        refunded = s.deposit - accrued;
        if (refunded > 0) {
            if (!token.transfer(s.employer, refunded)) revert TransferFailed();
        }
        emit Cancelled(streamId, refunded);
    }

    function getStream(uint256 streamId)
        external
        view
        returns (
            address employer,
            address payee,
            uint256 ratePerSecond,
            uint256 startTime,
            uint256 deposit,
            uint256 claimed,
            bool cancelled,
            uint256 cancelTime
        )
    {
        Stream storage s = streams[streamId];
        return (
            s.employer,
            s.payee,
            s.ratePerSecond,
            s.startTime,
            s.deposit,
            s.claimed,
            s.cancelled,
            s.cancelTime
        );
    }
}
