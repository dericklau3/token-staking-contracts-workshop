## Deployment Tutorial

```
# 1. install dependcies
forge install

# 2. write configuration
cp .env.example .env

# 3. deploy contract
forge script script/MasterChef.s.sol:MasterChefScript --rpc-url bsctest --broadcast

forge script script/MasterChefUpgradeable.s.sol:MasterChefUpgradeableScript --rpc-url bsctest --broadcast
```