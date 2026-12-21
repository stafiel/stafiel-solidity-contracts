// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./OrderReceiver.mainnet.sol";
import "../interfaces/IFeeTreasury.sol";
import "@openzeppelin/contracts/utils/Create2.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "../libraries/Errors.sol";

/**
 * @title OrderFactory
 * @dev Deploys OrderReceiver instances via CREATE2.
 */
contract OrderFactory is Ownable {

    // Platform addresses.
    address public platformRefunder;
    address public platformDeployment;
    address public platformOperator; // Optional.
    address public platformGovernor;
    address public feeTreasury;

    mapping(address => bool) private _orderReceivers;
    
    enum ConfigType {
        PLATFORM_REFUNDER,    // 0
        PLATFORM_DEPLOYMENT,  // 1
        PLATFORM_OPERATOR,    // 2
        PLATFORM_GOVERNOR,    // 3
        FEE_TREASURY          // 4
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
        bytes32 initCodeHash
    );

    event PlatformConfigUpdated(
        address indexed previousAddress,
        address indexed updatedAddress,
        ConfigType indexed configType
    );

    event DeploymentFailed(
        bytes32 indexed salt,
        address indexed merchant,
        address predicted,
        string reason
    );

    constructor(
        address _platformRefunder,
        address _platformDeployment,
        address _platformOperator,
        address _platformGovernor,
        address _feeTreasury
    ) Ownable(msg.sender) {
        require(_platformRefunder != address(0), "Invalid refunder");
        require(_platformDeployment != address(0), "Invalid deployment");
        require(_platformGovernor != address(0), "Invalid governor");
        require(_feeTreasury != address(0), "Invalid treasury");
        // address(0) disables operator.

        platformRefunder = _platformRefunder;
        platformDeployment = _platformDeployment;
        platformOperator = _platformOperator;
        platformGovernor = _platformGovernor;
        feeTreasury = _feeTreasury;
    }

    function _buildOrderReceiverInitCode(
        address merchant,
        address _feeTreasury,
        address token,
        uint256 orderAmount,
        uint16 feeRateBps,
        uint256 minFee,
        uint256 maxFee,
        address _platformRefunder,
        address _platformDeployment,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) internal pure returns (bytes memory) {
        return abi.encodePacked(
            type(OrderReceiver).creationCode,
            abi.encode(
                merchant, _feeTreasury, token, orderAmount,
                feeRateBps, minFee, maxFee, _platformRefunder,
                _platformDeployment, _platformOperator, _platformGovernor, _sweepUnlockDelay,
                _orderFactory
            )
        );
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
        address _platformRefunder,
        address _platformOperator,
        address _platformGovernor,
        uint64 _sweepUnlockDelay,
        address _orderFactory
    ) public view returns (address predicted, bytes32 initCodeHash, bytes32 configHash) {
        bytes memory bytecode = _buildOrderReceiverInitCode(
            merchant, _feeTreasury, token, orderAmount,
            feeRateBps, minFee, maxFee, _platformRefunder,
            platformDeployment, _platformOperator, _platformGovernor, _sweepUnlockDelay,
            _orderFactory
        );

        initCodeHash = keccak256(bytecode);
        predicted = Create2.computeAddress(salt, initCodeHash);

        configHash = keccak256(abi.encode(
            _platformRefunder,
            platformDeployment,
            _platformOperator,
            _platformGovernor,
            _feeTreasury,
            _sweepUnlockDelay
        ));
    }

    /**
     * @notice Expose keccak256(OrderReceiver.creationCode).
     */
    function orderReceiverCreationCodeHash() external pure returns (bytes32) {
        return keccak256(type(OrderReceiver).creationCode);
    }

    /**
     * @notice Deploy OrderReceiver with salt and config.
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
        address _platformRefunder,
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

        require(_feeTreasury == feeTreasury, "Treasury mismatch");
        require(_platformRefunder == platformRefunder, "Refunder mismatch");
        require(_platformOperator == platformOperator, "Operator mismatch");
        require(_platformGovernor == platformGovernor, "Governor mismatch");
        require(_orderFactory == address(this), "OrderFactory: invalid factory");

        bytes memory bytecode = _buildOrderReceiverInitCode(
            merchant,
            _feeTreasury,
            token,
            orderAmount,
            feeRateBps,
            minFee,
            maxFee,
            _platformRefunder,
            platformDeployment,
            _platformOperator,
            _platformGovernor,
            _sweepUnlockDelay,
            _orderFactory
        );

        address predicted = Create2.computeAddress(salt, keccak256(bytecode));

        deployed = Create2.deploy(0, salt, bytecode);

        if (deployed.code.length == 0) {
            emit DeploymentFailed(salt, merchant, predicted, "Contract deployment failed");
            revert MerchantErrors.ContractDeploymentFailed();
        }

        if (deployed != predicted) {
            emit DeploymentFailed(salt, merchant, predicted, "Address prediction mismatch");
            revert MerchantErrors.AddressPredictionMismatch(predicted, deployed);
        }

        _orderReceivers[deployed] = true;

        OrderReceiver deployedContract = OrderReceiver(payable(deployed));
        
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
            keccak256(abi.encode(
                _platformRefunder,
                platformDeployment,
                _platformOperator,
                _platformGovernor,
                _feeTreasury,
                _sweepUnlockDelay
            )),
            block.chainid,
            keccak256(bytecode)
        );
    }

    function notifyFeeCollectionFromOrder(address token, uint256 amount) external {
        require(_orderReceivers[msg.sender], "OrderFactory: unauthorized order");

        address treasury = OrderReceiver(payable(msg.sender)).feeTreasury();
        require(treasury == feeTreasury, "OrderFactory: treasury mismatch");

        IFeeTreasury(treasury).notifyFeeCollection(token, amount);
    }

    function updatePlatformRefunder(address updatedRefunder) external onlyOwner {
        require(updatedRefunder != address(0), "Invalid refunder");
        address previousRefunder = platformRefunder;
        platformRefunder = updatedRefunder;
        emit PlatformConfigUpdated(previousRefunder, updatedRefunder, ConfigType.PLATFORM_REFUNDER);
    }

    function updatePlatformDeployment(address updatedDeployment) external onlyOwner {
        require(updatedDeployment != address(0), "Invalid deployment");
        address previousDeployment = platformDeployment;
        platformDeployment = updatedDeployment;
        emit PlatformConfigUpdated(previousDeployment, updatedDeployment, ConfigType.PLATFORM_DEPLOYMENT);
    }
    
    function updatePlatformOperator(address updatedOperator) external onlyOwner {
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
    
}
