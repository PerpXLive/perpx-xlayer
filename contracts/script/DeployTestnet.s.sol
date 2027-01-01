// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {PoolManager} from "v4-core/PoolManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {PoolSwapTest} from "v4-core/test/PoolSwapTest.sol";
import {PoolModifyLiquidityTest} from "v4-core/test/PoolModifyLiquidityTest.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {PerpXHook} from "../src/PerpXHook.sol";
import {IAggregator} from "../src/PriceHistory.sol";
import {TestFeed, TestToken} from "../test/Mocks.sol";

/// Deploys PerpX with test money, a test feed and its own Uniswap v4, none of which exist on X Layer testnet.
contract DeployTestnet is Script {
    address constant FACTORY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    uint160 constant FLAGS = 1 << 13 | 1 << 7 | 1 << 6; // beforeInitialize, beforeSwap, afterSwap

    TestToken usd;
    TestToken btc;
    TestFeed feed;
    IPoolManager manager;
    PerpXEngine engine;
    PerpXHook hook;

    function run() external {
        require(block.chainid == 1952 || block.chainid == 31337, "testnet only");
        int256 price = vm.envOr("BTC_PRICE", int256(50_000e8));
        vm.startBroadcast();
        (, address me,) = vm.readCallers();
        usd = new TestToken("Test USDT0", "tUSDT0", 6);
        btc = new TestToken("Test BTC", "tBTC", 8);
        feed = new TestFeed(price);
        manager = new PoolManager(me);
        engine = new PerpXEngine(new QuantumLock(usd), IAggregator(address(feed)), me, 6, 5e6, type(uint128).max, false);

        bytes memory args = abi.encode(manager, engine, address(btc));
        bytes32 codeHash = keccak256(abi.encodePacked(type(PerpXHook).creationCode, args));
        uint256 salt;
        while (uint160(vm.computeCreate2Address(bytes32(salt), codeHash, FACTORY)) & 0x3fff != FLAGS) ++salt;
        hook = new PerpXHook{salt: bytes32(salt)}(manager, engine, address(btc));

        bool btcFirst = address(btc) < address(usd);
        PoolKey memory key = PoolKey(
            Currency.wrap(btcFirst ? address(btc) : address(usd)),
            Currency.wrap(btcFirst ? address(usd) : address(btc)),
            LPFeeLibrary.DYNAMIC_FEE_FLAG,
            60,
            IHooks(address(hook))
        );
        // One tBTC unit (1e-8) is worth price / 1e10 tUSDT0 units (1e-6).
        uint256 ratio = btcFirst ? uint256(price) * 1e8 : 1e28 / uint256(price); // scaled by 1e18
        manager.initialize(key, uint160(Math.sqrt(ratio) * 2 ** 96 / 1e9));

        PoolSwapTest swapper = new PoolSwapTest(manager);
        _fund(key, me);
        usd.approve(address(engine), type(uint256).max);
        engine.deposit(1_000_000e6, 0);
        vm.stopBroadcast();

        console2.log("tUSDT0  ", address(usd));
        console2.log("tBTC    ", address(btc));
        console2.log("feed    ", address(feed));
        console2.log("manager ", address(manager));
        console2.log("engine  ", address(engine));
        console2.log("lock    ", address(engine.lock()));
        console2.log("hook    ", address(hook));
        console2.log("swapper ", address(swapper));
    }

    /// About $4.5m of test money on each side of the pool.
    function _fund(PoolKey memory key, address me) private {
        PoolModifyLiquidityTest lp = new PoolModifyLiquidityTest(manager);
        usd.mint(me, 20_000_000e6);
        btc.mint(me, 1_000e8);
        usd.approve(address(lp), type(uint256).max);
        btc.approve(address(lp), type(uint256).max);
        lp.modifyLiquidity(key, ModifyLiquidityParams(-887220, 887220, 2e11, 0), "");
    }
}
