// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PerpXEngine} from "../src/PerpXEngine.sol";
import {QuantumLock} from "../src/QuantumLock.sol";
import {IAggregator} from "../src/PriceHistory.sol";
import {HookTest} from "./Hook.t.sol";
import {TestFeed, TestToken} from "./Mocks.sol";

/// Runs against a copy of X Layer mainnet, with the real Uniswap v4 and the real Chainlink BTC feed.
/// XLAYER_RPC=https://rpc.xlayer.tech forge test --match-contract ForkTest
contract ForkTest is HookTest {
    IPoolManager constant MANAGER = IPoolManager(0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32);
    IAggregator constant BTC_USD = IAggregator(0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4);

    function setUp() public override {
        string memory rpc = vm.envOr("XLAYER_RPC", string(""));
        vm.skip(bytes(rpc).length == 0);
        vm.createSelectFork(rpc);
        _build(MANAGER, new TestFeed(50_000e8));
    }

    function test_real_chainlink_feed() public {
        assertEq(BTC_USD.decimals(), 8);
        (uint80 id,,,,) = BTC_USD.latestRoundData();
        RewoundFeed old = new RewoundFeed(id - 200);
        PerpXEngine x = new PerpXEngine(new QuantumLock(usd), IAggregator(address(old)), address(this), 6, 5e6, type(uint128).max, false);
        usd.approve(address(x), type(uint256).max);
        x.deposit(100_000e6, 0);
        uint256 both = x.open(PerpXEngine.Side.Both, 100e6, 20);
        uint256 long = x.open(PerpXEngine.Side.Long, 100e6, 10);
        old.release(id - 1);
        while (!x.sync(64)) {}
        assertEq(x.count(), 200);
        (, int256 p,,,) = BTC_USD.getRoundData(id - 1);
        assertEq(x.priceAt(199), uint256(p));
        x.close(both);
        x.close(long);
        old.release(id);
        emit log_named_decimal_uint("both, 200 real rounds later", x.settle(both), 6);
        emit log_named_decimal_uint("long, 200 real rounds later", x.settle(long), 6);
        assertEq(x.locked(), 0);
    }
}

/// The real feed, as it looked at an earlier round.
contract RewoundFeed {
    IAggregator constant F = IAggregator(0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4);
    uint80 at;

    constructor(uint80 r) {
        at = r;
    }

    function release(uint80 r) external {
        at = r;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return F.getRoundData(at);
    }

    function getRoundData(uint80 id) external view returns (uint80, int256, uint256, uint256, uint80) {
        require(id <= at);
        return F.getRoundData(id);
    }
}
