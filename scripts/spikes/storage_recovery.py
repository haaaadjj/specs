"""M01-02 feasibility probe. Creates and removes its own synthetic workspace."""

import os
from contextlib import closing
from pathlib import Path
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from uuid import UUID


SOURCE = str(UUID(int=1))
VERSION = 2


def connect(path):
    connection = sqlite3.connect(path)
    connection.execute("PRAGMA foreign_keys = ON")
    return connection


def migrate(connection, fail=False):
    connection.execute("BEGIN IMMEDIATE")
    with connection:
        version = connection.execute("PRAGMA user_version").fetchone()[0]
        if version > VERSION:
            raise ValueError(f"Unsupported schema {version}")
        if version == 1:
            connection.execute(
                "ALTER TABLE folder ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0"
            )
            if fail:
                raise RuntimeError("Injected migration failure")
            connection.execute("PRAGMA user_version = 2")


def interrupt_import(root, promote):
    with closing(connect(root / "library.sqlite")) as connection:
        connection.execute("BEGIN IMMEDIATE")
        connection.execute("INSERT INTO source VALUES (?, 'ready')", (SOURCE,))
        stage = root / "Staging" / SOURCE
        stage.mkdir()
        (stage / "original").write_bytes(b"Synthetic lecture")
        if promote:
            stage.rename(root / "Sources" / SOURCE)
        os._exit(77)


class StorageRecoverySpike(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.database = self.root / "library.sqlite"
        for name in ("Staging", "Sources", "Recovery"):
            (self.root / name).mkdir()
        with closing(connect(self.database)) as connection, connection:
            connection.execute("PRAGMA journal_mode = WAL")
            connection.execute("CREATE TABLE folder(id TEXT PRIMARY KEY, name TEXT NOT NULL)")
            connection.execute("CREATE TABLE source(id TEXT PRIMARY KEY, state TEXT NOT NULL)")
            connection.execute("INSERT INTO folder VALUES ('root', 'Synthetic folder')")
            connection.execute("PRAGMA user_version = 1")

    def test_migration_rolls_back_then_preserves_data_on_reopen(self):
        with closing(connect(self.database)) as connection:
            with self.assertRaisesRegex(RuntimeError, "Injected migration failure"):
                migrate(connection, fail=True)
            self.assertEqual(connection.execute("PRAGMA user_version").fetchone(), (1,))
            self.assertEqual(len(connection.execute("PRAGMA table_info(folder)").fetchall()), 2)
            migrate(connection)

        with closing(connect(self.database)) as connection:
            self.assertEqual(connection.execute("PRAGMA user_version").fetchone(), (2,))
            self.assertEqual(
                connection.execute("SELECT id, name, sort_order FROM folder").fetchone(),
                ("root", "Synthetic folder", 0),
            )

    def test_rejects_future_schema_without_downgrading(self):
        with closing(connect(self.database)) as connection:
            connection.execute("PRAGMA user_version = 99")
            with self.assertRaisesRegex(ValueError, "Unsupported schema 99"):
                migrate(connection)
            self.assertEqual(connection.execute("PRAGMA user_version").fetchone(), (99,))
            self.assertEqual(connection.execute("SELECT count(*) FROM folder").fetchone(), (1,))

    def test_supports_fts5_in_a_synthetic_index(self):
        with closing(connect(self.database)) as connection:
            connection.execute("CREATE VIRTUAL TABLE probe USING fts5(body)")
            connection.execute("INSERT INTO probe VALUES (?)", ("Synthetic lecture about gravity",))
            self.assertEqual(
                connection.execute("SELECT count(*) FROM probe WHERE probe MATCH ?", ("gravity",)).fetchone(),
                (1,),
            )

    def test_interrupted_import_before_and_after_promotion(self):
        for location in ("Staging", "Sources"):
            with self.subTest(location=location):
                result = subprocess.run(
                    [sys.executable, "-c", "import storage_recovery as s; import sys; "
                     "from pathlib import Path; s.interrupt_import(Path(sys.argv[1]), sys.argv[2] == 'Sources')",
                     str(self.root), location],
                    cwd=Path(__file__).resolve().parent,
                    env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"},
                    timeout=10,
                    check=False,
                )
                self.assertEqual(result.returncode, 77)
                with closing(connect(self.database)) as connection:
                    self.assertEqual(connection.execute("SELECT count(*) FROM source").fetchone(), (0,))
                    self.assertEqual(connection.execute("PRAGMA integrity_check").fetchone(), ("ok",))
                recovered = self.root / "Recovery" / location
                (self.root / location / SOURCE).rename(recovered)
                self.assertEqual((recovered / "original").read_bytes(), b"Synthetic lecture")


if __name__ == "__main__":
    print(f"SQLite {sqlite3.sqlite_version}", flush=True)
    unittest.main()
