// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Script} from "forge-std/Script.sol";
import {IERC20} from "../src/Shipped.sol";
import {LocalShipped} from "../src/demo/LocalShipped.sol";
import {DemoToken} from "../src/demo/DemoToken.sol";

/// Deploys a LOCAL demo on anvil, with the real Primus attestor: proofs come from Primus.
/// Start anvil before the merges you want to claim with, e.g.
///   anvil --timestamp 1797000000 --port 8546 &
///   forge script script/Local.s.sol --rpc-url http://127.0.0.1:8546 --broadcast
contract Local is Script {
    uint256 constant DEPLOYER = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80; // anvil 0
    address constant PRIMUS = 0x5Ed3176045F68617B0958a61ac1868875C98C14d;

    function run() external {
        vm.startBroadcast(DEPLOYER);
        DemoToken token = new DemoToken();
        LocalShipped s = new LocalShipped(IERC20(address(token)), PRIMUS, 3 days);
        vm.stopBroadcast();
        string memory j = "d";
        vm.serializeUint(j, "chainId", block.chainid);
        vm.serializeAddress(j, "token", address(token));
        string memory out = vm.serializeAddress(j, "shipped", address(s));
        vm.writeJson(out, "../app/public/deployment.json");
    }
}
