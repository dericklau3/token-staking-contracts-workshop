// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";

import {MasterChefUpgradeable} from "../src/MasterChefUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockERC20U is ERC20 {
    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MasterChefUpgradeableV2 is MasterChefUpgradeable {
    function version() external pure returns (uint256) {
        return 2;
    }
}

contract MasterChefUpgradeableTest is Test {
    MockERC20U rewardToken;
    MockERC20U lpToken;
    MasterChefUpgradeable masterChef;

    address alice = makeAddr("alice");
    uint256 rewardPerBlock = 1e18;
    uint256 constant PID = 0;

    function setUp() public {
        rewardToken = new MockERC20U("Reward Token", "RWD");
        lpToken = new MockERC20U("LP Token", "LPT");

        MasterChefUpgradeable impl = new MasterChefUpgradeable();
        bytes memory initData = abi.encodeWithSelector(
            MasterChefUpgradeable.initialize.selector, IERC20(address(rewardToken)), rewardPerBlock, block.number
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        masterChef = MasterChefUpgradeable(address(proxy));

        masterChef.add(100, IERC20(address(lpToken)), false);

        rewardToken.mint(address(masterChef), 1_000_000e18);
        lpToken.mint(alice, 1_000e18);
        vm.prank(alice);
        lpToken.approve(address(masterChef), type(uint256).max);
    }

    function test_InitializeStateViaProxy() public view {
        assertEq(masterChef.owner(), address(this));
        assertEq(address(masterChef.rewardToken()), address(rewardToken));
        assertEq(masterChef.rewardPerBlock(), rewardPerBlock);
        assertEq(masterChef.totalAllocPoint(), 100);
        assertEq(masterChef.poolLength(), 1);
    }

    function test_Initialize_RevertWhenCalledTwice() public {
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        masterChef.initialize(IERC20(address(rewardToken)), rewardPerBlock, block.number);
    }

    function test_Upgrade_OnlyOwner() public {
        MasterChefUpgradeableV2 newImpl = new MasterChefUpgradeableV2();

        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, alice)
        );
        masterChef.upgradeToAndCall(address(newImpl), new bytes(0));
    }

    function test_Upgrade_PreservesState() public {
        vm.prank(alice);
        masterChef.deposit(PID, 100e18);
        vm.roll(block.number + 7);

        (uint256 stakedBefore, uint256 debtBefore) = masterChef.userInfo(PID, alice);
        uint256 totalAllocPointBefore = masterChef.totalAllocPoint();
        uint256 rewardPerBlockBefore = masterChef.rewardPerBlock();
        uint256 startBlockBefore = masterChef.startBlock();
        address ownerBefore = masterChef.owner();

        MasterChefUpgradeableV2 newImpl = new MasterChefUpgradeableV2();
        masterChef.upgradeToAndCall(address(newImpl), new bytes(0));

        MasterChefUpgradeableV2 upgraded = MasterChefUpgradeableV2(address(masterChef));
        (uint256 stakedAfter, uint256 debtAfter) = upgraded.userInfo(PID, alice);

        assertEq(upgraded.version(), 2);
        assertEq(upgraded.owner(), ownerBefore);
        assertEq(upgraded.totalAllocPoint(), totalAllocPointBefore);
        assertEq(upgraded.rewardPerBlock(), rewardPerBlockBefore);
        assertEq(upgraded.startBlock(), startBlockBefore);
        assertEq(stakedAfter, stakedBefore);
        assertEq(debtAfter, debtBefore);
        assertEq(upgraded.poolLength(), 1);
    }

    function test_Upgrade_ThenWithdrawStillWorks() public {
        vm.prank(alice);
        masterChef.deposit(PID, 100e18);
        vm.roll(block.number + 10);

        MasterChefUpgradeableV2 newImpl = new MasterChefUpgradeableV2();
        masterChef.upgradeToAndCall(address(newImpl), new bytes(0));

        uint256 rewardBefore = rewardToken.balanceOf(alice);
        vm.prank(alice);
        masterChef.withdraw(PID, 0);
        uint256 rewardAfter = rewardToken.balanceOf(alice);

        assertEq(rewardAfter - rewardBefore, 10 * rewardPerBlock);
    }
}
