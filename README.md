# nuclei-fp-filter – Nuclei False-Positive Filter + Custom Template Manager

Wrapper around **Nuclei** that reduces noise by filtering false positives after the scan and helps manage your custom templates.

## Features

- Runs Nuclei only against your custom templates
- Post-scan filtering (status, tech, body patterns)
- Basic confidence scoring
- Clean markdown summary
- Environment variable overrides

## Requirements

- nuclei ≥ v3.3
- jq
- yq (https://github.com/mikefarah/yq)
- bash ≥ 4

## Quick Start

```bash
git clone https://github.com/encrypter15/nuclei-fp-filter.git
cd nuclei-fp-filter
chmod +x nuclei-fp.sh

./nuclei-fp.sh -l alive.txt
./nuclei-fp.sh -l alive.txt -s critical,high --debug
```

## Contact

Maintained by **Encrypter**  
GitHub: [@encrypter15](https://github.com/encrypter15)  
Email: encrypter15@gmail.com

PRs welcome.

Happy hunting 🏴‍☠️
