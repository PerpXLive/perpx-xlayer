// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/types/BeforeSwapDelta.sol";
import {ModifyLiquidityParams, SwapParams} from "v4-core/types/PoolOperation.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {PerpXEngine} from "./PerpXEngine.sol";

/// @title The quantum hook: every swap is a measurement
/// @notice UNAUDITED PROTOTYPE. After each swap the engine records any new Chainlink rounds, which trims losing
///         positions. Before each swap, buying what PerpX longs are crowding into (or selling with shorts) costs more.
/// @dev The swap's own price is never used by the engine, so a large swap cannot move anyone's position.
contract PerpXHook is IHooks {
    uint24 public constant BASE_FEE = 500; // 0.05%
    uint24 public constant CROWD_FEE = 2500; // up to 0.25% more
    uint256 private constant SYNC_GAS = 600_000;
    uint256 private constant SYNC_ROUNDS = 3;

    IPoolManager public immutable manager;
    PerpXEngine public immutable engine;
    address public immutable base; // the token whose price the engine follows

    error NotManager();
    error NeedsDynamicFee();
    error WrongPair();
    error NotUsed();

    modifier onlyManager() {
        if (msg.sender != address(manager)) revert NotManager();
        _;
    }

    constructor(IPoolManager manager_, PerpXEngine engine_, address base_) {
        manager = manager_;
        engine = engine_;
        base = base_;
        Hooks.validateHookPermissions(
            this,
            Hooks.Permissions({
                beforeInitialize: true,
                afterInitialize: false,
                beforeAddLiquidity: false,
                afterAddLiquidity: false,
                beforeRemoveLiquidity: false,
                afterRemoveLiquidity: false,
                beforeSwap: true,
                afterSwap: true,
                beforeDonate: false,
                afterDonate: false,
                beforeSwapReturnDelta: false,
                afterSwapReturnDelta: false,
                afterAddLiquidityReturnDelta: false,
                afterRemoveLiquidityReturnDelta: false
            })
        );
    }

    function beforeInitialize(address, PoolKey calldata key, uint160) external view onlyManager returns (bytes4) {
        if (key.fee != LPFeeLibrary.DYNAMIC_FEE_FLAG) revert NeedsDynamicFee();
        address a = address(engine.asset());
        (address c0, address c1) = (address(uint160(key.currency0.toId())), address(uint160(key.currency1.toId())));
        if (!((c0 == base && c1 == a) || (c0 == a && c1 == base))) revert WrongPair();
        return IHooks.beforeInitialize.selector;
    }

    function beforeSwap(address, PoolKey calldata key, SwapParams calldata p, bytes calldata)
        external
        view
        onlyManager
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        (uint256 g, bool longsHeavier) = engine.imbalance();
        bool buysBase = p.zeroForOne == (address(uint160(key.currency1.toId())) == base);
        uint24 fee = BASE_FEE;
        if (g != 0 && buysBase == longsHeavier) fee += uint24(CROWD_FEE * g / 1e18);
        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, fee | LPFeeLibrary.OVERRIDE_FEE_FLAG);
    }

    function afterSwap(address, PoolKey calldata, SwapParams calldata, BalanceDelta, bytes calldata)
        external
        onlyManager
        returns (bytes4, int128)
    {
        // A problem with the engine or the feed must never stop a swap.
        try engine.sync{gas: SYNC_GAS}(SYNC_ROUNDS) {} catch {}
        return (IHooks.afterSwap.selector, 0);
    }

    function afterInitialize(address, PoolKey calldata, uint160, int24) external pure returns (bytes4) {
        revert NotUsed();
    }

    function beforeAddLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        revert NotUsed();
    }

    function afterAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure returns (bytes4, BalanceDelta) {
        revert NotUsed();
    }

    function beforeRemoveLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        revert NotUsed();
    }

    function afterRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure returns (bytes4, BalanceDelta) {
        revert NotUsed();
    }

    function beforeDonate(address, PoolKey calldata, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        revert NotUsed();
    }

    function afterDonate(address, PoolKey calldata, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        revert NotUsed();
    }
}
