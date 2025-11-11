# Crop-Hail-Severity-Index

## Overview

The Crop-Hail-Severity-Index is a parametric insurance system built on the Stacks blockchain that provides automated crop hail coverage based on radar-derived hail size and swath overlap data. This decentralized solution enables transparent, efficient, and immediate crop insurance payouts without traditional claims processing.

## Description

Parametric crop hail cover from radar-derived hail size and swath overlap. This system leverages MRMS (Multi-Radar Multi-Sensor) and MESH (Maximum Estimated Size of Hail) data to automatically trigger insurance payouts when hail events exceed predefined thresholds.

## System Architecture

The Crop-Hail-Severity-Index consists of three core smart contracts:

### 1. Hail Oracle Contract (`hail-oracle`)
**Purpose**: MRMS/MESH hail size swath inference with bias correction

This contract acts as the data oracle, ingesting and validating radar-derived hail measurements. It processes raw MRMS/MESH data, applies bias correction algorithms, and stores verified hail event data on-chain.

**Key Features**:
- Ingest hail size measurements from radar sources
- Apply statistical bias correction to raw data
- Store validated hail swath events with timestamps
- Provide data query functions for other contracts

### 2. Exposure Overlay Contract (`exposure-overlay`)
**Purpose**: Intersects hail swaths with insured field polygons

This contract manages the spatial analysis between recorded hail events and insured agricultural fields. It determines which fields were impacted by hail events and calculates the coverage area affected.

**Key Features**:
- Register insured field polygons with geographic coordinates
- Calculate intersection between hail swaths and field boundaries
- Determine coverage fraction (percentage of field affected)
- Track multiple hail events per field
- Maintain field ownership and policy information

### 3. Hail Payouts Contract (`hail-payouts`)
**Purpose**: Tiered payouts by swath severity and field coverage fraction

This contract implements the parametric payout logic, automatically calculating and distributing insurance claims based on hail severity and field coverage metrics.

**Key Features**:
- Define tiered payout structures based on severity levels
- Calculate payouts using coverage fraction multipliers
- Process automatic claims when threshold conditions are met
- Distribute payments to policyholders
- Maintain transparent payout history

## How It Works

1. **Data Ingestion**: The `hail-oracle` contract receives radar-derived hail measurements and validates them
2. **Impact Assessment**: The `exposure-overlay` contract checks if any registered fields intersect with the hail swath
3. **Payout Calculation**: The `hail-payouts` contract calculates the appropriate payout based on:
   - Hail size (severity)
   - Field coverage fraction
   - Policy terms and limits
4. **Automatic Distribution**: Qualifying claims trigger immediate payout to the policyholder's wallet

## Benefits

- **Transparency**: All data and payout calculations are verifiable on-chain
- **Speed**: Automated claims processing eliminates weeks of traditional paperwork
- **Accuracy**: Radar data provides objective measurement of hail events
- **Trust**: Smart contracts execute exactly as programmed, reducing disputes
- **Efficiency**: No claims adjusters or field inspections required

## Use Cases

- Crop insurance for farmers in hail-prone regions
- Risk management for agricultural cooperatives
- Parametric insurance products for specialty crops
- Weather derivative instruments for agribusiness

## Technical Stack

- **Blockchain**: Stacks (Bitcoin-secured)
- **Language**: Clarity (safe, decidable smart contract language)
- **Development**: Clarinet (local development and testing)
- **Data Source**: MRMS/MESH radar network

## Smart Contract Interactions

```
┌─────────────────┐
│  Hail Oracle    │ ◄─── Radar Data
│  (Data Source)  │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Exposure Overlay│ ◄─── Field Polygons
│  (Intersection) │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  Hail Payouts   │ ───► Payments
│  (Claims Logic) │
└─────────────────┘
```

## Getting Started

### Prerequisites

- Clarinet installed on your system
- Basic understanding of Clarity smart contracts
- Node.js and npm (for testing)

### Installation

```bash
# Clone the repository
git clone <repository-url>
cd Crop-Hail-Severity-Index

# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
clarinet test
```

### Development

```bash
# Create a new contract
clarinet contract new <contract-name>

# Check all contracts
clarinet check

# Run interactive console
clarinet console
```

## Testing

The project includes comprehensive test suites for each contract:

```bash
# Run all tests
npm test

# Run specific contract tests
clarinet test tests/hail-oracle_test.ts
clarinet test tests/exposure-overlay_test.ts
clarinet test tests/hail-payouts_test.ts
```

## Contract Deployment

Contracts can be deployed to Stacks mainnet or testnet:

```bash
# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet
clarinet deploy --mainnet
```

## Security Considerations

- All contracts are immutable once deployed
- Oracle data should be verified from multiple sources
- Field polygon data must be accurately georeferenced
- Payout calculations are deterministic and auditable
- No centralized admin keys or backdoors

## Future Enhancements

- Multi-oracle consensus for enhanced data reliability
- Integration with additional weather data sources
- Support for multiple crop types with varied sensitivities
- Historical hail pattern analysis for premium pricing
- Mobile app for field registration and claim tracking

## Contributing

Contributions are welcome! Please ensure:

- All contracts pass `clarinet check`
- Test coverage is maintained
- Code follows Clarity best practices
- Documentation is updated

## License

This project is open source and available under the MIT License.

## Support

For questions, issues, or feature requests, please open an issue on GitHub.

## Acknowledgments

- NOAA/MRMS for radar data infrastructure
- Stacks ecosystem for blockchain foundation
- Hiro for Clarinet development tools

---

**Note**: This is a demonstration project for parametric crop insurance on blockchain. Actual deployment would require integration with licensed weather data providers and regulatory compliance for insurance products.
