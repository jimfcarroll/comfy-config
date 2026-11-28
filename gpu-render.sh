#!/usr/bin/env bash
sudo nvidia-smi -pm 1 > /dev/null
sudo nvidia-smi -pl 400
# sudo nvidia-smi -lgc 0,1800        # uncomment with your value if 400 W isn't enough

