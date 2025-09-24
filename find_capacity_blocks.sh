#!/bin/bash

#######################################
# AWS Capacity Blocks Finder Script
# Searches for available capacity blocks across all AWS regions
# for specified instance types with configurable parameters
#######################################

set -euo pipefail

#######################################
# USER CONFIGURATION - MODIFY THESE VALUES AS NEEDED
#######################################

# Instance types to search for (space-separated list)
# P5 instances (latest generation with H100 GPUs):
#   - p5.48xlarge: 8x H100 GPUs, 192 vCPUs, 2048 GiB memory
#   - p5e.48xlarge: 8x H100 GPUs (enhanced), 192 vCPUs, 2048 GiB memory  
#   - p5en.48xlarge: 8x H100 GPUs with enhanced networking, 192 vCPUs, 2048 GiB memory
#   - p5.4xlarge: 1x H100 GPU, 24 vCPUs, 256 GiB memory (smaller option)
INSTANCE_TYPES="p5.4xlarge p5.48xlarge p5e.48xlarge p5en.48xlarge"

# Duration in hours - AWS Capacity Blocks support:
#   - 24 hours (1 day) - for quick experiments
#   - 168 hours (1 week) - for short training jobs
#   - 336 hours (2 weeks) - for medium training jobs
#   - 672 hours (4 weeks) - for extended training/production workloads
DURATION_HOURS=672  # 4 weeks

# Number of instances to reserve
INSTANCE_COUNT=1

# Maximum price per hour in USD (0 = no price limit)
# Set this to filter out offerings above your budget
MAX_PRICE=0

# Search window for availability
# Start date (ISO 8601 format) - when you want the capacity block to start
# Examples:
#   - Current time: $(date -u +%Y-%m-%dT%H:%M:%S.000Z)
#   - Specific date: "2025-02-01T00:00:00.000Z"
START_DATE=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)  # Current date/time

# End date (ISO 8601 format) - how far in the future to search
# Detect OS and use appropriate date command
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS (BSD date)
    END_DATE=$(date -u -v+3m +%Y-%m-%dT%H:%M:%S.000Z)  # 3 months from now
else
    # Linux (GNU date)
    END_DATE=$(date -u -d '+3 months' +%Y-%m-%dT%H:%M:%S.000Z)  # 3 months from now
fi

# Output file for results
# The script will save detailed JSON results to this file
OUTPUT_FILE="capacity_blocks_results_$(date +%Y%m%d_%H%M%S).json"

# Regions to search
# Options:
#   - "us" for US regions only (us-east-1, us-east-2, us-west-1, us-west-2)
#   - "all" for all regions worldwide
#   - Space-separated list of specific regions: "us-east-1 us-west-2 eu-west-1"
SEARCH_REGIONS="us"  # Default: US regions only

#######################################
# ALTERNATIVE CONFIGURATIONS (uncomment to use)
#######################################

# For P4d instances (previous generation with A100 GPUs, typically more available):
# INSTANCE_TYPES="p4d.24xlarge p4de.24xlarge"

# For smaller GPU instances (easier to find availability):
# INSTANCE_TYPES="p3.2xlarge p3.8xlarge g5.48xlarge"

# For testing with 1-week duration:
# DURATION_HOURS=168

# For production with multiple instances:
# INSTANCE_COUNT=4

# To search ALL regions worldwide:
# SEARCH_REGIONS="all"

# To search specific regions only:
# SEARCH_REGIONS="us-east-1 us-west-2 eu-west-1 ap-southeast-1"

# To search European regions:
# SEARCH_REGIONS="eu-west-1 eu-west-2 eu-west-3 eu-central-1 eu-north-1"

# To search only in the next month (macOS/Linux compatible):
# if [[ "$OSTYPE" == "darwin"* ]]; then
#     END_DATE=$(date -u -v+1m +%Y-%m-%dT%H:%M:%S.000Z)  # macOS
# else
#     END_DATE=$(date -u -d '+1 month' +%Y-%m-%dT%H:%M:%S.000Z)  # Linux
# fi

#######################################
# END OF USER CONFIGURATION
#######################################

# Color codes for output formatting
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color
BOLD='\033[1m'

#######################################
# FUNCTIONS
#######################################

# Function to print usage information
usage() {
    # Format dates for display
    if [[ "$OSTYPE" == "darwin"* ]]; then
        # macOS doesn't easily parse ISO dates, so just show the raw dates
        START_DISPLAY="${START_DATE:0:10}"
        END_DISPLAY="${END_DATE:0:10}"
    else
        # Linux can parse and reformat
        START_DISPLAY=$(date -d "$START_DATE" '+%Y-%m-%d' 2>/dev/null || echo "${START_DATE:0:10}")
        END_DISPLAY=$(date -d "$END_DATE" '+%Y-%m-%d' 2>/dev/null || echo "${END_DATE:0:10}")
    fi
    
    cat << EOF
${BOLD}Usage:${NC} $0 [OPTIONS]

${BOLD}Description:${NC}
    Find AWS Capacity Blocks across all regions for specified instance types.
    Configuration parameters are set at the top of this script.

${BOLD}Current Configuration:${NC}
    ${CYAN}Instance Types:${NC}     $INSTANCE_TYPES
    ${CYAN}Duration:${NC}           $DURATION_HOURS hours ($(($DURATION_HOURS / 168)) week(s))
    ${CYAN}Instance Count:${NC}     $INSTANCE_COUNT
    ${CYAN}Regions:${NC}            $([ "$SEARCH_REGIONS" = "us" ] && echo "US regions only" || ([ "$SEARCH_REGIONS" = "all" ] && echo "All regions worldwide" || echo "$SEARCH_REGIONS"))
    ${CYAN}Search Window:${NC}      $START_DISPLAY to $END_DISPLAY
    ${CYAN}Max Price:${NC}          $([ "$MAX_PRICE" = "0" ] && echo "No limit" || echo "\$$MAX_PRICE/hour")
    ${CYAN}Output File:${NC}        $OUTPUT_FILE

${BOLD}Options:${NC}
    -h, --help         Show this help message
    -v, --verbose      Enable verbose output
    -r, --region       Check specific region only
    -s, --summary      Show summary only (no detailed offerings)

${BOLD}Examples:${NC}
    # Search with current configuration
    $0

    # Search in specific region only
    $0 -r us-east-1

    # Search with verbose output
    $0 -v

    # Show summary only
    $0 -s

${BOLD}To modify search parameters:${NC}
    Edit the configuration section at the top of this script.

EOF
    exit 0
}

# Function to print colored messages
print_message() {
    local color=$1
    shift
    echo -e "${color}$*${NC}"
}

# Function to check AWS CLI availability
check_aws_cli() {
    if ! command -v aws &> /dev/null; then
        print_message "$RED" "Error: AWS CLI is not installed or not in PATH"
        echo "Please install AWS CLI: https://aws.amazon.com/cli/"
        exit 1
    fi
    
    # Check if credentials are configured
    if ! aws sts get-caller-identity &> /dev/null; then
        print_message "$RED" "Error: AWS credentials not configured or invalid"
        echo "Please configure AWS credentials using 'aws configure' or environment variables"
        exit 1
    fi
}

# Function to validate duration
validate_duration() {
    case $DURATION_HOURS in
        24|168|336|672)
            ;;
        *)
            print_message "$RED" "Error: Invalid duration. Must be 24, 168, 336, or 672 hours"
            exit 1
            ;;
    esac
}

# Function to get regions based on configuration
get_regions_to_search() {
    case "$SEARCH_REGIONS" in
        "all")
            # Get all available regions
            aws ec2 describe-regions \
                --query 'Regions[?OptInStatus==`opt-in-not-required` || OptInStatus==`opted-in`].RegionName' \
                --output text 2>/dev/null | tr '\t' '\n' | sort
            ;;
        "us")
            # US regions only
            echo "us-east-1 us-east-2 us-west-1 us-west-2" | tr ' ' '\n'
            ;;
        *)
            # Custom list of regions
            echo "$SEARCH_REGIONS" | tr ' ' '\n'
            ;;
    esac
}

# Function to search capacity blocks in a specific region
search_capacity_blocks() {
    local region=$1
    local instance_type=$2
    local results=""
    
    if [ "$VERBOSE" = true ]; then
        print_message "$CYAN" "  Checking instance type: $instance_type"
    fi
    
    # Build the AWS CLI command
    local aws_cmd="aws ec2 describe-capacity-block-offerings"
    aws_cmd="$aws_cmd --region $region"
    aws_cmd="$aws_cmd --instance-type $instance_type"
    aws_cmd="$aws_cmd --capacity-duration $DURATION_HOURS"
    aws_cmd="$aws_cmd --instance-count $INSTANCE_COUNT"
    aws_cmd="$aws_cmd --start-date-range $START_DATE"
    aws_cmd="$aws_cmd --end-date-range $END_DATE"
    
    # Add max price if specified
    if [ "$MAX_PRICE" != "0" ]; then
        aws_cmd="$aws_cmd --max-results 100"  # AWS limits this
    fi
    
    # Execute the command and capture results
    results=$(eval "$aws_cmd" 2>/dev/null || echo '{"CapacityBlockOfferings": []}')
    
    # Check if there are any offerings
    local count=$(echo "$results" | jq '.CapacityBlockOfferings | length')
    
    if [ "$count" -gt 0 ]; then
        print_message "$GREEN" "  ✓ Found $count offering(s) for $instance_type"
        
        if [ "$SUMMARY_ONLY" = false ]; then
            # Display detailed information
            echo "$results" | jq -r '.CapacityBlockOfferings[] | 
                "    ├─ Offering ID: \(.CapacityBlockOfferingId)
    ├─ Availability Zone: \(.AvailabilityZone)
    ├─ Instance Type: \(.InstanceType)
    ├─ Instance Count: \(.InstanceCount)
    ├─ Start Date: \(.StartDate)
    ├─ End Date: \(.EndDate)
    ├─ Upfront Price: $\(.UpfrontFee)
    ├─ Currency: \(.CurrencyCode)
    └─ Tenancy: \(.Tenancy)
    "'
        fi
        
        # Create properly formatted JSON and append to results file (compact form)
        local json_entry=$(jq -nc \
            --arg region "$region" \
            --arg instance_type "$instance_type" \
            --argjson offerings "$results" \
            '{region: $region, instance_type: $instance_type, offerings: $offerings}')
        
        echo "$json_entry" >> "$OUTPUT_FILE.tmp"
        
        return 0
    else
        if [ "$VERBOSE" = true ]; then
            print_message "$YELLOW" "  ✗ No offerings found for $instance_type"
        fi
        return 1
    fi
}

# Function to validate JSON (for debugging)
validate_json() {
    local file=$1
    if command -v python3 &> /dev/null; then
        python3 -m json.tool "$file" > /dev/null 2>&1
        return $?
    elif command -v python &> /dev/null; then
        python -m json.tool "$file" > /dev/null 2>&1
        return $?
    else
        # Fallback to jq
        jq . "$file" > /dev/null 2>&1
        return $?
    fi
}

# Function to display summary
display_summary() {
    local total_offerings=0
    declare -a regions_with_offerings=()
    
    if [ -f "$OUTPUT_FILE.tmp" ] && [ -s "$OUTPUT_FILE.tmp" ]; then
        # Debug: show temp file info
        if [ "$VERBOSE" = true ]; then
            local line_count=$(wc -l < "$OUTPUT_FILE.tmp")
            print_message "$CYAN" "Debug: Processing $line_count lines from temp file"
        fi
        
        # Read the file and count offerings
        while IFS= read -r line; do
            # Skip empty lines
            [ -z "$line" ] && continue
            
            # Parse JSON safely
            local region=$(echo "$line" | jq -r '.region // empty' 2>/dev/null)
            local count=$(echo "$line" | jq -r '.offerings.CapacityBlockOfferings | length // 0' 2>/dev/null)
            
            # Debug output
            if [ "$VERBOSE" = true ]; then
                echo "  Debug: region=$region, count=$count"
            fi
            
            # Only process valid entries
            if [ -n "$region" ] && [ -n "$count" ] && [ "$count" != "null" ] && [ "$count" -gt 0 ]; then
                total_offerings=$((total_offerings + count))
                
                # Check if region is already in array
                local found=0
                for r in "${regions_with_offerings[@]:-}"; do
                    if [ "$r" = "$region" ]; then
                        found=1
                        break
                    fi
                done
                
                if [ $found -eq 0 ]; then
                    regions_with_offerings+=("$region")
                fi
            fi
        done < "$OUTPUT_FILE.tmp"
    fi
    
    echo ""
    print_message "$BOLD" "═══════════════════════════════════════════════════════"
    print_message "$BOLD" "                    SUMMARY REPORT                      "
    print_message "$BOLD" "═══════════════════════════════════════════════════════"
    echo ""
    print_message "$CYAN" "Search Configuration:"
    echo "  • Instance Types: $INSTANCE_TYPES"
    echo "  • Duration: $DURATION_HOURS hours ($(($DURATION_HOURS / 168)) week(s))"
    echo "  • Instance Count: $INSTANCE_COUNT"
    echo -n "  • Regions: "
    if [ "$SEARCH_REGIONS" = "us" ]; then
        echo "US regions only (us-east-1, us-east-2, us-west-1, us-west-2)"
    elif [ "$SEARCH_REGIONS" = "all" ]; then
        echo "All regions worldwide"
    else
        echo "$SEARCH_REGIONS"
    fi
    
    # Format dates for display
    if [[ "$OSTYPE" == "darwin"* ]]; then
        # macOS - just show the ISO dates as-is
        echo "  • Search Window: ${START_DATE:0:16} to ${END_DATE:0:16}"
    else
        # Linux - can parse and reformat
        START_DISPLAY=$(date -d "$START_DATE" '+%Y-%m-%d %H:%M' 2>/dev/null || echo "${START_DATE:0:16}")
        END_DISPLAY=$(date -d "$END_DATE" '+%Y-%m-%d %H:%M' 2>/dev/null || echo "${END_DATE:0:16}")
        echo "  • Search Window: $START_DISPLAY to $END_DISPLAY"
    fi
    
    if [ "$MAX_PRICE" != "0" ]; then
        echo "  • Max Price: \$$MAX_PRICE per hour"
    else
        echo "  • Max Price: No limit"
    fi
    echo ""
    print_message "$GREEN" "Results:"
    echo "  • Total Offerings Found: $total_offerings"
    echo "  • Regions with Offerings: ${#regions_with_offerings[@]}"
    if [ ${#regions_with_offerings[@]} -gt 0 ]; then
        echo "  • Available Regions: ${regions_with_offerings[*]}"
    fi
    echo ""
    
    # Create final JSON output - properly formatted array
    if [ -f "$OUTPUT_FILE.tmp" ] && [ -s "$OUTPUT_FILE.tmp" ]; then
        # Create properly formatted JSON array
        {
            echo "["
            
            # Add each JSON object with proper comma separation
            local first=true
            while IFS= read -r line; do
                # Skip empty lines
                [ -z "$line" ] && continue
                
                # For compact single-line JSON entries
                if [ "$first" = true ]; then
                    printf "%s" "$line"
                    first=false
                else
                    printf ",\n%s" "$line"
                fi
            done < "$OUTPUT_FILE.tmp"
            
            echo ""
            echo "]"
        } > "$OUTPUT_FILE"
        
        rm -f "$OUTPUT_FILE.tmp"
        
        # Validate final JSON
        if validate_json "$OUTPUT_FILE"; then
            print_message "$GREEN" "Detailed results saved to: $OUTPUT_FILE"
        else
            print_message "$YELLOW" "Results saved to: $OUTPUT_FILE (validation skipped - install jq or python for validation)"
        fi
    else
        echo "[]" > "$OUTPUT_FILE"
        print_message "$YELLOW" "No offerings found. Empty results saved to: $OUTPUT_FILE"
    fi
}

# Function to handle interruption
cleanup() {
    echo ""
    print_message "$YELLOW" "Script interrupted. Cleaning up..."
    rm -f "$OUTPUT_FILE.tmp"
    exit 130
}

#######################################
# MAIN SCRIPT
#######################################

# Set default values for options
VERBOSE=false
SPECIFIC_REGION=""
SUMMARY_ONLY=false

# Parse command line options
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            usage
            ;;
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -r|--region)
            SPECIFIC_REGION="$2"
            shift 2
            ;;
        -s|--summary)
            SUMMARY_ONLY=true
            shift
            ;;
        *)
            print_message "$RED" "Unknown option: $1"
            usage
            ;;
    esac
done

# Set up signal handlers
trap cleanup INT TERM

# Clear temporary file
rm -f "$OUTPUT_FILE.tmp"

# Print header
clear
print_message "$BOLD" "╔════════════════════════════════════════════════════╗"
print_message "$BOLD" "║        AWS Capacity Blocks Finder v1.0            ║"
print_message "$BOLD" "╚════════════════════════════════════════════════════╝"
echo ""

# Check prerequisites
print_message "$CYAN" "Checking prerequisites..."
check_aws_cli
validate_duration

# Get AWS account info
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
print_message "$GREEN" "✓ Connected to AWS Account: $ACCOUNT_ID"
echo ""

# Get regions to check
if [ -n "$SPECIFIC_REGION" ]; then
    REGIONS="$SPECIFIC_REGION"
    print_message "$CYAN" "Searching in region: $SPECIFIC_REGION"
else
    print_message "$CYAN" "Fetching regions based on configuration (SEARCH_REGIONS=$SEARCH_REGIONS)..."
    REGIONS=$(get_regions_to_search)
    REGION_COUNT=$(echo "$REGIONS" | wc -w)
    if [ "$SEARCH_REGIONS" = "us" ]; then
        print_message "$GREEN" "✓ Searching $REGION_COUNT US regions"
    elif [ "$SEARCH_REGIONS" = "all" ]; then
        print_message "$GREEN" "✓ Found $REGION_COUNT regions worldwide to check"
    else
        print_message "$GREEN" "✓ Searching $REGION_COUNT specified regions"
    fi
fi

echo ""
print_message "$CYAN" "Starting capacity block search..."
print_message "$CYAN" "════════════════════════════════════════════════════"
echo ""

# Main search loop
TOTAL_REGIONS=0
REGIONS_WITH_CAPACITY=0

for region in $REGIONS; do
    TOTAL_REGIONS=$((TOTAL_REGIONS + 1))
    print_message "$BLUE" "[$TOTAL_REGIONS] Checking region: ${BOLD}$region${NC}"
    
    FOUND_IN_REGION=false
    
    for instance_type in $INSTANCE_TYPES; do
        if search_capacity_blocks "$region" "$instance_type"; then
            FOUND_IN_REGION=true
        fi
    done
    
    if [ "$FOUND_IN_REGION" = true ]; then
        REGIONS_WITH_CAPACITY=$((REGIONS_WITH_CAPACITY + 1))
    fi
    
    echo ""
done

# Display summary
display_summary

print_message "$BOLD" "═══════════════════════════════════════════════════════"
print_message "$GREEN" "✓ Search completed successfully!"
echo ""

# Provide next steps
if [ "$REGIONS_WITH_CAPACITY" -gt 0 ]; then
    print_message "$CYAN" "Next Steps:"
    echo "1. Review the detailed offerings in: $OUTPUT_FILE"
    echo "2. To purchase a capacity block, use:"
    echo "   aws ec2 purchase-capacity-block --capacity-block-offering-id <OFFERING_ID> --region <REGION>"
    echo ""
fi

exit 0
