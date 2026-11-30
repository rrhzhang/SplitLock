// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface ISplitLock {
    function joinTrip(uint256 tripId) external payable;
    function voteToSettle(uint256 tripId) external;
    function withdraw(uint256 tripId) external;
}

/// @dev Test fixture, not deployed: a trip member that rejects ETH, used to check that withdraw()
///      reverts with TransferFailed for this member without affecting anyone else.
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
