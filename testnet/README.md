# Testnet Deployments

These tables identify testnet contracts and test-only token contracts.
The published Solidity source and verification inputs correspond to the
[deployments on the repository home page](../README.md#deployments).

## EVM Testnet

### Stafiel Contracts And Mock Tokens

| Network | Chain ID | OrderFactory | FeeTreasury | Mock USDT | Mock USDC | FaucetBatchMinter |
| --- | ---: | --- | --- | --- | --- | --- |
| Ethereum Sepolia | 11155111 | [0xa8520d93FBb05Bd290e4e2cDCBae634A39B29B21](https://sepolia.etherscan.io/address/0xa8520d93FBb05Bd290e4e2cDCBae634A39B29B21) | [0x81ba4f56406a2c2F89CF47cD417EbF0E3277B0F9](https://sepolia.etherscan.io/address/0x81ba4f56406a2c2F89CF47cD417EbF0E3277B0F9) | [0xdCc868F9a7e7F8A14D0db1a3bD42c4d7e712C056](https://sepolia.etherscan.io/address/0xdCc868F9a7e7F8A14D0db1a3bD42c4d7e712C056) | [0x13E58CCaaE29942313A770C87dD3e3C82aE4f713](https://sepolia.etherscan.io/address/0x13E58CCaaE29942313A770C87dD3e3C82aE4f713) | [0xAC497148812835fb7B02948a4D0E0edae370B2fd](https://sepolia.etherscan.io/address/0xAC497148812835fb7B02948a4D0E0edae370B2fd) |
| BSC Testnet | 97 | [0xfF677e064Ef093CAbd077121418Ddd7E3edb1C07](https://testnet.bscscan.com/address/0xfF677e064Ef093CAbd077121418Ddd7E3edb1C07) | [0x8339D4eD3c252226D5D3cc85bF0e78fCF0CfDDD4](https://testnet.bscscan.com/address/0x8339D4eD3c252226D5D3cc85bF0e78fCF0CfDDD4) | [0xbaB0F59Da37F84c622551E4c8Dc368B16847656e](https://testnet.bscscan.com/address/0xbaB0F59Da37F84c622551E4c8Dc368B16847656e) | [0x3739CDB86c0F01243E60429365bE11D12363e855](https://testnet.bscscan.com/address/0x3739CDB86c0F01243E60429365bE11D12363e855) | [0xC8D9a19cc65A3EDB71428C3ce1A542B714162ee2](https://testnet.bscscan.com/address/0xC8D9a19cc65A3EDB71428C3ce1A542B714162ee2) |
| Base Sepolia | 84532 | [0xf4E47dD268b7A74b7adB453544ea1EFaFacd046B](https://sepolia.basescan.org/address/0xf4E47dD268b7A74b7adB453544ea1EFaFacd046B) | [0xDd8890F7ac0db0D6c1308de8C9f5911C73D4d9e6](https://sepolia.basescan.org/address/0xDd8890F7ac0db0D6c1308de8C9f5911C73D4d9e6) | `-` | [0xA20522a4523b7C318113F5a3a4Abd45f8ef975f9](https://sepolia.basescan.org/address/0xA20522a4523b7C318113F5a3a4Abd45f8ef975f9) | [0x37B04A8274138233CD016Ea5ba0754ceD9714D07](https://sepolia.basescan.org/address/0x37B04A8274138233CD016Ea5ba0754ceD9714D07) |
| Polygon Amoy | 80002 | [0xeC541352C59c7ca0c5930b9f07EF130ed01d6a8e](https://amoy.polygonscan.com/address/0xeC541352C59c7ca0c5930b9f07EF130ed01d6a8e) | [0x13C4Bc202c7131e252F245D9C0910f734Af4ab7C](https://amoy.polygonscan.com/address/0x13C4Bc202c7131e252F245D9C0910f734Af4ab7C) | [0x1FC44447F7Da0D4Ff640dAC8E76Bf3710999dAab](https://amoy.polygonscan.com/address/0x1FC44447F7Da0D4Ff640dAC8E76Bf3710999dAab) | [0x4Fa85E82062156E0f5cc461E08d034272C1b9ff1](https://amoy.polygonscan.com/address/0x4Fa85E82062156E0f5cc461E08d034272C1b9ff1) | [0x16e3A0fa767CBdd663bEdfE8D00B6CC449ca3A50](https://amoy.polygonscan.com/address/0x16e3A0fa767CBdd663bEdfE8D00B6CC449ca3A50) |

Testnet `OrderReceiver` creation code Keccak-256 for the listed Factories
at the EVM snapshot blocks below:

```text
0xac1dbde8b7e896c02592c278a3d36adb24c508195b18b2605724f90a9d1c3811
```

## Tron Nile

### Stafiel Contracts

| Network | Chain ID | OrderFactory | FeeTreasury | OrderReceiverImpl |
| --- | ---: | --- | --- | --- |
| Tron Nile | 3448148188 | [TUNfL8efYXNKg6dYSGR7SJabTq483zwhwr](https://nile.tronscan.org/#/contract/TUNfL8efYXNKg6dYSGR7SJabTq483zwhwr) | [TFvjGC8Nb7Fd2nKJYSZdMezH9LwnSV2C69](https://nile.tronscan.org/#/contract/TFvjGC8Nb7Fd2nKJYSZdMezH9LwnSV2C69) | [TDkMRNdaxx32mGEGEFQiHjpH124kBTRny5](https://nile.tronscan.org/#/contract/TDkMRNdaxx32mGEGEFQiHjpH124kBTRny5) |

Tron Nile `OrderReceiver` proxy init code Keccak-256 for the listed Factory
(node-height context below):

```text
0x8ae8b18574ce729a5a029cb6099ce964dac713b55262bbc9a704456dd8a4d000
```

### Token Contracts

| Network | Chain ID | USDT |
| --- | ---: | --- |
| Tron Nile | 3448148188 | [TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf](https://nile.tronscan.org/#/contract/TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf) |

## EVM Runtime Bytecode Snapshots

Keccak-256 of the decoded runtime bytes from `eth_getCode` at the listed block,
including metadata. These hashes identify testnet deployments.

| Network | Snapshot | OrderFactory | FeeTreasury | FaucetBatchMinter |
| --- | ---: | --- | --- | --- |
| Ethereum Sepolia | block 11835982 | `0xc794a5c63a36c6448d81fff6a912541e96ffcb038291e5ed7cfb315584ef95e0` | `0x7b989b997efc91f3666812c8cbc5fca92ff458df0f708c25707a8cc9a39fcef1` | `0x3137ce5a3bbf422e641223535cd80be6c9b207091a37a5e29b3e1ef33675a2cc` |
| BSC Testnet | block 134647903 | `0xc794a5c63a36c6448d81fff6a912541e96ffcb038291e5ed7cfb315584ef95e0` | `0x7b989b997efc91f3666812c8cbc5fca92ff458df0f708c25707a8cc9a39fcef1` | `0x3137ce5a3bbf422e641223535cd80be6c9b207091a37a5e29b3e1ef33675a2cc` |
| Base Sepolia | block 47635113 | `0xc794a5c63a36c6448d81fff6a912541e96ffcb038291e5ed7cfb315584ef95e0` | `0x7b989b997efc91f3666812c8cbc5fca92ff458df0f708c25707a8cc9a39fcef1` | `0x3137ce5a3bbf422e641223535cd80be6c9b207091a37a5e29b3e1ef33675a2cc` |
| Polygon Amoy | block 49216086 | `0xc794a5c63a36c6448d81fff6a912541e96ffcb038291e5ed7cfb315584ef95e0` | `0x7b989b997efc91f3666812c8cbc5fca92ff458df0f708c25707a8cc9a39fcef1` | `0x3137ce5a3bbf422e641223535cd80be6c9b207091a37a5e29b3e1ef33675a2cc` |

## Tron Contract Bytecode Snapshots

Keccak-256 of the decoded `bytecode` field returned by `wallet/getcontract`,
including metadata. The listed node-height range records the query context.

| Network | Observed height range | OrderFactory | FeeTreasury | OrderReceiverImpl |
| --- | ---: | --- | --- | --- |
| Tron Nile | 71501876-71501876 | `0xcca523668ff3b483ce3fe9d55dd87e36363261af2a1241b141f6b122c7432f3c` | `0xdca064e3dc58416e01204b42e75808e84f20680bcc4155803c2b8bee67606131` | `0xae3a3e9e8d4f33db61d6f29474904263ad868091f04d83642b1041325371fdfa` |
