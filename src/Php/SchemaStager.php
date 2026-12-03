<?php

declare(strict_types=1);

namespace StoneScriptAccounting;

use InvalidArgumentException;
use JsonException;
use RuntimeException;

/**
 * Copies this package's TENANT schema (src/<Feature>/Schema/{tables,functions}/*.pgsql) into an app's
 * tenant schema directory (e.g. docker/api/src/postgresql/tenant/postgresql), so the StoneScriptDB
 * Gateway deploys it with the app's own tenant objects on `php stone gateway:migrate-tenant`.
 *
 * Why a stager: the framework's `sync-vendor-schema` / `gateway:migrate-vendor-main` stages vendor
 * schema for the MAIN database only (vendor -> tenant routing does not exist), and the books live in
 * each tenant's database.
 *
 * Safety: a manifest (.accounting-staged.json in the target directory) records the hash of every file this
 * stager wrote. A target file is overwritten only when it is missing, already identical, or still exactly
 * what the stager wrote last time. Any other existing file with the same name (an app's own file, or a
 * hand-edited copy) is a CONFLICT: nothing is written and the run fails, unless $force. Files the manifest
 * lists but the package no longer ships are REPORTED as stale, never deleted (removing a file does not drop
 * the object; dropping is a reviewed migration). A changed TABLE file is reported separately: the gateway
 * creates tables only when missing, so the change needs a migration to reach existing tenants.
 */
final class SchemaStager
{
    public const BUCKETS = ['tables', 'functions'];
    public const MANIFEST = '.accounting-staged.json';

    public function __construct(private readonly string $packageRoot)
    {
        if (!is_dir($packageRoot . '/src')) {
            throw new InvalidArgumentException("not a stonescriptphp-accounting checkout: {$packageRoot}");
        }
    }

    public static function fromInstalledPackage(): self
    {
        return new self(dirname(__DIR__, 2));
    }

    /**
     * @return array<string, list<string>> bucket => absolute source file paths, sorted by basename
     */
    public function sourceFiles(): array
    {
        $out = [];
        foreach (self::BUCKETS as $bucket) {
            $files = glob($this->packageRoot . '/src/*/Schema/' . $bucket . '/*.pgsql') ?: [];
            usort($files, static fn (string $a, string $b): int => strcmp(basename($a), basename($b)));
            $out[$bucket] = $files;
        }
        return $out;
    }

    /**
     * @return array{created: list<string>, updated: list<string>, unchanged: list<string>, stale: list<string>,
     *               conflicts: list<string>, tables_changed: list<string>}
     */
    public function stage(string $targetDir, bool $dryRun = false, bool $force = false): array
    {
        $targetDir = rtrim($targetDir, '/');
        if (!is_dir($targetDir)) {
            throw new InvalidArgumentException("target directory does not exist: {$targetDir} (expected the app's tenant postgresql dir)");
        }
        $manifest = $this->readManifest($targetDir);
        $result = ['created' => [], 'updated' => [], 'unchanged' => [], 'stale' => [], 'conflicts' => [], 'tables_changed' => []];
        $writes = [];
        $shipped = [];

        foreach ($this->sourceFiles() as $bucket => $files) {
            foreach ($files as $src) {
                $key = $bucket . '/' . basename($src);
                $content = (string) file_get_contents($src);
                $shipped[$key] = hash('sha256', $content);
                $dest = $targetDir . '/' . $key;
                if (!is_file($dest)) {
                    $result['created'][] = $key;
                    $writes[$dest] = $content;
                    continue;
                }
                $current = (string) file_get_contents($dest);
                if ($current === $content) {
                    $result['unchanged'][] = $key;
                    continue;
                }
                $ours = isset($manifest[$key]) && hash_equals($manifest[$key], hash('sha256', $current));
                if (!$ours && !$force) {
                    $result['conflicts'][] = $key;
                    continue;
                }
                $result['updated'][] = $key;
                if ($bucket === 'tables') {
                    $result['tables_changed'][] = $key;
                }
                $writes[$dest] = $content;
            }
        }
        foreach (array_keys($manifest) as $key) {
            if (!isset($shipped[$key])) {
                $result['stale'][] = $key;
            }
        }

        if ($result['conflicts'] !== []) {
            throw new RuntimeException('refusing to overwrite files this stager did not write (app files or hand edits): '
                . implode(', ', $result['conflicts']) . '. Rename the app file, or re-run with --force to replace them.');
        }
        if ($dryRun) {
            return $result;
        }
        foreach (self::BUCKETS as $bucket) {
            $dir = $targetDir . '/' . $bucket;
            if (!is_dir($dir) && !mkdir($dir, 0755, true) && !is_dir($dir)) {
                throw new RuntimeException("cannot create {$dir}");
            }
        }
        foreach ($writes as $dest => $content) {
            if (file_put_contents($dest, $content) === false) {
                throw new RuntimeException("cannot write {$dest}");
            }
        }
        // stale entries stay in the manifest: they are still ours, and will be reported until removed by hand
        $keep = array_intersect_key($manifest, array_flip($result['stale']));
        $json = json_encode(['package' => 'progalaxyelabs/stonescriptphp-accounting', 'files' => $shipped + $keep],
            JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
        if ($json === false || file_put_contents($targetDir . '/' . self::MANIFEST, $json . "\n") === false) {
            throw new RuntimeException('cannot write the staging manifest');
        }
        return $result;
    }

    /** @return array<string, string> relative path => sha256 */
    private function readManifest(string $targetDir): array
    {
        $path = $targetDir . '/' . self::MANIFEST;
        if (!is_file($path)) {
            return [];
        }
        try {
            $data = json_decode((string) file_get_contents($path), true, 8, JSON_THROW_ON_ERROR);
        } catch (JsonException $e) {
            throw new RuntimeException("unreadable staging manifest {$path}: {$e->getMessage()}");
        }
        $files = is_array($data) && is_array($data['files'] ?? null) ? $data['files'] : [];
        return array_filter($files, static fn ($v, $k): bool => is_string($k) && is_string($v), ARRAY_FILTER_USE_BOTH);
    }
}
