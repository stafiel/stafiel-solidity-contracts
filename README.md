# Stafiel Solidity Contracts: Non-Custodial USDT and USDC Checkout for Online Merchants

Stafiel is a non-custodial stablecoin checkout and crypto payment gateway for
online merchants and ecommerce stores. Accept USDT and USDC payments across
Ethereum, BNB Smart Chain, Base, Polygon, Tron and Solana with hosted checkout and
payment APIs, follow every payment in real time, and receive settlement in a
wallet you control.

This repository publishes the source and mainnet addresses of the smart
contracts behind Stafiel payments on EVM networks and Tron. Stafiel's checkout,
APIs and merchant dashboard run as managed services at
[stafiel.com](https://stafiel.com).

[Get started](https://app.stafiel.com) · [Website](https://stafiel.com) · [Documentation](https://stafiel.com/documentation) · [Product demo](https://stafiel.com/demo/)

## Why Merchants Choose Stafiel

- **Non-custodial by design**: settlement goes to a wallet the merchant controls.
- **Fees as low as 0.9%**: keep more of every stablecoin payment.
- **Revenue priced in dollars**: Stafiel settles in USDT and USDC, so your confirmed revenue stays priced in dollars.
- **A unique payment address for every order**: each payment matches one order, so reconciliation stays simple.
- **Hosted checkout, widget or API**: add stablecoin payments to your website or online store with a hosted payment link or an embedded checkout widget, or build your own flow with payment APIs and webhooks.
- **Clear payment status**: track each order from checkout to confirmation and settlement in the merchant dashboard.

## Supported Networks and Tokens

| Network | Token standard | Tokens |
| --- | --- | --- |
| Ethereum | ERC20 | USDT, USDC |
| BNB Smart Chain (BSC) | BEP20 | USDT, USDC |
| Base | ERC20 | USDC |
| Polygon | ERC20 | USDT, USDC |
| Tron | TRC20 | USDT |
| Solana | SPL token | USDT, USDC |

Payments on Solana run on [Stafiel Solana Program](https://github.com/stafiel/stafiel-solana-program).

## FAQ

### How can my online store accept crypto payments?

Sign up at [app.stafiel.com](https://app.stafiel.com), set up your merchant
profile and settlement wallet, and create a checkout session for your first
order. Share its hosted payment link, and your customer pays in USDT or USDC.
You can do it all in the merchant dashboard without writing code.

### How does Stafiel checkout work for my customers?

The hosted checkout shows the exact amount, token, network and payment address.
Customers scan the QR code or copy the address, then confirm the payment in
their own wallet.

### Does Stafiel hold my funds?

Stafiel is non-custodial. You keep the keys to your own wallet, and settlement
goes straight to it.

### Can I accept TRC20 USDT on Tron?

Yes. You can accept TRC20 USDT on Tron with the same Stafiel checkout and merchant
dashboard you use for Ethereum, BNB Smart Chain, Base, Polygon and Solana.

## Deployments

### EVM

#### Stafiel Contracts

| Network | Chain ID | OrderFactory | FeeTreasury |
| --- | ---: | --- | --- |
| Ethereum | 1 | [0x1fE58b45478EBD96fe217a5604f1a840E3B2756E](https://etherscan.io/address/0x1fE58b45478EBD96fe217a5604f1a840E3B2756E) | [0x4D08C57Dc16664f39f471ef9CEf63d081B1eDBfE](https://etherscan.io/address/0x4D08C57Dc16664f39f471ef9CEf63d081B1eDBfE) |
| BSC | 56 | [0x17F0d191dA37fa5e69496cE41dbc7547Cd1eDaB0](https://bscscan.com/address/0x17F0d191dA37fa5e69496cE41dbc7547Cd1eDaB0) | [0xc53Cc718c935eD50FB6D0fF063cd96fE4Ea4a07F](https://bscscan.com/address/0xc53Cc718c935eD50FB6D0fF063cd96fE4Ea4a07F) |
| Base | 8453 | [0x25303aF6d0A8b3997cE57aBCB048335E7cc6D83f](https://basescan.org/address/0x25303aF6d0A8b3997cE57aBCB048335E7cc6D83f) | [0xB7Ff2C5F9198f334821C4e6566EF4CBfE7CE2dF0](https://basescan.org/address/0xB7Ff2C5F9198f334821C4e6566EF4CBfE7CE2dF0) |
| Polygon | 137 | [0x56334dA193A44079174da5329984aca495981320](https://polygonscan.com/address/0x56334dA193A44079174da5329984aca495981320) | [0xB7Ff2C5F9198f334821C4e6566EF4CBfE7CE2dF0](https://polygonscan.com/address/0xB7Ff2C5F9198f334821C4e6566EF4CBfE7CE2dF0) |

#### Token Contracts

| Network | Chain ID | USDT | USDC |
| --- | ---: | --- | --- |
| Ethereum | 1 | [0xdAC17F958D2ee523a2206206994597C13D831ec7](https://etherscan.io/address/0xdAC17F958D2ee523a2206206994597C13D831ec7) | [0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48](https://etherscan.io/address/0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48) |
| BSC | 56 | [0x55d398326f99059fF775485246999027B3197955](https://bscscan.com/address/0x55d398326f99059fF775485246999027B3197955) | [0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d](https://bscscan.com/address/0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d) |
| Base | 8453 | `-` | [0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913](https://basescan.org/address/0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913) |
| Polygon | 137 | [0xc2132D05D31c914a87C6611C10748AEb04B58e8F](https://polygonscan.com/address/0xc2132D05D31c914a87C6611C10748AEb04B58e8F) | [0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359](https://polygonscan.com/address/0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359) |

<details>
<summary>EVM bytecode hashes and snapshot details</summary>

`OrderReceiver` creation code Keccak-256 for the listed Factories
at the EVM snapshot blocks below:

```text
0xc1a4cee0ce73617fa8499d08cb08642b7bf676a7ac50e6a7b4db957d71ebbd8c
```

#### Runtime Bytecode Snapshots

Keccak-256 of the runtime bytecode returned by `eth_getCode` at the listed block.
Hashes cover decoded bytes, including metadata, rather than hexadecimal text.

| Network | Block | OrderFactory runtime | FeeTreasury runtime |
| --- | ---: | --- | --- |
| Ethereum | 26126752 | `0xe6502ce4dcd892ca269bf861c57c4bc5166550de188ead0df08658de6d977c6c` | `0xbb7b65a554efcefa7f97215eb54e0f56521892149e3bc4eacbbef605924550d8` |
| BSC | 125885620 | `0xe6502ce4dcd892ca269bf861c57c4bc5166550de188ead0df08658de6d977c6c` | `0xbb7b65a554efcefa7f97215eb54e0f56521892149e3bc4eacbbef605924550d8` |
| Base | 52210964 | `0xe6502ce4dcd892ca269bf861c57c4bc5166550de188ead0df08658de6d977c6c` | `0xbb7b65a554efcefa7f97215eb54e0f56521892149e3bc4eacbbef605924550d8` |
| Polygon | 95004152 | `0xe6502ce4dcd892ca269bf861c57c4bc5166550de188ead0df08658de6d977c6c` | `0xbb7b65a554efcefa7f97215eb54e0f56521892149e3bc4eacbbef605924550d8` |

</details>

### Tron

#### Stafiel Contracts

| Network | Chain ID | OrderFactory | FeeTreasury | OrderReceiverImpl |
| --- | ---: | --- | --- | --- |
| Tron | 728126428 | [TNP5dF8fesa1UiTBa24CHjJWPWjJDZEBwB](https://tronscan.org/#/contract/TNP5dF8fesa1UiTBa24CHjJWPWjJDZEBwB) | [TSTqpbVi6BN3G87mtKCJ336NDvZZJ1Qd95](https://tronscan.org/#/contract/TSTqpbVi6BN3G87mtKCJ336NDvZZJ1Qd95) | [TXfayL6GwYVcRvVfjubh7AAEGibkszGv59](https://tronscan.org/#/contract/TXfayL6GwYVcRvVfjubh7AAEGibkszGv59) |

#### Token Contracts

| Network | Chain ID | USDT |
| --- | ---: | --- |
| Tron | 728126428 | [TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t](https://tronscan.org/#/contract/TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t) |

<details>
<summary>Tron bytecode hashes and snapshot details</summary>

Tron `OrderReceiver` proxy init code Keccak-256 for the listed Factory:

```text
0xe13492182c415b8805cff200e247bd0622b1b85705193e2fbd1959768df264e1
```

The listed Factory creation code hash is
`0xfeed5faf1de7df518d3e07875c48a519b051dfc60f83ff02e6fc4bdae79c03a9`.

#### Runtime Bytecode

Keccak-256 of the decoded `runtimecode` field returned by `wallet/getcontractinfo`,
including metadata.

| Network | OrderFactory | FeeTreasury | OrderReceiverImpl |
| --- | --- | --- | --- |
| Tron | `0xd5b1f49dc0466d08024b23ecf00a2f61ab5c7cf0cf9ea79ef754a2f811be1586` | `0x98a1ee1bc7938a84b8590f33eb7b4dfe08686641d81f264994b3d7ddf2055b02` | `0x9c9088340be5db47f97239a645726a53e50a8f15301e2c38d426b2f38c6c06c3` |

</details>

## Verification

Compare a build of the current published Solidity source with the corresponding
on-chain deployments listed above. See the [Verification Procedure](verification/README.md)
for the source inputs, build, read-only chain queries and byte comparison steps.

## Security

See [SECURITY.md](SECURITY.md) to report a vulnerability.

## Testnet

See [testnet deployments](testnet/README.md) for testnet and Nile
contract addresses and token information.

Licensed under [Apache-2.0](LICENSE), except the [MIT-licensed EVM deployment sources](evm_contracts/LICENSE),
[Tron deployment sources](tron_contract/LICENSE), and [OpenZeppelin dependencies](verification/inputs/OpenZeppelin-LICENSE).
