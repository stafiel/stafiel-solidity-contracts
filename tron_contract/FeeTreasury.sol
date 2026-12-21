// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../libraries/Validation.sol";
import "../libraries/Errors.sol";

/**
 * @title FeeTreasury
 * @dev Collects and withdraws platform fees.
 */
contract FeeTreasury is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct TokenFees {
        uint256 totalCollected;
        uint256 totalWithdrawn;
        uint256 availableBalance;
    }

    mapping(address => TokenFees) public tokenFees;

    address[] public feeTokens;

    mapping(address => bool) public isTokenTracked;

    // 1-of-2 withdrawal authorization.
    address public withdrawalSigner;
    bool public requiresOneOfTwo;

    mapping(address => bool) public authorizedCollectors;

    mapping(address => bool) public withdrawalWhitelist;
    address[] public whitelistedAddresses;
    uint256 public constant MAX_WITHDRAWAL_WHITELIST_BATCH = 20;
    bytes21 private constant TRON_USDT_MAINNET = hex"41a614f803b6fd780986a42c78ec9c7f77e6ded13c";
    uint168 private constant TRON_PREFIX = uint168(0x41) << 160;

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

    event OneOfTwoRequirementUpdated(
        bool required,
        address indexed by
    );

    event AuthorizedCollectorUpdated(
        address indexed collector,
        bool authorized,
        address indexed by
    );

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

    event WithdrawalWhitelistUpdated(
        address indexed account,
        bool whitelisted,
        address indexed by
    );

    constructor() Ownable(msg.sender) {
        requiresOneOfTwo = false;
        withdrawalWhitelist[msg.sender] = true;
        whitelistedAddresses.push(msg.sender);
    }

    /**
     * @dev Authorized fee collector.
     */
    modifier onlyAuthorizedCollector() {
        if (!authorizedCollectors[msg.sender] && msg.sender != owner()) {
            revert MerchantErrors.NotAuthorizedCollector(msg.sender);
        }
        _;
    }

    /**
     * @dev Authorized withdrawal.
     */
    modifier onlyAuthorized() {
        if (msg.sender != owner() && (!requiresOneOfTwo || msg.sender != withdrawalSigner)) {
            revert MerchantErrors.NotAuthorizedWithdrawal(msg.sender);
        }
        _;
    }

    /**
     * @dev Whitelisted recipient.
     */
    modifier onlyWhitelistedRecipient(address to) {
        if (!withdrawalWhitelist[to]) {
            revert MerchantErrors.NotWhitelistedAddress(to);
        }
        _;
    }

    /**
     * @dev Accept TRX and track as address(0).
     */
    receive() external payable {
        if (msg.value > 0) {
            _updateFeeTracking(address(0), msg.value);
            emit FeeReceived(
                address(0),
                msg.sender,
                msg.value,
                address(this).balance,
                tokenFees[address(0)].totalCollected,
                block.timestamp
            );
        }
    }

    /**
     * @dev Record fee collection for a token.
     */
    function notifyFeeCollection(address token, uint256 amount) external onlyAuthorizedCollector {
        Validation.requireValidAddress(token);
        Validation.requireValidAmount(amount);

        uint256 currentBalance = IERC20(token).balanceOf(address(this));
        uint256 expectedBalance = tokenFees[token].availableBalance + amount;

        if (currentBalance < expectedBalance) {
            revert MerchantErrors.InsufficientTokenBalance(expectedBalance, currentBalance);
        }

        if (currentBalance != expectedBalance) {
            emit BalanceReconciled(
                token,
                tokenFees[token].availableBalance,
                currentBalance,
                currentBalance > expectedBalance ? currentBalance - expectedBalance : expectedBalance - currentBalance,
                msg.sender
            );
        }

        _updateFeeTracking(token, amount);
        emit FeeReceived(
            token,
            msg.sender,
            amount,
            currentBalance,
            tokenFees[token].totalCollected,
            block.timestamp
        );
    }

    /**
     * @dev Update fee tracking.
     */
    function _updateFeeTracking(address token, uint256 amount) internal {
        TokenFees storage fees = tokenFees[token];
        fees.totalCollected += amount;
        fees.availableBalance += amount;

        if (!isTokenTracked[token]) {
            feeTokens.push(token);
            isTokenTracked[token] = true;
        }
    }

    /**
     * @dev Withdraw fees for a specific token
     * @param token Token address (address(0) for TRX)
     * @param to Recipient address
     * @param amount Amount to withdraw
     */
    function withdrawFees(
        address token,
        address to,
        uint256 amount
    ) external onlyAuthorized onlyWhitelistedRecipient(to) nonReentrant {
        Validation.requireValidAddress(to);
        Validation.requireValidAmount(amount);

        TokenFees storage fees = tokenFees[token];
        if (fees.availableBalance < amount) {
            revert MerchantErrors.InsufficientBalance(amount, fees.availableBalance);
        }

        fees.availableBalance -= amount;
        fees.totalWithdrawn += amount;

        if (token == address(0)) {
            (bool success, ) = payable(to).call{value: amount}("");
            require(success, "TRX transfer failed");
        } else {
            _safeTransferToken(token, to, amount);
        }

        emit FeeWithdrawn(
            token,
            to,
            msg.sender,
            amount,
            fees.availableBalance,
            fees.totalWithdrawn,
            "regular_withdrawal"
        );
    }

    /**
     * @dev Batch withdraw multiple tokens with "all-or-nothing" semantics
     * All withdrawals must be possible or the entire transaction reverts
     * @param tokens Array of token addresses
     * @param to Recipient address
     * @param amounts Array of amounts to withdraw
     */
    function batchWithdrawFees(
        address[] calldata tokens,
        address to,
        uint256[] calldata amounts
    ) external onlyAuthorized onlyWhitelistedRecipient(to) nonReentrant {
        Validation.requireMatchingArrayLengths(tokens.length, amounts.length);
        Validation.requireValidAddress(to);

        uint256 length = tokens.length;

        for (uint256 i = 0; i < length;) {
            uint256 amount = amounts[i];
            if (amount > 0) {
                address tokenAddr = tokens[i];
                TokenFees storage fees = tokenFees[tokenAddr];
                if (fees.availableBalance < amount) {
                    revert MerchantErrors.InsufficientBalance(amount, fees.availableBalance);
                }
            }
            unchecked { ++i; }
        }

        for (uint256 i = 0; i < length;) {
            uint256 amount = amounts[i];
            if (amount > 0) {
                address tokenAddr = tokens[i];
                TokenFees storage fees = tokenFees[tokenAddr];

                fees.availableBalance -= amount;
                fees.totalWithdrawn += amount;

                if (tokenAddr == address(0)) {
                    (bool success, ) = payable(to).call{value: amount}("");
                    require(success, "TRX transfer failed");
                } else {
                    _safeTransferToken(tokenAddr, to, amount);
                }

                emit FeeWithdrawn(
                    tokenAddr,
                    to,
                    msg.sender,
                    amount,
                    fees.availableBalance,
                    fees.totalWithdrawn,
                    "batch_withdrawal"
                );
            }

            unchecked { ++i; }
        }
    }

    /**
     * @dev Get fee statistics for a token
     * @param token Token address
     * @return totalCollected Total fees collected
     * @return totalWithdrawn Total fees withdrawn
     * @return availableBalance Available balance for withdrawal
     */
    function getTokenFees(address token) external view returns (
        uint256 totalCollected,
        uint256 totalWithdrawn,
        uint256 availableBalance
    ) {
        TokenFees memory fees = tokenFees[token];
        return (fees.totalCollected, fees.totalWithdrawn, fees.availableBalance);
    }

    /**
     * @dev Get all tracked fee tokens
     * @return Array of token addresses
     */
    function getFeeTokens() external view returns (address[] memory) {
        return feeTokens;
    }

    /**
     * @dev Get summary of all fees
     * @return tokens Array of token addresses
     * @return totalCollected Array of total collected amounts
     * @return availableBalances Array of available balances
     */
    function getFeeSummary() external view returns (
        address[] memory tokens,
        uint256[] memory totalCollected,
        uint256[] memory availableBalances
    ) {
        uint256 length = feeTokens.length;
        tokens = new address[](length);
        totalCollected = new uint256[](length);
        availableBalances = new uint256[](length);

        for (uint256 i = 0; i < length;) {
            address tokenAddr = feeTokens[i];
            tokens[i] = tokenAddr;
            TokenFees memory fees = tokenFees[tokenAddr];
            totalCollected[i] = fees.totalCollected;
            availableBalances[i] = fees.availableBalance;

            unchecked {
                ++i;
            }
        }
    }

    /**
     * @dev Set withdrawal signer for multi-sig support
     * @param updatedSigner Address of the updated signer (cannot be zero address)
     */
    function setWithdrawalSigner(address updatedSigner) external onlyOwner {
        require(updatedSigner != address(0), "Invalid signer");
        address previousSigner = withdrawalSigner;
        withdrawalSigner = updatedSigner;
        emit WithdrawalSignerUpdated(previousSigner, updatedSigner, msg.sender);
    }

    /**
     * @dev Enable or disable 1-of-2 authorization requirement
     * When true: EITHER owner OR withdrawalSigner can authorize withdrawals
     * When false: only owner can authorize withdrawals
     * @param required Whether 1-of-2 authorization is required
     */
    function setOneOfTwoRequirement(bool required) external onlyOwner {
        if (required) {
            require(withdrawalSigner != address(0), "withdrawalSigner not set");
        }
        requiresOneOfTwo = required;
        emit OneOfTwoRequirementUpdated(required, msg.sender);
    }

    /**
     * @dev Add an authorized fee collector
     * @param collector Address to authorize
     */
    function addAuthorizedCollector(address collector) external onlyOwner {
        Validation.requireValidAddress(collector);
        if (authorizedCollectors[collector]) {
            revert MerchantErrors.CollectorAlreadyAuthorized(collector);
        }
        authorizedCollectors[collector] = true;
        emit AuthorizedCollectorUpdated(collector, true, msg.sender);
    }
    
    /**
     * @dev Remove an authorized fee collector
     * @param collector Address to remove
     */
    function removeAuthorizedCollector(address collector) external onlyOwner {
        if (!authorizedCollectors[collector]) {
            revert MerchantErrors.CollectorNotFound(collector);
        }
        authorizedCollectors[collector] = false;
        emit AuthorizedCollectorUpdated(collector, false, msg.sender);
    }
    
    /**
     * @dev Check if address is authorized collector
     * @param collector Address to check
     * @return True if authorized
     */
    function isAuthorizedCollector(address collector) external view returns (bool) {
        return authorizedCollectors[collector] || collector == owner();
    }

    /**
     * @dev Emergency function to recover any stuck tokens
     * Tracked-token excess is recovered before accounted fee balances are touched
     * @param token Token address
     * @param to Recipient address
     * @param amount Amount to recover
     */
    function emergencyRecover(
        address token,
        address to,
        uint256 amount
    ) external onlyOwner onlyWhitelistedRecipient(to) nonReentrant {
        Validation.requireValidAddress(to);
        Validation.requireValidAmount(amount);
        
        uint256 actualBalance = (token == address(0)) ? address(this).balance : IERC20(token).balanceOf(address(this));
        
        if (amount > actualBalance) {
            revert MerchantErrors.InsufficientBalance(amount, actualBalance);
        }

        bool wasTracked = isTokenTracked[token];
        if (wasTracked) {
            TokenFees storage fees = tokenFees[token];
            uint256 excessBalance = actualBalance > fees.availableBalance
                ? actualBalance - fees.availableBalance
                : 0;
            if (amount > excessBalance) {
                uint256 feeWithdrawalAmount = amount - excessBalance;
                fees.availableBalance -= feeWithdrawalAmount;
                fees.totalWithdrawn += feeWithdrawalAmount;
            }
        }
        
        if (token == address(0)) {
            (bool success, ) = payable(to).call{value: amount}("");
            require(success, "TRX transfer failed");
        } else {
            _safeTransferToken(token, to, amount);
        }
        
        emit EmergencyRecovery(
            token,
            to,
            msg.sender,
            amount,
            wasTracked,
            "emergency_recovery"
        );
    }

    /**
     * @dev Check if the treasury has sufficient balance for a withdrawal
     * @param token Token address
     * @param amount Amount to check
     * @return Whether the withdrawal is possible
     */
    function canWithdraw(address token, uint256 amount) external view returns (bool) {
        return tokenFees[token].availableBalance >= amount;
    }

    /**
     * @dev Reconcile tracked balance with actual balance for a specific token
     * This function aligns internal accounting with the actual on-chain balance
     * @param token Token address (address(0) for TRX)
     */
    function reconcileBalance(address token) external onlyOwner {
        uint256 actualBalance = (token == address(0)) ? 
            address(this).balance : IERC20(token).balanceOf(address(this));
        
        TokenFees storage fees = tokenFees[token];
        uint256 previousTrackedBalance = fees.availableBalance;
        
        int256 adjustment = int256(actualBalance) - int256(previousTrackedBalance);
        
        fees.availableBalance = actualBalance;
        
        if (!isTokenTracked[token] && actualBalance > 0) {
            feeTokens.push(token);
            isTokenTracked[token] = true;
            fees.totalCollected = actualBalance;
        }
        
        emit BalanceReconciled(
            token,
            previousTrackedBalance,
            actualBalance,
            uint256(adjustment >= 0 ? adjustment : -adjustment),
            msg.sender
        );
    }

    /**
     * @dev Reconcile all tracked tokens' balances
     * Iterates through all tracked tokens and reconciles each
     */
    function reconcileAllBalances() external onlyOwner {
        for (uint256 i = 0; i < feeTokens.length; i++) {
            address token = feeTokens[i];
            
            uint256 actualBalance = (token == address(0)) ? 
                address(this).balance : IERC20(token).balanceOf(address(this));
            
            TokenFees storage fees = tokenFees[token];
            uint256 previousTrackedBalance = fees.availableBalance;
            
            if (actualBalance != previousTrackedBalance) {
                int256 adjustment = int256(actualBalance) - int256(previousTrackedBalance);
                fees.availableBalance = actualBalance;
                
                emit BalanceReconciled(
                    token,
                    previousTrackedBalance,
                    actualBalance,
                    uint256(adjustment >= 0 ? adjustment : -adjustment),
                    msg.sender
                );
            }
        }
    }

    /**
     * @dev Get balance discrepancy for a token
     * @param token Token address
     * @return actualBalance Current on-chain balance
     * @return trackedBalance Currently tracked balance
     * @return discrepancy Absolute difference between actual and tracked
     * @return hasDiscrepancy Whether there is any discrepancy
     */
    function getBalanceDiscrepancy(address token) external view returns (
        uint256 actualBalance,
        uint256 trackedBalance,
        uint256 discrepancy,
        bool hasDiscrepancy
    ) {
        actualBalance = (token == address(0)) ? 
            address(this).balance : IERC20(token).balanceOf(address(this));
        trackedBalance = tokenFees[token].availableBalance;
        
        discrepancy = actualBalance > trackedBalance ? 
            actualBalance - trackedBalance : trackedBalance - actualBalance;
        hasDiscrepancy = discrepancy > 0;
    }

    /**
     * @dev Check all tokens for balance discrepancies
     * @return tokensWithDiscrepancy Array of tokens that have discrepancies
     * @return discrepancies Array of discrepancy amounts
     */
    function checkAllDiscrepancies() external view returns (
        address[] memory tokensWithDiscrepancy,
        uint256[] memory discrepancies
    ) {
        uint256 count = 0;
        
        for (uint256 i = 0; i < feeTokens.length; i++) {
            address token = feeTokens[i];
            uint256 actualBalance = (token == address(0)) ? 
                address(this).balance : IERC20(token).balanceOf(address(this));
            uint256 trackedBalance = tokenFees[token].availableBalance;
            
            if (actualBalance != trackedBalance) {
                count++;
            }
        }
        
        tokensWithDiscrepancy = new address[](count);
        discrepancies = new uint256[](count);
        uint256 index = 0;
        
        for (uint256 i = 0; i < feeTokens.length; i++) {
            address token = feeTokens[i];
            uint256 actualBalance = (token == address(0)) ? 
                address(this).balance : IERC20(token).balanceOf(address(this));
            uint256 trackedBalance = tokenFees[token].availableBalance;
            
            if (actualBalance != trackedBalance) {
                tokensWithDiscrepancy[index] = token;
                discrepancies[index] = actualBalance > trackedBalance ? 
                    actualBalance - trackedBalance : trackedBalance - actualBalance;
                index++;
            }
        }
    }

    /**
     * @dev Add an address to the withdrawal whitelist
     * This function is compatible with blockchain explorers (TronScan)
     * @param account Address to add to whitelist
     */
    function addToWithdrawalWhitelist(address account) external onlyOwner {
        Validation.requireValidAddress(account);
        if (withdrawalWhitelist[account]) {
            revert MerchantErrors.AddressAlreadyWhitelisted(account);
        }
        
        withdrawalWhitelist[account] = true;
        whitelistedAddresses.push(account);
        
        emit WithdrawalWhitelistUpdated(account, true, msg.sender);
    }

    /**
     * @dev Remove an address from the withdrawal whitelist
     * This function is compatible with blockchain explorers (TronScan)
     * @param account Address to remove from whitelist
     */
    function removeFromWithdrawalWhitelist(address account) external onlyOwner {
        if (!withdrawalWhitelist[account]) {
            revert MerchantErrors.AddressNotWhitelisted(account);
        }
        
        withdrawalWhitelist[account] = false;
        
        for (uint256 i = 0; i < whitelistedAddresses.length; i++) {
            if (whitelistedAddresses[i] == account) {
                whitelistedAddresses[i] = whitelistedAddresses[whitelistedAddresses.length - 1];
                whitelistedAddresses.pop();
                break;
            }
        }
        
        emit WithdrawalWhitelistUpdated(account, false, msg.sender);
    }

    /**
     * @dev Check if an address is whitelisted for withdrawals
     * @param account Address to check
     * @return True if whitelisted
     */
    function isWhitelisted(address account) external view returns (bool) {
        return withdrawalWhitelist[account];
    }

    /**
     * @dev Get all whitelisted addresses
     * @return Array of whitelisted addresses
     */
    function getWhitelistedAddresses() external view returns (address[] memory) {
        return whitelistedAddresses;
    }

    /**
     * @dev Get number of whitelisted addresses
     * @return Count of whitelisted addresses
     */
    function getWhitelistedCount() external view returns (uint256) {
        return whitelistedAddresses.length;
    }

    /**
     * @dev Batch add multiple addresses to whitelist
     * Gas-efficient way to add multiple addresses at once
     * @param accounts Array of addresses to whitelist
     */
    function batchAddToWithdrawalWhitelist(address[] calldata accounts) external onlyOwner {
        uint256 length = accounts.length;
        
        for (uint256 i = 0; i < length; i++) {
            address account = accounts[i];
            Validation.requireValidAddress(account);
            
            if (!withdrawalWhitelist[account]) {
                withdrawalWhitelist[account] = true;
                whitelistedAddresses.push(account);
                emit WithdrawalWhitelistUpdated(account, true, msg.sender);
            }
        }
    }

    /**
     * @dev Batch remove multiple addresses from whitelist
     * Gas-efficient way to remove multiple addresses at once
     * @param accounts Array of addresses to remove from whitelist
     */
    function batchRemoveFromWithdrawalWhitelist(address[] calldata accounts) external onlyOwner {
        uint256 length = accounts.length;
        if (length > MAX_WITHDRAWAL_WHITELIST_BATCH) {
            revert MerchantErrors.InvalidAmount(length);
        }
        
        for (uint256 i = 0; i < length; i++) {
            address account = accounts[i];
            
            if (withdrawalWhitelist[account]) {
                withdrawalWhitelist[account] = false;
                
                for (uint256 j = 0; j < whitelistedAddresses.length; j++) {
                    if (whitelistedAddresses[j] == account) {
                        whitelistedAddresses[j] = whitelistedAddresses[whitelistedAddresses.length - 1];
                        whitelistedAddresses.pop();
                        break;
                    }
                }
                
                emit WithdrawalWhitelistUpdated(account, false, msg.sender);
            }
        }
    }

    function _toTronHex(address addr) private pure returns (bytes21) {
        return bytes21(TRON_PREFIX | uint168(uint160(addr)));
    }

    function _safeTransferToken(address tokenAddr, address to, uint256 amount) internal {
        if (amount == 0) return;
        (bool success, bytes memory returndata) = tokenAddr.call(
            abi.encodeWithSelector(IERC20.transfer.selector, to, amount)
        );
        if (!success) {
            revert MerchantErrors.TransferFailed();
        }
        if (returndata.length > 0) {
            bool transferResult = abi.decode(returndata, (bool));
            if (!transferResult && _toTronHex(tokenAddr) != TRON_USDT_MAINNET) {
                revert MerchantErrors.TransferFailed();
            }
        }
    }
}
