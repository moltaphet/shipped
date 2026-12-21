// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {GitHubProof, Attestation, AttNetworkRequest, AttNetworkResponseResolve, Attestor} from "../src/GitHubProof.sol";

/// Exposes the library with calldata arguments, as the contract uses it.
contract Harness {
    function hash(Attestation calldata a) external pure returns (bytes32) {
        return GitHubProof.hash(a);
    }

    function verifyLink(Attestation calldata a, address attestor) external pure returns (GitHubProof.Link memory) {
        return GitHubProof.verifyLink(a, attestor);
    }

    function verifyPull(Attestation calldata a, address attestor, string calldata repo, uint256 n)
        external
        pure
        returns (GitHubProof.Pull memory)
    {
        return GitHubProof.verifyPull(a, attestor, repo, n);
    }

    function parseIsoTime(bytes calldata t) external pure returns (uint64) {
        return GitHubProof.parseIsoTime(t);
    }

    function parseFlat(bytes calldata d, string[] calldata keys) external pure returns (bytes[] memory) {
        return GitHubProof.parseFlat(d, keys);
    }

    function mentions(string calldata hay, address who) external pure returns (bool) {
        return GitHubProof.mentions(hay, who);
    }
}

/// Builds and signs attestations in the exact format Primus produces for GitHub reads.
abstract contract Signer is Test {
    Harness internal h = new Harness();
    uint256 internal constant KEY = 0xA11CE;
    address internal ATTESTOR = vm.addr(KEY);

    function _base(address recipient, string memory url, uint64 ts) internal pure returns (Attestation memory a) {
        a.recipient = recipient;
        a.request = AttNetworkRequest(url, "", "GET", "");
        a.timestamp = ts;
        a.additionParams = GitHubProof.PARAMS;
        a.attestors = new Attestor[](1);
        a.attestors[0] = Attestor(address(0), "https://primuslabs.xyz");
    }

    function linkAtt(address recipient, string memory login, uint64 id, string memory bio, uint64 ts)
        internal
        returns (Attestation memory a)
    {
        a = _base(recipient, string.concat("https://api.github.com/users/", login), ts);
        a.reponseResolve = new AttNetworkResponseResolve[](3);
        a.reponseResolve[0] = AttNetworkResponseResolve("login", "", "$.login");
        a.reponseResolve[1] = AttNetworkResponseResolve("id", "", "$.id");
        a.reponseResolve[2] = AttNetworkResponseResolve("bio", "", "$.bio");
        a.attConditions = GitHubProof.LINK_CONDITIONS;
        a.data = string.concat('{"bio":"', bio, '","id":"', vm.toString(id), '","login":"', login, '"}');
        sign(a);
    }

    function pullAtt(string memory repo, uint256 n, bool merged, string memory mergedAt, uint64 author, string memory base)
        internal
        returns (Attestation memory a)
    {
        a = _base(address(0xC0FFEE), string.concat("https://api.github.com/repos/", repo, "/pulls/", vm.toString(n)), 1);
        a.reponseResolve = new AttNetworkResponseResolve[](5);
        a.reponseResolve[0] = AttNetworkResponseResolve("merged", "", "$.merged");
        a.reponseResolve[1] = AttNetworkResponseResolve("mergedAt", "", "$.merged_at");
        a.reponseResolve[2] = AttNetworkResponseResolve("author", "", "$.user.id");
        a.reponseResolve[3] = AttNetworkResponseResolve("repo", "", "$.base.repo.full_name");
        a.reponseResolve[4] = AttNetworkResponseResolve("base", "", "$.base.ref");
        a.attConditions = GitHubProof.PR_CONDITIONS;
        a.data = string.concat(
            '{"author":"', vm.toString(author), '","base":"', base, '","merged":"', merged ? "true" : "false",
            '","mergedAt":"', mergedAt, '","repo":"', repo, '"}'
        );
        sign(a);
    }

    function sign(Attestation memory a) internal view {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(KEY, h.hash(a));
        a.signatures = new bytes[](1);
        a.signatures[0] = abi.encodePacked(r, s, v);
    }
}
