<?php

declare(strict_types=1);

namespace StoneScriptAccounting\Tests\Unit;

use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

/**
 * Static checks of the shipped SQL against what the StoneScriptDB Gateway can deploy safely:
 *  - the gateway tracks ONE function signature per functions/*.pgsql file (the first CREATE FUNCTION), so
 *    each file holds exactly one function, named like the file;
 *  - each tables/*.pgsql file declares one table and nothing destructive;
 *  - no psql meta-commands (the gateway executes files with libpq, not psql);
 *  - no destructive DDL (DROP TABLE / TRUNCATE / DROP COLUMN / ALTER COLUMN TYPE / DROP SCHEMA|DATABASE);
 *  - every object is accounting_-prefixed so it cannot collide with an app's own objects;
 *  - functions are LANGUAGE plpgsql (a LANGUAGE sql body is validated at CREATE time and would fail when the
 *    gateway deploys functions before a migration adds what they reference).
 */
final class SchemaLayoutTest extends TestCase
{
    /** @return array<string, array{string}> */
    public static function functionFiles(): array
    {
        return self::files('functions');
    }

    /** @return array<string, array{string}> */
    public static function tableFiles(): array
    {
        return self::files('tables');
    }

    /** @return array<string, array{string}> */
    public static function allFiles(): array
    {
        return self::files('functions') + self::files('tables');
    }

    #[DataProvider('functionFiles')]
    public function testOneFunctionPerFileNamedLikeTheFile(string $file): void
    {
        $sql = self::stripComments((string) file_get_contents($file));
        preg_match_all('/CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(\w+)\s*\(/i', $sql, $m);
        self::assertSame([basename($file, '.pgsql')], $m[1], basename($file) . ' must define exactly its own function');
        self::assertMatchesRegularExpression('/LANGUAGE\s+plpgsql/i', $sql, basename($file) . ' must be LANGUAGE plpgsql');
        self::assertDoesNotMatchRegularExpression('/LANGUAGE\s+sql\b/i', $sql);
    }

    #[DataProvider('tableFiles')]
    public function testOneTablePerFile(string $file): void
    {
        $sql = self::stripComments((string) file_get_contents($file));
        preg_match_all('/CREATE\s+TABLE\s+(\w+)/i', $sql, $m);
        self::assertCount(1, $m[1], basename($file));
        self::assertStringStartsWith('accounting_', $m[1][0]);
        self::assertDoesNotMatchRegularExpression('/CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION|\bDO\s+\$\$/i', $sql, 'tables files hold DDL only');
    }

    #[DataProvider('allFiles')]
    public function testNoDestructiveDdlNoMetaCommandsAndPrefixedObjects(string $file): void
    {
        $sql = self::stripComments((string) file_get_contents($file));
        self::assertDoesNotMatchRegularExpression('/DROP\s+TABLE|DROP\s+SCHEMA|DROP\s+DATABASE|DROP\s+COLUMN|ALTER\s+COLUMN\s+\w+\s+TYPE/i', $sql);
        self::assertDoesNotMatchRegularExpression('/^\s*TRUNCATE\b/im', $sql, 'no TRUNCATE statements');
        self::assertDoesNotMatchRegularExpression('/^\s*\\\\/m', $sql, 'no psql meta-commands');
        preg_match_all('/CREATE\s+(?:UNIQUE\s+)?INDEX\s+(\w+)/i', $sql, $idx);
        foreach ($idx[1] as $name) {
            self::assertMatchesRegularExpression('/^(idx_)?accounting_/', $name, "index {$name} must be accounting-prefixed");
        }
    }

    public function testTableFilesSortParentsBeforeChildren(): void
    {
        $order = array_map(static fn (array $f): string => basename($f[0]), array_values(self::tableFiles()));
        sort($order);
        $pos = array_flip($order);
        foreach (self::tableFiles() as [$file]) {
            $sql = self::stripComments((string) file_get_contents($file));
            preg_match_all('/REFERENCES\s+(\w+)/i', $sql, $refs);
            foreach (array_unique($refs[1]) as $parent) {
                $parentFile = null;
                foreach (self::tableFiles() as [$candidate]) {
                    if (preg_match('/CREATE\s+TABLE\s+' . preg_quote($parent, '/') . '\b/i', (string) file_get_contents($candidate))) {
                        $parentFile = basename($candidate);
                    }
                }
                self::assertNotNull($parentFile, "{$parent} referenced by " . basename($file) . ' is declared');
                self::assertLessThanOrEqual($pos[basename($file)], $pos[$parentFile], basename($file) . " sorts after {$parentFile}");
            }
        }
    }

    /** @return array<string, array{string}> */
    private static function files(string $bucket): array
    {
        $out = [];
        foreach (glob(dirname(__DIR__, 2) . '/src/*/Schema/' . $bucket . '/*.pgsql') ?: [] as $f) {
            $out[$bucket . '/' . basename($f)] = [$f];
        }
        return $out;
    }

    private static function stripComments(string $sql): string
    {
        return (string) preg_replace('/--[^\n]*/', '', $sql);
    }
}
