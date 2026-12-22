#!/usr/bin/env bash
# Deletes the local cluster and everything in it, the local database included.
set -euo pipefail
kind delete cluster --name hisaab
