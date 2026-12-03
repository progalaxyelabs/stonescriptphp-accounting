#!/usr/bin/env bash
# stonescriptphp-accounting :: PHP unit tests (schema stager + SQL layout lint).
# Usage: bash tests/run-php.sh [phpunit args]
# Run through work-management/scripts/heavy.sh in this workspace.
set -euo pipefail
cd "$(dirname "$0")/.."
composer install --no-interaction --no-progress -q
php vendor/bin/phpunit "$@"
