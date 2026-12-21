// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {Harness} from "./Helpers.sol";
import {LocalShipped as TestShipped} from "../src/demo/LocalShipped.sol";
import {GitHubProof, Attestation, AttNetworkRequest, AttNetworkResponseResolve, Attestor} from "../src/GitHubProof.sol";
import {Shipped, IERC20} from "../src/Shipped.sol";
import {DemoToken} from "../src/demo/DemoToken.sol";

/// A real Primus attestation of GET api.github.com/repos/moltaphet/unbroken/pulls/6, made with
/// app/scripts/prove.mjs on 20 Dec 2026 by the production attestor. Saved in test/fixtures.
contract RealGitHubTest is Test {
    Harness h = new Harness();
    address constant PRIMUS = 0x5Ed3176045F68617B0958a61ac1868875C98C14d;
    uint64 constant AUTHOR = 205556403; // moltaphet
    uint64 constant MERGED_AT = 1797797455; // 2026-12-20T20:10:55Z
    string constant REPO = "moltaphet/unbroken";

    function real() internal pure returns (Attestation memory a) {
        a.recipient = 0xA17CBCC5247856d538290DE3bf2016189dCef259;
        a.request = AttNetworkRequest("https://api.github.com/repos/moltaphet/unbroken/pulls/6", "", "GET", "");
        a.reponseResolve = new AttNetworkResponseResolve[](5);
        a.reponseResolve[0] = AttNetworkResponseResolve("merged", "", "$.merged");
        a.reponseResolve[1] = AttNetworkResponseResolve("mergedAt", "", "$.merged_at");
        a.reponseResolve[2] = AttNetworkResponseResolve("author", "", "$.user.id");
        a.reponseResolve[3] = AttNetworkResponseResolve("repo", "", "$.base.repo.full_name");
        a.reponseResolve[4] = AttNetworkResponseResolve("base", "", "$.base.ref");
        a.data =
            '{"author":"205556403","base":"main","merged":"true","mergedAt":"2026-12-20T20:10:55Z","repo":"moltaphet/unbroken"}';
        a.attConditions = GitHubProof.PR_CONDITIONS;
        a.timestamp = 1797801969545;
        a.additionParams = '{"algorithmType":"proxytls"}';
        a.attestors = new Attestor[](1);
        a.attestors[0] = Attestor(PRIMUS, "https://primuslabs.xyz");
        a.signatures = new bytes[](1);
        a.signatures[0] =
            hex"43ed05c5a1ad109a63ae8d5ec962ed37ea517ac237a2dfe5edd7d16432e9b5a44d6ebbf9d76eaf17660bb4997e62de18c42afb2c94adea72fe46fb7476279efc1b";
    }

    function test_fixtureMatchesTheSavedFile() public view {
        string memory j = vm.readFile("test/fixtures/pr-moltaphet-unbroken-6.json");
        Attestation memory a = real();
        assertEq(vm.parseJsonString(j, ".data"), a.data);
        assertEq(vm.parseJsonString(j, ".attConditions"), a.attConditions);
        assertEq(vm.parseJsonUint(j, ".timestamp"), a.timestamp);
        assertEq(vm.parseJsonBytes(j, ".signatures[0]"), a.signatures[0]);
    }

    function test_realPullPassesVerify() public view {
        GitHubProof.Pull memory p = h.verifyPull(real(), PRIMUS, REPO, 6);
        assertTrue(p.merged);
        assertEq(p.mergedAt, MERGED_AT);
        assertEq(p.author, AUTHOR);
        assertEq(p.repo, REPO);
        assertEq(p.base, "main");
    }

    function test_realPullRejectedForAnotherNumber() public {
        Attestation memory a = real();
        vm.expectRevert(GitHubProof.WrongRequest.selector);
        h.verifyPull(a, PRIMUS, REPO, 7);
    }

    function test_realPullRejectedForAnotherRepo() public {
        Attestation memory a = real();
        vm.expectRevert(GitHubProof.WrongRequest.selector);
        h.verifyPull(a, PRIMUS, "someone/else", 6);
    }

    function test_realPullRejectedIfAuthorEdited() public {
        Attestation memory a = real();
        a.data =
            '{"author":"1","base":"main","merged":"true","mergedAt":"2026-12-20T20:10:55Z","repo":"moltaphet/unbroken"}';
        vm.expectRevert(GitHubProof.WrongAttestor.selector);
        h.verifyPull(a, PRIMUS, REPO, 6);
    }

    function test_realPullRejectedForAnotherAttestor() public {
        Attestation memory a = real();
        vm.expectRevert(GitHubProof.WrongAttestor.selector);
        h.verifyPull(a, address(0xBEEF), REPO, 6);
    }

    /// The whole claim path with the real proof: only the link is set by hand, because a real
    /// link needs the wallet address in the GitHub bio.
    function test_realPullClaimsAndPays() public {
        DemoToken t = new DemoToken();
        TestShipped s = new TestShipped(IERC20(address(t)), PRIMUS, 3 days);
        address dev = address(0xD3D);
        s.setLink(AUTHOR, dev, "moltaphet");

        vm.warp(MERGED_AT - 1 days); // the bounty was posted before the merge
        address funder = address(0xF00D);
        t.mint(funder, 500e18);
        vm.startPrank(funder);
        t.approve(address(s), 500e18);
        uint256 id = s.post(REPO, "main", 1, 500e18, uint64(block.timestamp + 30 days));
        vm.stopPrank();

        vm.warp(MERGED_AT + 1 hours);
        s.claim(id, 6, real()); // anyone may submit it
        vm.warp(block.timestamp + 3 days);
        s.release(id);
        assertEq(t.balanceOf(dev), 500e18);
        assertEq(uint8(s.bounty(id).state), uint8(Shipped.State.Paid));
    }

    function test_realPullCannotClaimABountyPostedAfterTheMerge() public {
        DemoToken t = new DemoToken();
        TestShipped s = new TestShipped(IERC20(address(t)), PRIMUS, 3 days);
        s.setLink(AUTHOR, address(0xD3D), "moltaphet");
        vm.warp(MERGED_AT + 1);
        t.mint(address(this), 1e18);
        t.approve(address(s), 1e18);
        uint256 id = s.post(REPO, "main", 1, 1e18, uint64(block.timestamp + 30 days));
        vm.expectRevert(Shipped.MergedBeforePost.selector);
        s.claim(id, 6, real());
    }
}
