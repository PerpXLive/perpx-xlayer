// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PoolManager} from "v4-core/PoolManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {ModifyLiquidityParams, SwapParams} from "v4-core/types/PoolOperation.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {PoolSwapTest} from "v4-core/test/PoolSwapTest.sol";
import {PoolModifyLiquidityTest} from "v4-core/test/PoolModifyLiquidityTest.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {PerpXHook} from "../src/PerpXHook.sol";
import {IAggregator} from "../src/PriceHistory.sol";
import {TestFeed, TestToken} from "./Mocks.sol";

contract HookTest is Test {
    TestToken usd;
    TestToken btc;
    TestFeed feed;
    PerpXEngine e;
    IPoolManager m;
    PerpXHook hook;
    PoolSwapTest swapper;
    PoolKey key;
    // beforeInitialize | beforeSwap | afterSwap
    uint160 constant FLAGS = 1 << 13 | 1 << 7 | 1 << 6;

    function setUp() public virtual {
        vm.warp(1_800_000_000);
        _build(new PoolManager(address(this)), new TestFeed(50_000e8));
    }

    function _build(IPoolManager m_, TestFeed f) internal {
        m = m_;
        feed = f;
        usd = new TestToken("USD", "USD", 6);
        btc = new TestToken("BTC", "BTC", 8);
        e = new PerpXEngine(new QuantumLock(usd), IAggregator(address(f)), address(this), 6, 5e6, type(uint128).max, false);
        address at = address(uint160(0x9999 << 144) | FLAGS);
        deployCodeTo("PerpXHook.sol:PerpXHook", abi.encode(m, e, address(btc)), at);
        hook = PerpXHook(at);
        swapper = new PoolSwapTest(m);
        PoolModifyLiquidityTest lp = new PoolModifyLiquidityTest(m);
        (address a, address b) = address(usd) < address(btc) ? (address(usd), address(btc)) : (address(btc), address(usd));
        key = PoolKey(Currency.wrap(a), Currency.wrap(b), 0x800000, 60, IHooks(at));
        m.initialize(key, 1 << 96);
        for (uint256 i; i < 2; ++i) {
            TestToken t = i == 0 ? usd : btc;
            t.mint(address(this), 1e30);
            t.approve(address(lp), type(uint256).max);
            t.approve(address(swapper), type(uint256).max);
            t.approve(address(e), type(uint256).max);
        }
        lp.modifyLiquidity(key, ModifyLiquidityParams(-6000, 6000, 1e18, 0), "");
        e.deposit(100_000e6, 0);
    }

    /// Swaps 1e12 in and returns what came out.
    function _swap(bool buyBtc) internal returns (uint256) {
        bool z = buyBtc == (Currency.unwrap(key.currency1) == address(btc));
        BalanceDelta d = swapper.swap(
            key,
            SwapParams(z, -1e12, z ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1),
            PoolSwapTest.TestSettings(false, false),
            ""
        );
        return uint256(int256(z ? d.amount1() : d.amount0()));
    }

    function test_swap_is_a_measurement() public {
        uint64 n = e.count();
        feed.post(49_000e8);
        feed.post(48_000e8);
        _swap(true);
        assertEq(e.count(), n + 2);
        assertEq(e.priceAt(n + 1), 48_000e8);
    }

    function test_swap_price_never_reaches_the_engine() public {
        uint256 id = e.open(PerpXEngine.Side.Long, 100e6, 20);
        feed.post(50_000e8);
        _swap(true);
        uint256 v = e.valueOf(id);
        for (uint256 i; i < 5; ++i) {
            bool z = true;
            swapper.swap(
                key, SwapParams(z, -1e24, TickMath.getSqrtPriceAtTick(-5000)), PoolSwapTest.TestSettings(false, false), ""
            );
            z = false;
            swapper.swap(
                key, SwapParams(z, -1e24, TickMath.getSqrtPriceAtTick(5000)), PoolSwapTest.TestSettings(false, false), ""
            );
        }
        assertEq(e.valueOf(id), v);
    }

    function test_crowded_direction_pays_more() public {
        uint256 s = vm.snapshotState();
        uint256 calmBuy = _swap(true);
        vm.revertToState(s);
        uint256 calmSell = _swap(false);
        vm.revertToState(s);
        e.open(PerpXEngine.Side.Long, 100e6, 20); // g = 1, all longs
        s = vm.snapshotState();
        assertApproxEqRel(_swap(true), calmBuy * 9970 / 9995, 1e12);
        vm.revertToState(s);
        assertEq(_swap(false), calmSell);
    }

    function test_broken_feed_does_not_stop_swaps() public {
        feed.setBroken(true);
        assertGt(_swap(true), 0);
    }

    function test_only_the_manager_and_the_right_pool() public {
        vm.expectRevert(PerpXHook.NotManager.selector);
        hook.afterSwap(address(this), key, SwapParams(true, 1, 1), BalanceDelta.wrap(0), "");
        PoolKey memory k = key;
        k.fee = 3000;
        vm.expectRevert();
        m.initialize(k, 1 << 96);
        k = key;
        k.currency0 = Currency.wrap(address(0));
        vm.expectRevert();
        m.initialize(k, 1 << 96);
    }

    function test_measurement_gas() public {
        _swap(true);
        uint256 g = gasleft();
        _swap(true);
        uint256 quiet = g - gasleft();
        for (int256 i; i < 3; ++i) feed.post(49_000e8 + i);
        g = gasleft();
        _swap(true);
        emit log_named_uint("swap, nothing to measure", quiet);
        emit log_named_uint("swap, three rounds to measure", g - gasleft());
        assertEq(e.count(), 4);
    }
}
