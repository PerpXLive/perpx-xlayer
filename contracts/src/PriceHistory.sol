// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

interface IAggregator {
    function decimals() external view returns (uint8);
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function getRoundData(uint80 id) external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @title Every Chainlink round, in order, with cheap lowest/highest lookups
/// @notice Rounds are copied one by one, so who calls `sync`, and when, cannot change what is recorded.
/// @dev Level 0 holds prices. Level k, index i holds the low and high of rounds [i * 2^k, (i + 1) * 2^k).
///      Adding a round writes two slots on average. A range lookup reads O(log n) slots.
abstract contract PriceHistory {
    IAggregator public immutable feed;
    uint64 public count;
    uint64 public lastUpdate;
    uint80 public lastRound;
    mapping(uint256 level => mapping(uint256 index => uint256 lowHigh)) private _blocks;

    event Measured(uint64 indexed index, uint80 round, uint256 price);

    error BadFeed();

    constructor(IAggregator feed_) {
        feed = feed_;
        (uint80 id, int256 p,, uint256 at,) = feed_.latestRoundData();
        if (!_valid(p, at)) revert BadFeed();
        lastRound = id;
        _push(id, uint256(p), at);
    }

    /// @notice Copies up to `max` new rounds. Returns true once nothing is left to copy.
    function sync(uint256 max) public returns (bool) {
        (uint80 latest, int256 lp,, uint256 lat,) = feed.latestRoundData();
        uint80 id = lastRound;
        while (id != latest && max != 0) {
            --max;
            int256 p;
            uint256 at;
            bool walked;
            // Round ids carry a phase in their upper bits. Inside a phase they go up by one.
            if (id >> 64 == latest >> 64 && id < latest) {
                try feed.getRoundData(id + 1) returns (uint80, int256 a, uint256, uint256 u, uint80) {
                    (p, at, walked) = (a, u, true);
                } catch {}
            }
            if (walked) ++id;
            else (id, p, at) = (latest, lp, lat);
            lastRound = id;
            if (_valid(p, at)) _push(id, uint256(p), at);
        }
        return id == latest;
    }

    function priceAt(uint256 i) public view returns (uint256) {
        return uint128(_blocks[0][i]);
    }

    /// @notice Lowest and highest price over rounds `a` to `b`, both included.
    function range(uint256 a, uint256 b) public view returns (uint256 low, uint256 high) {
        require(a <= b && b < count);
        low = type(uint256).max;
        ++b;
        uint256 level;
        while (a < b) {
            if (a & 1 == 1) (low, high) = _merge(low, high, _blocks[level][a++]);
            if (b & 1 == 1) (low, high) = _merge(low, high, _blocks[level][--b]);
            a >>= 1;
            b >>= 1;
            ++level;
        }
    }

    function _push(uint80 id, uint256 price, uint256 at) private {
        uint256 i = count;
        uint256 node = price << 128 | price;
        _blocks[0][i] = node;
        uint256 level;
        uint256 k = i;
        while (k & 1 == 1) {
            (uint256 low, uint256 high) = _merge(uint128(node), node >> 128, _blocks[level][k - 1]);
            node = high << 128 | low;
            k >>= 1;
            _blocks[++level][k] = node;
        }
        count = uint64(i + 1);
        lastUpdate = uint64(at);
        emit Measured(uint64(i), id, price);
    }

    function _valid(int256 p, uint256 at) private view returns (bool) {
        return p > 0 && p <= int256(uint256(type(uint96).max)) && at != 0 && at <= block.timestamp;
    }

    function _merge(uint256 low, uint256 high, uint256 node) private pure returns (uint256, uint256) {
        uint256 l = uint128(node);
        uint256 h = node >> 128;
        return (l < low ? l : low, h > high ? h : high);
    }
}
