// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";

import {MasterChef} from "../src/MasterChef.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MasterChefTest is Test {
    MockERC20 rewardToken;
    MockERC20 lpToken;
    MasterChef masterChef;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 rewardPerBlock = 1e18;
    uint256 constant PID = 0;

    function setUp() public {
        rewardToken = new MockERC20("Reward Token", "RWD");
        lpToken = new MockERC20("LP Token", "LPT");

        masterChef = new MasterChef(IERC20(address(rewardToken)), rewardPerBlock, block.number);
        masterChef.add(100, IERC20(address(lpToken)), false);

        rewardToken.mint(address(masterChef), 1_000_000e18);
        lpToken.mint(alice, 1_000e18);
        lpToken.mint(bob, 1_000e18);

        vm.prank(alice);
        lpToken.approve(address(masterChef), type(uint256).max);

        vm.prank(bob);
        lpToken.approve(address(masterChef), type(uint256).max);
    }

    function test_InitializeState() public view {
        assertEq(masterChef.owner(), address(this));
        assertEq(address(masterChef.rewardToken()), address(rewardToken));
        assertEq(masterChef.rewardPerBlock(), rewardPerBlock);
        assertEq(masterChef.totalAllocPoint(), 100);
        assertEq(masterChef.poolLength(), 1);
    }

    function test_Constructor_RevertIfRewardTokenZero() public {
        vm.expectRevert(MasterChef.InvalidAddress.selector);
        new MasterChef(IERC20(address(0)), rewardPerBlock, block.number);
    }

    function test_Add_RevertIfNotOwner() public {
        MockERC20 lp2 = new MockERC20("LP2", "LP2");

        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice)
        );
        masterChef.add(10, IERC20(address(lp2)), false);
    }

    function test_Add_RevertIfLpTokenZero() public {
        vm.expectRevert(MasterChef.InvalidAddress.selector);
        masterChef.add(10, IERC20(address(0)), false);
    }

    function test_Set_UpdatesAllocPointAndTotalAllocPoint() public {
        MockERC20 lp2 = new MockERC20("LP2", "LP2");
        masterChef.add(100, IERC20(address(lp2)), false);

        assertEq(masterChef.totalAllocPoint(), 200);

        masterChef.set(1, 40, false);

        (, uint256 allocPoint,,) = masterChef.poolInfo(1);
        assertEq(allocPoint, 40);
        assertEq(masterChef.totalAllocPoint(), 140);
    }

    function test_DepositAndWithdrawZero_HarvestsRewards() public {
        uint256 amount = 100e18;

        vm.prank(alice);
        masterChef.deposit(PID, amount);

        uint256 depositBlock = block.number;
        vm.roll(depositBlock + 10);

        uint256 rewardBefore = rewardToken.balanceOf(alice);
        vm.prank(alice);
        masterChef.withdraw(PID, 0);
        uint256 rewardAfter = rewardToken.balanceOf(alice);

        assertEq(rewardAfter - rewardBefore, 10 * rewardPerBlock);
    }

    function test_Withdraw_TransfersStakeAndReward() public {
        uint256 amount = 100e18;
        uint256 withdrawAmount = 40e18;

        vm.prank(alice);
        masterChef.deposit(PID, amount);

        vm.roll(block.number + 5);

        uint256 lpBefore = lpToken.balanceOf(alice);
        uint256 rewardBefore = rewardToken.balanceOf(alice);

        vm.prank(alice);
        masterChef.withdraw(PID, withdrawAmount);

        (uint256 staked, uint256 rewardDebt) = masterChef.userInfo(PID, alice);

        assertEq(staked, amount - withdrawAmount);
        assertTrue(rewardDebt > 0);
        assertEq(lpToken.balanceOf(alice), lpBefore + withdrawAmount);
        assertEq(rewardToken.balanceOf(alice) - rewardBefore, 5 * rewardPerBlock);
    }

    function test_Withdraw_RevertIfInsufficientStake() public {
        vm.prank(alice);
        vm.expectRevert(MasterChef.InsufficientStake.selector);
        masterChef.withdraw(PID, 1);
    }

    function test_EmergencyWithdraw_ResetsUserAndReturnsLP() public {
        uint256 amount = 50e18;

        vm.prank(alice);
        masterChef.deposit(PID, amount);

        vm.roll(block.number + 8);

        uint256 rewardBefore = rewardToken.balanceOf(alice);
        uint256 lpBefore = lpToken.balanceOf(alice);

        vm.prank(alice);
        masterChef.emergencyWithdraw(PID);

        (uint256 staked, uint256 debt) = masterChef.userInfo(PID, alice);

        assertEq(staked, 0);
        assertEq(debt, 0);
        assertEq(lpToken.balanceOf(alice), lpBefore + amount);
        assertEq(rewardToken.balanceOf(alice), rewardBefore);
    }

    function test_PendingReward_ReturnsExpectedAmount() public {
        vm.prank(alice);
        masterChef.deposit(PID, 100e18);

        uint256 fromBlock = block.number;
        vm.roll(fromBlock + 7);

        uint256 pending = masterChef.pendingReward(PID, alice);
        assertEq(pending, 7 * rewardPerBlock);
    }

    function test_UpdateEmissionRate_OnlyOwner() public {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice)
        );
        masterChef.updateEmissionRate(2e18, false);
    }

    function test_UpdateEmissionRate_UpdatesValue() public {
        masterChef.updateEmissionRate(3e18, false);
        assertEq(masterChef.rewardPerBlock(), 3e18);
    }

    function test_InvalidPid_Reverts() public {
        vm.expectRevert(MasterChef.InvalidPool.selector);
        masterChef.pendingReward(1, alice);

        vm.prank(alice);
        vm.expectRevert(MasterChef.InvalidPool.selector);
        masterChef.deposit(1, 1);
    }
}
