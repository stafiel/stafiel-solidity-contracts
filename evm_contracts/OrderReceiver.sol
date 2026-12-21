// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./libraries/Validation.sol";
import "../libraries/Errors.sol";
interface IFeeCollectorProxy {
    function notifyFeeCollectionFromOrder(address token, uint256 amount) external;
}

/**
 * @title OrderReceiver
 * @dev Per-order settlement and refund contract.
 */
contract OrderReceiver is ReentrancyGuard {
    using SafeERC20 for IERC20;

    // Order status values.
    enum OrderStatus {
        AWAITING_PAYMENT,    // 0
        PARTIALLY_PAID,      // 1
        FULLY_PAID,          // 2
        SETTLED,             // 3
        REFUNDED             // 4
    }

    address public immutable merchant;
    address public immutable feeTreasury;
    address public immutable orderFactory;
    address public immutable token;
    uint256 public immutable orderAmount; // Expected amount in token's smallest unit
    uint16 public immutable feeRateBps; // Fee rate in basis points (1/10000)
    uint256 public immutable minFee; // Minimum fee in token's smallest unit
    uint256 public immutable maxFee; // Maximum fee for base order amount (0 = no cap)
    
    // Platform authority addresses
    address public immutable platformRefunder;   // Platform refund authorization address
    address public immutable platformDeployment; // Platform deployment/initialization signer
    address public immutable platformOperator;   // Platform daily operations address (optional)
    address public immutable platformGovernor;   // Sweep unlock extension authority
    
    // Sweep lock mechanism
    uint64 public immutable sweepUnlockAt;       // Sweep unlock time (deployment + delay)
    uint64 public immutable sweepUnlockMaxAt;    // Maximum allowed unlock time (deployment + 3 years)

    // State tracking
    uint256 public totalSwept; // Total amount that has been settled
    uint256 public totalFeesCharged; // Total fees charged across all settlements
    uint256 public lastSettledBalance; // Balance at the time of last settlement
    
    // Deployment-time fee calculation
    uint256 public immutable contractBalance; // Balance snapshot at deployment
    uint256 public immutable basePlatformFee; // Pre-calculated platform fee at deployment
    uint256 public initializationAmount; // Total paid at initialization (set during initialization)

    // Emergency pause mechanism
    bool public isPaused;
    
    // Contract close mechanism (permanent)
    bool public isClosed;

    // Fee accounting accumulators
    uint256 public totalRefunded;          // Total amount refunded
    uint256 public feePaid;                // Accumulated fee charged
    uint256 public merchantPaid;           // Accumulated amount transferred to merchant

    // Security limits
    uint256 public constant MAX_RECIPIENTS = 100; // Prevent gas attacks
    
    // Time constants
    uint64 public constant SWEEP_UNLOCK_DELAY = 48 hours; // Default sweep unlock delay
    uint256 public constant MAX_UNLOCK_PERIOD = 3 * 365 days; // Maximum unlock period
    
    // Counters
    uint256 public totalPayersCount;                  // Total number of payers (historical count)
    bool public hasMerchantRefunded;                 // Whether merchant refund has been executed

    struct PayerInfo {
        uint256 paidAmount;       // Total amount paid by this address
        uint256 refundedAmount;   // Total amount refunded to this address
        uint64 firstPaymentTime;  // Timestamp of first payment
        uint32 paymentCount;      // Number of payments made
    }
    
    mapping(address => PayerInfo) public payerInfo;   // Consolidated payer information
    address[] public payers;                          // List of payer addresses (for enumeration)

    bool private initialized;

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

    event OrderStatusChanged(
        address indexed merchant,
        OrderStatus indexed status,
        uint256 currentBalance,
        uint256 timestamp
    );

    event MerchantRefunded(
        address indexed recipient,
        uint256 amount,
        uint256 netAmount,
        address indexed merchant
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
    
    event PaymentInitialized(
        address[] payers,
        uint256[] amounts,
        address indexed initializer
    );
    
    modifier onlyBeneficiary() {
        if (msg.sender != merchant) {
            revert MerchantErrors.UnauthorizedCaller(msg.sender);
        }
        _;
    }

    modifier onlyPlatformGovernor() {
        if (msg.sender != platformGovernor) {
            revert MerchantErrors.UnauthorizedCaller(msg.sender);
        }
        _;
    }

    modifier onlyPlatformRefunder() {
        if (msg.sender != platformRefunder) {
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

    modifier beforeSweepUnlock() {
        uint64 currentUnlockAt = sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
        if (block.timestamp >= currentUnlockAt) {
            revert MerchantErrors.RefundWindowClosed(block.timestamp, currentUnlockAt);
        }
        _;
    }

    modifier notSettled() {
        if (totalSwept > 0) {
            revert MerchantErrors.AlreadySwept();
        }
        _;
    }
    
    modifier whenOperational() {
        if (isPaused || isClosed) {
            revert MerchantErrors.ContractPaused();
        }
        _;
    }

    constructor(
        address _merchant,
        address _feeTreasury,
        address _token,
        uint256 _orderAmount,
        uint16 _feeRateBps,
        uint256 _minFee,
        uint256 _maxFee,
        address _platformRefunder,
        address _platformDeployment,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) {
        require(_orderFactory != address(0), "Invalid factory");
        require(_orderFactory == msg.sender, "Factory mismatch");
        orderFactory = _orderFactory;

        _validateTokenWhitelist(_token);
        
        Validation.validateOrderParameters(
            _merchant,
            _feeTreasury,
            _token,
            _orderAmount,
            _feeRateBps,
            _minFee
        );
        
        if (_maxFee > 0 && _maxFee < _minFee) {
            revert MerchantErrors.MaxFeeLessThanMinFee(_maxFee, _minFee);
        }

        require(_platformRefunder != address(0), "Invalid platform refunder");
        require(_platformDeployment != address(0), "Invalid platform deployment");
        require(_platformGovernor != address(0), "Invalid platform governor");

        merchant = _merchant;
        feeTreasury = _feeTreasury;
        token = _token;
        orderAmount = _orderAmount;
        feeRateBps = _feeRateBps;
        minFee = _minFee;
        maxFee = _maxFee;

        platformRefunder = _platformRefunder;
        platformDeployment = _platformDeployment;
        platformOperator = _platformOperator;
        platformGovernor = _platformGovernor;

        uint64 resolvedSweepUnlockDelay = _sweepUnlockDelay == 0
            ? SWEEP_UNLOCK_DELAY
            : _sweepUnlockDelay;
        require(resolvedSweepUnlockDelay > 0, "Unlock delay must be positive");
        require(uint256(resolvedSweepUnlockDelay) <= MAX_UNLOCK_PERIOD, "Unlock delay too long");

        sweepUnlockAt = uint64(block.timestamp) + resolvedSweepUnlockDelay;

        sweepUnlockMaxAt = uint64(block.timestamp + MAX_UNLOCK_PERIOD);

        contractBalance = IERC20(_token).balanceOf(address(this));
        
        uint256 tempBalance = contractBalance;
        uint256 baseFee = 0;
        if (tempBalance > 0) {
            baseFee = (tempBalance * _feeRateBps) / 10000;
            baseFee = baseFee > _minFee ? baseFee : _minFee;
            if (_maxFee > 0 && baseFee > _maxFee) {
                baseFee = _maxFee;
            }
        }
        basePlatformFee = baseFee;

        initializationAmount = 0;
        
        totalPayersCount = 0;
        initialized = false;

    }

    /**
     * @dev Reject ETH transfers.
     */
    receive() external payable {
        revert MerchantErrors.ETHNotAccepted();
    }

    /**
     * @dev Reject unknown calls.
     */
    fallback() external payable {
        revert MerchantErrors.ETHNotAccepted();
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

    function _getInitializationNet() internal view returns (uint256) {
        require(initialized, "Contract not initialized");

        if (totalRefunded >= initializationAmount) {
            return 0;
        }
        return initializationAmount - totalRefunded;
    }

    function _getRemainingInitialization() internal view returns (uint256) {
        uint256 initializationNet = _getInitializationNet();
        if (totalSwept >= initializationNet) {
            return 0;
        }
        return initializationNet - totalSwept;
    }

    function _getEffectiveBalance() internal view returns (uint256) {
        uint256 actualBalance = IERC20(token).balanceOf(address(this));
        if (!initialized) {
            return actualBalance;
        }
        uint256 remaining = _getRemainingInitialization();
        return remaining < actualBalance ? remaining : actualBalance;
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
        initializedFlag = initialized;

        if (!initializedFlag) {
            return (currentBalance, unsettledBalance, 0, false);
        }

        initializationNet = _getInitializationNet();

        return (currentBalance, unsettledBalance, initializationNet, true);
    }
    
    /**
     * @dev Calculate base fee.
     */
    function calculateFee(uint256 amount) public view returns (uint256) {
        if (amount == 0) return 0;

        uint256 baseFee = 0;
        if (feeRateBps > 0) {
            require(
                amount <= type(uint256).max / feeRateBps,
                "Amount too large for fee calculation"
            );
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
        uint256 actualBalance = IERC20(token).balanceOf(address(this));
        uint256 initializationNet = _getInitializationNet();
        uint256 remainingInitialization = initializationNet > totalSwept
            ? initializationNet - totalSwept
            : 0;
        uint256 effectiveBalance = remainingInitialization < actualBalance
            ? remainingInitialization
            : actualBalance;
        if (effectiveBalance == 0) {
            revert MerchantErrors.NoFundsToSweep();
        }

        uint256 feeTarget = calculateFee(initializationNet);
        uint256 feeDue = feeTarget > feePaid ? feeTarget - feePaid : 0;

        uint256 merchantTarget = initializationNet > feeTarget ? initializationNet - feeTarget : 0;
        uint256 merchantDue = merchantTarget > merchantPaid ? merchantTarget - merchantPaid : 0;

        uint256 sweepAmount = feeDue + merchantDue;
        require(sweepAmount > 0, "No funds to sweep");
        require(sweepAmount <= effectiveBalance, "Insufficient balance");

        if (feeDue > 0) {
            IERC20(token).safeTransfer(feeTreasury, feeDue);
            _notifyFeeCollection(feeTreasury, token, feeDue);
            feePaid += feeDue;
        }

        if (merchantDue > 0) {
            IERC20(token).safeTransfer(merchant, merchantDue);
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

        emit OrderStatusChanged(merchant, OrderStatus.SETTLED, lastSettledBalance, block.timestamp);
    }

    /**
     * @dev Merchant refund to original payers.
     */
    function merchantRefund(
        address[] calldata recipients,
        uint256[] calldata amounts
    ) external onlyBeneficiary whenOperational nonReentrant notSettled beforeSweepUnlock {
        require(initialized, "Not initialized");
        require(!hasMerchantRefunded, "Merchant refund already executed");
        
        require(recipients.length == amounts.length, "Array length mismatch");
        require(recipients.length > 0, "Empty recipients");
        require(recipients.length <= MAX_RECIPIENTS, "Too many recipients");
        
        _validateUniqueRecipients(recipients);
        
        if (recipients.length > totalPayersCount) {
            revert MerchantErrors.RecipientsExceedPayersCount(recipients.length, totalPayersCount);
        }
        
        uint256 totalRefundAmount = 0;
        
        for (uint256 i = 0; i < recipients.length; i++) {
            require(recipients[i] != address(0), "Invalid recipient");
            require(amounts[i] > 0, "Invalid amount");
            
            PayerInfo storage payer = payerInfo[recipients[i]];
            require(payer.paidAmount > 0, "Not an original payer");
            
            require(amounts[i] <= payer.paidAmount, "Exceeds paid amount");
            
            require(
                payer.refundedAmount + amounts[i] <= payer.paidAmount,
                "Total refund exceeds paid amount"
            );
            
            totalRefundAmount += amounts[i];
        }
        
        require(totalRefundAmount <= refundableBalance(), "Exceeds refundable balance");
        
        hasMerchantRefunded = true;

        for (uint256 i = 0; i < recipients.length; i++) {
            payerInfo[recipients[i]].refundedAmount += amounts[i];
        }

        totalRefunded += totalRefundAmount;

        for (uint256 i = 0; i < recipients.length; i++) {
            IERC20(token).safeTransfer(recipients[i], amounts[i]);

            emit MerchantRefunded(recipients[i], amounts[i], amounts[i], msg.sender);
        }
        
        emit OrderStatusChanged(merchant, OrderStatus.REFUNDED, getBalance(), block.timestamp);
    }


    /**
     * @dev Validate unique recipients.
     */
    function _validateUniqueRecipients(address[] calldata recipients) internal pure {
        for (uint256 i = 0; i < recipients.length; i++) {
            for (uint256 j = i + 1; j < recipients.length; j++) {
                if (recipients[i] == recipients[j]) {
                    revert MerchantErrors.DuplicateRecipient(recipients[i]);
                }
            }
        }
    }

    /**
     * @dev Platform refund to original payers. Not blocked by pause.
     */
    function metaRefund(
        address[] calldata recipients,
        uint256[] calldata amounts
    ) external onlyPlatformRefunder nonReentrant {
        require(initialized, "Not initialized");
        require(recipients.length == amounts.length, "Array length mismatch");
        require(recipients.length > 0, "Empty recipients");
        require(recipients.length <= MAX_RECIPIENTS, "Too many recipients");
        
        _validateUniqueRecipients(recipients);
        
        if (recipients.length > totalPayersCount) {
            revert MerchantErrors.RecipientsExceedPayersCount(recipients.length, totalPayersCount);
        }
        
        uint256 totalRefundAmount = 0;
        
        for (uint256 i = 0; i < recipients.length; i++) {
            require(recipients[i] != address(0), "Invalid recipient");
            require(amounts[i] > 0, "Invalid amount");
            
            PayerInfo storage payer = payerInfo[recipients[i]];
            require(payer.paidAmount > 0, "Not an original payer");
            
            require(amounts[i] <= payer.paidAmount, "Exceeds paid amount");
            
            require(
                payer.refundedAmount + amounts[i] <= payer.paidAmount,
                "Total refund exceeds paid amount"
            );
            
            totalRefundAmount += amounts[i];
        }
        
        require(totalRefundAmount <= refundableBalance(), "Exceeds refundable balance");

        for (uint256 i = 0; i < recipients.length; i++) {
            payerInfo[recipients[i]].refundedAmount += amounts[i];
        }

        totalRefunded += totalRefundAmount;

        for (uint256 i = 0; i < recipients.length; i++) {
            IERC20(token).safeTransfer(recipients[i], amounts[i]);

            emit MerchantRefunded(recipients[i], amounts[i], amounts[i], msg.sender);
        }
        
        emit OrderStatusChanged(merchant, OrderStatus.REFUNDED, getBalance(), block.timestamp);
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
        require(updatedUnlockAt > currentUnlockAt, "Cannot advance unlock time");
        require(updatedUnlockAt <= sweepUnlockMaxAt, "Cannot exceed maximum unlock time");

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
     * @dev Get order info.
     */
    function getOrderInfo() external view returns (
        address _merchant,
        address _feeTreasury,
        address _token,
        uint256 _orderAmount,
        uint16 _feeRateBps,
        uint256 _minFee,
        uint256 _totalSwept,
        uint64 _sweepUnlockAt,
        uint64 _sweepUnlockMaxAt,
        address _platformRefunder,
        address _platformGovernor
    ) {
        uint64 currentUnlockAt = sweepUnlockAt_mutable > 0 ? sweepUnlockAt_mutable : sweepUnlockAt;
        return (
            merchant,
            feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            totalSwept,
            currentUnlockAt,
            sweepUnlockMaxAt,
            platformRefunder,
            platformGovernor
        );
    }

    /**
     * @dev Emergency pause function (only platform governor)
     */
    function emergencyPause() external onlyPlatformGovernor nonReentrant {
        require(!isPaused, "Already paused");
        isPaused = true;
        emit EmergencyPaused(msg.sender, block.timestamp);
    }
    
    /**
     * @dev Emergency resume function (only platform governor)
     */
    function emergencyResume() external onlyPlatformGovernor nonReentrant {
        require(isPaused, "Not paused");
        require(!isClosed, "Contract is closed");
        isPaused = false;
        emit EmergencyResumed(msg.sender, block.timestamp);
    }
    
    /**
     * @dev Close contract permanently.
     */
    function closeContract() external onlyPlatformGovernor nonReentrant {
        require(!isClosed, "Already closed");
        require(refundableBalance() == 0, "Must have zero refundable balance");
        isClosed = true;
        emit ContractClosed(msg.sender, block.timestamp);
    }

    /**
     * @dev Initialize payer list once; aggregates duplicates.
     */
    function initializePayments(
        address[] memory _payers,
        uint256[] memory _amounts
    ) external nonReentrant {
        require(msg.sender == platformDeployment, "Only platform deployment can initialize");
        require(!initialized, "Already initialized");
        require(_payers.length == _amounts.length, "Array length mismatch");
        require(_payers.length > 0, "Empty payers array");
        require(_payers.length <= MAX_RECIPIENTS, "Too many payers");

        uint256 totalAmounts = 0;
        for (uint256 i = 0; i < _amounts.length; i++) {
            require(totalAmounts + _amounts[i] >= totalAmounts, "Amount overflow");
            totalAmounts += _amounts[i];
        }

        initializationAmount = totalAmounts;

        require(
            initializationAmount <= contractBalance,
            "Initialization amount exceeds contract balance"
        );

        uint256 uniquePayersCount = 0;

        for (uint256 i = 0; i < _payers.length; i++) {
            require(_payers[i] != address(0), "Invalid payer address");
            require(_amounts[i] > 0, "Invalid amount");

            if (payerInfo[_payers[i]].paidAmount == 0) {
                payers.push(_payers[i]);
                payerInfo[_payers[i]] = PayerInfo({
                    paidAmount: _amounts[i],
                    refundedAmount: 0,
                    firstPaymentTime: uint64(block.timestamp),
                    paymentCount: 1
                });
                uniquePayersCount++;
            } else {
                uint256 currentPaid = payerInfo[_payers[i]].paidAmount;
                require(currentPaid + _amounts[i] >= currentPaid, "Amount accumulation overflow");

                payerInfo[_payers[i]].paidAmount = currentPaid + _amounts[i];

                payerInfo[_payers[i]].paymentCount++;
            }
        }

        totalPayersCount = uniquePayersCount;
        initialized = true;

        emit PaymentInitialized(_payers, _amounts, msg.sender);
    }
    
    /**
     * @dev Check if contract has been initialized with payment information
     * @return True if initialized, false otherwise
     */
    function isInitialized() external view returns (bool) {
        return initialized;
    }
    
    /**
     * @dev Validate token is in the whitelist (USDT/USDC only)
     * @param _token Token address to validate
     */
    function _validateTokenWhitelist(address _token) private view {
        uint256 chainId = block.chainid;

        if (chainId == 1) {
            if (
                _token == 0xdAC17F958D2ee523a2206206994597C13D831ec7 || // Ethereum USDT
                _token == 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48    // Ethereum USDC
            ) {
                return;
            }
        } else if (chainId == 8453) {
            if (
                _token == 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913    // Base USDC
            ) {
                return;
            }
        } else if (chainId == 56) {
            if (
                _token == 0x55d398326f99059fF775485246999027B3197955 || // BSC USDT
                _token == 0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d    // BSC USDC
            ) {
                return;
            }
        } else if (chainId == 137) {
            if (
                _token == 0xc2132D05D31c914a87C6611C10748AEb04B58e8F || // Polygon USDT
                _token == 0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359    // Polygon USDC
            ) {
                return;
            }
        }

        revert MerchantErrors.UnsupportedToken();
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
