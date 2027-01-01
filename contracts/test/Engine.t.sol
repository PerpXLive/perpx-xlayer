// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {IAggregator, PriceHistory} from "../src/PriceHistory.sol";
import {TestFeed, TestToken} from "./Mocks.sol";

contract EngineTest is Test {
    TestToken usd;
    TestFeed feed;
    PerpXEngine e;
    address lp = address(0x11);
    address bob = address(0xB0B);
    address eve = address(0xE7E);
    uint256 constant M = 100e6;
    int256 constant P = 50_000e8;

    function setUp() public {
        vm.warp(1_800_000_000);
        usd = new TestToken("USD", "USD", 6);
        feed = new TestFeed(P);
        e = new PerpXEngine(new QuantumLock(usd), IAggregator(address(feed)), address(this), 6, 5e6, type(uint128).max, false);
        address[3] memory who = [lp, bob, eve];
        for (uint256 i; i < 3; ++i) {
            usd.mint(who[i], 1e15);
            vm.prank(who[i]);
            usd.approve(address(e), type(uint256).max);
        }
        vm.prank(lp);
        e.deposit(100_000e6, 0);
    }

    function _post(int256 p) internal {
        vm.warp(block.timestamp + 1);
        feed.post(p);
    }

    function _open(PerpXEngine.Side s, uint256 lev) internal returns (uint256 id) {
        vm.prank(bob);
        id = e.open(s, M, lev);
        _post(P);
        e.sync(9);
    }

    function _close(uint256 id, int256 p) internal returns (uint256) {
        vm.prank(bob);
        e.close(id);
        _post(p);
        return e.settle(id);
    }

    function _slide(int256 a, int256 b) internal {
        // 0.1% steps, like a feed that updates often
        int256 p = a;
        while (p != b) {
            p = a > b ? p * 999 / 1000 : p * 1001 / 1000;
            if (a > b ? p < b : p > b) p = b;
            _post(p);
        }
        while (!e.sync(64)) {}
    }

    // value and fees

    function test_winning_long_keeps_full_size() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        // +6% at 20x is +120%. Fees on $2,000 are 0.05% to close plus a second of holding.
        assertApproxEqAbs(_close(id, P * 106 / 100), 220e6 - 1e6, 100);
    }

    function test_losing_long_is_trimmed_not_liquidated() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        _slide(P, P * 94 / 100);
        assertApproxEqAbs(e.valueOf(id), 29.01e6 - 1e6, 0.05e6); // 0.94^20 = 29.0%
        _slide(P * 94 / 100, P);
        assertApproxEqAbs(e.valueOf(id), 66.04e6 - 1e6, 0.05e6);
    }

    function test_both_wins_either_way_and_loses_on_round_trip() public {
        uint256 id = _open(PerpXEngine.Side.Both, 20);
        uint256 s = vm.snapshotState();
        _slide(P, P * 106 / 100);
        assertApproxEqAbs(e.valueOf(id), 125.6e6 - 1e6, 0.1e6);
        _slide(P * 106 / 100, P);
        assertApproxEqAbs(e.valueOf(id), 83.2e6 - 1e6, 0.1e6);
        vm.revertToState(s);
        _slide(P, P * 94 / 100);
        assertApproxEqAbs(e.valueOf(id), 124.5e6 - 1e6, 0.1e6);
    }

    function test_payout_is_capped_at_five_times_margin() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        assertApproxEqAbs(_close(id, P * 2), 500e6 - 1e6, 100);
    }

    function test_crash_to_almost_nothing_pays_zero() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        assertEq(_close(id, 1), 0);
        assertEq(e.locked(), 0);
    }

    function test_holding_fee() public {
        uint256 id = _open(PerpXEngine.Side.Both, 20);
        vm.warp(block.timestamp + 10 days);
        // 0.1% of $2,000 for 10 days, plus 0.05% to close
        assertApproxEqAbs(_close(id, P), 100e6 - 20e6 - 1e6, 100);
    }

    function test_crowd_fee_hits_only_the_heavy_side() public {
        uint256 a = _open(PerpXEngine.Side.Long, 20);
        uint256 b = _open(PerpXEngine.Side.Long, 20);
        uint256 c = _open(PerpXEngine.Side.Short, 20);
        vm.warp(block.timestamp + 9 days);
        uint256 paidLong = _close(a, P);
        uint256 paidShort = _close(c, P);
        assertApproxEqAbs(paidShort - paidLong, 6e6, 0.01e6); // g = 1/3: 0.0333% a day on $2,000 for 9 days
        _close(b, P);
        (uint256 g,) = e.imbalance();
        assertEq(g, 0);
    }

    // orders

    function test_fills_only_at_rounds_after_the_order() public {
        _post(P * 110 / 100); // the market has already moved, but nobody has synced
        vm.prank(bob);
        uint256 id = e.open(PerpXEngine.Side.Long, M, 20);
        (,,, uint64 openIndex,,,,,,) = e.positions(id);
        assertEq(openIndex, 2);
        _post(P * 111 / 100);
        e.sync(9);
        assertEq(e.priceAt(openIndex), uint256(P * 111 / 100));
        vm.startPrank(bob);
        vm.expectRevert(PerpXEngine.AlreadyFilled.selector);
        e.cancel(id);
        e.close(id);
        vm.expectRevert(PerpXEngine.NotFilled.selector);
        e.settle(id);
        vm.expectRevert(PerpXEngine.AlreadyClosing.selector);
        e.close(id);
    }

    function test_late_settle_ignores_later_prices() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        vm.prank(bob);
        e.close(id);
        _post(P * 102 / 100);
        _post(P / 2);
        _post(P * 3);
        vm.warp(block.timestamp + 30 days);
        assertApproxEqAbs(e.settle(id), 140e6 - 1e6, 100);
    }

    function test_cancel_returns_everything() public {
        uint256 was = usd.balanceOf(bob);
        vm.startPrank(bob);
        uint256 id = e.open(PerpXEngine.Side.Both, M + 1, 7);
        vm.expectRevert(PerpXEngine.NotFilled.selector);
        e.close(id);
        e.cancel(id);
        vm.expectRevert(PerpXEngine.NotOwner.selector);
        e.cancel(id);
        assertEq(usd.balanceOf(bob), was);
        assertEq(e.locked() + e.longReserve() + e.shortReserve() + e.longSize() + e.shortSize(), 0);
    }

    function test_strangers_cannot_touch_a_position_but_can_settle_it() public {
        uint256 id = _open(PerpXEngine.Side.Long, 5);
        vm.prank(eve);
        vm.expectRevert(PerpXEngine.NotOwner.selector);
        e.close(id);
        vm.prank(bob);
        e.close(id);
        _post(P);
        uint256 was = usd.balanceOf(bob);
        vm.prank(eve);
        uint256 paid = e.settle(id);
        assertEq(usd.balanceOf(bob) - was, paid);
        vm.expectRevert(PerpXEngine.NotFilled.selector);
        e.settle(id);
    }

    function test_bad_orders() public {
        vm.startPrank(bob);
        vm.expectRevert(PerpXEngine.BadInput.selector);
        e.open(PerpXEngine.Side.Long, M, 21);
        vm.expectRevert(PerpXEngine.BadInput.selector);
        e.open(PerpXEngine.Side.Long, M, 1);
        vm.expectRevert(PerpXEngine.BadInput.selector);
        e.open(PerpXEngine.Side.Long, 1e6, 5);
    }

    // limits

    function test_one_sided_limit_and_pool_limit() public {
        vm.startPrank(bob);
        e.open(PerpXEngine.Side.Long, 3_700e6, 10); // reserves $14,800 of $100,000
        vm.expectRevert(PerpXEngine.TooOneSided.selector);
        e.open(PerpXEngine.Side.Long, 100e6, 10);
        e.open(PerpXEngine.Side.Short, 7_000e6, 10); // the other side is welcome
        vm.expectRevert(PerpXEngine.PoolFull.selector);
        e.open(PerpXEngine.Side.Both, 2_000e6, 10);
    }

    function test_pause_stops_opens_only() public {
        uint256 id = _open(PerpXEngine.Side.Long, 5);
        vm.prank(eve);
        vm.expectRevert(PerpXEngine.NotOwner.selector);
        e.pauseOpens(true);
        e.pauseOpens(true);
        vm.prank(bob);
        vm.expectRevert(PerpXEngine.Paused.selector);
        e.open(PerpXEngine.Side.Long, M, 5);
        assertGt(_close(id, P), 0);
        vm.prank(lp);
        e.withdraw(1e6, 0);
    }

    // pool

    function test_first_depositor_cannot_steal_by_donating() public {
        PerpXEngine n = new PerpXEngine(new QuantumLock(usd), IAggregator(address(feed)), address(this), 6, 5e6, type(uint128).max, false);
        vm.startPrank(eve);
        usd.approve(address(n), type(uint256).max);
        n.deposit(1001, 0);
        usd.transfer(address(n), 1_000e6);
        vm.stopPrank();
        vm.startPrank(bob);
        usd.approve(address(n), type(uint256).max);
        uint256 sh = n.deposit(100e6, 0);
        assertEq(n.withdraw(sh, 0), 100e6);
    }

    function test_pool_entry_and_exit_cannot_take_from_others() public {
        uint256 id = _open(PerpXEngine.Side.Long, 20);
        _post(P * 110 / 100); // traders are winning, so the pool is worth less than it looks
        vm.startPrank(eve);
        uint256 sh = e.deposit(50_000e6, 0);
        assertLe(e.withdraw(sh, 0), 50_000e6);
        vm.stopPrank();
        uint256 floor = e.poolFloor();
        _close(id, P * 110 / 100);
        assertGe(e.poolFloor(), floor);
    }

    // feed

    function test_silent_feed_for_three_days_pays_at_last_round() public {
        uint256 id = _open(PerpXEngine.Side.Long, 10);
        _post(P * 103 / 100);
        vm.prank(bob);
        e.close(id);
        vm.expectRevert(PerpXEngine.NotFilled.selector);
        e.settle(id);
        vm.warp(block.timestamp + 3 days + 1);
        assertApproxEqAbs(e.settle(id), 130e6 - 0.5e6, 100);
    }

    function test_broken_feed_cannot_trap_money() public {
        uint256 id = _open(PerpXEngine.Side.Long, 10);
        vm.prank(bob);
        uint256 pending = e.open(PerpXEngine.Side.Short, M, 10);
        feed.setBroken(true);
        vm.startPrank(bob);
        vm.expectRevert(PerpXEngine.NotSynced.selector);
        e.close(id);
        vm.warp(block.timestamp + 3 days + 1);
        e.close(id);
        e.cancel(pending);
        assertGt(e.settle(id), 95e6);
        vm.stopPrank();
        uint256 sh = e.balanceOf(lp);
        vm.prank(lp);
        e.withdraw(sh, 0);
    }

    function test_low_gas_cannot_pass_off_a_live_feed_as_dead() public {
        uint256 id = _open(PerpXEngine.Side.Long, 10);
        for (uint256 i; i < 40; ++i) _post(P * 90 / 100);
        vm.warp(block.timestamp + 3 days + 1); // nobody synced, so the engine's last round is old
        uint256 n = e.count();
        for (uint256 gas = 60_000; gas < 3_000_000; gas = gas * 105 / 100) {
            uint256 s = vm.snapshotState();
            vm.prank(bob);
            (bool ok,) = address(e).call{gas: gas}(abi.encodeCall(e.close, (id)));
            if (ok) assertEq(e.count(), n + 40);
            vm.revertToState(s);
        }
    }

    function test_new_feed_phase_and_bad_answers() public {
        _post(P + 1);
        feed.newPhase(P * 2);
        assertTrue(e.sync(9));
        assertEq(e.priceAt(e.count() - 1), uint256(P * 2));
        uint64 n = e.count();
        _post(0);
        _post(-5);
        _post(P);
        assertTrue(e.sync(9));
        assertEq(e.count(), n + 1);
    }

    // maths

    function testFuzz_range_matches_a_plain_scan(uint256 seed, uint8 len) public {
        uint256 n = uint256(len) % 150 + 2;
        uint256[] memory p = new uint256[](n);
        p[0] = uint256(P);
        for (uint256 i = 1; i < n; ++i) {
            p[i] = uint256(keccak256(abi.encode(seed, i))) % 1e13 + 1;
            _post(int256(p[i]));
        }
        while (!e.sync(64)) {}
        uint256 a = seed % n;
        uint256 b = a + (seed >> 128) % (n - a);
        uint256 lo = type(uint256).max;
        uint256 hi;
        for (uint256 i = a; i <= b; ++i) {
            if (p[i] < lo) lo = p[i];
            if (p[i] > hi) hi = p[i];
        }
        (uint256 l, uint256 h) = e.range(a, b);
        assertEq(l, lo);
        assertEq(h, hi);
    }

    /// Values from a separate Python program using exact fractions, on 400 real BTC rounds from X Layer.
    function test_matches_python_on_real_prices() public {
        string memory j = vm.readFile("test/vectors.json");
        uint256[] memory px = abi.decode(vm.parseJson(j, ".prices"), (uint256[]));
        uint256[] memory c = abi.decode(vm.parseJson(j, ".cases"), (uint256[]));
        TestFeed f = new TestFeed(int256(px[0]));
        EngineProbe q = new EngineProbe(usd, IAggregator(address(f)));
        for (uint256 i = 1; i < px.length; ++i) f.post(int256(px[i]));
        while (!q.sync(64)) {}
        assertEq(q.count(), px.length);
        for (uint256 i; i < c.length; i += 5) {
            uint256 v = q.probe(c[i], c[i + 1], c[i + 2], PerpXEngine.Side(c[i + 3]), 1e12);
            assertApproxEqAbs(v, c[i + 4], 50);
            assertLe(v, c[i + 4]); // rounds against the trader
        }
    }

    function test_private_run_is_for_the_guardian_only() public {
        TestToken t = new TestToken("T", "T", 6);
        TestFeed f = new TestFeed(50_000e8);
        PerpXEngine x = new PerpXEngine(new QuantumLock(t), IAggregator(address(f)), address(this), 6, 5e6, 5_000e6, true);
        address other = address(0xBEEF);
        t.mint(address(this), 1e12);
        t.mint(other, 1e12);
        t.approve(address(x), type(uint256).max);
        x.deposit(1_000e6, 0);
        vm.startPrank(other);
        t.approve(address(x), type(uint256).max);
        vm.expectRevert(PerpXEngine.PrivateRun.selector);
        x.deposit(100e6, 0);
        vm.expectRevert(PerpXEngine.PrivateRun.selector);
        x.open(PerpXEngine.Side.Both, 10e6, 5);
        vm.stopPrank();
        uint256 id = x.open(PerpXEngine.Side.Both, 10e6, 5);
        f.post(50_000e8);
        x.close(id);
        f.post(50_000e8);
        assertGt(x.settle(id), 0);
        x.withdraw(x.balanceOf(address(this)), 0);
    }

    function test_deposits_stop_at_the_cap() public {
        TestToken t = new TestToken("T", "T", 6);
        IAggregator f = IAggregator(address(new TestFeed(50_000e8)));
        PerpXEngine x = new PerpXEngine(new QuantumLock(t), f, address(this), 6, 5e6, 5_000e6, false);
        t.mint(address(this), 1e12);
        t.approve(address(x), type(uint256).max);
        x.deposit(5_000e6, 0);
        vm.expectRevert(PerpXEngine.DepositsFull.selector);
        x.deposit(1, 0);
        x.withdraw(1_000e6, 0); // leaving still works, and makes room
        x.deposit(1_000e6 - 1, 0);
    }
}

/// Exposes the engine's own value formula for given rounds by writing a position straight to storage.
contract EngineProbe is PerpXEngine {
    constructor(TestToken t, IAggregator f) PerpXEngine(new QuantumLock(t), f, address(0), 6, 1, type(uint128).max, false) {}

    function probe(uint256 a, uint256 b, uint256 lev, Side side, uint256 margin) external returns (uint256) {
        Position storage p = positions[1];
        (p.owner, p.side, p.leverage, p.margin) = (address(1), side, uint8(lev), uint128(margin));
        (p.openIndex, p.closeIndex) = (uint64(a), uint64(b));
        (p.openedAt, p.closedAt) = (1, 1);
        uint256 fee = (margin * lev * TRADE_FEE + 1e18 - 1) / 1e18;
        return this.valueOf(1) + fee;
    }
}
