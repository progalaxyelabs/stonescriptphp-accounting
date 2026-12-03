<?php

declare(strict_types=1);

namespace StoneScriptAccounting\Tests\Unit;

use InvalidArgumentException;
use PHPUnit\Framework\TestCase;
use RuntimeException;
use StoneScriptAccounting\SchemaStager;

final class SchemaStagerTest extends TestCase
{
    private string $root;
    private string $target;

    protected function setUp(): void
    {
        $this->root = dirname(__DIR__, 2);
        $this->target = $this->root . '/.run-php/stager-' . bin2hex(random_bytes(4));
        mkdir($this->target, 0755, true);
    }

    protected function tearDown(): void
    {
        $this->rrmdir($this->target);
    }

    public function testStagesEveryTableAndFunctionIntoTheMatchingBucketAndWritesAManifest(): void
    {
        $stager = new SchemaStager($this->root);
        $sources = $stager->sourceFiles();
        $result = $stager->stage($this->target);

        self::assertCount(count($sources['tables']) + count($sources['functions']), $result['created']);
        self::assertSame([], $result['updated']);
        self::assertFileExists($this->target . '/tables/accounting_030_journal_entries.pgsql');
        self::assertFileEquals(
            $this->root . '/src/Accounting/Schema/functions/accounting__post_entry.pgsql',
            $this->target . '/functions/accounting__post_entry.pgsql'
        );
        $manifest = json_decode((string) file_get_contents($this->target . '/' . SchemaStager::MANIFEST), true);
        self::assertSame(hash_file('sha256', $this->target . '/functions/accounting__post_entry.pgsql'),
            $manifest['files']['functions/accounting__post_entry.pgsql']);
    }

    public function testSecondRunIsANoOp(): void
    {
        $stager = new SchemaStager($this->root);
        $stager->stage($this->target);
        $result = $stager->stage($this->target);

        self::assertSame([], $result['created']);
        self::assertSame([], $result['updated']);
        self::assertNotEmpty($result['unchanged']);
    }

    public function testAnUntouchedCopyOfAnOlderVersionIsUpdatedAndTableChangesAreFlagged(): void
    {
        $stager = new SchemaStager($this->root);
        $stager->stage($this->target);
        // simulate "the previous package version": the file and the manifest agree on older content
        foreach (['functions/accounting_post_receipt.pgsql', 'tables/accounting_120_assets.pgsql'] as $key) {
            file_put_contents($this->target . '/' . $key, "-- older version of {$key}\n");
        }
        $manifestPath = $this->target . '/' . SchemaStager::MANIFEST;
        $manifest = json_decode((string) file_get_contents($manifestPath), true);
        foreach (['functions/accounting_post_receipt.pgsql', 'tables/accounting_120_assets.pgsql'] as $key) {
            $manifest['files'][$key] = hash_file('sha256', $this->target . '/' . $key);
        }
        file_put_contents($manifestPath, json_encode($manifest));

        $result = $stager->stage($this->target);

        self::assertSame(['tables/accounting_120_assets.pgsql', 'functions/accounting_post_receipt.pgsql'], $result['updated']);
        self::assertSame(['tables/accounting_120_assets.pgsql'], $result['tables_changed']);
        self::assertFileEquals($this->root . '/src/Accounting/Schema/functions/accounting_post_receipt.pgsql',
            $this->target . '/functions/accounting_post_receipt.pgsql');
    }

    public function testAHandEditedCopyIsAConflictAndNothingIsWritten(): void
    {
        $stager = new SchemaStager($this->root);
        $stager->stage($this->target);
        file_put_contents($this->target . '/functions/accounting_post_receipt.pgsql', '-- edited by hand');
        unlink($this->target . '/functions/accounting_post_payment.pgsql');

        try {
            $stager->stage($this->target);
            self::fail('a hand-edited copy must not be overwritten');
        } catch (RuntimeException $e) {
            self::assertStringContainsString('functions/accounting_post_receipt.pgsql', $e->getMessage());
        }
        self::assertSame('-- edited by hand', file_get_contents($this->target . '/functions/accounting_post_receipt.pgsql'));
        self::assertFileDoesNotExist($this->target . '/functions/accounting_post_payment.pgsql', 'nothing is written when there is a conflict');

        $result = $stager->stage($this->target, false, true);
        self::assertContains('functions/accounting_post_receipt.pgsql', $result['updated'], '--force replaces it');
    }

    public function testAnAppFileWithTheSameNameIsNeverOverwrittenWithoutForce(): void
    {
        mkdir($this->target . '/functions', 0755, true);
        file_put_contents($this->target . '/functions/accounting_post_expense.pgsql', 'app code');

        $this->expectException(RuntimeException::class);
        try {
            (new SchemaStager($this->root))->stage($this->target);
        } finally {
            self::assertSame('app code', file_get_contents($this->target . '/functions/accounting_post_expense.pgsql'));
        }
    }

    public function testOnlyManifestFilesAreReportedStaleAndNothingIsDeleted(): void
    {
        mkdir($this->target . '/functions', 0755, true);
        file_put_contents($this->target . '/functions/accounting_issue_library_book.pgsql', 'an app function named accounting_*');
        file_put_contents($this->target . '/functions/accounting_old_removed.pgsql', 'old');
        file_put_contents($this->target . '/' . SchemaStager::MANIFEST,
            json_encode(['files' => ['functions/accounting_old_removed.pgsql' => hash('sha256', 'old')]]));

        $result = (new SchemaStager($this->root))->stage($this->target);

        self::assertSame(['functions/accounting_old_removed.pgsql'], $result['stale']);
        self::assertFileExists($this->target . '/functions/accounting_old_removed.pgsql');
        self::assertSame('an app function named accounting_*', file_get_contents($this->target . '/functions/accounting_issue_library_book.pgsql'));
    }

    public function testDryRunWritesNothing(): void
    {
        $result = (new SchemaStager($this->root))->stage($this->target, true);

        self::assertNotEmpty($result['created']);
        self::assertDirectoryDoesNotExist($this->target . '/functions');
        self::assertFileDoesNotExist($this->target . '/' . SchemaStager::MANIFEST);
    }

    public function testMissingTargetIsRefused(): void
    {
        $this->expectException(InvalidArgumentException::class);
        (new SchemaStager($this->root))->stage($this->target . '/nope');
    }

    public function testNotAPackageRootIsRefused(): void
    {
        $this->expectException(InvalidArgumentException::class);
        new SchemaStager($this->target);
    }

    public function testCliStagesReportsAndFailsOnConflict(): void
    {
        $bin = escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg($this->root . '/bin/accounting-stage-tenant-schema');
        exec($bin . ' ' . escapeshellarg($this->target) . ' 2>&1', $out, $code);
        self::assertSame(0, $code, implode("\n", $out));
        self::assertMatchesRegularExpression('/^\d+ created, 0 updated, 0 unchanged$/', $out[0]);
        self::assertFileExists($this->target . '/tables/accounting_120_assets.pgsql');

        file_put_contents($this->target . '/functions/accounting_post_receipt.pgsql', '-- edited');
        exec($bin . ' ' . escapeshellarg($this->target) . ' 2>&1', $out2, $code2);
        self::assertSame(1, $code2, 'conflict -> exit 1');
        self::assertStringContainsString('refusing to overwrite', implode("\n", $out2));

        exec($bin . ' 2>&1', $out3, $code3);
        self::assertSame(2, $code3, 'no target -> usage error');
    }

    private function rrmdir(string $dir): void
    {
        if (!is_dir($dir)) {
            return;
        }
        foreach (scandir($dir) ?: [] as $item) {
            if ($item === '.' || $item === '..') {
                continue;
            }
            $path = $dir . '/' . $item;
            is_dir($path) ? $this->rrmdir($path) : unlink($path);
        }
        rmdir($dir);
    }
}
