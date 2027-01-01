// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IAggregator, PriceHistory} from "./PriceHistory.sol";
import {QuantumLock} from "./QuantumLock.sol";

/// @title PerpX engine: one market, one pool
/// @notice UNAUDITED PROTOTYPE. A losing position is trimmed so its leverage never exceeds its starting leverage.
///         There is no liquidation. A position can be long, short, or both at once.
/// @dev With trimming at every new low m since entry a, a long's margin is margin * (m / a)^leverage, and its value is
///      that plus the gain from m to the current price at full leverage. So value needs only entry, extreme and price.
///      Orders fill at the first Chainlink round recorded after them, so nobody trades on a price they already know.
///      The most a position can be paid is locked when it is ordered, so the contract can always pay everyone.
contract PerpXEngine is PriceHistory, ERC20, ReentrancyGuard {
    using SafeERC20 for IERC20;

    enum Side {
        Long,
        Short,
        Both
    }

    struct Position {
        address owner;
        Side side;
        uint8 leverage;
        uint64 openIndex; // round that fills the open
        uint64 closeIndex; // round that fills the close, 0 until a close is ordered
        uint40 openedAt;
        uint40 closedAt;
        uint128 margin;
        uint128 longFeeMark; // crowd fee counter at the open; once closing, the amount that built up in between
        uint128 shortFeeMark;
    }

    uint256 public constant MIN_LEVERAGE = 2;
    uint256 public constant MAX_LEVERAGE = 20;
    uint256 public constant MAX_PAYOUT = 5; // times margin, margin included
    uint256 public constant TRADE_FEE = 0.0005e18; // of starting size, to open and again to close
    uint256 public constant HOLD_FEE = 0.001e18; // of starting size, per day
    uint256 public constant CROWD_FEE = 0.001e18; // extra per day on the heavier side, times g
    uint256 public constant MAX_USE = 0.5e18; // share of the pool that open positions may reserve
    uint256 public constant MAX_TILT = 0.15e18; // share of the pool that one side may reserve beyond the other
    uint256 public constant FEED_DEAD = 3 days;
    uint256 private constant WAD = 1e18;
    uint256 private constant DEAD_SHARES = 1000;

    IERC20 public immutable asset;
    QuantumLock public immutable lock;
    address public immutable guardian;
    uint256 public immutable minMargin;
    uint256 public immutable maxDeposits; // deposits stop once the contract would hold more than this
    bool public immutable guardianOnly; // a private run: only the guardian can trade or fund the pool, for good
    uint8 private immutable _decimals;

    uint256 public balance; // tokens accounted for; donations are ignored
    uint256 public locked; // the most that open positions could be paid, plus opening fees not yet earned
    uint256 public longReserve;
    uint256 public shortReserve;
    uint256 public longSize;
    uint256 public shortSize;
    uint128 public longFee; // crowd fee per unit of size so far
    uint128 public shortFee;
    uint40 public feesAt;
    bool public opensPaused;
    uint256 public nextId = 1;
    mapping(uint256 id => Position) public positions;

    event Ordered(uint256 indexed id, address indexed owner, Side side, uint256 margin, uint256 leverage, uint64 fillsAt);
    event Cancelled(uint256 indexed id);
    event CloseOrdered(uint256 indexed id, uint64 fillsAt);
    event Settled(uint256 indexed id, uint256 value, uint256 fee, uint256 payout);
    event Deposited(address indexed owner, uint256 assets, uint256 shares);
    event Withdrawn(address indexed owner, uint256 assets, uint256 shares);
    event OpensPaused(bool paused);

    error NotSynced();
    error NotOwner();
    error BadInput();
    error Paused();
    error PoolFull();
    error DepositsFull();
    error PrivateRun();
    error TooOneSided();
    error AlreadyFilled();
    error NotFilled();
    error AlreadyClosing();
    error Slippage();
    error SharesLocked();

    constructor(QuantumLock lock_, IAggregator feed_, address guardian_, uint8 assetDecimals, uint256 minMargin_, uint256 maxDeposits_, bool guardianOnly_)
        PriceHistory(feed_)
        ERC20("PerpX pool share", "pxLP")
    {
        lock = lock_;
        asset = lock_.asset();
        guardian = guardian_;
        _decimals = assetDecimals;
        minMargin = minMargin_;
        maxDeposits = maxDeposits_;
        guardianOnly = guardianOnly_;
        feesAt = uint40(block.timestamp);
    }

    // ---------------------------------------------------------------- traders

    /// @notice Order a position. It fills at the next recorded round. You pay margin plus the opening fee.
    function open(Side side, uint256 margin, uint256 leverage) external nonReentrant returns (uint256 id) {
        _checkAllowed();
        if (opensPaused) revert Paused();
        if (leverage < MIN_LEVERAGE || leverage > MAX_LEVERAGE || margin < minMargin || margin > type(uint96).max) {
            revert BadInput();
        }
        if (!sync(64)) revert NotSynced();
        _accrue();
        uint256 size = margin * leverage;
        uint256 fee = size * TRADE_FEE / WAD;
        uint256 reserve = margin * (MAX_PAYOUT - 1);
        uint256 pool = poolFloor() + longReserve + shortReserve;

        (uint256 l, uint256 s) = _split(side, reserve);
        uint256 longs = longReserve += l;
        uint256 shorts = shortReserve += s;
        if (longs + shorts > pool * MAX_USE / WAD) revert PoolFull();
        // Orders that reduce the tilt are always welcome.
        if (side == Side.Long && longs > shorts && longs - shorts > pool * MAX_TILT / WAD) revert TooOneSided();
        if (side == Side.Short && shorts > longs && shorts - longs > pool * MAX_TILT / WAD) revert TooOneSided();
        (l, s) = _split(side, size);
        longSize += l;
        shortSize += s;
        locked += margin * MAX_PAYOUT + fee;
        balance += margin + fee;

        id = nextId++;
        positions[id] = Position({
            owner: msg.sender,
            side: side,
            leverage: uint8(leverage),
            openIndex: count,
            closeIndex: 0,
            openedAt: uint40(block.timestamp),
            closedAt: 0,
            margin: uint128(margin),
            longFeeMark: longFee,
            shortFeeMark: shortFee
        });
        emit Ordered(id, msg.sender, side, margin, leverage, count);
        asset.safeTransferFrom(msg.sender, address(this), margin + fee);
    }

    /// @notice Take back an order that has not been filled, with its fee.
    function cancel(uint256 id) external nonReentrant {
        Position memory p = positions[id];
        if (p.owner != msg.sender) revert NotOwner();
        if (!_syncOrDead()) revert NotSynced();
        if (count > p.openIndex) revert AlreadyFilled();
        _accrue();
        _release(id, p);
        uint256 back = uint256(p.margin) + _openFee(p);
        balance -= back;
        emit Cancelled(id);
        _pay(msg.sender, back);
    }

    /// @notice Order a close. It fills at the next recorded round.
    function close(uint256 id) external nonReentrant {
        Position storage p = positions[id];
        if (p.owner != msg.sender) revert NotOwner();
        if (p.closeIndex != 0) revert AlreadyClosing();
        if (!_syncOrDead()) revert NotSynced();
        if (count <= p.openIndex) revert NotFilled();
        _accrue();
        p.longFeeMark = longFee - p.longFeeMark;
        p.shortFeeMark = shortFee - p.shortFeeMark;
        p.closeIndex = count;
        p.closedAt = uint40(block.timestamp);
        emit CloseOrdered(id, count);
    }

    /// @notice Pay out a close once its round is in. Anyone can call; the owner gets the money.
    /// @dev If the feed has been silent for three days, the last recorded round is used instead.
    function settle(uint256 id) external nonReentrant returns (uint256 payout) {
        Position memory p = positions[id];
        if (p.closeIndex == 0) revert NotFilled();
        if (count <= p.closeIndex) {
            bool synced = _syncOrDead();
            if (count <= p.closeIndex) {
                if (!synced || block.timestamp <= uint256(lastUpdate) + FEED_DEAD) revert NotFilled();
                p.closeIndex = count - 1;
            }
        }
        _accrue();
        uint256 value = _value(p, p.closeIndex);
        uint256 fee = _closeFee(p, p.closedAt);
        payout = value > fee ? value - fee : 0;
        _release(id, p);
        balance -= payout;
        emit Settled(id, value, fee, payout);
        if (payout != 0) _pay(p.owner, payout);
    }

    /// @notice What a position is worth at the last recorded round, after the fees due so far.
    /// @dev The crowd fee is counted up to the last time anyone traded.
    function valueOf(uint256 id) external view returns (uint256) {
        Position memory p = positions[id];
        if (p.owner == address(0)) return 0;
        if (count <= p.openIndex) return p.margin;
        uint256 at = p.closeIndex != 0 && p.closeIndex < count ? p.closeIndex : count - 1;
        uint256 value = _value(p, at);
        uint256 fee = _closeFee(p, p.closedAt != 0 ? p.closedAt : block.timestamp);
        return value > fee ? value - fee : 0;
    }

    /// @notice g: the imbalance between longs and shorts, from 0 to 1e18, and which side is heavier.
    function imbalance() public view returns (uint256 g, bool longsHeavier) {
        uint256 total = longSize + shortSize;
        longsHeavier = longSize > shortSize;
        if (total != 0) g = (longsHeavier ? longSize - shortSize : shortSize - longSize) * WAD / total;
    }

    // ------------------------------------------------------------------- pool

    /// @notice The pool's money if every trader were paid the most they could be.
    function poolFloor() public view returns (uint256) {
        return balance - locked;
    }

    /// @notice Add money to the pool. Shares are priced as if every open trade loses everything.
    /// @dev That price is never below the true one, so a deposit cannot take value from those already in.
    function deposit(uint256 assets, uint256 minShares) external nonReentrant returns (uint256 shares) {
        _checkAllowed();
        if (balance + assets > maxDeposits) revert DepositsFull();
        uint256 supply = totalSupply();
        if (supply == 0) {
            if (assets <= DEAD_SHARES) revert BadInput();
            shares = assets - DEAD_SHARES;
            _mint(address(0xdead), DEAD_SHARES);
        } else {
            shares = assets * supply / balance;
        }
        if (shares == 0 || shares < minShares) revert Slippage();
        balance += assets;
        _mint(msg.sender, shares);
        emit Deposited(msg.sender, assets, shares);
        asset.safeTransferFrom(msg.sender, address(this), assets);
    }

    /// @notice Leave the pool. Shares are priced as if every open trade wins the most it can.
    /// @dev That price is never above the true one, so leaving cannot take value from those who stay.
    function withdraw(uint256 shares, uint256 minAssets) external nonReentrant returns (uint256 assets) {
        assets = shares * poolFloor() / totalSupply();
        if (assets == 0 || assets < minAssets) revert Slippage();
        _burn(msg.sender, shares);
        balance -= assets;
        emit Withdrawn(msg.sender, assets, shares);
        _pay(msg.sender, assets);
    }

    /// @notice The guardian's only power: stop new positions. Closing and withdrawing always work.
    function pauseOpens(bool paused) external {
        if (msg.sender != guardian) revert NotOwner();
        opensPaused = paused;
        emit OpensPaused(paused);
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    // --------------------------------------------------------------- internals

    /// @dev Like `sync`, but a feed that no longer answers at all counts as having nothing left to copy.
    ///      The feed itself is asked again, so running `sync` out of gas does not pass for a dead feed.
    function _syncOrDead() private returns (bool) {
        try this.sync(64) returns (bool synced) {
            return synced;
        } catch {
            try feed.latestRoundData() returns (uint80, int256, uint256, uint256, uint80) {
                return false;
            } catch {
                return block.timestamp > uint256(lastUpdate) + FEED_DEAD;
            }
        }
    }

    /// @dev Money for an account with a quantum lock always goes into the lock, never to the wallet.
    function _pay(address to, uint256 amount) private {
        if (lock.isLocked(to)) {
            asset.forceApprove(address(lock), amount);
            lock.depositFor(to, amount);
        } else {
            asset.safeTransfer(to, amount);
        }
    }

    /// @dev Shares of an account with a quantum lock can only be cashed out into the lock, not sent elsewhere.
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0) && lock.isLocked(from)) revert SharesLocked();
        super._update(from, to, value);
    }

    function _checkAllowed() private view {
        if (guardianOnly && msg.sender != guardian) revert PrivateRun();
    }

    function _split(Side side, uint256 v) private pure returns (uint256 l, uint256 s) {
        if (side == Side.Long) return (v, 0);
        if (side == Side.Short) return (0, v);
        return (v / 2, v / 2);
    }

    function _openFee(Position memory p) private pure returns (uint256) {
        return uint256(p.margin) * p.leverage * TRADE_FEE / WAD;
    }

    function _closeFee(Position memory p, uint256 until) private view returns (uint256) {
        uint256 size = uint256(p.margin) * p.leverage;
        (uint256 l, uint256 s) = _split(p.side, size);
        // No fee builds up while a close waits for its round.
        (uint256 fl, uint256 fs) = p.closeIndex != 0
            ? (p.longFeeMark, p.shortFeeMark)
            : (longFee - p.longFeeMark, shortFee - p.shortFeeMark);
        uint256 crowd = l * fl + s * fs;
        return (size * (TRADE_FEE + HOLD_FEE * (until - p.openedAt) / 1 days) + crowd + WAD - 1) / WAD;
    }

    function _accrue() private {
        uint256 dt = block.timestamp - feesAt;
        if (dt == 0) return;
        feesAt = uint40(block.timestamp);
        (uint256 g, bool longsHeavier) = imbalance();
        uint128 add = uint128(CROWD_FEE * g / WAD * dt / 1 days);
        if (longsHeavier) longFee += add;
        else shortFee += add;
    }

    function _release(uint256 id, Position memory p) private {
        uint256 margin = p.margin;
        (uint256 l, uint256 s) = _split(p.side, margin * (MAX_PAYOUT - 1));
        longReserve -= l;
        shortReserve -= s;
        (l, s) = _split(p.side, margin * p.leverage);
        longSize -= l;
        shortSize -= s;
        locked -= margin * MAX_PAYOUT + _openFee(p);
        delete positions[id];
    }

    /// @dev Value before fees at round `at`, capped at MAX_PAYOUT times margin. Rounds down.
    function _value(Position memory p, uint256 at) private view returns (uint256 v) {
        uint256 entry = priceAt(p.openIndex);
        uint256 price = priceAt(at);
        (uint256 low, uint256 high) = range(p.openIndex, at);
        (uint256 l, uint256 s) = _split(p.side, p.margin);
        uint256 lev = p.leverage;
        if (l != 0) {
            uint256 left = l * _pow(low * WAD / entry, lev) / WAD;
            v = left + left * lev * (price - low) / low;
        }
        if (s != 0) {
            uint256 left = s * _pow(entry * WAD / high, lev) / WAD;
            v += left + left * lev * (high - price) / high;
        }
        uint256 most = uint256(p.margin) * MAX_PAYOUT;
        if (v > most) v = most;
    }

    function _pow(uint256 x, uint256 n) private pure returns (uint256 z) {
        z = WAD;
        while (n != 0) {
            if (n & 1 == 1) z = z * x / WAD;
            x = x * x / WAD;
            n >>= 1;
        }
    }
}
