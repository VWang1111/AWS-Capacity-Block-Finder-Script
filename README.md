# AWS Capacity Blocks Finder

A comprehensive bash script to search for AWS EC2 Capacity Blocks across all regions for high-performance GPU instances.

## Overview

AWS Capacity Blocks allow you to reserve GPU capacity for machine learning workloads at predictable costs. This script automates the discovery of available capacity blocks across all AWS regions for specified instance types.

## Features

- 🌍 **Multi-Region Search**: Automatically searches across all AWS regions
- ⚙️ **Easy Configuration**: All parameters configurable at the top of the script
- 📊 **Detailed Reporting**: JSON output with comprehensive offering details
- 🎨 **Color-Coded Output**: Easy-to-read terminal output with progress indicators
- 🔍 **Flexible Filtering**: Filter by price, date range, and instance specifications
- 📝 **Summary Reports**: Quick overview of all findings across regions

## Prerequisites

- **AWS CLI**: Version 2.x or higher
- **jq**: JSON processor for parsing AWS responses
- **Valid AWS Credentials**: Configured via `aws configure` or environment variables
- **Bash**: Version 4.0 or higher (macOS and Linux compatible)

### Installation of Prerequisites

#### macOS
```bash
# Install AWS CLI
brew install awscli
# or download from https://awscli.amazonaws.com/AWSCLIV2.pkg

# Install jq
brew install jq

# Configure AWS credentials
aws configure
```

#### Linux
```bash
# Install AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

# Install jq
sudo apt-get install jq  # Ubuntu/Debian
sudo yum install jq      # RHEL/CentOS/Amazon Linux

# Configure AWS credentials
aws configure
```

## Quick Start

```bash
# Make the script executable
chmod +x find_capacity_blocks.sh

# Run with default settings (p5 instances, 4 weeks, 1 instance)
./find_capacity_blocks.sh

# To change settings, edit the configuration section at the top of the script
vim find_capacity_blocks.sh  # Edit configuration
./find_capacity_blocks.sh     # Run with new settings
```

## Configuration

All configuration is done by editing the variables at the top of `find_capacity_blocks.sh`:

```bash
# Instance types to search for
INSTANCE_TYPES="p5.4xlarge p5.48xlarge p5e.48xlarge p5en.48xlarge"

# Duration in hours (24, 168, 336, or 672)
DURATION_HOURS=672  # 4 weeks

# Number of instances to reserve
INSTANCE_COUNT=1

# Maximum price per hour in USD (0 = no limit)
MAX_PRICE=0

# Regions to search
# Options: "us" (US regions only), "all" (worldwide), or specific regions
SEARCH_REGIONS="us"  # Default: US regions only

# Search window dates - the script auto-detects your OS
START_DATE=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)  # Current time

# End date auto-detects macOS vs Linux:
if [[ "$OSTYPE" == "darwin"* ]]; then
    END_DATE=$(date -u -v+3m +%Y-%m-%dT%H:%M:%S.000Z)  # macOS: 3 months
else
    END_DATE=$(date -u -d '+3 months' +%Y-%m-%dT%H:%M:%S.000Z)  # Linux: 3 months
fi

# Output file for results
OUTPUT_FILE="capacity_blocks_results_$(date +%Y%m%d_%H%M%S).json"
```

**Note**: The script automatically detects whether you're on macOS or Linux and uses the appropriate date command syntax.

### Configuration Examples

The script includes commented examples for common configurations:

- **P4d instances** (A100 GPUs, more availability)
- **Smaller GPU instances** (easier to find)
- **Different durations** (1 week, 2 weeks)
- **Multiple instances** (for distributed training)
- **Custom date ranges**

## Usage Examples

### 1. Basic Search
```bash
# Run with the configured settings in the script
./find_capacity_blocks.sh
```

### 2. Search in Specific Region Only
```bash
./find_capacity_blocks.sh -r us-east-1
```

### 3. Verbose Output
```bash
./find_capacity_blocks.sh -v
```

### 4. Summary Only (No Detailed Offerings)
```bash
./find_capacity_blocks.sh -s
```

### 5. Check Multiple Regions with Verbose Output
```bash
./find_capacity_blocks.sh -v
```

### 6. Modifying Configuration
```bash
# Edit the script to change configuration
nano find_capacity_blocks.sh
# or
vim find_capacity_blocks.sh

# Look for the "USER CONFIGURATION" section at the top
# Modify the values as needed, then save and run:
./find_capacity_blocks.sh
```

### Common Configuration Changes

To search for different instance types or durations, edit these lines at the top of the script:

```bash
# For P4d instances (previous generation, more available)
INSTANCE_TYPES="p4d.24xlarge p4de.24xlarge"

# For 1-week duration instead of 4 weeks
DURATION_HOURS=168

# For multiple instances
INSTANCE_COUNT=4

# To search ALL regions worldwide (instead of US only)
SEARCH_REGIONS="all"

# To search specific regions only
SEARCH_REGIONS="us-east-1 us-west-2 eu-west-1"

# To search European regions
SEARCH_REGIONS="eu-west-1 eu-west-2 eu-west-3 eu-central-1"

# To limit search to next month (OS-compatible)
if [[ "$OSTYPE" == "darwin"* ]]; then
    END_DATE=$(date -u -v+1m +%Y-%m-%dT%H:%M:%S.000Z)  # macOS
else
    END_DATE=$(date -u -d '+1 month' +%Y-%m-%dT%H:%M:%S.000Z)  # Linux
fi

# To set a maximum price limit
MAX_PRICE=50  # $50 per hour maximum
```

## Output Format

The script generates two types of output:

### Terminal Output
- Color-coded progress indicators
- Real-time search results
- Summary report with key metrics

### JSON File Output
```json
[
  {
    "region": "us-east-1",
    "instance_type": "p5.48xlarge",
    "offerings": {
      "CapacityBlockOfferings": [
        {
          "CapacityBlockOfferingId": "cbo-abc123",
          "InstanceType": "p5.48xlarge",
          "AvailabilityZone": "us-east-1a",
          "InstanceCount": 1,
          "StartDate": "2025-02-01T00:00:00.000Z",
          "EndDate": "2025-02-29T00:00:00.000Z",
          "UpfrontFee": "10000.00",
          "CurrencyCode": "USD",
          "Tenancy": "default"
        }
      ]
    }
  }
]
```

## Purchasing a Capacity Block

Once you've identified a suitable capacity block, purchase it using:

```bash
aws ec2 purchase-capacity-block \
  --capacity-block-offering-id <OFFERING_ID> \
  --region <REGION>

# Example
aws ec2 purchase-capacity-block \
  --capacity-block-offering-id cbo-abc123def456 \
  --region us-east-1
```

## Instance Type Reference

### P5 Family (Latest Generation - H100 GPUs)
- `p5.48xlarge`: 8x H100 GPUs, 192 vCPUs, 2048 GiB memory
- `p5e.48xlarge`: 8x H100 GPUs (enhanced), 192 vCPUs, 2048 GiB memory
- `p5en.48xlarge`: 8x H100 GPUs, enhanced networking, 192 vCPUs, 2048 GiB memory

### P4 Family (Previous Generation - A100 GPUs)
- `p4d.24xlarge`: 8x A100 GPUs, 96 vCPUs, 1152 GiB memory
- `p4de.24xlarge`: 8x A100 GPUs (enhanced), 96 vCPUs, 1152 GiB memory

## AWS Capacity Blocks Duration Options

| Duration | Hours | Use Case |
|----------|-------|----------|
| 1 day | 24 | Quick experiments, testing |
| 1 week | 168 | Short training jobs |
| 2 weeks | 336 | Medium training jobs |
| 4 weeks | 672 | Extended training, production workloads |

## Troubleshooting

### Common Issues and Solutions

#### 1. AWS CLI Not Found
```bash
Error: AWS CLI is not installed or not in PATH
```
**Solution**: Install AWS CLI following the prerequisites section

#### 2. Invalid AWS Credentials
```bash
Error: AWS credentials not configured or invalid
```
**Solution**: Run `aws configure` or set AWS environment variables

#### 3. No Capacity Found
- Check if the instance types are available in the regions
- Adjust the date range to search further in the future
- Try different instance types or smaller instance counts

#### 4. Permission Errors
```bash
An error occurred (UnauthorizedOperation)
```
**Solution**: Ensure your IAM user/role has the following permissions:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeCapacityBlockOfferings",
        "ec2:PurchaseCapacityBlock",
        "ec2:DescribeRegions"
      ],
      "Resource": "*"
    }
  ]
}
```

## Best Practices

1. **Plan Ahead**: Capacity blocks are often booked weeks in advance
2. **Check Multiple Regions**: Availability varies significantly by region
3. **Consider Alternatives**: If P5 instances aren't available, consider P4d
4. **Monitor Costs**: Capacity blocks require upfront payment
5. **Book Early**: Popular configurations sell out quickly

## Cost Optimization Tips

1. **Compare Regions**: Prices may vary between regions
2. **Right-size Duration**: Don't reserve longer than needed
3. **Batch Workloads**: Combine multiple jobs in the same reservation
4. **Consider Spot Instances**: For fault-tolerant workloads

## Monitoring and Alerts

Set up CloudWatch alarms for capacity block utilization:

```bash
aws cloudwatch put-metric-alarm \
  --alarm-name capacity-block-utilization \
  --alarm-description "Alert when capacity block is underutilized" \
  --metric-name CPUUtilization \
  --namespace AWS/EC2 \
  --statistic Average \
  --period 300 \
  --threshold 20 \
  --comparison-operator LessThanThreshold
```

## Advanced Usage

### Automation with Cron
```bash
# Add to crontab to check daily at 9 AM
0 9 * * * /home/ubuntu/find_capacity_blocks.sh -s >> /var/log/capacity_blocks.log 2>&1
```

### Integration with CI/CD
```yaml
# GitHub Actions example
- name: Find Capacity Blocks
  run: |
    chmod +x find_capacity_blocks.sh
    INSTANCE_TYPES="${{ env.GPU_TYPES }}" ./find_capacity_blocks.sh
```

## Support and Resources

- [AWS Capacity Blocks Documentation](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-capacity-blocks.html)
- [EC2 Instance Types](https://aws.amazon.com/ec2/instance-types/)
- [AWS Pricing Calculator](https://calculator.aws/)

## License

This script is provided as-is for AWS capacity planning purposes.

## Contributing

Suggestions and improvements are welcome! Please ensure any modifications maintain backward compatibility.

## Version History

- **v1.0** (2025-01): Initial release with multi-region search and comprehensive reporting

---

**Note**: Capacity block availability is dynamic and changes frequently. Regular monitoring is recommended for critical workloads.
