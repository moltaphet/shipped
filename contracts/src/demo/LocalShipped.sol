// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Shipped, IERC20} from "../Shipped.sol";

/// LOCAL DEMO AND TESTS ONLY: Shipped with a back door that links a GitHub account without a
/// proof (a real link needs the wallet address in the GitHub bio). Never deploy it publicly.
contract LocalShipped is Shipped {
    constructor(IERC20 t, address a, uint64 r) Shipped(t, a, r) {}

    function setLink(uint64 github, address wallet, string calldata login) external {
        address old = walletOf[github];
        if (old != address(0)) delete githubOf[old];
        walletOf[github] = wallet;
        githubOf[wallet] = github;
        loginOf[github] = login;
        emit Linked(github, wallet, login);
    }
}
