# Verification Procedure

Compare the current published source with the contracts in [Deployments](../README.md#deployments).

## Before you start

Download or clone this repository, then enter `stafiel-solidity-contracts`:

```sh
cd stafiel-solidity-contracts
```

## 1. Select a contract

Choose a contract:

| Family | SOURCE_UNIT | PUBLISHED_FILE | CONTRACT_NAME |
| --- | --- | --- | --- |
| EVM | `evm_contracts/mainnet/OrderFactory.mainnet.sol` | `evm_contracts/OrderFactory.sol` | `OrderFactory` |
| EVM | `evm_contracts/mainnet/FeeTreasury.mainnet.sol` | `evm_contracts/FeeTreasury.sol` | `FeeTreasury` |
| Tron | `mainnet/OrderFactory.mainnet.sol` | `tron_contract/OrderFactory.sol` | `OrderFactory` |
| Tron | `mainnet/FeeTreasury.mainnet.sol` | `tron_contract/FeeTreasury.sol` | `FeeTreasury` |
| Tron | `mainnet/OrderReceiverImpl.mainnet.sol` | `tron_contract/OrderReceiverImpl.sol` | `OrderReceiverImpl` |

Source-unit names and imports retain the deployment compiler paths, resolved by the
Standard JSON inputs. Published files use `evm_contracts/*.sol` and `tron_contract/*.sol`.
The EVM Receiver's `evm_contracts/mainnet/libraries/Validation.sol` is published as
`evm_contracts/libraries/ReceiverValidation.sol`; Treasury uses `libraries/Validation.sol`.

Set `SOURCE_UNIT` and `CONTRACT_NAME` from the selected row. Example: EVM `OrderFactory`:

```sh
SOURCE_UNIT='evm_contracts/mainnet/OrderFactory.mainnet.sol'
CONTRACT_NAME='OrderFactory'
```

Create a fresh output directory:

```sh
set -e
VERIFY_DIR=$(mktemp -d)
```

## 2. Compile the selected family

The [EVM input](inputs/evm.json), [Tron Factory input](inputs/tron-factory-mainnet.json)
and [Tron Treasury/implementation input](inputs/tron.json) include source,
dependencies and compiler settings.
Use the compiler section for the selected family.

### EVM

Use `solc 0.8.20+commit.a1b79de6` from the
[official compiler releases](https://github.com/ethereum/solidity/releases/tag/v0.8.20).

The download below is the macOS amd64 build. It runs on Intel Macs and on Apple silicon through Rosetta 2.

Download and verify the EVM compiler:

```sh
curl --fail --location \
  'https://binaries.soliditylang.org/macosx-amd64/solc-macosx-amd64-v0.8.20+commit.a1b79de6' \
  --output "$VERIFY_DIR/solc"
test "$(shasum -a 256 "$VERIFY_DIR/solc" | cut -d ' ' -f 1)" = \
  fc329945e0068e4e955d0a7b583776dc8d25e72ab657a044618a7ce7dd0519aa
chmod u+x "$VERIFY_DIR/solc"
```

Compile the EVM input:

```sh
"$VERIFY_DIR/solc" --standard-json < verification/inputs/evm.json > "$VERIFY_DIR/evm-output.json"
BUILD_OUTPUT="$VERIFY_DIR/evm-output.json"
BUILD_INPUT='verification/inputs/evm.json'
SOURCE_ROOT='.'
```

### Tron

Use the WASM compiler and wrapper pinned in [the toolchain record](toolchains/tron.json).
Node.js runs this compiler; `solc` 0.8.26 supplies its wrapper.

Download the Tron compiler:

```sh
curl --fail --location \
  'https://raw.githubusercontent.com/tronprotocol/solc-bin/main/wasm/soljson-v0.8.25+commit.77bd169f.js' \
  --output "$VERIFY_DIR/soljson-v0.8.25+commit.77bd169f.js"
```

Install the compiler wrapper and compile the Tron input:

```sh
case "$CONTRACT_NAME" in
  OrderFactory) BUILD_INPUT='verification/inputs/tron-factory-mainnet.json' ;;
  FeeTreasury|OrderReceiverImpl) BUILD_INPUT='verification/inputs/tron.json' ;;
  *) echo 'Select a Tron contract from the table above'; exit 1 ;;
esac
npm install --prefix "$VERIFY_DIR/solc-js" --ignore-scripts --no-save solc@0.8.26
NODE_PATH="$VERIFY_DIR/solc-js/node_modules" node - \
  "$VERIFY_DIR/soljson-v0.8.25+commit.77bd169f.js" \
  "$BUILD_INPUT" "$VERIFY_DIR/tron-output.json" <<'NODE'
const fs = require('node:fs');
const crypto = require('node:crypto');
if (require('solc/package.json').version !== '0.8.26') throw Error('wrapper version');
const wasm = fs.readFileSync(process.argv[2]);
if (crypto.createHash('sha256').update(wasm).digest('hex') !==
    '70a068c5b090ef1b1b2410f92713eabc459501edfebb127034a46f9448d9d244') {
  throw Error('compiler checksum');
}
const wrapper = require('solc/wrapper');
const compiler = wrapper(require(process.argv[2]));
if (compiler.version() !== '0.8.25+commit.77bd169f.Emscripten.clang') {
  throw Error('compiler version');
}
const input = fs.readFileSync(process.argv[3], 'utf8');
fs.writeFileSync(process.argv[4], compiler.compile(input));
NODE
BUILD_OUTPUT="$VERIFY_DIR/tron-output.json"
SOURCE_ROOT='tron_contract'
```

The Factory build uses its own dependency source copies. The Treasury and implementation
input also contains a retired Factory source
([sources/retained/OrderFactory.sol](sources/retained/OrderFactory.sol)); that source does
not change the Treasury or implementation bytecode.

## 3. Extract local runtime bytes

Check that the compiled project sources match the published files:

```sh
jq -r '.sources | keys[] | select(startswith("@openzeppelin/") | not)' \
  "$BUILD_INPUT" > "$VERIFY_DIR/source-units.txt"
while IFS= read -r SOURCE; do
  jq -j --arg s "$SOURCE" '.sources[$s].content' "$BUILD_INPUT" \
    > "$VERIFY_DIR/embedded-source.sol"
  case "$SOURCE" in
    evm_contracts/mainnet/libraries/Validation.sol)
      SOURCE_FILE='evm_contracts/libraries/ReceiverValidation.sol' ;;
    mainnet/OrderFactory.mainnet.sol)
      if [ "$BUILD_INPUT" = 'verification/inputs/tron.json' ]; then
        SOURCE_FILE='../verification/sources/retained/OrderFactory.sol'
      else
        SOURCE_FILE='OrderFactory.sol'
      fi ;;
    mainnet/OrderReceiverImpl.mainnet.sol)
      if [ "$BUILD_INPUT" = 'verification/inputs/tron-factory-mainnet.json' ]; then
        SOURCE_FILE='../verification/sources/factory/OrderReceiverImpl.sol'
      else
        SOURCE_FILE='OrderReceiverImpl.sol'
      fi ;;
    mainnet/libraries/Validation.sol)
      SOURCE_FILE='../verification/sources/factory/Validation.sol' ;;
    *) SOURCE_FILE=$(printf '%s\n' "$SOURCE" | sed 's@mainnet/@@; s@\.mainnet\.sol$@.sol@') ;;
  esac
  cmp "$SOURCE_ROOT/$SOURCE_FILE" "$VERIFY_DIR/embedded-source.sol"
done < "$VERIFY_DIR/source-units.txt"
```

Check for build errors:

```sh
jq -e 'all(.errors[]?; .severity != "error")' "$BUILD_OUTPUT"
```

Validate and save the runtime bytes:

```sh
jq -er --arg s "$SOURCE_UNIT" --arg c "$CONTRACT_NAME" '
  .contracts[$s][$c].evm.deployedBytecode
  | select(type == "object")
  | select((.linkReferences // {} | length) == 0)
  | select((.immutableReferences // {} | length) == 0)
  | .object | select(type == "string")
  | select(test("^([0-9a-fA-F]{2})+$"))
' "$BUILD_OUTPUT" > "$VERIFY_DIR/local-runtime.hex"
xxd -r -p "$VERIFY_DIR/local-runtime.hex" > "$VERIFY_DIR/local-runtime.bin"
```

## 4. Read the selected chain

Use the chain section for the selected family.

### EVM

Example: Ethereum `OrderFactory`. You can use your preferred Ethereum RPC:

```sh
EVM_RPC_URL="https://ethereum-rpc.publicnode.com"
CONTRACT_ADDRESS='0x1fE58b45478EBD96fe217a5604f1a840E3B2756E'
EXPECTED_CHAIN_ID=1
```

For another listed EVM deployment, replace `CONTRACT_ADDRESS` and `EXPECTED_CHAIN_ID`
with the values from Deployments. Replace the URL when using another network.
Check the chain ID and get a finalized block:

```sh
curl --fail --silent --show-error "$EVM_RPC_URL" -H 'Content-Type: application/json' \
  --data '{"jsonrpc":"2.0","id":1,"method":"eth_chainId","params":[]}' \
  -o "$VERIFY_DIR/chain.json"
jq -e '.error == null and (.result | test("^0x[0-9a-fA-F]+$"))' "$VERIFY_DIR/chain.json"
CHAIN_HEX=$(jq -r '.result' "$VERIFY_DIR/chain.json")
test "$((CHAIN_HEX))" -eq "$EXPECTED_CHAIN_ID"
curl --fail --silent --show-error "$EVM_RPC_URL" -H 'Content-Type: application/json' \
  --data '{"jsonrpc":"2.0","id":1,"method":"eth_getBlockByNumber","params":["finalized",false]}' \
  -o "$VERIFY_DIR/block-before.json"
jq -e '.error == null and
  (.result.number | type == "string" and test("^0x(0|[1-9a-f][0-9a-f]*)$"))' \
  "$VERIFY_DIR/block-before.json"
BLOCK_HEX=$(jq -er '.result.number' "$VERIFY_DIR/block-before.json")
```

Read the contract's runtime bytecode at that block:

```sh
jq -n --arg a "$CONTRACT_ADDRESS" --arg b "$BLOCK_HEX" \
  '{jsonrpc:"2.0",method:"eth_getCode",params:[$a,$b],id:1}' \
  > "$VERIFY_DIR/code-request.json"
curl --fail --silent --show-error "$EVM_RPC_URL" \
  -H 'Content-Type: application/json' \
  --data-binary @"$VERIFY_DIR/code-request.json" \
  -o "$VERIFY_DIR/evm-code.json"
```

Check that the response contains bytecode:

```sh
jq -e '.error == null and (.result | type == "string" and
  test("^0x([0-9a-fA-F]{2})+$"))' "$VERIFY_DIR/evm-code.json"
```

Decode the runtime bytecode:

```sh
jq -r '.result | ltrimstr("0x")' "$VERIFY_DIR/evm-code.json" \
  > "$VERIFY_DIR/onchain-runtime.hex"
xxd -r -p "$VERIFY_DIR/onchain-runtime.hex" > "$VERIFY_DIR/onchain-runtime.bin"
```

### Tron

Example: Tron `OrderFactory`. You can use your preferred Tron FullNode HTTP API endpoint:

```sh
TRON_RPC_URL="https://api.trongrid.io"
TRON_CONTRACT_ADDRESS='TNP5dF8fesa1UiTBa24CHjJWPWjJDZEBwB'
```

For another Tron deployment, replace `TRON_CONTRACT_ADDRESS` with the address from
Deployments.

Read the contract's runtime bytecode:

```sh
jq -n --arg address "$TRON_CONTRACT_ADDRESS" \
  '{value:$address,visible:true}' > "$VERIFY_DIR/tron-request.json"
curl --fail --silent --show-error "${TRON_RPC_URL%/}/wallet/getcontractinfo" \
  -H 'Content-Type: application/json' \
  --data-binary @"$VERIFY_DIR/tron-request.json" \
  -o "$VERIFY_DIR/tron-code.json"
```

Check that the response contains runtime bytecode:

```sh
jq -e '.Error == null and .error == null and
  (.runtimecode | type == "string" and test("^(0x)?([0-9a-fA-F]{2})+$"))' \
  "$VERIFY_DIR/tron-code.json"
```

Decode the runtime bytecode:

```sh
jq -r '.runtimecode | ltrimstr("0x")' "$VERIFY_DIR/tron-code.json" \
  > "$VERIFY_DIR/onchain-runtime.hex"
xxd -r -p "$VERIFY_DIR/onchain-runtime.hex" > "$VERIFY_DIR/onchain-runtime.bin"
```

The Nile hashes in the [testnet deployments](../testnet/README.md) cover the deployment `bytecode` from `wallet/getcontract`, not `runtimecode`.

## 5. Compare

Compare the decoded bytes, including metadata:

```sh
COMPARE_STATUS=0
cmp "$VERIFY_DIR/local-runtime.bin" "$VERIFY_DIR/onchain-runtime.bin" || COMPARE_STATUS=$?
printf 'Comparison exit code: %s\n' "$COMPARE_STATUS"
if [ "$COMPARE_STATUS" -ne 0 ]; then
  exit "$COMPARE_STATUS"
fi
```

Read the comparison exit code: `0` = exact match, `1` = mismatch, `2` = comparison error.
Build, input and RPC errors leave the comparison incomplete.
