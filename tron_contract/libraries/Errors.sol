// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MerchantErrors
 * @dev Custom error definitions for gas-efficient error handling
 */
library MerchantErrors {
    // Common validation errors
    error InvalidAddress(address addr);
    error InvalidAmount(uint256 amount);
    error InvalidTimestamp(uint256 timestamp);
    error InvalidString(string str);
    error InvalidFeeRate(uint16 feeRate);
    error ArrayLengthMismatch(uint256 length1, uint256 length2);
    error UnsupportedToken();
    
    // OrderReceiver errors
    error NoFundsToSweep();
    error UnauthorizedCaller(address caller);
    
    // Refund errors
    error SweepLocked(uint256 currentTime, uint256 unlockTime);
    
    // Fee errors
    error MaxFeeLessThanMinFee(uint256 maxFee, uint256 minFee);
    
    // Emergency pause errors
    error ContractPaused();
    
    error ContractClosed();
    error InvalidStateTransition();
    error CloseConditionsNotMet();
    
    // OrderFactory errors
    error FeeExceedsOrderAmount(uint256 minFee, uint256 orderAmount);
    error ExpirationTooFar(uint256 expiresAt, uint256 maxAllowed);
    error AddressPredictionMismatch(address predicted, address actual);
    
    // FeeTreasury errors
    error NotAuthorizedCollector(address caller);
    error InsufficientBalance(uint256 requested, uint256 available);
    error InsufficientTokenBalance(uint256 expected, uint256 actual);
    error NotAuthorizedWithdrawal(address caller);
    error CollectorAlreadyAuthorized(address collector);
    error CollectorNotFound(address collector);
    error NotWhitelistedAddress(address recipient);
    error AddressAlreadyWhitelisted(address recipient);
    error AddressNotWhitelisted(address recipient);
    
    // General contract errors
    error TransferFailed();
}
