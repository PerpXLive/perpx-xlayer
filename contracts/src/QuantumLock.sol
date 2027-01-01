// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title The quantum lock: money that leaves only with a hash-based signature
/// @notice UNAUDITED PROTOTYPE. Ordinary wallet signatures could be forged by a large enough quantum computer.
///         Once an account sets a key here, its money moves only with a Winternitz one-time signature, which rests on
///         keccak256 alone. The wallet's own key is then not enough to take the money out.
/// @dev Every signature also names the next key, so each key is used once. Signing two different withdrawals with the
///      same key weakens it: if a withdrawal does not go through, send the same one again.
///      Anyone may submit a signed withdrawal. Every detail is signed, so they can only do what the owner asked.
contract QuantumLock {
    using SafeERC20 for IERC20;

    uint256 public constant CHAINS = 67; // 64 hex digits of the message and 3 of the checksum
    uint256 private constant TOP = 15;

    struct Account {
        bytes32 key;
        uint128 balance;
        uint64 nonce;
    }

    IERC20 public immutable asset;
    mapping(address owner => Account) public accounts;

    event KeySet(address indexed owner, bytes32 key);
    event Received(address indexed owner, uint256 amount);
    event Withdrawn(address indexed owner, address indexed to, uint256 amount, bytes32 nextKey);

    error AlreadyLocked();
    error NotLocked();
    error BadKey();
    error BadSignature();
    error NotEnough();

    constructor(IERC20 asset_) {
        asset = asset_;
    }

    function isLocked(address owner) external view returns (bool) {
        return accounts[owner].key != 0;
    }

    /// @notice Set your first key. After this, only a signature from it can replace it.
    function setKey(bytes32 key) external {
        if (key == 0) revert BadKey();
        Account storage a = accounts[msg.sender];
        if (a.key != 0) revert AlreadyLocked();
        a.key = key;
        emit KeySet(msg.sender, key);
    }

    /// @notice Put money in an account that has a key.
    function depositFor(address owner, uint256 amount) external {
        Account storage a = accounts[owner];
        if (a.key == 0) revert NotLocked();
        if (amount > type(uint96).max) revert NotEnough();
        a.balance += uint128(amount);
        emit Received(owner, amount);
        asset.safeTransferFrom(msg.sender, address(this), amount);
    }

    /// @notice Withdraw, and move to `nextKey`. An amount of 0 only changes the key.
    function withdraw(
        address owner,
        address to,
        uint256 amount,
        bytes32 nextKey,
        bytes32 seed,
        bytes32[67] calldata signature
    ) external {
        Account storage a = accounts[owner];
        bytes32 key = a.key;
        if (key == 0) revert NotLocked();
        if (nextKey == 0 || nextKey == key) revert BadKey();
        if (amount > a.balance) revert NotEnough();
        if (recover(seed, signature, digest(owner, to, amount, a.nonce, nextKey)) != key) revert BadSignature();
        a.key = nextKey;
        a.balance -= uint128(amount);
        ++a.nonce;
        emit Withdrawn(owner, to, amount, nextKey);
        if (amount != 0) asset.safeTransfer(to, amount);
    }

    function digest(address owner, address to, uint256 amount, uint256 nonce, bytes32 nextKey)
        public
        view
        returns (bytes32)
    {
        return keccak256(abi.encode(block.chainid, address(this), owner, to, amount, nonce, nextKey));
    }

    /// @notice The key that a signature of `message` belongs to.
    function recover(bytes32 seed, bytes32[67] calldata signature, bytes32 message) public pure returns (bytes32 key) {
        uint256 sum;
        for (uint256 i; i < 64; ++i) {
            sum += TOP - (uint256(message) >> (252 - 4 * i) & 15);
        }
        assembly ("memory-safe") {
            // out: seed, then the top of each chain. step: seed | chain | step | value, 66 bytes.
            let out := mload(0x40)
            let step := add(out, 2208) // 69 words
            mstore(0x40, add(step, 96))
            mstore(out, seed)
            mstore(step, seed)
            for { let i := 0 } lt(i, 67) { i := add(i, 1) } {
                let d
                switch lt(i, 64)
                case 1 { d := and(shr(sub(252, mul(4, i)), message), 15) }
                default { d := and(shr(mul(4, sub(66, i)), sum), 15) }
                let v := calldataload(add(signature, mul(32, i)))
                mstore8(add(step, 32), i)
                for {} lt(d, 15) { d := add(d, 1) } {
                    mstore8(add(step, 33), d)
                    mstore(add(step, 34), v)
                    v := keccak256(step, 66)
                }
                mstore(add(out, mul(32, add(i, 1))), v)
            }
            key := keccak256(out, 2176) // seed and 67 tops
        }
    }
}
