// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {GitHubProof, Attestation} from "./GitHubProof.sol";

interface IERC20 {
    function transfer(address to, uint256 v) external returns (bool);
    function transferFrom(address from, address to, uint256 v) external returns (bool);
}

/// Bounties on GitHub issues, paid when a pull request is merged.
///
/// A developer links their GitHub account once by putting their wallet address in their
/// GitHub bio and submitting a Primus proof of the profile. Anyone can then claim a bounty
/// with a Primus proof that a pull request by a linked account was merged into the bounty's
/// repository and branch after the bounty was posted. The funder has a review window to
/// reject a claim (a merged PR that does not fix the issue); otherwise anyone can release
/// the payment to the developer's linked wallet. A merge is something only the repository's
/// maintainers can do, which is what keeps claims scarce.
contract Shipped {
    using GitHubProof for Attestation;

    enum State {
        None,
        Open,
        Claimed,
        Paid,
        Refunded
    }

    struct Bounty {
        address funder;
        uint96 amount;
        uint64 postedAt;
        uint64 deadline; // claims after this are refused; an open bounty can then be refunded
        uint64 issue; // shown, not proven: the review window is what ties a PR to the issue
        State state;
        uint64 pr; // pending or paid pull request
        uint64 dev; // its author's GitHub id
        uint64 claimedAt;
        string repo; // owner/name, exactly as the GitHub API spells it
        string branch; // base branch the PR must be merged into
    }

    error Bad();
    error WrongState();
    error NotFunder();
    error TooEarly();
    error TooLate();
    error NotRecipient();
    error NotInBio();
    error StaleLink();
    error NotLinked();
    error NotMerged();
    error WrongRepo();
    error WrongBranch();
    error MergedBeforePost();
    error Rejected();

    event Linked(uint64 indexed github, address indexed wallet, string login);
    event Posted(uint256 indexed id, address indexed funder, string repo, uint64 issue, uint256 amount, uint64 deadline);
    event Claimed(uint256 indexed id, uint64 pr, uint64 indexed dev);
    event ClaimRejected(uint256 indexed id, uint64 pr);
    event Paid(uint256 indexed id, uint64 indexed dev, address wallet, uint256 amount);
    event Refunded(uint256 indexed id);

    IERC20 public immutable token;
    address public immutable attestor;
    uint64 public immutable review; // seconds the funder has to reject a claim
    uint64 public constant LINK_MAX_AGE = 1 hours;

    Bounty[] internal _bounties;
    mapping(uint64 github => address) public walletOf;
    mapping(address => uint64) public githubOf;
    mapping(uint64 github => string) public loginOf;
    mapping(uint64 github => uint64) public linkedAtMs; // attestation time of the current link
    mapping(uint256 id => mapping(uint64 pr => bool)) public rejected;

    constructor(IERC20 token_, address attestor_, uint64 review_) {
        if (address(token_) == address(0) || attestor_ == address(0) || review_ == 0) revert Bad();
        token = token_;
        attestor = attestor_;
        review = review_;
    }

    // ---- accounts ---------------------------------------------------------------------------

    /// Link the GitHub account in `a` to the caller. The proof must be made for the caller, be
    /// at most an hour old, and the profile's bio must contain the caller's address.
    function link(Attestation calldata a) external {
        if (a.recipient != msg.sender) revert NotRecipient();
        GitHubProof.Link memory l = a.verifyLink(attestor);
        if (!GitHubProof.mentions(l.bio, msg.sender)) revert NotInBio();
        uint256 nowMs = block.timestamp * 1000;
        if (a.timestamp + LINK_MAX_AGE * 1000 < nowMs || a.timestamp > nowMs + 5 minutes * 1000) revert StaleLink();
        // A newer link wins; an older proof cannot be replayed to undo it.
        if (a.timestamp <= linkedAtMs[l.id]) revert StaleLink();

        address old = walletOf[l.id];
        if (old != address(0)) delete githubOf[old];
        uint64 prev = githubOf[msg.sender];
        if (prev != 0 && prev != l.id) delete walletOf[prev];
        walletOf[l.id] = msg.sender;
        githubOf[msg.sender] = l.id;
        loginOf[l.id] = l.login;
        linkedAtMs[l.id] = a.timestamp;
        emit Linked(l.id, msg.sender, l.login);
    }

    // ---- bounties ---------------------------------------------------------------------------

    function post(string calldata repo, string calldata branch, uint64 issue, uint96 amount, uint64 deadline)
        external
        returns (uint256 id)
    {
        if (amount == 0 || issue == 0 || bytes(repo).length == 0 || bytes(branch).length == 0) revert Bad();
        if (deadline < block.timestamp + 2 * review) revert Bad();
        if (!token.transferFrom(msg.sender, address(this), amount)) revert Bad();
        id = _bounties.length;
        Bounty storage b = _bounties.push();
        b.funder = msg.sender;
        b.amount = amount;
        b.postedAt = uint64(block.timestamp);
        b.deadline = deadline;
        b.issue = issue;
        b.state = State.Open;
        b.repo = repo;
        b.branch = branch;
        emit Posted(id, msg.sender, repo, issue, amount, deadline);
    }

    /// Claim with a proof that pull request `pr` in the bounty's repository was merged into its
    /// branch after the bounty was posted, by a linked account. Anyone may submit it: the money
    /// can only go to the author's linked wallet.
    function claim(uint256 id, uint64 pr, Attestation calldata a) external {
        Bounty storage b = _get(id);
        if (b.state != State.Open) revert WrongState();
        if (block.timestamp > b.deadline) revert TooLate();
        if (rejected[id][pr]) revert Rejected();
        GitHubProof.Pull memory p = a.verifyPull(attestor, b.repo, pr);
        if (!p.merged) revert NotMerged();
        if (keccak256(bytes(p.repo)) != keccak256(bytes(b.repo))) revert WrongRepo();
        if (keccak256(bytes(p.base)) != keccak256(bytes(b.branch))) revert WrongBranch();
        if (p.mergedAt < b.postedAt) revert MergedBeforePost();
        if (walletOf[p.author] == address(0)) revert NotLinked();
        (b.state, b.pr, b.dev, b.claimedAt) = (State.Claimed, pr, p.author, uint64(block.timestamp));
        emit Claimed(id, pr, p.author);
    }

    /// The funder says the claimed PR does not fix the issue. Only during the review window.
    /// The same PR can never claim this bounty again.
    function reject(uint256 id) external {
        Bounty storage b = _get(id);
        if (msg.sender != b.funder) revert NotFunder();
        if (b.state != State.Claimed) revert WrongState();
        if (block.timestamp >= b.claimedAt + review) revert TooLate();
        rejected[id][b.pr] = true;
        emit ClaimRejected(id, b.pr);
        (b.state, b.pr, b.dev, b.claimedAt) = (State.Open, 0, 0, 0);
    }

    /// The funder pays at once instead of waiting out the review window.
    function approve(uint256 id) external {
        Bounty storage b = _get(id);
        if (msg.sender != b.funder) revert NotFunder();
        if (b.state != State.Claimed) revert WrongState();
        _pay(id, b);
    }

    /// Anyone, once the review window has passed without a rejection.
    function release(uint256 id) external {
        Bounty storage b = _get(id);
        if (b.state != State.Claimed) revert WrongState();
        if (block.timestamp < b.claimedAt + review) revert TooEarly();
        _pay(id, b);
    }

    /// The funder takes the money back after the deadline if nothing is claimed.
    function refund(uint256 id) external {
        Bounty storage b = _get(id);
        if (msg.sender != b.funder) revert NotFunder();
        if (b.state != State.Open) revert WrongState();
        if (block.timestamp <= b.deadline) revert TooEarly();
        b.state = State.Refunded;
        emit Refunded(id);
        if (!token.transfer(b.funder, b.amount)) revert Bad();
    }

    // ---- views ------------------------------------------------------------------------------

    function count() external view returns (uint256) {
        return _bounties.length;
    }

    function bounty(uint256 id) external view returns (Bounty memory) {
        return _get(id);
    }

    // ---- internals --------------------------------------------------------------------------

    function _pay(uint256 id, Bounty storage b) private {
        address to = walletOf[b.dev];
        if (to == address(0)) revert NotLinked(); // unlinked since the claim: wait for a relink
        b.state = State.Paid;
        emit Paid(id, b.dev, to, b.amount);
        if (!token.transfer(to, b.amount)) revert Bad();
    }

    function _get(uint256 id) private view returns (Bounty storage) {
        if (id >= _bounties.length) revert Bad();
        return _bounties[id];
    }
}
