# blood-pgkit

PostgreSQL for [Blood](https://github.com/anomalyco/blood) programs, on top of Blood's own `pg` client.

| Package | Holds | Entry points |
|---|---|---|
| `pgkit` | clock, files, network, random | `open`, `Session.query`, `Session.exec`, `Session.script`, `transact`, `settle`, `Pool.with`, `Pool.transact`, `listen`, `Listener.next` |
| `pgkit.core` | nothing | `Limits`, `judge_reply`, `judge_status`, `after_settled`, `Feed` |
| `pgkit.scratch` | clock, environment, files, network, processes | `start`, `Server.stop`: a throwaway PostgreSQL 19 in Docker for tests |

Your package lists both `pgkit` and `pg`, because parameters and errors are `pg` types. Then run `blood pkg lock`.

```blood
deps: [
    Dep { name: "pgkit", source: .Git { url: "https://github.com/ericfode/blood-pgkit.git", rev: "<commit>", path: "pkg/pgkit" }, caps: [.Clock, .Fs, .Net, .Random] }
    Dep { name: "pg", source: .Blood, caps: [.Clock, .Fs, .Net, .Random] }
]
grants: [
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

`bash gate.sh` runs everything. It needs Blood 0.0.19 and Docker.
