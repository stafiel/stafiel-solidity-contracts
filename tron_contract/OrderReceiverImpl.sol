// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../libraries/Validation.sol";
import "../libraries/Errors.sol";

interface IFeeCollectorProxy {
    function notifyFeeCollectionFromOrder(address token, uint256 amount) external;
}

/**
 * @title OrderReceiverImpl
 * @dev Implementation logic for minimal proxy receiver contracts.
 */
contract OrderReceiverImpl is ReentrancyGuard {
    using SafeERC20 for IERC20;

    address public merchant;
    address public feeTreasury;
    address public orderFactory;
    address public token;
    uint256 public orderAmount; // Expected amount in token's smallest unit
    uint16 public feeRateBps; // Fee rate in basis points (1/10000)
    uint256 public minFee; // Minimum fee in token's smallest unit
    uint256 public maxFee; // Maximum fee for base order amount (0 = no cap)

    // Platform authority addresses
    address public platformOperator;   // Platform daily operations address
    address public platformGovernor;   // Sweep unlock extension authority

    // Sweep lock mechanism
    uint64 public sweepUnlockAt;       // Sweep unlock time (deployment + delay)
    uint64 public sweepUnlockMaxAt;    // Maximum allowed unlock time (deployment + 3 years)

    // State tracking
    uint256 public totalSwept; // Total amount that has been settled
    uint256 public totalFeesCharged; // Total fees charged across all settlements
    uint256 public lastSettledBalance; // Balance at the time of last settlement

    // Deployment-time fee calculation
    uint256 public contractBalance; // Balance snapshot at deployment
    uint256 public basePlatformFee; // Pre-calculated platform fee at deployment
    uint256 public initializationAmount; // Total paid at initialization (set at deployment)

    // Emergency pause mechanism
    bool public isPaused;

    // Contract close mechanism (permanent)
    bool public isClosed;

    // Fee accounting accumulators
    uint256 public feePaid;                // Accumulated fee charged
    uint256 public merchantPaid;           // Accumulated amount transferred to merchant

    bytes21 private constant TRON_USDT_MAINNET = hex"41a614f803b6fd780986a42c78ec9c7f77e6ded13c";
    uint168 private constant TRON_PREFIX = uint168(0x41) << 160;

    // Time constants
    uint64 public constant SWEEP_UNLOCK_DELAY = 48 hours; // Default sweep unlock delay
    uint256 public constant MAX_UNLOCK_PERIOD = 3 * 365 days; // Maximum unlock period

    struct InitParams {
        address merchant;
        address feeTreasury;
        address token;
        uint256 orderAmount;
        uint16 feeRateBps;
        uint256 minFee;
        uint256 maxFee;
        address platformOperator;
        address platformGovernor;
        uint64 sweepUnlockDelay;
        address orderFactory;
    }

    uint64 public sweepUnlockAt_mutable; // Mutable version that can be extended

    // Events
    event Settlement(
        address indexed merchant,
        address indexed feeTreasury,
        address indexed token,
        uint256 totalAmount,
        uint256 merchantAmount,
        uint256 platformFee,
        uint256 totalSwept,
        uint256 totalFeesCharged
    );

    event SweepUnlockDelayed(
        uint64 previousUnlockAt,
        uint64 updatedUnlockAt,
        address indexed operator,
        uint256 reasonCode,
        bytes32 caseId
    );

    // Emergency pause events
    event EmergencyPaused(address indexed by, uint256 timestamp);
    event EmergencyResumed(address indexed by, uint256 timestamp);

    // Contract close event
    event ContractClosed(address indexed by, uint256 timestamp);

    modifier onlyPlatformGovernor() {
        if (msg.sender != platformGovernor) {
            revert MerchantErrors.UnauthorizedCaller(msg.sender);
        }
        _;
    }

    modifier onlyPlatformOperator() {
        if (platformOperator == address(0) || msg.sender != platformOperator) {
            revert MerchantErrors.UnauthorizedCaller(msg.sender);
        }
        _;
    }

    modifier sweepUnlocked() {
        uint64 currentUnlockAt = sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
        if (block.timestamp < currentUnlockAt) {
            revert MerchantErrors.SweepLocked(block.timestamp, currentUnlockAt);
        }
        _;
    }

    modifier whenOperational() {
        if (isPaused || isClosed) {
            revert MerchantErrors.ContractPaused();
        }
        _;
    }

    /**
     * @dev Initialize proxy state (called once by OrderFactory).
     */
    function initialize(InitParams calldata params) external nonReentrant {
        if (merchant != address(0)) {
            revert MerchantErrors.InvalidStateTransition();
        }
        if (params.orderFactory == address(0)) {
            revert MerchantErrors.InvalidAddress(params.orderFactory);
        }
        if (params.orderFactory != msg.sender) {
            revert MerchantErrors.UnauthorizedCaller(msg.sender);
        }

        _validateTokenWhitelist(params.token);

        Validation.validateOrderParameters(
            params.merchant,
            params.feeTreasury,
            params.token,
            params.orderAmount,
            params.feeRateBps,
            params.minFee
        );

        if (params.maxFee > 0 && params.maxFee < params.minFee) {
            revert MerchantErrors.MaxFeeLessThanMinFee(params.maxFee, params.minFee);
        }

        if (params.platformOperator == address(0)) {
            revert MerchantErrors.InvalidAddress(params.platformOperator);
        }
        if (params.platformGovernor == address(0)) {
            revert MerchantErrors.InvalidAddress(params.platformGovernor);
        }

        merchant = params.merchant;
        feeTreasury = params.feeTreasury;
        token = params.token;
        orderAmount = params.orderAmount;
        feeRateBps = params.feeRateBps;
        minFee = params.minFee;
        maxFee = params.maxFee;

        platformOperator = params.platformOperator;
        platformGovernor = params.platformGovernor;

        uint64 resolvedSweepUnlockDelay = params.sweepUnlockDelay == 0
            ? SWEEP_UNLOCK_DELAY
            : params.sweepUnlockDelay;
        if (resolvedSweepUnlockDelay == 0) {
            revert MerchantErrors.InvalidAmount(uint256(resolvedSweepUnlockDelay));
        }
        if (uint256(resolvedSweepUnlockDelay) > MAX_UNLOCK_PERIOD) {
            revert MerchantErrors.ExpirationTooFar(resolvedSweepUnlockDelay, MAX_UNLOCK_PERIOD);
        }

        sweepUnlockAt = uint64(block.timestamp) + resolvedSweepUnlockDelay;
        sweepUnlockMaxAt = uint64(block.timestamp + MAX_UNLOCK_PERIOD);

        orderFactory = params.orderFactory;

        contractBalance = IERC20(params.token).balanceOf(address(this));

        uint256 tempBalance = contractBalance;
        uint256 baseFee = 0;
        if (tempBalance > 0) {
            baseFee = (tempBalance * params.feeRateBps) / 10000;
            baseFee = baseFee > params.minFee ? baseFee : params.minFee;
            if (params.maxFee > 0 && baseFee > params.maxFee) {
                baseFee = params.maxFee;
            }
        }
        basePlatformFee = baseFee;

        initializationAmount = contractBalance;
    }

    /**
     * @dev Get current token balance of this contract
     */
    function getBalance() public view returns (uint256) {
        return _getEffectiveBalance();
    }

    /**
     * @dev Get unsettled balance (new funds since last settlement)
     * This represents the amount available for the next settlement
     */
    function getUnsettledBalance() public view returns (uint256) {
        return _refundableBalance();
    }

    /**
     * @dev Get refundable balance (same as unsettled balance)
     */
    function refundableBalance() public view returns (uint256) {
        return _refundableBalance();
    }

    function _refundableBalance() internal view returns (uint256) {
        uint256 currentBalance = _getEffectiveBalance();
        return currentBalance > lastSettledBalance ? currentBalance - lastSettledBalance : 0;
    }

    function _getRemainingInitialization() internal view returns (uint256) {
        if (totalSwept >= initializationAmount) {
            return 0;
        }
        return initializationAmount - totalSwept;
    }

    function _getEffectiveBalance() internal view returns (uint256) {
        return _getRemainingInitialization();
    }

    /**
     * @dev Check if sweep is currently unlocked
     */
    function isSweepOpen() public view returns (bool) {
        uint64 currentUnlockAt = sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
        return block.timestamp >= currentUnlockAt;
    }

    /**
     * @dev Snapshot settlement-related balances for offchain evaluation.
     */
    function getSettlementSnapshot() external view returns (
        uint256 currentBalance,
        uint256 unsettledBalance,
        uint256 initializationNet,
        bool initializedFlag
    ) {
        currentBalance = getBalance();
        unsettledBalance = getUnsettledBalance();
        initializationNet = initializationAmount;
        initializedFlag = merchant != address(0);

        return (currentBalance, unsettledBalance, initializationNet, initializedFlag);
    }

    /**
     * @dev Calculate base fee.
     */
    function calculateFee(uint256 amount) public view returns (uint256) {
        if (amount == 0) return 0;

        uint256 baseFee = 0;
        if (feeRateBps > 0) {
            if (amount > type(uint256).max / feeRateBps) {
                revert MerchantErrors.InvalidAmount(amount);
            }
            baseFee = (amount * feeRateBps) / 10000;
        }

        baseFee = baseFee > minFee ? baseFee : minFee;

        if (maxFee > 0 && baseFee > maxFee) {
            baseFee = maxFee;
        }

        return baseFee > amount ? amount : baseFee;
    }

    /**
     * @dev Sweep unsettled balance.
     */
    function sweep() external onlyPlatformOperator whenOperational nonReentrant sweepUnlocked {
        uint256 remainingInitialization = _getRemainingInitialization();
        if (remainingInitialization == 0) {
            revert MerchantErrors.NoFundsToSweep();
        }

        uint256 feeTarget = calculateFee(initializationAmount);
        uint256 feeDue = feeTarget > feePaid ? feeTarget - feePaid : 0;

        uint256 merchantTarget = initializationAmount > feeTarget ? initializationAmount - feeTarget : 0;
        uint256 merchantDue = merchantTarget > merchantPaid ? merchantTarget - merchantPaid : 0;

        uint256 sweepAmount = feeDue + merchantDue;
        if (sweepAmount == 0) {
            revert MerchantErrors.NoFundsToSweep();
        }
        if (sweepAmount > remainingInitialization) {
            revert MerchantErrors.InsufficientBalance(sweepAmount, remainingInitialization);
        }

        if (feeDue > 0) {
            _safeTransferToken(token, feeTreasury, feeDue);
            _notifyFeeCollection(feeTreasury, token, feeDue);
            feePaid += feeDue;
        }

        if (merchantDue > 0) {
            _safeTransferToken(token, merchant, merchantDue);
            merchantPaid += merchantDue;
        }

        totalFeesCharged = feePaid;
        totalSwept += sweepAmount;
        lastSettledBalance = _getEffectiveBalance();

        emit Settlement(
            merchant,
            feeTreasury,
            token,
            sweepAmount,
            merchantDue,
            feeDue,
            totalSwept,
            totalFeesCharged
        );
    }

    /**
     * @dev Extend sweep unlock time.
     */
    function extendSweepUnlock(
        uint64 updatedUnlockAt,
        uint256 reasonCode,
        bytes32 caseId
    ) external onlyPlatformGovernor {
        uint64 currentUnlockAt = sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
        if (updatedUnlockAt <= currentUnlockAt) {
            revert MerchantErrors.InvalidTimestamp(updatedUnlockAt);
        }
        if (updatedUnlockAt > sweepUnlockMaxAt) {
            revert MerchantErrors.ExpirationTooFar(updatedUnlockAt, sweepUnlockMaxAt);
        }

        uint64 previousUnlockAt = currentUnlockAt;
        sweepUnlockAt_mutable = updatedUnlockAt;

        emit SweepUnlockDelayed(previousUnlockAt, updatedUnlockAt, msg.sender, reasonCode, caseId);
    }

    /**
     * @dev Get sweep unlock time.
     */
    function getSweepUnlockAt() external view returns (uint64) {
        return sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
    }

    /**
     * @dev Emergency pause function (only platform governor)
     */
    function emergencyPause() external onlyPlatformGovernor nonReentrant {
        if (isPaused) {
            revert MerchantErrors.ContractPaused();
        }
        isPaused = true;
        emit EmergencyPaused(msg.sender, block.timestamp);
    }

    /**
     * @dev Emergency resume function (only platform governor)
     */
    function emergencyResume() external onlyPlatformGovernor nonReentrant {
        if (!isPaused) {
            revert MerchantErrors.InvalidStateTransition();
        }
        if (isClosed) {
            revert MerchantErrors.ContractClosed();
        }
        isPaused = false;
        emit EmergencyResumed(msg.sender, block.timestamp);
    }

    /**
     * @dev Close contract permanently.
     */
    function closeContract() external onlyPlatformGovernor nonReentrant {
        if (isClosed) {
            revert MerchantErrors.ContractClosed();
        }
        if (refundableBalance() != 0) {
            revert MerchantErrors.CloseConditionsNotMet();
        }
        isClosed = true;
        emit ContractClosed(msg.sender, block.timestamp);
    }

    /**
     * @dev Validate token is in the whitelist (TRC20 USDT only).
     * @param _token Token address to validate
     */
    function _validateTokenWhitelist(address _token) private pure {
        if (_toTronHex(_token) == TRON_USDT_MAINNET) { // USDT (Mainnet) base58: TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t
            return; // Token is whitelisted
        }

        revert MerchantErrors.UnsupportedToken();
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

    /**
     * @dev Internal function to notify FeeTreasury of fee collection
     * Safely handles cases where treasury doesn't implement interface or reverts
     * @param treasury The FeeTreasury address
     * @param tokenAddr The token address
     * @param amount The amount collected
     */
    function _notifyFeeCollection(address treasury, address tokenAddr, uint256 amount) internal {
        if (treasury == address(0) || amount == 0) return;
        if (orderFactory == address(0)) return;

        try IFeeCollectorProxy(orderFactory).notifyFeeCollectionFromOrder(tokenAddr, amount) {
            // Success - fee collection notified via factory
        } catch {
            // Proxy call failed; continue without reverting to preserve sweep execution
        }
    }
}
