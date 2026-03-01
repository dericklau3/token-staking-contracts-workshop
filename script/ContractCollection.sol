// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {BaseDeployScript} from "./BaseDeployScript.sol";

import {MasterChef} from "../src/MasterChef.sol";
import {MasterChefUpgradeable} from "../src/MasterChefUpgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract ContractCollection is BaseDeployScript {

    function deployMasterChef(
        address rewardToken,
        uint256 rewardPerBlock,
        uint256 startBlock
    ) public returns (MasterChef masterChef) {
        masterChef = new MasterChef(IERC20(rewardToken), rewardPerBlock, startBlock);
        saveContract("masterChef", address(masterChef));
    }

    function deployMasterChefUpgradeable(
        address rewardToken,
        uint256 rewardPerBlock,
        uint256 startBlock
    ) public returns (MasterChefUpgradeable masterChefUpgradeable) {
        MasterChefUpgradeable impl = new MasterChefUpgradeable();
        saveContract("masterChefUpgradeableImpl", address(impl));

        bytes memory data =
            abi.encodeWithSignature("initialize(address,uint256,uint256)", rewardToken, rewardPerBlock, startBlock);

        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), data);
        masterChefUpgradeable = MasterChefUpgradeable(address(proxy));
        saveContract("masterChefUpgradeable", address(proxy));
    }

    function upgradeMasterChefUpgradeable() public {
        MasterChefUpgradeable newImpl = new MasterChefUpgradeable();
        saveContract("masterChefUpgradeableImpl", address(newImpl));

        address proxyAddr = getContractAddress("masterChefUpgradeable");
        MasterChefUpgradeable(proxyAddr).upgradeToAndCall(address(newImpl), new bytes(0));
    }
}
