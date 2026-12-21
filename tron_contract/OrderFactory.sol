// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./OrderReceiverImpl.mainnet.sol";
import "../interfaces/IFeeTreasury.sol";
import "@openzeppelin/contracts/proxy/Clones.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "../libraries/Errors.sol";

/**
 * @title OrderFactory
 * @dev Deploys OrderReceiver proxies via CREATE2 (EIP-1167).
 */
contract OrderFactory is Ownable {

    // Platform addresses.
    address public platformOperator; // Required for sweep operations.
    address public platformGovernor;
    address public feeTreasury;
    address public orderReceiverImpl;

    mapping(address => bool) private _orderReceivers;
    
    enum ConfigType {
        PLATFORM_OPERATOR,    // 0
        PLATFORM_GOVERNOR,    // 1
        FEE_TREASURY          // 2
    }

    event OrderReceiverDeployed(
        address indexed orderReceiver,
        address indexed merchant,
        address feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        uint64 sweepUnlockAt,
        bytes32 salt,
        address deployer,
        bytes32 configHash,
        uint256 chainId,
        bytes32 initCodeHash,
        address implementation
    );

    event PlatformConfigUpdated(
        address indexed previousAddress,
        address indexed updatedAddress,
        ConfigType indexed configType
    );

    event OrderReceiverImplementationUpdated(
        address indexed previousImplementation,
        address indexed updatedImplementation
    );

    event DeploymentFailed(
        bytes32 indexed salt,
        address indexed merchant,
        address predicted,
        string reason
    );

    constructor(
        address _orderReceiverImpl,
        address _platformOperator,
        address _platformGovernor,
        address _feeTreasury
    ) Ownable(msg.sender) {
        require(_orderReceiverImpl != address(0), "Invalid receiver implementation");
        require(_platformGovernor != address(0), "Invalid governor");
        require(_feeTreasury != address(0), "Invalid treasury");
        // address(0) disables operator.

        orderReceiverImpl = _orderReceiverImpl;
        platformOperator = _platformOperator;
        platformGovernor = _platformGovernor;
        feeTreasury = _feeTreasury;
    }

    function _buildOrderReceiverInitParams(
        address merchant,
        address _feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) internal pure returns (OrderReceiverImpl.InitParams memory) {
        return OrderReceiverImpl.InitParams({
            merchant: merchant,
            feeTreasury: _feeTreasury,
            token: token,
            orderAmount: orderAmount,
            feeRateBps: feeRateBps,
            minFee: minFee,
            maxFee: maxFee,
            platformOperator: _platformOperator,
            platformGovernor: _platformGovernor,
            sweepUnlockDelay: _sweepUnlockDelay,
            orderFactory: _orderFactory
        });
    }

    function _proxyInitCodeHash(address implementation) internal pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(
                hex"3d602d80600a3d3981f3",
                hex"363d3d373d3d3d363d73",
                implementation,
                hex"5af43d82803e903d91602b57fd5bf3"
            )
        );
    }

    function _predictTronDeterministicAddress(
        address implementation,
        bytes32 salt,
        address deployer
    ) internal pure returns (address) {
        bytes32 initCodeHash = _proxyInitCodeHash(implementation);
        bytes32 hash = keccak256(abi.encodePacked(bytes1(0x41), deployer, salt, initCodeHash));
        return address(uint160(uint256(hash)));
    }

    function _computeConfigHash(
        address merchant,
        address _feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) internal pure returns (bytes32) {
        return keccak256(abi.encode(
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            _platformOperator,
            _platformGovernor,
            _sweepUnlockDelay,
            _orderFactory
        ));
    }

    function _computeEffectiveSalt(bytes32 userSalt, bytes32 configHash) internal pure returns (bytes32) {
        return keccak256(abi.encode(userSalt, configHash));
    }

    /**
     * @notice Compute order address and config hash for CREATE2.
     */
    function computeOrderAddressWithSaltAndConfig(
        bytes32 salt,
        address merchant,
        address _feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) public view returns (address predicted, bytes32 initCodeHash, bytes32 configHash) {
        configHash = _computeConfigHash(
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            _platformOperator,
            _platformGovernor,
            _sweepUnlockDelay,
            _orderFactory
        );
        bytes32 effectiveSalt = _computeEffectiveSalt(salt, configHash);
        predicted = _predictTronDeterministicAddress(orderReceiverImpl, effectiveSalt, address(this));
        initCodeHash = _proxyInitCodeHash(orderReceiverImpl);
    }

    /**
     * @notice Expose keccak256(EIP-1167 proxy init code).
     */
    function orderReceiverProxyInitCodeHash() external view returns (bytes32) {
        return _proxyInitCodeHash(orderReceiverImpl);
    }

    /**
     * @notice Deploy OrderReceiver proxy with salt and config.
     */
    function deployOrderReceiverWithSaltAndConfig(
        bytes32 salt,
        address merchant,
        address _feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) public onlyOwner returns (address deployed) {
        require(merchant != address(0), "Invalid merchant");
        require(_feeTreasury != address(0), "Invalid treasury");
        require(token != address(0), "Invalid token");
        require(orderAmount > 0, "Invalid amount");
        require(feeRateBps <= 10000, "Fee > 100%");
        require(_platformOperator != address(0), "Invalid operator");

        require(_feeTreasury == feeTreasury, "Treasury mismatch");
        require(_platformOperator == platformOperator, "Operator mismatch");
        require(_platformGovernor == platformGovernor, "Governor mismatch");
        require(_orderFactory == address(this), "OrderFactory: invalid factory");

        OrderReceiverImpl.InitParams memory params = _buildOrderReceiverInitParams(
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            _platformOperator,
            _platformGovernor,
            _sweepUnlockDelay,
            _orderFactory
        );
        bytes32 configHash = _computeConfigHash(
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            _platformOperator,
            _platformGovernor,
            _sweepUnlockDelay,
            _orderFactory
        );
        bytes32 effectiveSalt = _computeEffectiveSalt(salt, configHash);
        address predicted = _predictTronDeterministicAddress(
            orderReceiverImpl, effectiveSalt, address(this)
        );
        deployed = Clones.cloneDeterministic(orderReceiverImpl, effectiveSalt);

        if (deployed != predicted) {
            emit DeploymentFailed(salt, merchant, predicted, "Address prediction mismatch");
            revert MerchantErrors.AddressPredictionMismatch(predicted, deployed);
        }

        _orderReceivers[deployed] = true;

        OrderReceiverImpl deployedContract = OrderReceiverImpl(payable(deployed));
        deployedContract.initialize(params);

        uint64 sweepUnlockAt = deployedContract.getSweepUnlockAt();

        emit OrderReceiverDeployed(
            deployed,
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            sweepUnlockAt,
            salt,
            msg.sender,
            configHash,
            block.chainid,
            _proxyInitCodeHash(orderReceiverImpl),
            orderReceiverImpl
        );
    }

    function notifyFeeCollectionFromOrder(address token, uint256 amount) external {
        require(_orderReceivers[msg.sender], "OrderFactory: unauthorized order");

        address treasury = OrderReceiverImpl(payable(msg.sender)).feeTreasury();
        require(treasury == feeTreasury, "OrderFactory: treasury mismatch");

        IFeeTreasury(treasury).notifyFeeCollection(token, amount);
    }

    function updatePlatformOperator(address updatedOperator) external onlyOwner {
        require(updatedOperator != address(0), "Invalid operator");
        address previousOperator = platformOperator;
        platformOperator = updatedOperator;
        emit PlatformConfigUpdated(previousOperator, updatedOperator, ConfigType.PLATFORM_OPERATOR);
    }
    
    function updatePlatformGovernor(address updatedGovernor) external onlyOwner {
        require(updatedGovernor != address(0), "Invalid governor");
        address previousGovernor = platformGovernor;
        platformGovernor = updatedGovernor;
        emit PlatformConfigUpdated(previousGovernor, updatedGovernor, ConfigType.PLATFORM_GOVERNOR);
    }
    
    function updateFeeTreasury(address updatedFeeTreasury) external onlyOwner {
        require(updatedFeeTreasury != address(0), "Invalid treasury");
        address previousFeeTreasury = feeTreasury;
        feeTreasury = updatedFeeTreasury;
        emit PlatformConfigUpdated(previousFeeTreasury, updatedFeeTreasury, ConfigType.FEE_TREASURY);
    }

    function updateOrderReceiverImpl(address updatedImpl) external onlyOwner {
        require(updatedImpl != address(0), "Invalid receiver implementation");
        address previousImpl = orderReceiverImpl;
        orderReceiverImpl = updatedImpl;
        emit OrderReceiverImplementationUpdated(previousImpl, updatedImpl);
    }
    
}
