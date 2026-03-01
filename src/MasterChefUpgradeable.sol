// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts/proxy/utils/UUPSUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title MasterChefUpgradeable
 * @notice UUPS-upgradeable MasterChef variant.
 */
contract MasterChefUpgradeable is
    Initializable,
    OwnableUpgradeable,
    ReentrancyGuardTransient,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;

    struct UserInfo {
        uint256 amount;
        uint256 rewardDebt;
    }

    struct PoolInfo {
        IERC20 lpToken;
        uint256 allocPoint;
        uint256 lastRewardBlock;
        uint256 accRewardPerShare;
    }

    error InvalidAddress();
    error InvalidPool();
    error InsufficientStake();

    event Deposit(address indexed user, uint256 indexed pid, uint256 amount);
    event Withdraw(address indexed user, uint256 indexed pid, uint256 amount);
    event EmergencyWithdraw(address indexed user, uint256 indexed pid, uint256 amount);
    event Harvest(address indexed user, uint256 indexed pid, uint256 amount);
    event AddPool(uint256 indexed pid, address indexed lpToken, uint256 allocPoint);
    event SetPool(uint256 indexed pid, uint256 allocPoint);
    event UpdateEmissionRate(uint256 oldRewardPerBlock, uint256 newRewardPerBlock);

    IERC20 public rewardToken;
    uint256 public rewardPerBlock;
    uint256 public totalAllocPoint;
    uint256 public startBlock;

    uint256 private constant ACC_REWARD_PRECISION = 1e12;

    PoolInfo[] public poolInfo;
    mapping(uint256 => mapping(address => UserInfo)) public userInfo;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(IERC20 rewardToken_, uint256 rewardPerBlock_, uint256 startBlock_) external initializer {
        require(address(rewardToken_) != address(0), InvalidAddress());

        __Ownable_init(msg.sender);

        rewardToken = rewardToken_;
        rewardPerBlock = rewardPerBlock_;
        startBlock = startBlock_;
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    modifier validPid(uint256 pid) {
        require(pid < poolInfo.length, InvalidPool());
        _;
    }

    function poolLength() external view returns (uint256) {
        return poolInfo.length;
    }

    function add(uint256 allocPoint, IERC20 lpToken, bool withUpdate) external onlyOwner {
        require(address(lpToken) != address(0), InvalidAddress());

        if (withUpdate) {
            massUpdatePools();
        }

        uint256 lastRewardBlock = block.number > startBlock ? block.number : startBlock;
        totalAllocPoint += allocPoint;

        poolInfo.push(
            PoolInfo({
                lpToken: lpToken,
                allocPoint: allocPoint,
                lastRewardBlock: lastRewardBlock,
                accRewardPerShare: 0
            })
        );

        emit AddPool(poolInfo.length - 1, address(lpToken), allocPoint);
    }

    function set(uint256 pid, uint256 allocPoint, bool withUpdate) external onlyOwner validPid(pid) {
        if (withUpdate) {
            massUpdatePools();
        }

        PoolInfo storage pool = poolInfo[pid];
        totalAllocPoint = totalAllocPoint - pool.allocPoint + allocPoint;
        pool.allocPoint = allocPoint;

        emit SetPool(pid, allocPoint);
    }

    function pendingReward(uint256 pid, address user) external view validPid(pid) returns (uint256) {
        PoolInfo memory pool = poolInfo[pid];
        UserInfo memory info = userInfo[pid][user];

        uint256 accRewardPerShare = pool.accRewardPerShare;
        uint256 lpSupply = pool.lpToken.balanceOf(address(this));

        if (block.number > pool.lastRewardBlock && lpSupply != 0 && pool.allocPoint != 0 && totalAllocPoint != 0) {
            uint256 multiplier = block.number - pool.lastRewardBlock;
            uint256 reward = (multiplier * rewardPerBlock * pool.allocPoint) / totalAllocPoint;
            accRewardPerShare += (reward * ACC_REWARD_PRECISION) / lpSupply;
        }

        return (info.amount * accRewardPerShare) / ACC_REWARD_PRECISION - info.rewardDebt;
    }

    function massUpdatePools() public {
        uint256 length = poolInfo.length;
        for (uint256 pid = 0; pid < length; ++pid) {
            updatePool(pid);
        }
    }

    function updatePool(uint256 pid) public validPid(pid) {
        PoolInfo memory pool = poolInfo[pid];

        if (block.number <= pool.lastRewardBlock) {
            return;
        }

        uint256 lpSupply = pool.lpToken.balanceOf(address(this));
        if (lpSupply == 0 || pool.allocPoint == 0 || totalAllocPoint == 0) {
            pool.lastRewardBlock = block.number;
            poolInfo[pid] = pool;
            return;
        }

        uint256 multiplier = block.number - pool.lastRewardBlock;
        uint256 reward = (multiplier * rewardPerBlock * pool.allocPoint) / totalAllocPoint;

        pool.accRewardPerShare += (reward * ACC_REWARD_PRECISION) / lpSupply;
        pool.lastRewardBlock = block.number;
        poolInfo[pid] = pool;
    }

    function deposit(uint256 pid, uint256 amount) external nonReentrant validPid(pid) {
        PoolInfo storage pool = poolInfo[pid];
        UserInfo storage user = userInfo[pid][msg.sender];

        updatePool(pid);

        if (user.amount > 0) {
            uint256 pending = (user.amount * pool.accRewardPerShare) / ACC_REWARD_PRECISION - user.rewardDebt;
            _payReward(msg.sender, pid, pending);
        }

        if (amount > 0) {
            pool.lpToken.safeTransferFrom(msg.sender, address(this), amount);
            user.amount += amount;
        }

        user.rewardDebt = (user.amount * pool.accRewardPerShare) / ACC_REWARD_PRECISION;
        emit Deposit(msg.sender, pid, amount);
    }

    function withdraw(uint256 pid, uint256 amount) external nonReentrant validPid(pid) {
        PoolInfo storage pool = poolInfo[pid];
        UserInfo storage user = userInfo[pid][msg.sender];

        require(user.amount >= amount, InsufficientStake());

        updatePool(pid);

        uint256 pending = (user.amount * pool.accRewardPerShare) / ACC_REWARD_PRECISION - user.rewardDebt;
        _payReward(msg.sender, pid, pending);

        user.amount -= amount;
        user.rewardDebt = (user.amount * pool.accRewardPerShare) / ACC_REWARD_PRECISION;
        pool.lpToken.safeTransfer(msg.sender, amount);
        emit Withdraw(msg.sender, pid, amount);
    }

    function emergencyWithdraw(uint256 pid) external nonReentrant validPid(pid) {
        PoolInfo storage pool = poolInfo[pid];
        UserInfo storage user = userInfo[pid][msg.sender];

        uint256 amount = user.amount;
        user.amount = 0;
        user.rewardDebt = 0;

        pool.lpToken.safeTransfer(msg.sender, amount);
        emit EmergencyWithdraw(msg.sender, pid, amount);
    }

    function updateEmissionRate(uint256 newRewardPerBlock, bool withUpdate) external onlyOwner {
        if (withUpdate) {
            massUpdatePools();
        }

        emit UpdateEmissionRate(rewardPerBlock, newRewardPerBlock);
        rewardPerBlock = newRewardPerBlock;
    }

    function _payReward(address to, uint256 pid, uint256 pending) internal {
        if (pending == 0) {
            return;
        }

        uint256 balance = rewardToken.balanceOf(address(this));
        uint256 paid = pending > balance ? balance : pending;

        if (paid > 0) {
            rewardToken.safeTransfer(to, paid);
            emit Harvest(to, pid, paid);
        }
    }
}
