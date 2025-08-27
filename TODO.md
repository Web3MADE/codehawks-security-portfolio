## TODO

- [x] Refine L1BossBridge suite with PoC from findings (go over lesson)
- [] Setup Zksync bridge suite
- [] Perform Invariant testing for L1-L2 bridges


### Invariant notes

define invariants: parts of the system/protcool/smart contract that must always hold true regardless of state changes or interactions with external systems.

What are the invariants of BossBridge repo?

- Since most invarants are conservation laws, ask, what cannot be created or destroyed unexpectedly?



- withdrawals must be approved by a bridge operator 
- the same amount of tokens on L2 must always equal L1
- when the `L1BossBridge.sol` contract is paused, no further interactions can occur

The invariant I will be testing is this:
- the same amount of tokens minted on L2 must always equal tokens locked on L1 vault

The reverse must be true
- The same amount of tokens locked on L2 must always be equal to tokens minted on L1.

The problem is, the L2 part doesn't exist yet? 
- How can we simulate this?

Let's have fun with this.

1. Create a ZkSync compatible (L2) bridge contract suite to bridge to Ethereum (mimic BossBridge)
2. Apply the changes we found in L1BossBridge suite for the L2.
3. Write Invariant test


### How would I write a ZkSync compatible L2 contract suite?
Keep one codebase: write contracts once (Solidity 0.8.x).

Compile twice when needed:

forge build (EVM)

forge build --zksync (zkSync)
Use fallback_oz / --zk-fallback-oz if you hit size limits. 
ZKsync Docs
foundry-book.zksync.io

Run unit tests for both targets:

EVM: forge test

zkSync: forge test --zksync 
ZKsync Docs

Spin up the Docker L1–L2 stack for end-to-end bridge tests so the watcher/relayer handles the L1→L2 mint automatically. 
ZKsync Docs

(Optional) Use CLI/SDK to drive deposits/finalizations in tests or scripts. 
ZKsync Docs

### Auditing bridges

A critical part of bridge auditing is not in the contracts themselves — it’s reviewing what external trust assumptions the system has (validators, relayers, proof system).

E.g. “If 2/3 of the relayer set collude, this invariant breaks.”

This step is conceptual, not just technical.