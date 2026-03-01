// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import "./ContractCollection.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MasterChefUpgradeableScript is ContractCollection {
    uint256 privatekey = vm.envUint("PRIVATEKEY");

    function run() public {
        vm.startBroadcast(privatekey);

        Config memory cfg = _getConfig();

        MasterChefUpgradeable masterChefUpgradeable =
            deployMasterChefUpgradeable(cfg.rewardToken, cfg.rewardPerBlock, cfg.startBlock);
        masterChefUpgradeable.add(100, IERC20(cfg.weth), true);

        vm.stopBroadcast();
    }

    function runUpgrade() public {
        vm.startBroadcast(privatekey);
        upgradeMasterChefUpgradeable();
        vm.stopBroadcast();
    }
}
