# Restaurant Reservation Smart Contract

A robust Clarity smart contract for managing restaurant reservations on the Stacks blockchain. This contract enables restaurants to accept reservations with STX token deposits, manage time slots, and handle cancellations with automated refunds.

## Features

### Core Functionality
- **Restaurant Registration**: Restaurants can register with name and deposit requirements
- **Time Slot Management**: Initialize and manage reservation slots with capacity limits
- **Reservation System**: Guests can book tables with STX deposits
- **Confirmation Flow**: Restaurants confirm reservations before service
- **Cancellation Policy**: 24-hour cancellation window with automatic refunds
- **Earnings Tracking**: Restaurants can track and withdraw earnings
- **Reservation History**: Guests can view their booking history

### Security Features
- Access control for restaurant owners and guests
- Deposit requirements to prevent no-shows
- Time validation (prevents past bookings)
- Capacity management per time slot
- Cancellation window enforcement
- Protected fund transfers

## Contract Architecture

### Data Structures

**Restaurants Map**
```clarity
{
  name: string-ascii,
  owner: principal,
  deposit-amount: uint,
  active: bool,
  total-earnings: uint
}
