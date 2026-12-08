// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/PayeeRegistry.sol";

contract PayeeRegistryTest is Test {
    PayeeRegistry registry;
    address employer = address(0xE111);
    address other = address(0x0B);
    address payee = address(0x1234);

    function setUp() public {
        registry = new PayeeRegistry();
    }

    function testConfirmSetsConfirmed() public {
        vm.prank(employer);
        registry.confirmPayee(payee, "Nisa Agent");
        assertTrue(registry.isConfirmed(payee));
        (string memory name, address by, uint256 at, bool confirmed) = registry.payeeInfo(payee);
        assertEq(name, "Nisa Agent");
        assertEq(by, employer);
        assertEq(at, block.timestamp);
        assertTrue(confirmed);
    }

    function testConfirmEmptyNameReverts() public {
        vm.prank(employer);
        vm.expectRevert(PayeeRegistry.EmptyName.selector);
        registry.confirmPayee(payee, "");
    }

    function testConfirmZeroAddressReverts() public {
        vm.prank(employer);
        vm.expectRevert(PayeeRegistry.ZeroAddress.selector);
        registry.confirmPayee(address(0), "Nobody");
    }

    function testRevokeByRegistrarClears() public {
        vm.prank(employer);
        registry.confirmPayee(payee, "Nisa Agent");
        vm.prank(employer);
        registry.revokePayee(payee);
        assertFalse(registry.isConfirmed(payee));
    }

    function testRevokeByNonRegistrarReverts() public {
        vm.prank(employer);
        registry.confirmPayee(payee, "Nisa Agent");
        vm.prank(other);
        vm.expectRevert(PayeeRegistry.NotRegistrar.selector);
        registry.revokePayee(payee);
    }

    function testRevokeUnregisteredReverts() public {
        // nobody registered this payee, so registeredBy is address(0)
        vm.prank(other);
        vm.expectRevert(PayeeRegistry.NotRegistrar.selector);
        registry.revokePayee(payee);
    }

    function testReconfirmAfterRevokeWorks() public {
        vm.prank(employer);
        registry.confirmPayee(payee, "Nisa Agent");
        vm.prank(employer);
        registry.revokePayee(payee);
        assertFalse(registry.isConfirmed(payee));
        vm.prank(other);
        registry.confirmPayee(payee, "Nisa Agent v2");
        assertTrue(registry.isConfirmed(payee));
        (, address by,,) = registry.payeeInfo(payee);
        assertEq(by, other);
    }

    function testUnregisteredIsNotConfirmed() public view {
        assertFalse(registry.isConfirmed(payee));
    }
}
