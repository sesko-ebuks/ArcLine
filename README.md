# ArcLine

ArcLine is a Clarity smart contract deployed on the Stacks blockchain that provides end-to-end authenticity and performance certification for sports equipment. It creates an immutable, on-chain provenance record for every registered piece of equipment by combining materials composition data, third-party stress testing results, and direct athlete endorsements into a single verifiable bundle.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Roles](#roles)
  - [Equipment Lifecycle](#equipment-lifecycle)
  - [Status Codes](#status-codes)
  - [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Certifier Management](#certifier-management)
  - [Athlete Management](#athlete-management)
  - [Equipment Registration](#equipment-registration)
  - [Stress Test Certification](#stress-test-certification)
  - [Equipment Status Management](#equipment-status-management)
  - [Athlete Endorsements](#athlete-endorsements)
  - [Read-Only Queries](#read-only-queries)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)

---

## Overview

Counterfeit sports equipment and unverified performance claims pose real risks to athletes and consumers. ArcLine solves this by anchoring three distinct trust layers on-chain:

1. **Materials provenance** — manufacturers declare the exact composition of each item at registration time.
2. **Stress test certification** — accredited third-party labs submit standardized test results that gate an equipment item from pending to certified.
3. **Athlete endorsement provenance** — verified athletes link their on-chain identity to specific certified equipment items, with optional time-bounded endorsement windows.

Every status transition is written to an append-only audit log, giving regulators, retailers, and consumers a tamper-resistant history of every equipment record.

---

## Features

- **Unique serial number enforcement** — prevents duplicate equipment registrations at the contract level.
- **Role-based access control** — contract owner, approved certifiers, and self-registered athletes each have strictly scoped permissions.
- **Structured stress-test data** — certifications store test standard, stress cycles, maximum load, temperature range, and a 0–100 composite pass rating.
- **Immutable status audit log** — every status change records the previous state, new state, actor, reason string, and block height.
- **One-endorsement-per-athlete-per-item guard** — deduplication map prevents redundant endorsement records.
- **Time-bounded endorsements** — athletes may specify an end block or leave endorsements open-ended.
- **Full provenance bundle query** — a single read-only call returns equipment data, stress certification, endorsement count, and certified status together.
- **Owner override** — the contract owner can replace a stress certification after re-testing and restore revoked or recalled items to certified status.

---

## Architecture

### Roles

| Role | Description |
|---|---|
| Contract Owner | The principal that deployed the contract. Registers certifiers, overrides certifications, issues revocations and recalls, restores items, and revokes endorsements. |
| Certifier | A testing laboratory or accreditation body registered by the contract owner. Submits stress test results that certify equipment. |
| Athlete | Any principal that self-registers. Can endorse certified equipment and revoke their own endorsements. |
| Manufacturer | Any principal that calls `register-equipment`. Identified by `tx-sender` at registration time. |

### Equipment Lifecycle

```
register-equipment
       |
       v
   [PENDING]
       |
       | submit-stress-certification (by active certifier)
       v
  [CERTIFIED] <----- restore-equipment (by owner)
       |                     ^
       |---> revoke-equipment |
       |         v            |
       |     [REVOKED] -------+
       |
       |---> recall-equipment
                 v
            [RECALLED] -------> restore-equipment (by owner)
```

### Status Codes

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-PENDING` | `u0` | Registered, awaiting stress test certification |
| `STATUS-CERTIFIED` | `u1` | Passed stress testing; eligible for athlete endorsement |
| `STATUS-REVOKED` | `u2` | Certification revoked due to safety or compliance issue |
| `STATUS-RECALLED` | `u3` | Product recall issued |

### Error Codes

| Constant | Code | Trigger Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks permission for the action |
| `ERR-ALREADY-REGISTERED` | `u101` | Serial number, certifier address, or athlete address already registered |
| `ERR-EQUIPMENT-NOT-FOUND` | `u102` | Equipment ID does not exist |
| `ERR-INVALID-STATUS` | `u103` | Equipment is in a state that disallows the operation |
| `ERR-ALREADY-CERTIFIED` | `u104` | Stress certification already exists for this equipment ID |
| `ERR-NOT-CERTIFIED` | `u105` | Operation requires certified status or an existing certification record |
| `ERR-INVALID-RATING` | `u106` | `pass-rating` exceeds `u100` |
| `ERR-INVALID-INPUT` | `u107` | Empty string argument, invalid cycle count, or invalid temperature range |
| `ERR-CERTIFIER-NOT-FOUND` | `u108` | Certifier ID does not exist |
| `ERR-ATHLETE-NOT-FOUND` | `u109` | Athlete ID does not exist |
| `ERR-ENDORSEMENT-NOT-FOUND` | `u110` | Endorsement ID does not exist |
| `ERR-ALREADY-ENDORSED` | `u111` | Athlete has already endorsed this equipment item |
| `ERR-EQUIPMENT-REVOKED` | `u112` | Equipment is revoked or recalled; certification blocked |
| `ERR-CERTIFIER-INACTIVE` | `u113` | Certifier exists but has been deactivated |

---

## Contract Functions

### Certifier Management

---

#### `register-certifier`

Registers a new testing laboratory or certification body. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `certifier-name` | `(string-ascii 128)` | Human-readable name of the certifying organization |
| `certifier-addr` | `principal` | Stacks address that will submit certifications on behalf of this organization |
| `accreditation` | `(string-ascii 64)` | Accreditation body reference string, e.g. `"ISO-17025"` |

**Returns:** `(ok uint)` — the newly assigned certifier ID, or one of `ERR-NOT-AUTHORIZED`, `ERR-ALREADY-REGISTERED`, `ERR-INVALID-INPUT`.

---

#### `set-certifier-active`

Activates or deactivates an existing certifier. An inactive certifier cannot submit stress certifications. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `certifier-id` | `uint` | ID of the certifier to update |
| `active` | `bool` | `true` to activate, `false` to deactivate |

**Returns:** `(ok true)`, or one of `ERR-NOT-AUTHORIZED`, `ERR-CERTIFIER-NOT-FOUND`.

---

### Athlete Management

---

#### `register-athlete`

Self-registration endpoint. Any Stacks principal may call this to register themselves as an athlete. Each principal may only register once.

| Parameter | Type | Description |
|---|---|---|
| `athlete-name` | `(string-ascii 128)` | Display name of the athlete |
| `sport` | `(string-ascii 64)` | Sport discipline, e.g. `"cycling"` or `"alpine-skiing"` |

**Returns:** `(ok uint)` — the newly assigned athlete ID, or one of `ERR-ALREADY-REGISTERED`, `ERR-INVALID-INPUT`.

---

#### `set-athlete-active`

Activates or deactivates an athlete record. The contract owner or the athlete themselves may call this function. An inactive athlete cannot create new endorsements.

| Parameter | Type | Description |
|---|---|---|
| `athlete-id` | `uint` | ID of the athlete to update |
| `active` | `bool` | `true` to activate, `false` to deactivate |

**Returns:** `(ok true)`, or one of `ERR-ATHLETE-NOT-FOUND`, `ERR-NOT-AUTHORIZED`.

---

### Equipment Registration

---

#### `register-equipment`

Registers a new piece of sports equipment. The calling principal is recorded as the manufacturer. Serial numbers must be globally unique.

| Parameter | Type | Description |
|---|---|---|
| `serial-number` | `(string-ascii 64)` | Manufacturer's unique serial number for this item |
| `product-name` | `(string-ascii 128)` | Human-readable product name |
| `category` | `(string-ascii 32)` | Equipment category, e.g. `"bicycle-helmet"` or `"ski-boot"` |
| `materials` | `(string-ascii 256)` | Materials composition string, e.g. `"carbon-fiber:60,titanium:25,polymer:15"` |
| `manufacture-date` | `uint` | Caller-supplied block height representing the manufacture date |

**Returns:** `(ok uint)` — the newly assigned equipment ID, or one of `ERR-ALREADY-REGISTERED`, `ERR-INVALID-INPUT`.

---

#### `update-materials`

Allows the original manufacturer to correct or update the materials composition string while the equipment is still in `STATUS-PENDING`. Once certified, the materials field is immutable.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to update |
| `materials` | `(string-ascii 256)` | Updated materials composition string |

**Returns:** `(ok true)`, or one of `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-STATUS`.

---

### Stress Test Certification

---

#### `submit-stress-certification`

Submits the results of a stress test conducted by an accredited laboratory. The calling principal must be a registered, active certifier. Equipment must be in a non-revoked, non-recalled state, and must not have an existing certification record. A successful call promotes the equipment status to `STATUS-CERTIFIED`.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item being certified |
| `test-standard` | `(string-ascii 64)` | Standard applied during testing, e.g. `"ISO-9001"` or `"ASTM-F2040"` |
| `cycles-tested` | `uint` | Number of stress cycles performed (max `u1000000`) |
| `max-load-kg` | `uint` | Maximum load applied during testing, in kilograms |
| `temp-min-celsius` | `int` | Minimum temperature during testing (signed integer, degrees Celsius) |
| `temp-max-celsius` | `int` | Maximum temperature during testing; must be strictly greater than `temp-min-celsius` |
| `pass-rating` | `uint` | Composite pass score from 0 to 100 |
| `notes` | `(string-ascii 256)` | Free-text notes from the certifier |

**Returns:** `(ok uint)` — the certifier ID, or one of `ERR-NOT-AUTHORIZED`, `ERR-CERTIFIER-INACTIVE`, `ERR-EQUIPMENT-NOT-FOUND`, `ERR-ALREADY-CERTIFIED`, `ERR-INVALID-INPUT`, `ERR-INVALID-RATING`, `ERR-EQUIPMENT-REVOKED`.

---

#### `override-stress-certification`

Replaces any existing stress certification record for an equipment item. Used after re-testing. The certifier ID is recorded as `u0` to signal a contract-owner-level override. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to re-certify |
| `test-standard` | `(string-ascii 64)` | Standard used in the override test |
| `cycles-tested` | `uint` | Number of cycles in the override test (max `u1000000`) |
| `max-load-kg` | `uint` | Maximum load in the override test, in kilograms |
| `temp-min-celsius` | `int` | Minimum temperature in the override test |
| `temp-max-celsius` | `int` | Maximum temperature; must exceed `temp-min-celsius` |
| `pass-rating` | `uint` | New composite pass score (0–100) |
| `notes` | `(string-ascii 256)` | Notes accompanying the override |

**Returns:** `(ok true)`, or one of `ERR-NOT-AUTHORIZED`, `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`, `ERR-INVALID-RATING`.

---

### Equipment Status Management

---

#### `revoke-equipment`

Sets equipment status to `STATUS-REVOKED` and appends an audit log entry. Used when a safety or compliance issue is discovered after certification. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to revoke |
| `reason` | `(string-ascii 128)` | Human-readable reason for revocation |

**Returns:** `(ok true)`, or one of `ERR-NOT-AUTHORIZED`, `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`.

---

#### `recall-equipment`

Sets equipment status to `STATUS-RECALLED` and appends an audit log entry. Used to issue a formal product recall. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to recall |
| `reason` | `(string-ascii 128)` | Human-readable reason for the recall |

**Returns:** `(ok true)`, or one of `ERR-NOT-AUTHORIZED`, `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`.

---

#### `restore-equipment`

Restores an equipment item from `STATUS-REVOKED` or `STATUS-RECALLED` back to `STATUS-CERTIFIED`. A stress certification record must already exist. Appends an audit log entry. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to restore |
| `reason` | `(string-ascii 128)` | Human-readable reason for restoration |

**Returns:** `(ok true)`, or one of `ERR-NOT-AUTHORIZED`, `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`, `ERR-NOT-CERTIFIED`, `ERR-INVALID-STATUS`.

---

### Athlete Endorsements

---

#### `endorse-equipment`

Creates an on-chain endorsement linking the calling athlete to a specific certified equipment item. The equipment must be in `STATUS-CERTIFIED`. Each athlete may endorse a given item only once. An optional `end-block` can be supplied to create a time-bounded endorsement; pass `u0` for an open-ended endorsement.

| Parameter | Type | Description |
|---|---|---|
| `equipment-id` | `uint` | ID of the equipment item to endorse |
| `performance-note` | `(string-ascii 256)` | Athlete's personal performance statement regarding the equipment |
| `end-block` | `uint` | Block height at which the endorsement expires; `u0` for no expiry |

**Returns:** `(ok uint)` — the newly assigned endorsement ID, or one of `ERR-EQUIPMENT-NOT-FOUND`, `ERR-INVALID-INPUT`, `ERR-NOT-AUTHORIZED`, `ERR-NOT-CERTIFIED`, `ERR-ALREADY-ENDORSED`.

---

#### `revoke-endorsement`

Sets an endorsement's `active` flag to `false`. The athlete who created the endorsement or the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `endorsement-id` | `uint` | ID of the endorsement to revoke |
| `reason` | `(string-ascii 128)` | Human-readable reason for revoking the endorsement |

**Returns:** `(ok true)`, or one of `ERR-ENDORSEMENT-NOT-FOUND`, `ERR-INVALID-INPUT`, `ERR-NOT-AUTHORIZED`.

---

### Read-Only Queries

| Function | Parameters | Returns |
|---|---|---|
| `get-equipment` | `equipment-id: uint` | Full equipment record or `none` |
| `get-equipment-by-serial` | `serial-number: (string-ascii 64)` | Equipment record looked up by serial number, or `none` |
| `get-stress-certification` | `equipment-id: uint` | Stress certification record or `none` |
| `get-certifier` | `certifier-id: uint` | Certifier record or `none` |
| `get-certifier-by-address` | `addr: principal` | Certifier record for the given address, or `none` |
| `get-athlete` | `athlete-id: uint` | Athlete record or `none` |
| `get-athlete-by-address` | `addr: principal` | Athlete record for the given address, or `none` |
| `get-endorsement` | `endorsement-id: uint` | Endorsement record or `none` |
| `get-endorsement-by-athlete-equipment` | `athlete-id: uint, equipment-id: uint` | Endorsement record for the given athlete–equipment pair, or `none` |
| `get-athlete-endorsement-count` | `athlete-id: uint` | Total number of endorsements made by the athlete |
| `get-athlete-endorsement-at-index` | `athlete-id: uint, index: uint` | Endorsement record at the given index in the athlete's endorsement list, or `none` |
| `get-equipment-endorsement-count` | `equipment-id: uint` | Total number of endorsements received by the equipment item |
| `get-equipment-endorsement-at-index` | `equipment-id: uint, index: uint` | Endorsement record at the given index in the equipment's endorsement list, or `none` |
| `get-status-log-count` | `equipment-id: uint` | Number of audit log entries for the equipment item |
| `get-status-log-entry` | `equipment-id: uint, entry: uint` | A single audit log entry, or `none` |
| `is-equipment-certified` | `equipment-id: uint` | `true` if the equipment exists and has `STATUS-CERTIFIED` |
| `get-total-equipment` | — | Total number of registered equipment items |
| `get-total-certifiers` | — | Total number of registered certifiers |
| `get-total-athletes` | — | Total number of registered athletes |
| `get-total-endorsements` | — | Total number of endorsements ever created |
| `get-provenance-summary` | `equipment-id: uint` | Tuple containing the equipment record, stress certification, endorsement count, and certified status; or `none` if the equipment does not exist |

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org) v18 or later
- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / macOS (direct binary)**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

**Windows (winget)**

```powershell
winget install HiroSystems.Clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/arcline.git
cd arcline
```

### Initialize the Clarinet Project

If the `Clarinet.toml` project file is not already present, initialize a new project and add the contract:

```bash
clarinet new arcline
cd arcline
```

Place `arcline.clar` inside the `contracts/` directory, then register it in `Clarinet.toml`:

```toml
[contracts.arcline]
path = "contracts/arcline.clar"
clarity_version = 2
epoch = "2.5"
```

### Install Dependencies and Check the Contract

```bash
clarinet check
```

A successful check produces no errors and confirms the contract is syntactically valid.

---

## Deployment

### Local Development (Clarinet Console)

Start an interactive Clarity REPL against a local simnet:

```bash
clarinet console
```

Within the console you can call any function directly:

```clarity
(contract-call? .arcline register-certifier "SafeTest Labs" 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM "ISO-17025")
```

### Run Automated Tests

Place test files in the `tests/` directory. Clarinet supports both TypeScript (Vitest) and Clarinet-native test files.

```bash
clarinet test
```

### Deploy to Stacks Testnet

1. Configure your deployer account in `settings/Testnet.toml`. Add the mnemonic for the deployer wallet under the `[accounts]` section.

2. Obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Deploy using the Clarinet deploy command:

```bash
clarinet deployments apply --devnet
```

For testnet, generate and apply a deployment plan:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Confirm deployment by searching for the contract address in the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Deploy to Stacks Mainnet

1. Ensure the deployer wallet in `settings/Mainnet.toml` holds sufficient STX to cover the deployment transaction fee.

2. Generate the mainnet deployment plan and review it carefully:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Record the deployed contract address. All subsequent interactions will reference it as `<deployer-address>.arcline`.

---

## Usage Examples

The following examples use the Clarinet console (`clarinet console`) against the local simnet. Replace principals and values as appropriate for testnet or mainnet calls.

### Register a Certifier

```clarity
(contract-call? .arcline register-certifier
  "Alpine Safety Institute"
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG
  "ISO-17025-2017"
)
```

### Register an Equipment Item

```clarity
(contract-call? .arcline register-equipment
  "SN-2024-HELMET-00142"
  "ArcLine Pro Ski Helmet"
  "ski-helmet"
  "polycarbonate:55,eps-foam:30,abs-shell:15"
  u150000
)
```

### Submit a Stress Certification

Called from the certifier's principal:

```clarity
(contract-call? .arcline submit-stress-certification
  u1
  "ASTM-F2040"
  u500000
  u250
  -40
  60
  u94
  "All impact zones passed drop test at 2.0m. No delamination observed."
)
```

### Register an Athlete and Endorse Equipment

```clarity
;; Register athlete
(contract-call? .arcline register-athlete "Jordan Mercer" "alpine-skiing")

;; Endorse equipment item u1, open-ended
(contract-call? .arcline endorse-equipment
  u1
  "Used this helmet throughout the World Cup season. Exceptional energy absorption on course."
  u0
)
```

### Retrieve a Full Provenance Summary

```clarity
(contract-call? .arcline get-provenance-summary u1)
```

### Revoke Equipment

```clarity
(contract-call? .arcline revoke-equipment u1 "Pending investigation into liner delamination reports")
```

---

## Security Considerations

- **Contract owner key management** — the `CONTRACT-OWNER` principal is set permanently at deploy time to `tx-sender`. Use a multisig or hardware-secured wallet for the deployer account on mainnet.
- **Certifier address custody** — certifier addresses have the power to promote equipment from pending to certified. Treat certifier key material with the same security standards applied to the accreditation relationship itself.
- **Materials string trust** — the `materials` field is a free-text declaration supplied by the manufacturer. ArcLine records it immutably but does not independently verify it. Off-chain assay reports should be referenced or hash-linked in the materials string where possible.
- **Manufacture date is caller-supplied** — the `manufacture-date` field accepts a block height from the caller. It is not validated against `stacks-block-height` and should be treated as a declared value rather than a verified timestamp.
- **Endorsement active flag** — revoking an endorsement sets `active` to `false` but does not delete the record. Historical endorsements remain queryable by endorsement ID, which supports auditability.
- **No token or value transfer** — ArcLine does not handle STX or SIP-010 token transfers. All contract calls require only standard transaction fees.