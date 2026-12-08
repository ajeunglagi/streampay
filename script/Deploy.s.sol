// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/PayeeRegistry.sol";
import "../src/StreamPayroll.sol";
import "../src/MilestoneVesting.sol";
import "../src/IERC20.sol";

/// @notice Deploy all three payroll contracts to Aevum testnet (chain 44005).
/// @dev Usage: PRIVATE_KEY=<throwaway testnet key> forge script script/Deploy.s.sol
///      --rpc-url https://rpc-test.qday.info --broadcast
contract Deploy is Script {
    address constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(pk);
        PayeeRegistry registry = new PayeeRegistry();
        StreamPayroll payroll = new StreamPayroll(IERC20(TUSD8), registry);
        MilestoneVesting vesting = new MilestoneVesting(IERC20(TUSD8));
        vm.stopBroadcast();
        console.log("PayeeRegistry:   ", address(registry));
        console.log("StreamPayroll:   ", address(payroll));
        console.log("MilestoneVesting:", address(vesting));
        console.log("tUSD8:           ", TUSD8);
    }
}
