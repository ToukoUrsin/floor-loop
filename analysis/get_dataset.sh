#!/bin/bash
# Download the contest dataset CSVs at the pinned commit (see src/python/floorloop/config.py) into analysis/dataset/
set -e
cd "$(dirname "$0")"
read -r SHA FILES < <(python3 - <<'EOF'
import re
s = open("../src/python/floorloop/config.py").read()
sha = re.search(r'DATASET_COMMIT = "([0-9a-f]+)"', s).group(1)
names = re.findall(r'"(\w+)"', re.search(r"DATASET_FILES = \[(.*?)\]", s, re.S).group(1))
print(sha, " ".join(names))
EOF
)
mkdir -p dataset
for f in $FILES; do
  curl -fsSL --retry 3 -o "dataset/$f.csv" "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/$SHA/dataset/$f.csv"
done
echo "$(ls dataset | wc -l) files in analysis/dataset"
