// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./Errors.sol";

/**
 * @title Validation
 * @dev Shared validation functions for consistent input checking
 */
library Validation {
    
    /**
     * @dev Validate an address is not zero
     * @param addr Address to validate
     */
    function requireValidAddress(address addr) internal pure {
        if (addr == address(0)) {
            revert MerchantErrors.InvalidAddress(addr);
        }
    }
    
    /**
     * @dev Validate amount is greater than zero
     * @param amount Amount to validate
     */
    function requireValidAmount(uint256 amount) internal pure {
        if (amount == 0) {
            revert MerchantErrors.InvalidAmount(amount);
        }
    }
    
    /**
     * @dev Validate fee rate is within bounds (0-10000 bps)
     * @param feeRateBps Fee rate in basis points
     */
    function requireValidFeeRate(uint16 feeRateBps) internal pure {
        if (feeRateBps > 10000) {
            revert MerchantErrors.InvalidFeeRate(feeRateBps);
        }
    }
    
    /**
     * @dev Validate array lengths match
     * @param length1 First array length
     * @param length2 Second array length
     */
    function requireMatchingArrayLengths(uint256 length1, uint256 length2) internal pure {
        if (length1 != length2) {
            revert MerchantErrors.ArrayLengthMismatch(length1, length2);
        }
    }
    
    /**
     * @dev Validate order parameters comprehensively (v1.5.2: expires_at removed)
     * @param merchant Merchant address
     * @param feeTreasury Fee treasury address
     * @param token Token address
     * @param orderAmount Order amount
     * @param feeRateBps Fee rate in basis points
     * @param minFee Minimum fee
     */
    function validateOrderParameters(
        address merchant,
        address feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee
    ) internal pure {
        requireValidAddress(merchant);
        requireValidAddress(feeTreasury);
        requireValidAddress(token);
        requireValidAmount(orderAmount);
        requireValidFeeRate(feeRateBps);
        
        // Additional business logic validation
        if (minFee > orderAmount) {
            revert MerchantErrors.FeeExceedsOrderAmount(minFee, orderAmount);
        }
    }

}
