// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IFeeTreasury
 * @dev Full interface for FeeTreasury contract to keep ABI in sync with implementation
 */
interface IFeeTreasury {
  event FeeReceived(
    address indexed token,
    address indexed from,
    uint256 amount,
    uint256 updatedBalance,
    uint256 totalCollected,
    uint256 timestamp
  );

  event FeeWithdrawn(
    address indexed token,
    address indexed to,
    address indexed by,
    uint256 amount,
    uint256 remainingBalance,
    uint256 totalWithdrawn,
    string reason
  );

  event WithdrawalSignerUpdated(
    address indexed previousSigner,
    address indexed updatedSigner,
    address indexed by
  );

  event OneOfTwoRequirementUpdated(bool required, address indexed by);

  event AuthorizedCollectorUpdated(address indexed collector, bool authorized, address indexed by);

  event EmergencyRecovery(
    address indexed token,
    address indexed to,
    address indexed by,
    uint256 amount,
    bool wasTracked,
    string reason
  );

  event BalanceReconciled(
    address indexed token,
    uint256 previousTrackedBalance,
    uint256 actualBalance,
    uint256 adjustment,
    address indexed by
  );

  event WithdrawalWhitelistUpdated(address indexed account, bool whitelisted, address indexed by);

  function addAuthorizedCollector(address collector) external;

  function addToWithdrawalWhitelist(address account) external;

  function authorizedCollectors(address collector) external view returns (bool);

  function batchAddToWithdrawalWhitelist(address[] calldata accounts) external;

  function batchRemoveFromWithdrawalWhitelist(address[] calldata accounts) external;

  function batchWithdrawFees(
    address[] calldata tokens,
    address to,
    uint256[] calldata amounts
  ) external;

  function canWithdraw(address token, uint256 amount) external view returns (bool);

  function checkAllDiscrepancies()
    external
    view
    returns (address[] memory tokensWithDiscrepancy, uint256[] memory discrepancies);

  function emergencyRecover(address token, address to, uint256 amount) external;

  function feeTokens(uint256 index) external view returns (address);

  function getBalanceDiscrepancy(address token)
    external
    view
    returns (
      uint256 actualBalance,
      uint256 trackedBalance,
      uint256 discrepancy,
      bool hasDiscrepancy
    );

  function getFeeSummary()
    external
    view
    returns (
      address[] memory tokens,
      uint256[] memory totalCollected,
      uint256[] memory availableBalances
    );

  function getFeeTokens() external view returns (address[] memory);

  function getTokenFees(address token)
    external
    view
    returns (uint256 totalCollected, uint256 totalWithdrawn, uint256 availableBalance);

  function getWhitelistedAddresses() external view returns (address[] memory);

  function getWhitelistedCount() external view returns (uint256);

  function isAuthorizedCollector(address collector) external view returns (bool);

  function isTokenTracked(address token) external view returns (bool);

  function isWhitelisted(address account) external view returns (bool);

  function notifyFeeCollection(address token, uint256 amount) external;

  function owner() external view returns (address);

  function reconcileAllBalances() external;

  function reconcileBalance(address token) external;

  function removeAuthorizedCollector(address collector) external;

  function removeFromWithdrawalWhitelist(address account) external;

  function renounceOwnership() external;

  function requiresOneOfTwo() external view returns (bool);

  function setOneOfTwoRequirement(bool required) external;

  function setWithdrawalSigner(address updatedSigner) external;

  function tokenFees(address token)
    external
    view
    returns (uint256 totalCollected, uint256 totalWithdrawn, uint256 availableBalance);

  function transferOwnership(address newOwner) external;

  function whitelistedAddresses(uint256 index) external view returns (address);

  function withdrawFees(address token, address to, uint256 amount) external;

  function withdrawalSigner() external view returns (address);

  function withdrawalWhitelist(address account) external view returns (bool);
}
