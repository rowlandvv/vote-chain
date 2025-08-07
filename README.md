# Vote Chain - Smart Contract Documentation

## Overview
Vote Chain implements quadratic voting with delegation, multi-stage proposals, and vote decay mechanisms to create fair, sybil-resistant decentralized governance.

## Problem Solved
- **Whale Dominance**: Quadratic voting reduces large holder influence
- **Voter Apathy**: Delegation enables passive participation
- **Sybil Attacks**: Vote cost increases quadratically
- **Rushed Decisions**: Multi-stage proposals with time delays

## Key Features

### Quadratic Voting
- Vote power = √(tokens spent)
- Cost increases quadratically per additional vote
- Prevents whale dominance
- Encourages broader participation

### Proposal Stages
1. **Discussion**: 1 day before voting
2. **Voting**: Active voting period
3. **Execution Delay**: Time-lock before execution
4. **Veto Window**: Emergency intervention period

### Delegation System
- Time-bound vote delegation
- Auto-renewal option
- Delegated quadratic voting power
- Transparent delegation tracking

## Contract Functions

### Proposal Management

#### `create-proposal`
- **Parameters**: title, description, action-codes, target-contracts
- **Returns**: proposal-id
- **Requirements**: Minimum stake, locks tokens

#### `cast-vote`
- **Parameters**: proposal-id, token-amount, support
- **Returns**: vote-power
- **Effect**: Quadratic vote calculation, token lock

#### `delegate-votes`
- **Parameters**: delegate, duration, auto-renew
- **Effect**: Assigns voting power to delegate

#### `cast-delegated-vote`
- **Parameters**: proposal-id, delegator, support
- **Requirement**: Must be authorized delegate

#### `execute-proposal`
- **Parameters**: proposal-id
- **Requirements**: Passed quorum, majority support, delay elapsed

#### `cancel-proposal`
- **Parameters**: proposal-id
- **Requirement**: Proposer only, before voting starts

#### `emergency-veto`
- **Parameters**: proposal-id
- **Requirement**: Contract owner, within veto window

### Read Functions
- `get-proposal`: Full proposal details
- `get-proposal-stage`: Current stage
- `get-vote`: Individual vote record
- `get-delegation`: Delegation status
- `calculate-voting-power`: Preview quadratic power
- `get-governance-params`: System parameters

## Voting Mechanics

### Quadratic Formula
```
voting_power = √(tokens_locked)
vote_cost(n) = n²
```

### Vote Decay
```
decayed_power = power × (0.95^periods_elapsed)
```

## Usage Examples

```clarity
;; Create proposal
(contract-call? .vote-chain create-proposal
    u"Increase Treasury Allocation"
    u"Proposal to increase development fund by 10%"
    (list u1 u2)  ;; action codes
    (list 'SP2J6... 'SP3K8...))  ;; target contracts

;; Cast quadratic vote (100 tokens = 10 vote power)
(contract-call? .vote-chain cast-vote u1 u100 true)

;; Delegate voting power
(contract-call? .vote-chain delegate-votes 
    'SP2J6Y09...  ;; delegate address
    u10080        ;; 7 days
    true)         ;; auto-renew

;; Execute passed proposal
(contract-call? .vote-chain execute-proposal u1)
```

## Security Features
1. **Token Locking**: Prevents double-voting
2. **Multi-stage Process**: Time for review
3. **Quorum Requirements**: Minimum participation
4. **Emergency Veto**: Safety mechanism
5. **Quadratic Cost**: Sybil resistance
6. **Delegation Expiry**: Time-bound delegation

## Governance Parameters
- **Quorum**: 1M tokens minimum
- **Proposal Duration**: ~7 days
- **Execution Delay**: ~1 day
- **Min Proposal Stake**: 10,000 tokens
- **Vote Decay Rate**: 95% per period

## Deployment
1. Deploy contract
2. Set governance token address
3. Configure parameters
4. Initialize with founding members
5. Begin proposal submissions

## Testing Checklist
- Quadratic vote calculations
- Token locking/unlocking
- Multi-stage transitions
- Delegation mechanics
- Quorum validation
- Emergency procedures
- Vote decay application

## Attack Mitigations
- **Sybil**: Quadratic cost scaling
- **Flash Loans**: Token locking period
- **Spam**: Minimum proposal stake
- **Rush**: Execution delays
- **Whale Control**: Quadratic voting
- **Abandonment**: Delegation system
