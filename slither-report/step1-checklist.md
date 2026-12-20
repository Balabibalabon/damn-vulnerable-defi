Summary
 - [arbitrary-send-erc20](#arbitrary-send-erc20) (1 results) (High)
 - [controlled-delegatecall](#controlled-delegatecall) (1 results) (High)
 - [unused-return](#unused-return) (2 results) (Medium)
 - [missing-zero-check](#missing-zero-check) (2 results) (Low)
 - [reentrancy-events](#reentrancy-events) (1 results) (Low)
 - [timestamp](#timestamp) (1 results) (Low)
 - [pragma](#pragma) (1 results) (Informational)
 - [low-level-calls](#low-level-calls) (1 results) (Informational)
 - [naming-convention](#naming-convention) (5 results) (Informational)
## arbitrary-send-erc20
Impact: High
Confidence: High
 - [ ] ID-0
[UnstoppableVault.flashLoan(IERC3156FlashBorrower,address,uint256,bytes)](src/unstoppable/UnstoppableVault.sol#L78-L104) uses arbitrary from in transferFrom: [ERC20(_token).safeTransferFrom(address(receiver),address(this),amount + fee)](src/unstoppable/UnstoppableVault.sol#L100)

src/unstoppable/UnstoppableVault.sol#L78-L104


## controlled-delegatecall
Impact: High
Confidence: Medium
 - [ ] ID-1
[UnstoppableVault.execute(address,bytes)](src/unstoppable/UnstoppableVault.sol#L124-L127) uses delegatecall to a input-controlled function id
	- [(success,None) = target.delegatecall(data)](src/unstoppable/UnstoppableVault.sol#L125)

src/unstoppable/UnstoppableVault.sol#L124-L127


## unused-return
Impact: Medium
Confidence: Medium
 - [ ] ID-2
[UnstoppableMonitor.onFlashLoan(address,address,uint256,uint256,bytes)](src/unstoppable/UnstoppableMonitor.sol#L23-L34) ignores return value by [ERC20(token).approve(address(vault),amount)](src/unstoppable/UnstoppableMonitor.sol#L31)

src/unstoppable/UnstoppableMonitor.sol#L23-L34


 - [ ] ID-3
[UnstoppableMonitor.checkFlashLoan(uint256)](src/unstoppable/UnstoppableMonitor.sol#L36-L53) ignores return value by [vault.flashLoan(this,asset,amount,bytes())](src/unstoppable/UnstoppableMonitor.sol#L41-L52)

src/unstoppable/UnstoppableMonitor.sol#L36-L53


## missing-zero-check
Impact: Low
Confidence: Medium
 - [ ] ID-4
[UnstoppableVault.constructor(ERC20,address,address)._feeRecipient](src/unstoppable/UnstoppableVault.sol#L34) lacks a zero-check on :
		- [feeRecipient = _feeRecipient](src/unstoppable/UnstoppableVault.sol#L38)

src/unstoppable/UnstoppableVault.sol#L34


 - [ ] ID-5
[UnstoppableVault.execute(address,bytes).target](src/unstoppable/UnstoppableVault.sol#L124) lacks a zero-check on :
		- [(success,None) = target.delegatecall(data)](src/unstoppable/UnstoppableVault.sol#L125)

src/unstoppable/UnstoppableVault.sol#L124


## reentrancy-events
Impact: Low
Confidence: Medium
 - [ ] ID-6
Reentrancy in [UnstoppableMonitor.checkFlashLoan(uint256)](src/unstoppable/UnstoppableMonitor.sol#L36-L53):
	External calls:
	- [vault.flashLoan(this,asset,amount,bytes())](src/unstoppable/UnstoppableMonitor.sol#L41-L52)
	Event emitted after the call(s):
	- [FlashLoanStatus(true)](src/unstoppable/UnstoppableMonitor.sol#L42)
	- [FlashLoanStatus(false)](src/unstoppable/UnstoppableMonitor.sol#L45)

src/unstoppable/UnstoppableMonitor.sol#L36-L53


## timestamp
Impact: Low
Confidence: Medium
 - [ ] ID-7
[UnstoppableVault.flashFee(address,uint256)](src/unstoppable/UnstoppableVault.sol#L56-L66) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp < end && _amount < maxFlashLoan(_token)](src/unstoppable/UnstoppableVault.sol#L61)

src/unstoppable/UnstoppableVault.sol#L56-L66


## pragma
Impact: Informational
Confidence: High
 - [ ] ID-8
11 different versions of Solidity are used:
	- Version constraint >=0.4.22<0.9.0 is used by:
		-[>=0.4.22<0.9.0](lib/forge-std/src/console.sol#L2)
	- Version constraint ^0.8.20 is used by:
		-[^0.8.20](lib/openzeppelin-contracts-upgradeable/contracts/access/OwnableUpgradeable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts-upgradeable/contracts/proxy/utils/Initializable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts-upgradeable/contracts/utils/ContextUpgradeable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/access/AccessControl.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/access/IAccessControl.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/access/extensions/AccessControlEnumerable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/access/extensions/IAccessControlEnumerable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/governance/utils/IVotes.sol#L3)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/governance/utils/Votes.sol#L3)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC1967.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC20.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC3156.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC3156FlashBorrower.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC3156FlashLender.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC5267.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC5805.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/IERC6372.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/draft-IERC1822.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol#L3)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/proxy/Clones.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/proxy/Proxy.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/proxy/beacon/IBeacon.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC1155/ERC1155.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC1155/IERC1155.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC1155/IERC1155Receiver.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC1155/extensions/IERC1155MetadataURI.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC1155/utils/ERC1155Utils.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/extensions/ERC20Permit.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/extensions/ERC20Votes.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Permit.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/ERC721.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/IERC721.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/extensions/ERC721Burnable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/extensions/IERC721Metadata.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/token/ERC721/utils/ERC721Utils.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Address.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Arrays.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Comparators.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Context.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Create2.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Errors.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Nonces.sol#L3)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Panic.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Pausable.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/ShortStrings.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/SlotDerivation.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/StorageSlot.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/Strings.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/cryptography/EIP712.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/cryptography/Hashes.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/cryptography/MerkleProof.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/introspection/ERC165.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/introspection/IERC165.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/math/Math.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/math/SafeCast.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/math/SignedMath.sol#L4)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/structs/BitMaps.sol#L3)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/structs/Checkpoints.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/structs/EnumerableSet.sol#L5)
		-[^0.8.20](lib/openzeppelin-contracts/contracts/utils/types/Time.sol#L4)
	- Version constraint ^0.8.22 is used by:
		-[^0.8.22](lib/openzeppelin-contracts-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol#L4)
		-[^0.8.22](lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol#L4)
		-[^0.8.22](lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Utils.sol#L4)
	- Version constraint ^0.8.0 is used by:
		-[^0.8.0](lib/permit2/src/interfaces/IAllowanceTransfer.sol#L2)
		-[^0.8.0](lib/permit2/src/interfaces/IEIP712.sol#L2)
		-[^0.8.0](lib/permit2/src/interfaces/IPermit2.sol#L2)
		-[^0.8.0](lib/permit2/src/interfaces/ISignatureTransfer.sol#L2)
		-[^0.8.0](lib/v3-core/contracts/libraries/FullMath.sol#L2)
		-[^0.8.0](lib/v3-core/contracts/libraries/TickMath.sol#L2)
	- Version constraint >=0.7.0<0.9.0 is used by:
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/Safe.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/base/Executor.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/base/FallbackManager.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/base/GuardManager.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/base/ModuleManager.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/base/OwnerManager.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/Enum.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/NativeCurrencyPaymentFallback.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/SecuredTokenTransfer.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/SelfAuthorized.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/SignatureDecoder.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/Singleton.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/common/StorageAccessible.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/external/SafeMath.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/interfaces/IERC165.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/interfaces/ISignatureValidator.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/proxies/IProxyCreationCallback.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/proxies/SafeProxy.sol#L2)
		-[>=0.7.0<0.9.0](lib/safe-smart-account/contracts/proxies/SafeProxyFactory.sol#L2)
	- Version constraint ^0.8.4 is used by:
		-[^0.8.4](lib/solady/src/auth/Ownable.sol#L2)
		-[^0.8.4](lib/solady/src/auth/OwnableRoles.sol#L2)
		-[^0.8.4](lib/solady/src/utils/EIP712.sol#L2)
		-[^0.8.4](lib/solady/src/utils/FixedPointMathLib.sol#L2)
		-[^0.8.4](lib/solady/src/utils/Initializable.sol#L2)
		-[^0.8.4](lib/solady/src/utils/LibSort.sol#L2)
		-[^0.8.4](lib/solady/src/utils/ReentrancyGuard.sol#L2)
		-[^0.8.4](lib/solady/src/utils/SafeTransferLib.sol#L2)
	- Version constraint >=0.8.0 is used by:
		-[>=0.8.0](lib/solmate/src/auth/Owned.sol#L2)
		-[>=0.8.0](lib/solmate/src/tokens/ERC20.sol#L2)
		-[>=0.8.0](lib/solmate/src/tokens/ERC4626.sol#L2)
		-[>=0.8.0](lib/solmate/src/tokens/WETH.sol#L2)
		-[>=0.8.0](lib/solmate/src/utils/FixedPointMathLib.sol#L2)
		-[>=0.8.0](lib/solmate/src/utils/SafeTransferLib.sol#L2)
	- Version constraint >=0.5.0 is used by:
		-[>=0.5.0](lib/v2-core/contracts/interfaces/IUniswapV2Pair.sol#L1)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/IERC20Minimal.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/IUniswapV3Pool.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolActions.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolDerivedState.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolErrors.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolEvents.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolImmutables.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolOwnerActions.sol#L2)
		-[>=0.5.0](lib/v3-core/contracts/interfaces/pool/IUniswapV3PoolState.sol#L2)
	- Version constraint >=0.6.0 is used by:
		-[>=0.6.0](lib/v3-core/contracts/libraries/TransferHelper.sol#L2)
	- Version constraint >=0.5.0<0.9.0 is used by:
		-[>=0.5.0<0.9.0](lib/v3-periphery/contracts/libraries/OracleLibrary.sol#L2)
	- Version constraint =0.8.25 is used by:
		-[=0.8.25](src/DamnValuableNFT.sol#L3)
		-[=0.8.25](src/DamnValuableStaking.sol#L3)
		-[=0.8.25](src/DamnValuableToken.sol#L3)
		-[=0.8.25](src/DamnValuableVotes.sol#L3)
		-[=0.8.25](src/abi-smuggling/AuthorizedExecutor.sol#L3)
		-[=0.8.25](src/abi-smuggling/SelfAuthorizedVault.sol#L3)
		-[=0.8.25](src/backdoor/WalletRegistry.sol#L3)
		-[=0.8.25](src/climber/ClimberConstants.sol#L3)
		-[=0.8.25](src/climber/ClimberErrors.sol#L3)
		-[=0.8.25](src/climber/ClimberTimelock.sol#L3)
		-[=0.8.25](src/climber/ClimberTimelockBase.sol#L3)
		-[=0.8.25](src/climber/ClimberVault.sol#L3)
		-[=0.8.25](src/compromised/Exchange.sol#L3)
		-[=0.8.25](src/compromised/TrustfulOracle.sol#L3)
		-[=0.8.25](src/compromised/TrustfulOracleInitializer.sol#L3)
		-[=0.8.25](src/curvy-puppet/CurvyPuppetLending.sol#L3)
		-[=0.8.25](src/curvy-puppet/CurvyPuppetOracle.sol#L3)
		-[=0.8.25](src/curvy-puppet/ICryptoSwapFactory.sol#L3)
		-[=0.8.25](src/curvy-puppet/ICryptoSwapPool.sol#L3)
		-[=0.8.25](src/curvy-puppet/IStableSwap.sol#L3)
		-[=0.8.25](src/free-rider/FreeRiderNFTMarketplace.sol#L3)
		-[=0.8.25](src/free-rider/FreeRiderRecoveryManager.sol#L3)
		-[=0.8.25](src/naive-receiver/BasicForwarder.sol#L3)
		-[=0.8.25](src/naive-receiver/FlashLoanReceiver.sol#L3)
		-[=0.8.25](src/naive-receiver/Multicall.sol#L3)
		-[=0.8.25](src/naive-receiver/NaiveReceiverPool.sol#L3)
		-[=0.8.25](src/puppet-v2/PuppetV2Pool.sol#L3)
		-[=0.8.25](src/puppet-v2/UniswapV2Library.sol#L3)
		-[=0.8.25](src/puppet-v3/INonfungiblePositionManager.sol#L3)
		-[=0.8.25](src/puppet-v3/PuppetV3Pool.sol#L3)
		-[=0.8.25](src/puppet/IUniswapV1Exchange.sol#L2)
		-[=0.8.25](src/puppet/IUniswapV1Factory.sol#L2)
		-[=0.8.25](src/puppet/PuppetPool.sol#L3)
		-[=0.8.25](src/selfie/ISimpleGovernance.sol#L3)
		-[=0.8.25](src/selfie/SelfiePool.sol#L3)
		-[=0.8.25](src/selfie/SimpleGovernance.sol#L3)
		-[=0.8.25](src/shards/IShardsNFTMarketplace.sol#L3)
		-[=0.8.25](src/shards/ShardsFeeVault.sol#L3)
		-[=0.8.25](src/shards/ShardsNFTMarketplace.sol#L3)
		-[=0.8.25](src/side-entrance/SideEntranceLenderPool.sol#L3)
		-[=0.8.25](src/the-rewarder/TheRewarderDistributor.sol#L3)
		-[=0.8.25](src/truster/TrusterLenderPool.sol#L3)
		-[=0.8.25](src/unstoppable/UnstoppableMonitor.sol#L3)
		-[=0.8.25](src/unstoppable/UnstoppableVault.sol#L3)
		-[=0.8.25](src/wallet-mining/AuthorizerFactory.sol#L3)
		-[=0.8.25](src/wallet-mining/AuthorizerUpgradeable.sol#L3)
		-[=0.8.25](src/wallet-mining/TransparentProxy.sol#L3)
		-[=0.8.25](src/wallet-mining/WalletDeployer.sol#L3)
		-[=0.8.25](src/withdrawal/L1Forwarder.sol#L3)
		-[=0.8.25](src/withdrawal/L1Gateway.sol#L3)
		-[=0.8.25](src/withdrawal/L2Handler.sol#L3)
		-[=0.8.25](src/withdrawal/L2MessageStore.sol#L3)
		-[=0.8.25](src/withdrawal/TokenBridge.sol#L3)

lib/forge-std/src/console.sol#L2


## low-level-calls
Impact: Informational
Confidence: High
 - [ ] ID-9
Low level call in [UnstoppableVault.execute(address,bytes)](src/unstoppable/UnstoppableVault.sol#L124-L127):
	- [(success,None) = target.delegatecall(data)](src/unstoppable/UnstoppableVault.sol#L125)

src/unstoppable/UnstoppableVault.sol#L124-L127


## naming-convention
Impact: Informational
Confidence: High
 - [ ] ID-10
Parameter [UnstoppableVault.flashFee(address,uint256)._token](src/unstoppable/UnstoppableVault.sol#L56) is not in mixedCase

src/unstoppable/UnstoppableVault.sol#L56


 - [ ] ID-11
Parameter [UnstoppableVault.setFeeRecipient(address)._feeRecipient](src/unstoppable/UnstoppableVault.sol#L116) is not in mixedCase

src/unstoppable/UnstoppableVault.sol#L116


 - [ ] ID-12
Parameter [UnstoppableVault.flashLoan(IERC3156FlashBorrower,address,uint256,bytes)._token](src/unstoppable/UnstoppableVault.sol#L78) is not in mixedCase

src/unstoppable/UnstoppableVault.sol#L78


 - [ ] ID-13
Parameter [UnstoppableVault.flashFee(address,uint256)._amount](src/unstoppable/UnstoppableVault.sol#L56) is not in mixedCase

src/unstoppable/UnstoppableVault.sol#L56


 - [ ] ID-14
Parameter [UnstoppableVault.maxFlashLoan(address)._token](src/unstoppable/UnstoppableVault.sol#L45) is not in mixedCase

src/unstoppable/UnstoppableVault.sol#L45


