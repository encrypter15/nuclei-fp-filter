#!/usr/bin/env bash
# nuclei-fp.sh
# Nuclei False-Positive Filter + Custom Template Runner

set -euo pipefail

VERSION="0.9.1"
CONFIG_FILE="${NUCLEI_FP_CONFIG:-./config/filters.yaml}"
TEMPLATES_DIR="${NUCLEI_FP_TEMPLATES:-./custom-templates}"
OUTPUT_DIR="${NUCLEI_FP_OUTPUT:-./output}/$(date +%Y%m%d-%H%M%S)"

usage() {
    cat <<USAGE
Usage: ./nuclei-fp.sh [options] -l live-hosts.txt

Options:
  -l, --list FILE           File with list of URLs/hosts (required)
  -t, --templates DIR       Custom templates directory (default: ./custom-templates)
  -c, --config FILE         Filter config file (default: ./config/filters.yaml)
  -o, --output DIR          Base output directory (default: ./output/YYYYMMDD-HHMMSS)
  -s, --severity STR        Comma-separated severities (default: critical,high,medium)
  -r, --rate-limit INT      Requests per second (default: 50)
  -h, --help                Show this help
  --debug                   Show debug output

Examples:
  ./nuclei-fp.sh -l alive.txt
  ./nuclei-fp.sh -l alive.txt -s critical,high --debug
USAGE
    exit 1
}

# Argument parsing
while [[ $# -gt 0 ]]; do
    case $1 in
        -l|--list)          INPUT_LIST="$2"; shift 2 ;;
        -t|--templates)     TEMPLATES_DIR="$2"; shift 2 ;;
        -c|--config)        CONFIG_FILE="$2"; shift 2 ;;
        -o|--output)        OUTPUT_BASE="$2"; shift 2 ;;
        -s|--severity)      SEVERITY="$2"; shift 2 ;;
        -r|--rate-limit)    RATE_LIMIT="$2"; shift 2 ;;
        --debug)            DEBUG=1; shift ;;
        -h|--help)          usage ;;
        *)                  echo "Unknown option: $1"; usage ;;
    esac
done

[[ -z "${INPUT_LIST:-}" || ! -f "$INPUT_LIST" ]] && { echo "Error: -l live-hosts.txt is required"; usage; }

SEVERITY="${SEVERITY:-critical,high,medium}"
RATE_LIMIT="${RATE_LIMIT:-50}"
DEBUG="${DEBUG:-0}"
OUTPUT_DIR="${OUTPUT_BASE:-./output}/$(date +%Y%m%d-%H%M%S)"

mkdir -p "$OUTPUT_DIR/raw" "$OUTPUT_DIR/filtered"

echo "[nuclei-fp v${VERSION}]"
echo "  Input list   : $INPUT_LIST ($(wc -l < "$INPUT_LIST") targets)"
echo "  Templates    : $TEMPLATES_DIR"
echo "  Config       : $CONFIG_FILE"
echo "  Output       : $OUTPUT_DIR"
echo "  Severity     : $SEVERITY"
echo "  Rate limit   : $RATE_LIMIT req/s"
echo ""

# Run Nuclei
RAW_JSON="$OUTPUT_DIR/raw/nuclei-raw.json"

echo "[1/3] Running Nuclei scan..."

nuclei -l "$INPUT_LIST" \
    -t "$TEMPLATES_DIR" \
    -severity "$SEVERITY" \
    -rate-limit "$RATE_LIMIT" \
    -jsonl -o "$RAW_JSON" \
    -silent ${DEBUG:+-v} || {
        echo "Nuclei scan failed. Check nuclei installation / templates."
        exit 2
    }

[[ ! -s "$RAW_JSON" ]] && { echo "No findings. Done."; exit 0; }

echo "  → $(jq 'length' "$RAW_JSON") raw findings"

# Apply filters
FILTERED_JSON="$OUTPUT_DIR/filtered/nuclei-filtered.json"
SUMMARY_MD="$OUTPUT_DIR/SUMMARY.md"

echo "[2/3] Applying false-positive filters..."

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "Warning: Config file $CONFIG_FILE not found — creating minimal default"
    cat > "$CONFIG_FILE" <<'DEFAULT'
exclude_status:
  - 404
  - 403
  - 429
exclude_tech:
  - "Cloudflare"
  - "Akamai"
exclude_body_regex:
  - '(?i)page not found'
  - '(?i)access denied'
  - '(?i)rate limit'
min_confidence: 0.6
DEFAULT
fi

# Simple jq filtering (expandable)
jq --slurpfile cfg <(yq e -o=json "$CONFIG_FILE") -c '
  . as $f |
  if (.info.severity | test("critical|high")) then .confidence = 0.9
  elif (.info.severity == "medium") then .confidence = 0.7
  else .confidence = 0.5 end |
  if (.matched | test($cfg[0].exclude_body_regex[]?; "i")) then empty
  elif (.http_status? | IN($cfg[0].exclude_status[])) then empty
  elif (.tech? | IN($cfg[0].exclude_tech[])) then empty
  else .
  end
' "$RAW_JSON" > "$FILTERED_JSON.tmp" && mv "$FILTERED_JSON.tmp" "$FILTERED_JSON"

FOUND=$(jq 'length' "$FILTERED_JSON")
echo "  → $FOUND findings after filtering"

# Generate summary
echo "[3/3] Generating summary..."

{
    echo "# Nuclei Scan Summary – $(date '+%Y-%m-%d %H:%M')"
    echo ""
    echo "**Input hosts** : $(wc -l < "$INPUT_LIST")"
    echo "**Severity**    : $SEVERITY"
    echo "**Templates**   : $TEMPLATES_DIR"
    echo ""
    echo "## High Confidence Findings"
    jq -r 'select(.confidence >= 0.8) | "- **\(.info.severity | ascii_upcase)** \(.info.name) – \(.host) – \(.matched-at)"' "$FILTERED_JSON" | sort -u || echo "  (none)"
    echo ""
    echo "## All Filtered Findings"
    jq -r '"- \(.info.severity) \(.info.name) @ \(.host) – conf: \(.confidence)"' "$FILTERED_JSON" | sort -u || echo "  (none)"
    echo ""
    echo "Full raw JSON: raw/nuclei-raw.json"
    echo "Filtered JSON: filtered/nuclei-filtered.json"
} > "$SUMMARY_MD"

echo ""
echo "═══════════════════════════════════════════════"
echo "                FINISHED"
echo "═══════════════════════════════════════════════"
echo "Summary       : $SUMMARY_MD"
echo "Filtered JSON : $FILTERED_JSON"
echo "Raw results   : $RAW_JSON"
echo ""
echo "Tip: open SUMMARY.md in any markdown viewer"
echo ""

exit 0
