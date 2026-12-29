# blood-pgkit

[![BloodPkg](https://bloodpkg.org/badge/ericfode/blood-pgkit.svg)](https://bloodpkg.org/pkg/ericfode/blood-pgkit/)

PostgreSQL for [Blood](https://github.com/anomalyco/blood) programs, on top of Blood's own `pg` client.

| Package | Holds | Entry points |
|---|---|---|
| `pgkit` | clock, files, network, random | `open`, `Session.query`, `Session.exec`, `Session.script`, `transact`, `settle`, `Pool.with`, `Pool.transact`, `listen`, `Listener.next`, `Session.select`, `find`, `insert`, `insert_new`, `insert_all`, `upsert_all`, `check_schema` |
| `pgkit.core` | nothing | `Limits`, `judge_reply`, `judge_status`, `after_settled`, `Feed`, `Column`, and the derives `Row`, `Keyed`, `New`, `Object`, `Recordset`, `SqlType` |
| `pgkit.schema` | nothing | `render`: Blood source for a set of tables |
| `pgkit.generate` | as `pgkit.scratch`, and standard output | program that turns a schema file into Blood types |
| `pgkit.scratch` | clock, environment, files, network, processes | `start`, `Server.stop`: a throwaway PostgreSQL 19 in Docker for tests |
| `pgkit.live` | its tests only: clock, environment, files, network, processes, random | the tests that need PostgreSQL, apart so that a copy of `pgkit` and `pgkit.core` tests without Docker |

Your package lists `pg` because parameters and errors are its types, and `pgkit.core` if you use typed rows. Then run `blood pkg lock`.

```blood
deps: [
    Dep { name: "pgkit", source: .Git { url: "https://github.com/ericfode/blood-pgkit.git", tag: "v0.2.0", path: "pkg/pgkit" }, caps: [.Clock, .Fs, .Net, .Random] }
    Dep { name: "pgkit.core", source: .Git { url: "https://github.com/ericfode/blood-pgkit.git", tag: "v0.2.0", path: "pkg/core" }, caps: [] }
    Dep { name: "pg", source: .Blood, caps: [.Clock, .Fs, .Net, .Random] }
]
grants: [
    Grant { via: ["pgkit", "schedule"], caps: [.Clock] }
    Grant { via: ["pg", "tls"], caps: [.Fs] }
    Grant { via: ["pg", "tls.io"], caps: [.Fs, .Net] }
]
```

```blood
let s = pgkit.open(pgkit.Target {
    place: .Socket { dir: "/run/postgresql", port: 5432 }
    user: "app"
    database: "app"
})?
defer s.close()

let out = pgkit.transact(mut s, .{}) { mut tx =>
    tx.exec("INSERT INTO notes (body) VALUES ($$1)", [pg.Param.text("hello")])?
}?
match out {
    .Committed(_) => (),
    .InDoubt { doubt, .. } => remember(doubt),
}
```

`transact` has three endings. A failure means that nothing was written. `Committed` means that the server confirmed the commit. `InDoubt` means that the connection was lost after COMMIT was sent, so either may be true. Pass the `Doubt` to `settle` on a new session. It answers `Committed`, `NotCommitted`, `StillRunning` (ask again shortly) or `CannotTell`.

`CannotTell` follows a server crash. PostgreSQL can give the transaction number of lost work to a later transaction, so "committed" is not proof there. Look for your own row instead.

A session opens with limits already in force: 60 seconds for a statement, 10 for a lock and 30 for an idle open transaction. Change them in `Target.limits`.

`Pool.transact` repeats work that wrote nothing because the server refused the order of commits or the line was lost, and settles a doubt itself. Its body runs again on each try, so keep outside effects out of it. `InDoubt` remains for a server that cannot tell or does not answer in time. A pool hands out a session after checking that its line is up, and closes any that comes back broken or inside a transaction. Settings that a body changes stay with the session.

`Listener.next` returns `Reread` after every connection and whenever notes were dropped: read everything you follow again, because changes may have passed unheard. After that, each `Note` arrives once while the line holds. Over TCP it looks for notes every 20 ms. On a local socket it sleeps until one arrives.

## Typed rows

Write your tables as SQL, then generate their types from a checkout of this repository. The program loads the file into a throwaway PostgreSQL 19 and reads the tables back, so any valid SQL works.

```
blood run pgkit.generate.main -- schema.sql pkg/tables/tables.blood app.tables
```

Commit the output. Run the same command with `--check` in your gate, and it fails when the output is out of date. The package that holds the output needs only the `pgkit.core` line.

```blood
let note: app.tables.Note = s.insert(app.tables.NewNote { body: "hello" })?
let same = s.find(app.tables.Note.key(note.id))?
let recent = s.select<app.tables.Note>("WHERE t.at_ms > $$1 ORDER BY t.id", [pgkit.param(since)])?
let differences = s.check_schema(app.tables.schema_lines())?
```

- Each table becomes a struct with its facts as attributes. The compiler writes the rest from it: `Row` reads and inserts it, `Keyed` gives `Note.key`, and `New` gives `NewNote`, where `.None` in a column with a default means the default. Generated columns are read and never written.
- `insert_all` sends every row in one COPY. `upsert_all` replaces rows that have the same key. Each does all of its work or none. Called inside `transact`, they are part of that transaction.
- `insert_new` answers whether the row was new.
- `numeric` stays exact text. JSON numbers keep their digits. `timestamptz` holds microseconds, for years 1677 to 2262. A type the library does not know is read as text.
- `check_schema` compares tables, columns, constraints, indexes, triggers, functions, views, sequences, types and row policies. It leaves out partitions, owners, grants and anything an extension made. Generate with the same major version of PostgreSQL that you run, because the wording of definitions differs between versions.

The generated file holds only declarations, and you can write one by hand:

```blood
@derive(Eq, Show, pgkit.core.Row, pgkit.core.Keyed, pgkit.core.New)
@pgkit.core.Row(table: "note")
pub struct Note {
    @pgkit.core.Row(key: 1, default: true)
    pub id: i64
    pub body: str
    @pgkit.core.Row(column: "At ms", default: true)
    pub at_ms: i64
}
```

## Lists inside your own SQL

A query stays SQL. The lists in it that repeat a type come from the type, so a new field needs no second edit.

```blood
@derive(std.Json, pgkit.core.Object, pgkit.core.Recordset)
pub struct Draft {
    @std.Json(rename: "noteId")
    @pgkit.core.Row(column: "id")
    pub note_id: i64
    pub body: str
}

let read = "SELECT ${Draft.object("n")}::text FROM note n"
let keep = "${pgkit.core.insert_into<Note>("n")} SELECT d.\"noteId\", d.body, 0 FROM ${Draft.recordset("$$1::jsonb", "d")}
    ${pgkit.core.or_replace<Note>()}"
```

- `Draft.object("n")` is `json_build_object('noteId', "n"."id", 'body', "n"."body")`. An empty alias gives bare column names. JSON names follow `rename`, and `rename_all` when it is `camelCase` or `snake_case`.
- `Draft.recordset("$$1::jsonb", "d")` is `jsonb_to_recordset($$1::jsonb) AS "d" ("noteId" bigint, "body" text)`. Lists, maps and records arrive as `jsonb`. Put `@derive(pgkit.core.SqlType)` on your own types inside such a record.
- `insert_into<Note>`, `written_from<Note>` and `or_replace<Note>` give the insert with its columns, the same columns of an alias, and `ON CONFLICT (key) DO UPDATE SET` for every other column.

From 0.1 to 0.2, generate your tables again. Calls stay the same. The generated structs now need `pgkit.core` at the same tag.

`bash gate.sh` runs everything. It needs Blood 0.0.19 and Docker.

## Status

Early, like Blood itself. It is tested with Blood 0.0.19 and may need changes for later versions. The interface can change between tags, so pin one.

Bug reports are welcome as issues. Include the Blood version and a small example. For a security problem, use "Report a vulnerability" on the Security tab instead.

MIT license, see [LICENSE](LICENSE).

Other libraries in this set:

- [blood-mcp](https://github.com/ericfode/blood-mcp): Model Context Protocol servers and clients
- [blood-oauth](https://github.com/ericfode/blood-oauth): OAuth 2.1 authorization server
- [blood-passkey](https://github.com/ericfode/blood-passkey): passkey sign-in (WebAuthn)
- [blood-workers](https://github.com/ericfode/blood-workers): work in separate processes
- [blood-views](https://github.com/ericfode/blood-views): derived views that update only what changed
- [blood-spacemolt](https://github.com/ericfode/blood-spacemolt): typed client and fake server for the game SpaceMolt
