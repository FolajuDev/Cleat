# Cleat Options Trading Platform

A comprehensive smart contract for trading American and European options on the Stacks blockchain, built with Clarity.

## Overview

Cleat is a decentralized options trading platform that enables users to create, buy, and exercise both American and European-style options contracts. The platform supports call and put options with automated premium calculations, collateral management, and proper settlement mechanisms.

## Features

### Option Types
- **Call Options**: Right to buy the underlying asset at the strike price
- **Put Options**: Right to sell the underlying asset at the strike price
- **American Options**: Can be exercised at any time before expiration
- **European Options**: Can only be exercised at expiration

### Core Functionality
- Create custom options contracts with specified parameters
- Buy existing options from other users with premium payments
- Exercise options following proper American/European rules
- Automatic settlement of expired options
- Collateral management system for secure trading
- Built-in premium calculation using simplified Black-Scholes model

### Safety Features
- Comprehensive error handling with 12 distinct error codes
- Automatic collateral requirement calculations
- Authorization checks for all sensitive operations
- Platform fee mechanism with administrative controls
- Proper validation for all input parameters

## Smart Contract Functions

### Public Functions

#### `create-option`
Creates a new options contract with the following parameters:
- `underlying-asset`: String identifier for the underlying asset
- `option-type`: CALL (u1) or PUT (u2)
- `exercise-type`: AMERICAN (u1) or EUROPEAN (u2)
- `strike-price`: Strike price in microSTX
- `premium`: Premium amount in microSTX
- `expiry-height`: Block height when option expires
- `quantity`: Number of units in the contract

#### `buy-option`
Purchase an existing option by providing the option ID. Transfers the premium from buyer to seller (minus platform fee).

#### `exercise-option`
Exercise an owned option. American options can be exercised anytime before expiry, while European options can only be exercised at expiry.

#### `settle-expired-option`
Settle an expired option and release collateral. Automatically exercises profitable European options at expiry.

#### `deposit-collateral` / `withdraw-collateral`
Manage collateral balance for creating and backing options contracts.

### Read-Only Functions

#### `get-option`
Retrieve complete details for any option by ID.

#### `get-user-options`
Get list of option IDs owned by a specific user.

#### `get-collateral-balance`
Check collateral balance for any user.

#### `is-option-expired`
Check if an option has passed its expiry block height.

#### `calculate-premium`
Calculate option premium using simplified Black-Scholes approximation.

## Usage Examples

### Creating a Call Option
```clarity
(contract-call? .cleat create-option 
  "STX" 
  u1    ;; CALL
  u1    ;; AMERICAN
  u1000000  ;; Strike price (1 STX)
  u50000    ;; Premium (0.05 STX)
  u1000     ;; Expires in 1000 blocks
  u100)     ;; 100 units
```

### Buying an Option
```clarity
(contract-call? .cleat buy-option u1)
```

### Exercising an Option
```clarity
(contract-call? .cleat exercise-option u1)
```

## Contract Architecture

### Data Storage
- **Options Map**: Stores all option contract details
- **User Options**: Tracks options owned by each user
- **Collateral Pool**: Manages user collateral balances

### Collateral System
The contract automatically calculates and locks the required collateral when creating options:
- **Call Options**: Collateral based on underlying asset quantity
- **Put Options**: Collateral equal to strike price × quantity

### Premium Calculation
Uses a simplified Black-Scholes model considering:
- Current spot price vs strike price (moneyness)
- Time to expiration
- Implied volatility
- Intrinsic and time value components

## Error Codes

| Code | Description |
|------|-------------|
| u1 | Unauthorized access |
| u2 | Invalid option parameters |
| u3 | Insufficient balance |
| u4 | Option expired |
| u5 | Option not expired |
| u6 | Already exercised |
| u7 | Invalid premium |
| u8 | Invalid strike price |
| u9 | Invalid expiry |
| u10 | Option not found |
| u11 | Insufficient collateral |
| u12 | American exercise only |

## Platform Administration

The contract includes administrative functions for platform management:
- Update platform fee (maximum 5%)
- Monitor platform statistics
- Emergency controls for contract maintenance