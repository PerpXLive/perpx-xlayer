// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {IAggregator} from "../src/PriceHistory.sol";
import {TestFeed, TestToken} from "./Mocks.sol";

/// Random traders, pool members and price jumps of up to 30% a round.
contract Handler is Test {
    PerpXEngine public e;
    TestFeed public feed;
    TestToken usd;
    uint256[] public ids;
    uint256 public settled;
    int256 p = 50_000e8;

    constructor(PerpXEngine e_, TestToken u) {
        e = e_;
        usd = u;
    }

    function setFeed(TestFeed f) external {
        feed = f;
    }

    function _who(uint256 s) internal returns (address a) {
        a = address(uint160(0x1000 + s % 4));
        vm.startPrank(a);
        usd.mint(a, 1e12);
        usd.approve(address(e), type(uint256).max);
    }

    function price(uint256 s) external {
        vm.warp(block.timestamp + s % 2 days + 1);
        p = p * int256(700 + (s >> 64) % 651) / 1000 + 1;
        if (p < 1e6) p = 50_000e8;
        if (p > 1e16) p = 50_000e8;
        vm.prank(feed.owner());
        feed.post(p);
    }

    function open(uint256 s, uint256 m, uint256 lev, uint256 side) external {
        _who(s);
        try e.open(PerpXEngine.Side(side % 3), bound(m, 5e6, 20_000e6), bound(lev, 2, 20)) returns (uint256 id) {
            ids.push(id);
        } catch (bytes memory err) {
            bytes4 x = bytes4(err);
            require(x == PerpXEngine.PoolFull.selector || x == PerpXEngine.TooOneSided.selector, "open");
        }
        vm.stopPrank();
    }

    function act(uint256 s) external {
        if (ids.length == 0) return;
        uint256 k = s % ids.length;
        uint256 id = ids[k];
        (address o,,, uint64 oi, uint64 ci,,,,,) = e.positions(id);
        e.sync(64);
        if (ci != 0) {
            if (e.count() <= ci) return;
            e.settle(id); // must never fail for lack of money
            ++settled;
        } else if (e.count() <= oi) {
            vm.prank(o);
            e.cancel(id);
        } else {
            vm.prank(o);
            e.close(id);
            return;
        }
        ids[k] = ids[ids.length - 1];
        ids.pop();
    }

    function deposit(uint256 s, uint256 a) external {
        _who(s);
        e.deposit(bound(a, 1e6, 100_000e6), 0);
        vm.stopPrank();
    }

    function withdraw(uint256 s, uint256 a) external {
        address w = _who(s);
        uint256 b = e.balanceOf(w);
        if (b > 1e6) try e.withdraw(bound(a, 1e6, b), 0) {} catch {}
        vm.stopPrank();
    }

    function total() external view returns (uint256 t) {
        for (uint256 i; i < ids.length; ++i) t += e.valueOf(ids[i]);
    }
}

contract InvariantTest is Test {
    PerpXEngine e;
    TestToken usd;
    Handler h;

    function setUp() public {
        vm.warp(1_800_000_000);
        usd = new TestToken("USD", "USD", 6);
        TestFeed feed = new TestFeed(50_000e8);
        e = new PerpXEngine(new QuantumLock(usd), IAggregator(address(feed)), address(this), 6, 5e6, type(uint128).max, false);
        h = new Handler(e, usd);
        h.setFeed(feed);
        usd.mint(address(this), 1e12);
        usd.approve(address(e), 1e12);
        e.deposit(200_000e6, 0);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](7);
        sel[0] = h.price.selector;
        sel[1] = h.price.selector;
        sel[2] = h.open.selector;
        sel[3] = h.act.selector;
        sel[4] = h.act.selector;
        sel[5] = h.deposit.selector;
        sel[6] = h.withdraw.selector;
        targetSelector(FuzzSelector(address(h), sel));
    }

    function invariant_everyone_can_always_be_paid() public view {
        assertEq(usd.balanceOf(address(e)), e.balance());
        assertGe(e.balance(), e.locked());
        assertLe(h.total(), e.locked());
    }

    function invariant_empty_book_has_no_leftovers() public view {
        uint256 open;
        for (uint256 i = 1; i < e.nextId(); ++i) {
            (address o,,,,,,,,,) = e.positions(i);
            if (o != address(0)) ++open;
        }
        if (open == 0) assertEq(e.locked() + e.longSize() + e.shortSize() + e.longReserve() + e.shortReserve(), 0);
    }
}
