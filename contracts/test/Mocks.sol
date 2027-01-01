// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Test token. Anyone can mint.
contract TestToken is ERC20 {
    uint8 private immutable _d;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

/// @notice Test feed. Only its owner can post prices.
contract TestFeed {
    uint8 public constant decimals = 8;
    address public immutable owner = msg.sender;
    uint16 public phase = 1;
    uint64 public round;
    bool public broken;
    mapping(uint80 => int256) public answers;
    mapping(uint80 => uint256) public times;

    constructor(int256 p) {
        post(p);
    }

    function post(int256 p) public {
        require(msg.sender == owner);
        uint80 id = uint80(phase) << 64 | ++round;
        answers[id] = p;
        times[id] = block.timestamp;
    }

    function newPhase(int256 p) external {
        ++phase;
        round = 0;
        post(p);
    }

    function setBroken(bool b) external {
        require(msg.sender == owner);
        broken = b;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return getRoundData(uint80(phase) << 64 | round);
    }

    function getRoundData(uint80 id) public view returns (uint80, int256, uint256, uint256, uint80) {
        require(!broken && times[id] != 0);
        return (id, answers[id], times[id], times[id], id);
    }
}
