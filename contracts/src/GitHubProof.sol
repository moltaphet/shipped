// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// Primus attestation layout, field for field. `reponseResolve` is Primus's own spelling.
struct AttNetworkRequest {
    string url;
    string header;
    string method;
    string body;
}

struct AttNetworkResponseResolve {
    string keyName;
    string parseType;
    string parsePath;
}

struct Attestor {
    address attestorAddr;
    string url;
}

struct Attestation {
    address recipient;
    AttNetworkRequest request;
    AttNetworkResponseResolve[] reponseResolve;
    string data;
    string attConditions;
    uint64 timestamp;
    string additionParams;
    Attestor[] attestors;
    bytes[] signatures;
}

/// Checks Primus attestations of two public GitHub API reads:
///   GET https://api.github.com/users/{login}              reveals login, id, bio
///   GET https://api.github.com/repos/{repo}/pulls/{n}     reveals merged, merged_at, user.id, base repo, base ref
///
/// The signed hash packs its fields with no separators, so every field is pinned exactly:
/// otherwise bytes could move from one field into the next and still hash the same.
/// Formats below are taken from real attestations made on 20 Dec 2026: header and body are
/// recorded empty, parseType empty, and `data` lists its keys in alphabetical order (the
/// parser accepts any order anyway).
library GitHubProof {
    error SignatureCount();
    error BadSignature();
    error WrongAttestor();
    error WrongRequest();
    error WrongResolves();
    error WrongConditions();
    error WrongParams();
    error BadData();

    string internal constant API = "https://api.github.com/";
    string internal constant PARAMS = '{"algorithmType":"proxytls"}';
    string internal constant LINK_CONDITIONS =
        '[{"op":"REVEAL_STRING","field":"$.login","reveal_id":"login"},{"op":"REVEAL_STRING","field":"$.id","reveal_id":"id"},{"op":"REVEAL_STRING","field":"$.bio","reveal_id":"bio"}]';
    string internal constant PR_CONDITIONS =
        '[{"op":"REVEAL_STRING","field":"$.merged","reveal_id":"merged"},{"op":"REVEAL_STRING","field":"$.merged_at","reveal_id":"mergedAt"},{"op":"REVEAL_STRING","field":"$.user.id","reveal_id":"author"},{"op":"REVEAL_STRING","field":"$.base.repo.full_name","reveal_id":"repo"},{"op":"REVEAL_STRING","field":"$.base.ref","reveal_id":"base"}]';
    // secp256k1 order / 2: higher s values are the malleable twin of a valid signature.
    uint256 private constant HALF_N = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    struct Link {
        string login;
        uint64 id; // GitHub's numeric user id: it survives a rename, the login does not
        string bio; // exactly as revealed, JSON escapes included
    }

    struct Pull {
        bool merged;
        uint64 mergedAt; // unix seconds
        uint64 author; // numeric user id
        string repo; // base repository, owner/name
        string base; // base branch
    }

    // ---- signature ------------------------------------------------------------------------

    /// Primus's attestation hash (see PrimusZKTLS.encodeAttestation).
    function hash(Attestation calldata a) internal pure returns (bytes32) {
        AttNetworkRequest calldata q = a.request;
        bytes memory resolves;
        for (uint256 i; i < a.reponseResolve.length; ++i) {
            AttNetworkResponseResolve calldata r = a.reponseResolve[i];
            resolves = bytes.concat(resolves, bytes(r.keyName), bytes(r.parseType), bytes(r.parsePath));
        }
        return keccak256(
            abi.encodePacked(
                a.recipient,
                keccak256(abi.encodePacked(q.url, q.header, q.method, q.body)),
                keccak256(resolves),
                a.data,
                a.attConditions,
                a.timestamp,
                a.additionParams
            )
        );
    }

    /// The signer of `digest`, refusing malformed and malleable signatures.
    function recover(bytes32 digest, bytes calldata sig) internal pure returns (address signer) {
        if (sig.length != 65) revert BadSignature();
        bytes32 r = bytes32(sig[0:32]);
        bytes32 s = bytes32(sig[32:64]);
        uint8 v = uint8(sig[64]);
        if (v < 27) v += 27;
        if ((v != 27 && v != 28) || uint256(s) > HALF_N) revert BadSignature();
        signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) revert BadSignature();
    }

    // ---- the two reads ----------------------------------------------------------------------

    /// A profile read. The login in the URL must be the login GitHub returned, so the id and
    /// bio belong to the account the URL names.
    function verifyLink(Attestation calldata a, address attestor) internal pure returns (Link memory out) {
        _common(a, attestor, LINK_CONDITIONS, _keys3("login", "id", "bio"));
        bytes[] memory v = parseFlat(bytes(a.data), _sorted(_keys3("login", "id", "bio")));
        // sorted keys: bio, id, login
        out.bio = string(v[0]);
        out.id = _uint64(v[1]);
        out.login = string(v[2]);
        if (bytes(out.login).length == 0) revert BadData();
        if (!_eq(a.request.url, string.concat(API, "users/", out.login))) revert WrongRequest();
    }

    /// A pull request read for `repo` and `number`. The URL is rebuilt here, so the proof can only
    /// be about that pull request.
    function verifyPull(Attestation calldata a, address attestor, string memory repo, uint256 number)
        internal
        pure
        returns (Pull memory out)
    {
        string[] memory keys = new string[](5);
        (keys[0], keys[1], keys[2], keys[3], keys[4]) = ("merged", "mergedAt", "author", "repo", "base");
        _common(a, attestor, PR_CONDITIONS, keys);
        if (!_eq(a.request.url, string.concat(API, "repos/", repo, "/pulls/", _dec(number)))) revert WrongRequest();
        bytes[] memory v = parseFlat(bytes(a.data), _sorted(keys));
        // sorted keys: author, base, merged, mergedAt, repo
        out.author = _uint64(v[0]);
        out.base = string(v[1]);
        if (keccak256(v[2]) == keccak256("true")) out.merged = true;
        else if (keccak256(v[2]) != keccak256("false")) revert BadData();
        if (out.merged) out.mergedAt = parseIsoTime(v[3]);
        out.repo = string(v[4]);
    }

    function _common(Attestation calldata a, address attestor, string memory conditions, string[] memory keys)
        private
        pure
    {
        if (a.signatures.length != 1) revert SignatureCount();
        if (recover(hash(a), a.signatures[0]) != attestor) revert WrongAttestor();
        if (!_eq(a.request.method, "GET")) revert WrongRequest();
        string calldata h = a.request.header;
        if (!(_eq(h, "") || _eq(h, "{}"))) revert WrongRequest();
        if (bytes(a.request.body).length != 0) revert WrongRequest();
        // What fills each key is decided by the conditions, so they are pinned exactly.
        if (!_eq(a.attConditions, conditions)) revert WrongConditions();
        if (!_eq(a.additionParams, PARAMS)) revert WrongParams();
        AttNetworkResponseResolve[] calldata rr = a.reponseResolve;
        if (rr.length != keys.length) revert WrongResolves();
        for (uint256 i; i < rr.length; ++i) {
            if (!_eq(rr[i].keyName, keys[i]) || !(bytes(rr[i].parseType).length == 0 || _eq(rr[i].parseType, "json"))) {
                revert WrongResolves();
            }
        }
    }

    // ---- parsing ----------------------------------------------------------------------------

    /// Strict parser for a flat object whose values are all JSON strings, e.g.
    /// `{"a":"1","b":"x\"y"}`. Returns the raw value bytes for `keys` (which must be sorted),
    /// in that order. Every key must appear exactly once and nothing else may appear; keys may
    /// come in any order. No whitespace is allowed, as Primus writes none.
    function parseFlat(bytes memory d, string[] memory keys) internal pure returns (bytes[] memory vals) {
        uint256 n = keys.length;
        vals = new bytes[](n);
        bool[] memory seen = new bool[](n);
        if (d.length < 2 || d[0] != "{" || d[d.length - 1] != "}") revert BadData();
        uint256 i = 1;
        for (uint256 count; count < n; ++count) {
            if (count > 0) {
                if (d[i] != ",") revert BadData();
                ++i;
            }
            (bytes memory key, uint256 j) = _string(d, i);
            if (j >= d.length || d[j] != ":") revert BadData();
            (bytes memory val, uint256 k) = _string(d, j + 1);
            uint256 slot = n;
            for (uint256 s; s < n; ++s) {
                if (keccak256(key) == keccak256(bytes(keys[s]))) slot = s;
            }
            if (slot == n || seen[slot]) revert BadData();
            seen[slot] = true;
            vals[slot] = val;
            i = k;
        }
        if (i != d.length - 1) revert BadData();
    }

    /// The JSON string starting at d[i] (which must be a quote): its raw contents, and the index
    /// just past the closing quote. Escapes are skipped over, not decoded.
    function _string(bytes memory d, uint256 i) private pure returns (bytes memory s, uint256 end) {
        if (i >= d.length || d[i] != '"') revert BadData();
        uint256 j = i + 1;
        while (j < d.length && d[j] != '"') {
            if (d[j] == "\\") ++j;
            ++j;
        }
        if (j >= d.length) revert BadData();
        s = new bytes(j - i - 1);
        for (uint256 k; k < s.length; ++k) {
            s[k] = d[i + 1 + k];
        }
        end = j + 1;
    }

    /// `YYYY-MM-DDTHH:MM:SSZ` to unix seconds.
    function parseIsoTime(bytes memory t) internal pure returns (uint64) {
        if (
            t.length != 20 || t[4] != "-" || t[7] != "-" || t[10] != "T" || t[13] != ":" || t[16] != ":"
                || t[19] != "Z"
        ) revert BadData();
        uint256 y = _digits(t, 0, 4);
        uint256 mo = _digits(t, 5, 2);
        uint256 d = _digits(t, 8, 2);
        uint256 h = _digits(t, 11, 2);
        uint256 mi = _digits(t, 14, 2);
        uint256 s = _digits(t, 17, 2);
        if (y < 1970 || mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59) revert BadData();
        return uint64(_days(y, mo, d) * 86400 + h * 3600 + mi * 60 + s);
    }

    /// Days since 1970-01-01 for a proleptic Gregorian date (Howard Hinnant's days_from_civil).
    function _days(uint256 y, uint256 m, uint256 d) private pure returns (uint256) {
        if (m <= 2) y -= 1;
        uint256 era = y / 400;
        uint256 yoe = y - era * 400;
        uint256 doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1;
        uint256 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        return era * 146097 + doe - 719468;
    }

    function _digits(bytes memory t, uint256 at, uint256 len) private pure returns (uint256 v) {
        for (uint256 k; k < len; ++k) {
            uint8 c = uint8(t[at + k]);
            if (c < 48 || c > 57) revert BadData();
            v = v * 10 + (c - 48);
        }
    }

    function _uint64(bytes memory b) private pure returns (uint64) {
        if (b.length == 0 || b.length > 19 || (b.length > 1 && b[0] == "0")) revert BadData();
        return uint64(_digits(b, 0, b.length));
    }

    // ---- small helpers ----------------------------------------------------------------------

    /// True if `hay` contains the lowercase hex of `who` (with 0x), ignoring case in `hay`.
    function mentions(string memory hay, address who) internal pure returns (bool) {
        bytes memory h = bytes(hay);
        bytes memory n = bytes(hexOf(who));
        if (h.length < n.length) return false;
        for (uint256 i; i + n.length <= h.length; ++i) {
            uint256 k;
            while (k < n.length && _lower(h[i + k]) == n[k]) ++k;
            if (k == n.length) return true;
        }
        return false;
    }

    function hexOf(address who) internal pure returns (string memory) {
        bytes memory out = new bytes(42);
        out[0] = "0";
        out[1] = "x";
        bytes16 digits = "0123456789abcdef";
        uint160 x = uint160(who);
        for (uint256 i = 42; i > 2; --i) {
            out[i - 1] = digits[x & 0xf];
            x >>= 4;
        }
        return string(out);
    }

    function _lower(bytes1 c) private pure returns (bytes1) {
        return (c >= "A" && c <= "Z") ? bytes1(uint8(c) + 32) : c;
    }

    function _dec(uint256 v) private pure returns (string memory) {
        if (v == 0) return "0";
        bytes memory b;
        while (v > 0) {
            b = bytes.concat(bytes1(uint8(48 + v % 10)), b);
            v /= 10;
        }
        return string(b);
    }

    function _keys3(string memory a, string memory b, string memory c) private pure returns (string[] memory k) {
        k = new string[](3);
        (k[0], k[1], k[2]) = (a, b, c);
    }

    /// Insertion sort by bytes, for a handful of short keys.
    function _sorted(string[] memory k) private pure returns (string[] memory s) {
        s = new string[](k.length);
        for (uint256 i; i < k.length; ++i) {
            s[i] = k[i];
        }
        for (uint256 i = 1; i < s.length; ++i) {
            string memory x = s[i];
            uint256 j = i;
            while (j > 0 && _less(x, s[j - 1])) {
                s[j] = s[j - 1];
                --j;
            }
            s[j] = x;
        }
    }

    function _less(string memory a, string memory b) private pure returns (bool) {
        bytes memory x = bytes(a);
        bytes memory y = bytes(b);
        uint256 n = x.length < y.length ? x.length : y.length;
        for (uint256 i; i < n; ++i) {
            if (x[i] != y[i]) return x[i] < y[i];
        }
        return x.length < y.length;
    }

    function _eq(string calldata a, string memory b) private pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
