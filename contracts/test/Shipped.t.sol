// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Signer} from "./Helpers.sol";
import {GitHubProof, Attestation} from "../src/GitHubProof.sol";
import {Shipped, IERC20} from "../src/Shipped.sol";
import {DemoToken} from "../src/demo/DemoToken.sol";

contract ShippedTest is Signer {
    DemoToken t;
    Shipped s;
    uint64 constant REVIEW = 3 days;
    string constant REPO = "acme/widgets";
    uint64 constant DEV = 4242;
    address dev = makeAddr("dev");
    address funder = makeAddr("funder");
    address stranger = makeAddr("stranger");
    uint256 id;

    function setUp() public {
        vm.warp(1_800_000_000);
        t = new DemoToken();
        s = new Shipped(IERC20(address(t)), ATTESTOR, REVIEW);
        t.mint(funder, 1000e18);
        vm.prank(funder);
        t.approve(address(s), type(uint256).max);
        vm.prank(funder);
        id = s.post(REPO, "main", 17, 500e18, uint64(block.timestamp + 30 days));
    }

    function nowMs() internal view returns (uint64) {
        return uint64(block.timestamp * 1000);
    }

    function bioFor(address w) internal pure returns (string memory) {
        return string.concat("builder. wallet: ", GitHubProof.hexOf(w));
    }

    function linkDev() internal {
        Attestation memory a = linkAtt(dev, "dev-one", DEV, bioFor(dev), nowMs());
        vm.prank(dev);
        s.link(a);
    }

    /// An ISO date `secs` after the bounty was posted (setUp time is 2027-01-15T08:00:00Z).
    function iso(uint256 secs) internal pure returns (string memory) {
        uint256 t0 = 1_800_000_000 + secs;
        uint256 rem = t0 % 86400;
        string memory clock = string.concat(_2(rem / 3600), ":", _2((rem % 3600) / 60), ":", _2(rem % 60));
        return string.concat(_date(t0 / 86400), "T", clock, "Z");
    }

    /// civil_from_days (Howard Hinnant).
    function _date(uint256 day) internal pure returns (string memory) {
        uint256 z = day + 719468;
        uint256 era = z / 146097;
        uint256 doe = z - era * 146097;
        uint256 yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
        uint256 doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
        uint256 mp = (5 * doy + 2) / 153;
        uint256 m = mp < 10 ? mp + 3 : mp - 9;
        uint256 y = yoe + era * 400 + (m <= 2 ? 1 : 0);
        return string.concat(vm.toString(y), "-", _2(m), "-", _2(doy - (153 * mp + 2) / 5 + 1));
    }

    function _2(uint256 v) internal pure returns (string memory) {
        return v < 10 ? string.concat("0", vm.toString(v)) : vm.toString(v);
    }

    // ---- date parser -----------------------------------------------------------------------

    function test_isoTimes() public view {
        assertEq(h.parseIsoTime("1970-01-01T00:00:00Z"), 0);
        assertEq(h.parseIsoTime("2000-02-29T23:59:59Z"), 951868799);
        assertEq(h.parseIsoTime("2026-12-20T20:10:55Z"), 1797797455);
        assertEq(h.parseIsoTime(bytes(iso(0))), 1_800_000_000);
    }

    function testFuzz_isoRoundTrip(uint32 secs) public view {
        assertEq(h.parseIsoTime(bytes(iso(secs))), 1_800_000_000 + uint256(secs));
    }

    function test_isoRejectsMalformed() public {
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseIsoTime("2026-12-20 20:10:55Z");
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseIsoTime("2026-13-20T20:10:55Z");
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseIsoTime("2026-12-20T20:10:55+01:00");
    }

    // ---- flat parser -----------------------------------------------------------------------

    function keys2() internal pure returns (string[] memory k) {
        k = new string[](2);
        (k[0], k[1]) = ("a", "b");
    }

    function test_flatAnyOrderAndEscapes() public view {
        bytes[] memory v = h.parseFlat('{"b":"x\\"y","a":"1"}', keys2());
        assertEq(string(v[0]), "1");
        assertEq(string(v[1]), 'x\\"y');
    }

    function test_flatRejectsDuplicatesExtrasMissingAndSpaces() public {
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseFlat('{"a":"1","a":"2"}', keys2());
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseFlat('{"a":"1","b":"2","c":"3"}', keys2());
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseFlat('{"a":"1"}', keys2());
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseFlat('{"a":"1", "b":"2"}', keys2());
        vm.expectRevert(GitHubProof.BadData.selector);
        h.parseFlat('{"a":1,"b":"2"}', keys2());
    }

    function test_mentionsIgnoresCase() public view {
        address w = 0xA17CBCC5247856d538290DE3bf2016189dCef259;
        assertTrue(h.mentions("pay me at 0xA17CBCC5247856d538290DE3bf2016189dCef259 thanks", w));
        assertTrue(h.mentions("0xa17cbcc5247856d538290de3bf2016189dcef259", w));
        assertFalse(h.mentions("0xa17cbcc5247856d538290de3bf2016189dcef25", w));
        assertFalse(h.mentions("", w));
    }

    // ---- linking ---------------------------------------------------------------------------

    function test_link() public {
        linkDev();
        assertEq(s.walletOf(DEV), dev);
        assertEq(s.githubOf(dev), DEV);
        assertEq(s.loginOf(DEV), "dev-one");
    }

    function test_linkNeedsTheCallerAsRecipient() public {
        Attestation memory a = linkAtt(dev, "dev-one", DEV, bioFor(dev), nowMs());
        vm.prank(stranger);
        vm.expectRevert(Shipped.NotRecipient.selector);
        s.link(a);
    }

    function test_linkNeedsTheAddressInTheBio() public {
        Attestation memory a = linkAtt(dev, "dev-one", DEV, bioFor(stranger), nowMs());
        vm.prank(dev);
        vm.expectRevert(Shipped.NotInBio.selector);
        s.link(a);
    }

    function test_linkRefusesAnOldProof() public {
        Attestation memory a = linkAtt(dev, "dev-one", DEV, bioFor(dev), nowMs() - 2 hours * 1000);
        vm.prank(dev);
        vm.expectRevert(Shipped.StaleLink.selector);
        s.link(a);
    }

    function test_linkUrlMustNameTheSameLogin() public {
        Attestation memory a = linkAtt(dev, "dev-one", DEV, bioFor(dev), nowMs());
        a.request.url = "https://api.github.com/users/someone-else";
        sign(a);
        vm.prank(dev);
        vm.expectRevert(GitHubProof.WrongRequest.selector);
        s.link(a);
    }

    function test_relinkMovesTheAccountAndOldProofsCannotUndoIt() public {
        Attestation memory first = linkAtt(dev, "dev-one", DEV, bioFor(dev), nowMs());
        vm.prank(dev);
        s.link(first);

        address next = makeAddr("next");
        vm.warp(block.timestamp + 10 minutes);
        Attestation memory second = linkAtt(next, "dev-one", DEV, bioFor(next), nowMs());
        vm.prank(next);
        s.link(second);
        assertEq(s.walletOf(DEV), next);
        assertEq(s.githubOf(dev), 0);

        vm.prank(dev);
        vm.expectRevert(Shipped.StaleLink.selector);
        s.link(first);
    }

    // ---- claims ----------------------------------------------------------------------------

    function claimWith(uint64 pr, bool merged, uint256 afterPost, uint64 author, string memory base) internal {
        s.claim(id, pr, pullAtt(REPO, pr, merged, iso(afterPost), author, base));
    }

    /// Builds the proof first: expectRevert applies to the next call, and signing is a call.
    function claimFails(bytes4 err, uint64 pr, bool merged, uint256 afterPost, uint64 author, string memory base)
        internal
    {
        Attestation memory a = pullAtt(REPO, pr, merged, iso(afterPost), author, base);
        vm.expectRevert(err);
        s.claim(id, pr, a);
    }

    function test_fullFlowPaysAfterReview() public {
        linkDev();
        vm.warp(block.timestamp + 2 days);
        vm.prank(stranger);
        claimWith(5, true, 1 days, DEV, "main");
        Shipped.Bounty memory b = s.bounty(id);
        assertEq(uint8(b.state), uint8(Shipped.State.Claimed));
        assertEq(b.dev, DEV);

        vm.expectRevert(Shipped.TooEarly.selector);
        s.release(id);
        vm.warp(block.timestamp + REVIEW);
        vm.prank(stranger);
        s.release(id);
        assertEq(t.balanceOf(dev), 500e18);
    }

    function test_funderCanApproveAtOnce() public {
        linkDev();
        claimWith(5, true, 0, DEV, "main");
        vm.prank(stranger);
        vm.expectRevert(Shipped.NotFunder.selector);
        s.approve(id);
        vm.prank(funder);
        s.approve(id);
        assertEq(t.balanceOf(dev), 500e18);
    }

    function test_rejectReopensAndThatPrCannotClaimAgain() public {
        linkDev();
        claimWith(5, true, 0, DEV, "main");
        vm.prank(funder);
        s.reject(id);
        assertEq(uint8(s.bounty(id).state), uint8(Shipped.State.Open));
        claimFails(Shipped.Rejected.selector, 5, true, 0, DEV, "main");
        claimWith(6, true, 60, DEV, "main"); // another PR still can
    }

    function test_rejectOnlyDuringReview() public {
        linkDev();
        claimWith(5, true, 0, DEV, "main");
        vm.warp(block.timestamp + REVIEW);
        vm.prank(funder);
        vm.expectRevert(Shipped.TooLate.selector);
        s.reject(id);
    }

    function test_claimChecks() public {
        linkDev();
        claimFails(Shipped.NotMerged.selector, 5, false, 0, DEV, "main");
        claimFails(Shipped.WrongBranch.selector, 5, true, 0, DEV, "dev");
        claimFails(Shipped.NotLinked.selector, 5, true, 0, 99, "main");
    }

    function test_mergedBeforeThePostDoesNotCount() public {
        linkDev();
        vm.warp(block.timestamp + 1 days);
        Attestation memory a = pullAtt(REPO, 5, true, "2027-01-15T07:59:59Z", DEV, "main");
        vm.expectRevert(Shipped.MergedBeforePost.selector);
        s.claim(id, 5, a);
    }

    function test_proofForAnotherPrOrRepoIsRefused() public {
        linkDev();
        Attestation memory a = pullAtt(REPO, 5, true, iso(0), DEV, "main");
        vm.expectRevert(GitHubProof.WrongRequest.selector);
        s.claim(id, 6, a);
        Attestation memory b = pullAtt("acme/other", 5, true, iso(0), DEV, "main");
        vm.expectRevert(GitHubProof.WrongRequest.selector);
        s.claim(id, 5, b);
    }

    function test_noClaimAfterDeadlineAndRefund() public {
        linkDev();
        vm.warp(block.timestamp + 30 days + 1);
        claimFails(Shipped.TooLate.selector, 5, true, 0, DEV, "main");
        vm.prank(stranger);
        vm.expectRevert(Shipped.NotFunder.selector);
        s.refund(id);
        vm.prank(funder);
        s.refund(id);
        assertEq(t.balanceOf(funder), 1000e18);
    }

    function test_noRefundBeforeDeadlineOrWhileClaimed() public {
        linkDev();
        vm.prank(funder);
        vm.expectRevert(Shipped.TooEarly.selector);
        s.refund(id);
        claimWith(5, true, 0, DEV, "main");
        vm.warp(block.timestamp + 31 days);
        vm.prank(funder);
        vm.expectRevert(Shipped.WrongState.selector);
        s.refund(id);
        s.release(id); // a claim made in time still pays
        assertEq(t.balanceOf(dev), 500e18);
    }

    function test_paysTheWalletLinkedAtPaymentTime() public {
        linkDev();
        claimWith(5, true, 0, DEV, "main");
        address next = makeAddr("next");
        vm.warp(block.timestamp + 1 hours);
        Attestation memory a = linkAtt(next, "dev-one", DEV, bioFor(next), nowMs());
        vm.prank(next);
        s.link(a);
        vm.warp(block.timestamp + REVIEW);
        s.release(id);
        assertEq(t.balanceOf(next), 500e18);
        assertEq(t.balanceOf(dev), 0);
    }

    function test_postChecks() public {
        vm.startPrank(funder);
        vm.expectRevert(Shipped.Bad.selector);
        s.post(REPO, "main", 1, 0, uint64(block.timestamp + 30 days));
        vm.expectRevert(Shipped.Bad.selector);
        s.post(REPO, "main", 1, 1e18, uint64(block.timestamp + REVIEW));
        vm.stopPrank();
    }

    function test_paidBountyCannotBeClaimedOrRefundedAgain() public {
        linkDev();
        claimWith(5, true, 0, DEV, "main");
        vm.prank(funder);
        s.approve(id);
        claimFails(Shipped.WrongState.selector, 6, true, 0, DEV, "main");
        vm.warp(block.timestamp + 31 days);
        vm.prank(funder);
        vm.expectRevert(Shipped.WrongState.selector);
        s.refund(id);
    }
}
