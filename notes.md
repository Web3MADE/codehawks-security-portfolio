TODO:
1. Write invariant test suite (define invariants and then write tests)
2. write PoC for `L1BossBridge::sendToL1` - the low level call is an exploit
- For the same function, write a PoC for Gas bomb exploit


q - when handling events off-chain and passing payload to L2 for minting, how can we verify it is legitimate?


L1Vault.sol
- can only hande one ERC20 token per instance.

TokenFactory.sol

When unsure about certain logic (assembly usage), use the audit-checklist to see what vulnerabilities may exist:
checkist: https://github.com/Cyfrin/audit-checklist/blob/main/checklist.json 

- Are the EVM Opcodes compatible across all EVM chains??


ECDSA (Elliptic Curve Digital Signature Algorithm) notes:
- Private key signs a message "Hello world" and. cryptographically genrates a signature/signed message
- The public key can be verified as the signer of the message (signed message + public key = confirmed)

ERC-191 = signed data standards - so contracts can follow a standard folowing the r, s, v signature (signed_data)

In summary:
1. Private key + message (data, function selector, parameters)
2. Use Elliptic Curve Digital Signature Algorithm
- This outputs v, r, and s (r and s are standard outputs of ECDSA, v is the recovery id to enable public key recovery)
- We can use these values to verify someone's signature using `ecrecover`

Polygon case study ($7billion bug):
custom ecrecovery method failed to return zero if invalid address
no further checks were made to prevent invalid address receiving the trasfer of MRC20 tokens
Hacker took 800,000 tokens as a result

How to find large bug bounties (strategies from first guy to find the bug, Leon):
1. Find a project and search for bugs (know protocol in and out) - this doesn't work for leon
2. Find a BUG and THEN search for projects (takes a LOT of researching, know all different exploits) - research & grow strategy.
3. Be fast with new updates (immunefi bbp-updates discord channel notifications)
4. Be creative with finding your edge (found forums of communities that MIGHT submit for bug bounty, target the contracts BEFORE there was a bounty)
5. Know your tooling (Foundry, solidity visual developer)
6. Don't be afraid of audited projects (many bugs he found were already audited by "top firms")
7. Find your niche - many devs understand the code, but lack domain knowledge/business logic errors (Be a master of security + domain expert)

