#!/usr/bin/env bash
max=2000

usage() { echo "Usage: ${0##*/} [-f|--fast] [-c|--cool]" >&2; exit "${1:-1}"; }

while (($#)); do
    case "$1" in
        -f|--fast) max=2200 ;;
        -c|--cool) max=1800 ;;
        -h|--help) usage 0 ;;
        *) echo "Unknown option: $1" >&2; usage ;;
    esac
    shift
done

sudo nvidia-smi -pm 1 > /dev/null
sudo nvidia-smi -pl 400
sudo nvidia-smi -lgc 0,"$max"
