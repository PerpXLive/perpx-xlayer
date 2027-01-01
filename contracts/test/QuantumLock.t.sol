// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {IAggregator} from "../src/PriceHistory.sol";
import {TestFeed, TestToken} from "./Mocks.sol";

/// Signatures come from lock.js, the same code the website runs.
contract QuantumLockTest is Test {
    TestToken usd;
    QuantumLock lock;
    PerpXEngine e;
    TestFeed feed;
    address bob = address(0xB0B);
    address eve = address(0xE7E);
    bytes32[] keys;
    bytes32[] seeds;
    bytes32[] sigs;

    function setUp() public {
        vm.warp(1_800_000_000);
        usd = new TestToken("USD", "USD", 6);
        deployCodeTo("QuantumLock.sol:QuantumLock", abi.encode(usd), address(0x10c4));
        lock = QuantumLock(address(0x10c4));
        feed = new TestFeed(50_000e8);
        e = new PerpXEngine(lock, IAggregator(address(feed)), address(this), 6, 5e6, type(uint128).max, false);
        string memory j = vm.readFile("test/lock-vectors.json");
        keys = abi.decode(vm.parseJson(j, ".keys"), (bytes32[]));
        seeds = abi.decode(vm.parseJson(j, ".seeds"), (bytes32[]));
        sigs = abi.decode(vm.parseJson(j, ".sigs"), (bytes32[]));
        assertEq(abi.decode(vm.parseJson(j, ".empty"), (bytes32)), keccak256(""));
        bytes memory sevens = new bytes(500);
        for (uint256 i; i < 500; ++i) sevens[i] = 0x07;
        assertEq(abi.decode(vm.parseJson(j, ".long"), (bytes32)), keccak256(sevens));
        for (uint256 i; i < 2; ++i) {
            address who = i == 0 ? bob : address(this);
            usd.mint(who, 1e12);
            vm.startPrank(who);
            usd.approve(address(lock), type(uint256).max);
            usd.approve(address(e), type(uint256).max);
            vm.stopPrank();
        }
        vm.prank(bob);
        lock.setKey(keys[0]);
        lock.depositFor(bob, 100e6);
        e.deposit(100_000e6, 0);
    }

    function _sig(uint256 n) internal view returns (bytes32[67] memory s) {
        for (uint256 i; i < 67; ++i) s[i] = sigs[n * 67 + i];
    }

    function test_website_signatures_open_the_lock_in_order() public {
        lock.withdraw(bob, eve, 40e6, keys[1], seeds[0], _sig(0)); // sent by a stranger, which is fine
        assertEq(usd.balanceOf(eve), 40e6);
        vm.expectRevert(QuantumLock.BadSignature.selector);
        lock.withdraw(bob, eve, 40e6, keys[1 + 1], seeds[0], _sig(0));
        lock.withdraw(bob, eve, 1, keys[2], seeds[1], _sig(1));
        lock.withdraw(bob, eve, 0, keys[3], seeds[2], _sig(2));
        (bytes32 k, uint128 b, uint64 n) = lock.accounts(bob);
        assertEq(k, keys[3]);
        assertEq(b, 60e6 - 1);
        assertEq(n, 3);
    }

    function test_a_used_signature_is_useless() public {
        lock.withdraw(bob, eve, 40e6, keys[1], seeds[0], _sig(0));
        vm.expectRevert(QuantumLock.BadKey.selector);
        lock.withdraw(bob, eve, 40e6, keys[1], seeds[0], _sig(0));
    }

    function test_the_wallet_alone_cannot_take_anything() public {
        vm.startPrank(bob); // someone who has broken bob's ordinary key
        vm.expectRevert(QuantumLock.AlreadyLocked.selector);
        lock.setKey(keys[1]);
        vm.expectRevert(QuantumLock.BadSignature.selector);
        lock.withdraw(bob, bob, 100e6, keys[1], seeds[0], _sig(0));
    }

    function testFuzz_changing_anything_breaks_it(uint256 x, uint8 where, uint8 bit) public {
        bytes32[67] memory s = _sig(0);
        uint256 w = where % 5;
        address to = eve;
        uint256 amount = 40e6;
        bytes32 next = keys[1];
        bytes32 seed = seeds[0];
        if (w == 0) s[x % 67] ^= bytes32(uint256(1) << bit);
        if (w == 1) to = address(uint160(eve) ^ uint160(1) << (bit % 160));
        if (w == 2) amount = (x % 40e6) + (bit & 1) * 40_000_001;
        if (w == 3) next ^= bytes32(uint256(1) << bit);
        if (w == 4) seed ^= bytes32(uint256(1) << bit);
        vm.expectRevert(QuantumLock.BadSignature.selector);
        lock.withdraw(bob, to, amount, next, seed, s);
    }

    function test_other_chains_and_locks_do_not_accept_it() public {
        vm.chainId(196);
        vm.expectRevert(QuantumLock.BadSignature.selector);
        lock.withdraw(bob, eve, 40e6, keys[1], seeds[0], _sig(0));
    }

    function test_cannot_overdraw_or_use_an_account_without_a_key() public {
        vm.expectRevert(QuantumLock.NotEnough.selector);
        lock.withdraw(bob, eve, 101e6, keys[1], seeds[0], _sig(0));
        vm.expectRevert(QuantumLock.NotLocked.selector);
        lock.withdraw(eve, eve, 0, keys[1], seeds[0], _sig(0));
        vm.expectRevert(QuantumLock.NotLocked.selector);
        lock.depositFor(eve, 1);
    }

    function test_engine_pays_locked_traders_into_the_lock() public {
        vm.startPrank(bob);
        uint256 id = e.open(PerpXEngine.Side.Both, 100e6, 20);
        e.cancel(id);
        (, uint128 b,) = lock.accounts(bob);
        assertEq(b, 201e6); // margin and fee came back into the lock
        id = e.open(PerpXEngine.Side.Long, 100e6, 20);
        feed2(50_000e8);
        uint256 wallet = usd.balanceOf(bob);
        vm.startPrank(bob);
        e.close(id);
        feed2(51_000e8);
        uint256 paid = e.settle(id);
        assertGt(paid, 138e6);
        (, uint128 c,) = lock.accounts(bob);
        assertEq(c - b, paid);
        assertEq(usd.balanceOf(bob), wallet);
    }

    function feed2(int256 p) internal {
        vm.stopPrank();
        vm.warp(block.timestamp + 1);
        feed.post(p);
        e.sync(9);
    }

    function test_locked_pool_shares_can_only_leave_through_the_lock() public {
        vm.startPrank(bob);
        uint256 sh = e.deposit(1_000e6, 0);
        vm.expectRevert(PerpXEngine.SharesLocked.selector);
        e.transfer(eve, sh);
        uint256 got = e.withdraw(sh, 0);
        (, uint128 b,) = lock.accounts(bob);
        assertEq(b, 100e6 + got);
    }

    function test_gas() public {
        bytes32[67] memory s = _sig(0);
        uint256 g = gasleft();
        lock.withdraw(bob, eve, 40e6, keys[1], seeds[0], s);
        emit log_named_uint("withdrawal gas", g - gasleft());
    }
}
