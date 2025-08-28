// __| |_____________________________________________________| |__
// __   _____________________________________________________   __
//   | |                                                     | |
//   | | ____                  ____       _     _            | |
//   | || __ )  ___  ___ ___  | __ ) _ __(_) __| | __ _  ___ | |
//   | ||  _ \ / _ \/ __/ __| |  _ \| '__| |/ _` |/ _` |/ _ \| |
//   | || |_) | (_) \__ \__ \ | |_) | |  | | (_| | (_| |  __/| |
//   | ||____/ \___/|___/___/ |____/|_|  |_|\__,_|\__, |\___|| |
//   | |                                          |___/      | |
// __| |_____________________________________________________| |__
// __   _____________________________________________________   __
//   | |                                                     | |

// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { IERC20 } from "@openzeppelin/contracts/interfaces/IERC20.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { MessageHashUtils } from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import { ECDSA } from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Address } from "@openzeppelin/contracts/utils/Address.sol";


import { L1Vault } from "./L1Vault.sol";

contract L1BossBridge is Ownable, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using Address for address; // Utility/library for safe address function calls

    // @audit-info should be immutable
    uint256 public DEPOSIT_LIMIT = 100_000 ether; // 100_000e18

    mapping(address => uint256) public nonces; // track per-signer nonces


    IERC20 public immutable token;
    L1Vault public immutable vault;
    mapping(address account => bool isSigner) public signers; // e multiple signers can exist

    error L1BossBridge__DepositLimitReached();
    error L1BossBridge__Unauthorized();
    error L1BossBridge__CallFailed();

    event Deposit(address from, address to, uint256 amount);
    event WithdrawTokensToL1(address from, address to, uint256 amount);

    constructor(IERC20 _token) Ownable(msg.sender) {
        token = _token;
        vault = new L1Vault(token);
        // Allows the bridge to move tokens out of the vault to facilitate withdrawals
        vault.approveTo(address(this), type(uint256).max);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }
    // @audit-low/medium - owner can still setSigner when contract is not paused
    function setSigner(address account, bool enabled) external onlyOwner {
        signers[account] = enabled;
    }

    /*
     * @notice Locks tokens in the vault and emits a Deposit event
     * the unlock event will trigger the L2 minting process. There are nodes listening
     * for this event and will mint the corresponding tokens on L2. This is a centralized process.
     * 
     * @param from The address of the user who is depositing tokens
     * @param l2Recipient The address of the user who will receive the tokens on L2
     * @param amount The amount of tokens to deposit
     */
    // @audit-high if a user approves the bridge, anyone can steal their funds
    // IMPACT = high, LIKELIHOOD = high
    // @audit-high2 Because the vault approve dthe bridge
    // anyone can be the l2Recipient, and "steal" from the vault
    // minting infinite tokens on the layer 2
    function depositTokensToL2(address l2Recipient, uint256 amount) external whenNotPaused {
      // @audit-high DoS if limit already reached and attacker spams this function - nobody can use contract
      /**
       * TODO: add deposit fee to prevent DoS/bridge being blocked
       * */
        
        if (token.balanceOf(address(vault)) + amount > DEPOSIT_LIMIT) {
            revert L1BossBridge__DepositLimitReached();
        }
        token.safeTransferFrom(msg.sender, address(vault), amount);

        // Our off-chain service picks up this event and mints the corresponding tokens on L2
        // @audit-info should follow CEI (before safeTranserFrom)
        emit Deposit(msg.sender, l2Recipient, amount);
    }

    /*
     * @notice This is the function responsible for withdrawing tokens from L2 to L1.
     * Our L2 will have a similar mechanism for withdrawing tokens from L1 to L2.
     * @notice The signature is required to prevent replay attacks. 
     * 
     * @param to The address of the user who will receive the tokens on L1
     * @param amount The amount of tokens to withdraw
     * @param v The v value of the signature
     * @param r The r value of the signature
     * @param s The s value of the signature
     */
    // 1. user signs a message (eth_sign) generating an ECDSA signature on the secp256k1 curve
    // 2. The signature is usually returned as 65 bytes [r = 32 bytes, s = 32 bytes, v = 1 byte]
    // r = x-coordinate of a point on the elliptic curve, derived during signing
    // s = proof scalar that ties the message, your private key, and r together.abi
    // v = recovery ID that tells the EVM which one of the two possible public keys to recover from r, s
    // v = 0 or 1 (since EIP-155)
    // messageHash = keccak256 hash of signed data
    // singatures are verified with ecrecover(messageHash, v ,r ,s) returns original address that signed message
    function withdrawTokensToL1(address to, uint256 amount, uint8 v, bytes32 r, bytes32 s) external {
        _sendToL1(
            v,
            r,
            s,
            abi.encode( // encode the message as bytes
                address(token),  // token to transfer
                0, // value is 0 because it's an ERC20, not ether transfer
                abi.encodeCall(IERC20.transferFrom, (address(vault), to, amount)) // 
            )
        );
    }

    /*
     * @notice This is the function responsible for withdrawing ETH from L2 to L1.
     *  q - wrapper function says this is responsible for transfering tokens, but THIS function says for transferring eth
     * @param v The v value of the signature
     * @param r The r value of the signature
     * @param s The s value of the signature
     * @param message The message/data to be sent to L1 (can be blank)
     *    // Create hash of payload + nonce
     * we need to include the nonce in the wrapper function - change this to private
        bytes32 messageHash = keccak256(
            abi.encodePacked(address(this), signer, nonce, data)
        ).toEthSignedMessageHash();
     */
    // @audit-why have as public if it's meant to be used private/internally?
    function _sendToL1(uint8 v, bytes32 r, bytes32 s, bytes memory message) private nonReentrant whenNotPaused {
      // TODO: understand ECDSA recover method
      // TODO: understand MessageHashUtils from OpenZeppelin

      // Step 1: first recover signer from the message (without nonce) 
      // Note: this is a non-standard way of verifying signatures, EIP-712 is gives a structure
      address tempSigner = ECDSA.recover(
          MessageHashUtils.toEthSignedMessageHash(keccak256(message)),
          v, r, s
      );
      require(tempSigner != address(0), "bad sig");

      // Step 2: get this signer’s current nonce
      uint256 currentNonce = nonces[tempSigner];

      // Step 3: build the hash that *should* have been signed
      // Note: inefficient hashing mechanism, use inline assembly
      bytes32 fullHash = keccak256(
          abi.encodePacked(address(this), message, currentNonce)
      );

      address signer = ECDSA.recover(
          MessageHashUtils.toEthSignedMessageHash(fullHash),
          v, r, s
      );
      require(signer == tempSigner, "invalid nonce/sig");

      // Step 4: increment nonce for this signer
      nonces[signer] = currentNonce + 1;

      // Step 5: decode and call target
      (address target, uint256 value, bytes memory data) =
          abi.decode(message, (address, uint256, bytes));

      
      // q what is this low-level call SUPPOSED to do? What contract/where/why? - approve token vault
      // @audit-high, this could call L1Vault approveTo - allowing anyone to drain the vault
      // q how to prevent gas bombs? (use OpenZeppelin lib?)

      /**
       * @dev I assume this is supposed to withdraw from L1vault, so will hardcode this
       * since allowing the caller to define is a high-finding exploit, they can drain vault
       * bytes memory returndata = Address.functionCall(target, data);
       */

      /**
       * The purpose of this function is to withdraw tokens from L2 vault to L1
       * Event should be emitted FIRST (CEI) so L2 can lock tokens
       * L1 tokens should be transferred to the target
       * 
       * 
       *     function transferFrom(address from, address to, uint256 value) public virtual returns (bool) {
      */
      emit WithdrawTokensToL1(address(vault), target, value);
      // TODO: unit test this works as expected
      token.safeTransferFrom(address(vault), target, value);
      // if (!success) {
      //     revert L1BossBridge__CallFailed();
      // }
      // @audit-medium no withdrawal event
    }
}
