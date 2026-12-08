// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PayeeRegistry — Confirmation of Payee for Aevum payroll.
/// @notice An employer confirms a payee (name + address pair) on-chain.
///         StreamPayroll refuses to start a stream for an unconfirmed payee,
///         so the first payment can never go to a mistyped address.
contract PayeeRegistry {
    struct Payee {
        string name;
        address registeredBy;
        uint256 registeredAt;
        bool confirmed;
    }

    mapping(address => Payee) private _payees;

    event PayeeConfirmed(address indexed payee, string name, address indexed registeredBy);
    event PayeeRevoked(address indexed payee, address indexed revokedBy);

    error ZeroAddress();
    error EmptyName();
    error NotRegistrar();

    /// @notice Confirm a payee name/address pair. Callable by any employer;
    ///         the caller is recorded as the registrar.
    function confirmPayee(address payee, string calldata name) external {
        if (payee == address(0)) revert ZeroAddress();
        if (bytes(name).length == 0) revert EmptyName();
        _payees[payee] = Payee({
            name: name,
            registeredBy: msg.sender,
            registeredAt: block.timestamp,
            confirmed: true
        });
        emit PayeeConfirmed(payee, name, msg.sender);
    }

    /// @notice Revoke a confirmation. Only the employer who registered it.
    function revokePayee(address payee) external {
        Payee storage p = _payees[payee];
        if (p.registeredBy != msg.sender) revert NotRegistrar();
        p.confirmed = false;
        emit PayeeRevoked(payee, msg.sender);
    }

    function isConfirmed(address payee) external view returns (bool) {
        return _payees[payee].confirmed;
    }

    function payeeInfo(address payee)
        external
        view
        returns (string memory name, address registeredBy, uint256 registeredAt, bool confirmed)
    {
        Payee storage p = _payees[payee];
        return (p.name, p.registeredBy, p.registeredAt, p.confirmed);
    }
}
