// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// TEST-ONLY helper (not part of the project, don't upload to Remix): a trip member whose address
// refuses ETH, used to check that withdraw() reverts with TransferFailed without affecting others.
interface ISplitLock {
    function joinTrip(uint256 tripId) external payable;
    function voteToSettle(uint256 tripId) external;
    function withdraw(uint256 tripId) external;
}

contract RejectingMember {
    ISplitLock private immutable splitLock;

    constructor(ISplitLock _splitLock) payable {
        splitLock = _splitLock;
    }

    function join(uint256 tripId, uint256 amount) external { splitLock.joinTrip{value: amount}(tripId); }
    function vote(uint256 tripId) external { splitLock.voteToSettle(tripId); }
    function withdraw(uint256 tripId) external { splitLock.withdraw(tripId); }
    // No receive() or fallback(), so any ETH sent here is rejected.
}
