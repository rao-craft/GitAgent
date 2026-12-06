# Testing GitAgent

How `git` is tested: its own suite over recorded answers, a gated install of a real runner, a gated run against
stand-in CLIs, and a gated live run. The suite never reaches a host: every `gh`, `glab` and `git` answer in it is
recorded, with made-up names (`mara`, `tidewater`, `quill-press`, `tidegauge`), and its sign-in tests run a stand-in
`gh` of its own (`Tests/Fixtures/signin/gh`). No test signs a real CLI in, reads a real token or runs `brew`: every
token in it is made up.

Granite is pinned by revision, in `Package.swift` and `Package.resolved`: `37777b7` (declared actions, with the door
that holds every answer to them; before it, `secrets`, the `signin` and `secret` interactions, `AgentHost.secret(_:)`).
An installer resolves the runner afresh, so a branch would build whatever Granite's main is that day.

**GitLab has had no live run.** `glab` is not installed on the Mac this was written on. Every `glab` command the agent
uses is one `glab`'s documentation gives, and every answer it parses is in the shape GitLab's API documentation
gives. It is tested against recorded answers and against a stand-in `glab` written from the same documentation, which
proves the agent and the stand-in agree with each other and with the documentation as read, not that GitLab agrees.
The first run against GitLab is a test: expect to correct flags and formats.

**No real sign-in has run.** `login` has never signed a real `gh` or `glab` in: a test that did would touch a real
account. What `gh auth login --web` prints with no terminal (the one-time code line, then "Open this URL to continue
in your web browser: …") is written from `gh`'s own source, its flags from the help recorded from `gh` 2.103.3, and
`gh auth status` from the stand-in's recording of it. The first real `login` is a test of those lines.

## The suite

```
swift test                                                       # every action over recorded answers, and the agent
GIT_BUILD=1 swift test --filter GitBuildTests                    # installed with Granite's AgentInstaller, called over the wire (gated)
GIT_STAND=<the stand folder> swift test --filter GitStandTests   # the real agent against stand-in gh and glab (gated)
GIT_LIVE=1 swift test --filter GitLiveTests                      # GitHub itself (gated: it makes a repository; see below)
```

What it pins:

- **Every outcome held to its declaration** (`HeldRun`): each run of GitCore's suite that is answered is held, as the
  agent's host holds its answer, to what its action declares: the action the call asked for or its moment's default,
  every key the action always gives, no key it does not, and only the kinds it makes. A table that drifts from the run
  fails the test that showed it, naming the key or the kind.
- **What an action is handed** (`ReadingTests`): a call read for an action's fields keeps those and no other (the
  person's words, the folder, the moment and the action always); an action requires only fields it reads, and the
  three that require one are `tag` and `release` (`tag`) and `rename` (`to`), whose refusals without them are pinned in
  the tag, release and guarded tests; only an action that acts makes anything; what a call with no action does in each
  moment; the keys an outcome holds, in the answer's order.
- **The moment**: with no action, where the folder stands in sourcing, in craft and with no phase; the route in
  strategizing; in test the remote's head against the local head and the head commit's runs. Every acting action is
  refused in sourcing and strategizing before anything runs, naming the plan step; every looking action is answered
  in every phase.
- **Status**: ahead and behind counted against the remote's head; a remote head the folder has not fetched; no
  remote; a remote the host lacks; a remote on another host; a remote that cannot be read said as a problem with the
  rest of what was read.
- **The owner**: the order of the rules; two candidates refused with both; a host narrowing them; a login's only
  owner; siblings read from the folders beside; a remote's address in every spelling; routes kept, read and forgotten.
- **Create**: private with no `--public` and no `--push`; public only when the call says so; the repositories beside
  the folder deciding the owner; two owners beside it refused with both, then done once `owner` says which; a kept
  route deciding the next folder; a name taken refused before anything is made; an owner the login cannot create
  under; a repository made whose push is refused answered as both halves, with nothing tried again; no commit; a
  folder's own remote; a create that does not read back refused.
- **Push**: read back against the local head; nothing sent when the remote has it; `-u` for a branch with no
  upstream; another branch refused; a forced push refused without the person's word and always
  `--force-with-lease` with it; a lease that does not hold; the ssh key refusal saying unlock the Mac and nothing
  changed to get around it; a rejected push never answered with force; a repository that is not there; a protected
  branch; a clean exit that does not read back; a push that does not answer; files not committed; the route kept.
- **Tag**: annotated or lightweight as the repository tags; a first tag; a tag that is out not moved, with the next
  names; a name the repository moves, moved with a lease on the object it named; the next build number where the
  repository numbers; a local tag on another commit; a read-back that fails; the release-script problem; the
  convention read from tags alone.
- **Release**: created from the tag that is there with its file, both read back, the file by name and size; the tag
  made and pushed first; an existing release updated; notes from a file; a file not whole or not there as a problem
  that stays owed; a missing file refused before anything; a repository with its own release script told so and
  nothing tagged; every kind of release script found.
- **Pull request**: the branch pushed first, then opened into the default branch and read back; the open one updated
  and not opened again; nothing to change; by number; one that is merged not changed; the default branch refused; no
  action that merges.
- **Runs**: listed newest first; a failed run with its failed step and the end of its log; one run watched to its
  end; not watched unless asked, and watched without asking in test; the watch limit said; a commit's runs with its
  checks and what another service reported; a run that has not shown up given a moment, only where the repository has
  runs; a long log cut on whole lines.
- **Looking**: who is signed in on each host with no token read; a missing CLI as a fact with its fix; an owner's
  repositories; pulls, releases, workflows, tags; a repository, a pull request, a release, a commit, a file and a
  folder; what is not there refused with where to look; secrets by name only.
- **Only on the person's words**: visibility, rename and delete each refused for asks that do not say the word and
  for no ask; done with the word and read back; the word read as a whole word, at a sentence's end too; a delete
  needing the repository named, by its whole name or a part no other repository of the owner shares; the scope
  refusal; a delete that still answers.
- **Workflow, settings, mirror**: a started run found as the one that was not there before; a run that does not show
  up as a problem; topics added and removed; settings that already read as asked; a mirror to the other host with
  `--all` and `--tags`, never `--mirror`, its heads read back.
- **Refusals**: a missing CLI (call `setup`, or `brew install gh`, `brew install glab`); no login (call `login`, or
  `gh auth login`, `glab auth login`); a host out of reach; a call that does not answer; every call carrying a time
  limit; git missing; a push failure read for what it is, case by case.
- **Setup**: an installed CLI read back by its version and nothing installed; an install with Homebrew read back,
  given an install's time; the folder's remote choosing `glab`, the call's `host` first; no Homebrew naming where
  each CLI can be had; an install that fails, one that does not read back on the PATH, one the network stopped.
- **Login**: a login read back and nothing started, the token never read; GitHub's sign-in started detached in the
  agent's own folder and answered at once with its page and code, the login still owed; a second `login` saying the
  same page and starting nothing; a later `login` reading the login back once the person finished, and forgetting the
  sign-in; `status` saying a waiting sign-in again (a host that needs the login a problem, not a refusal), reading one
  that ended back, and saying one that ended without a login; a token the host holds given on standard input alone
  (never an argument, a print, a dump or the outcome), a waiting page stopped for it; a refused token asked for again
  by name; GitLab signing in with its token on standard input, and asking for it by name with none; a sign-in that
  prints no page stopped and refused; one that ends at once said in its own words; one past its code's 15 minutes
  never signalled, and another started; a missing CLI saying call `setup`; no folder from the host, nothing kept;
  the page, code and user read from what the CLIs print. No `--git-protocol` given. After a login it made, on https,
  git's helpers read, `gh auth setup-git` run and read back (a run that fails or does not read back a `credential`
  problem, the login still `created`); a login already there, ssh and GitLab leaving git alone; git's helpers read
  for `gh`'s after the last empty one. `status` with a sign-in read back in a folder that is not a repository (or
  none) saying it with a `call` problem, waiting or ended; a sign-in kept when the CLI cannot be asked; while a turn
  gathers, a login git cannot push with yet kept, and finished by `login`.
- **Setup and login act**: both refused in sourcing and strategizing before anything runs, naming their plan step.
- **GitLab**: status, create with the remote added, a failed pipeline with its job's log, the states in one
  vocabulary, a merge request, a release, variable names asked for by name so no value leaves the server, visibility,
  a person's projects and a group's, a pipeline started, topics, a file and a folder.
- **The process door**: a tool found on the PATH it was given and nowhere else; output gathered; a missing tool; a
  tool that does not answer ended; every child told not to ask, its environment passed as it came; standard input
  closed, or holding the one thing given (read by the child, absent from the command's line, print and dump; a child
  that reads none of it harms nothing); a detached start that writes its log, runs where it was told, is handed no
  descriptor of ours (one held open without close-on-exec is checked), runs on after the start answered, and is
  stopped and waited for; recorded answers in order, longest key first.
- **The agent**: its record; the schema a model sees (26 fields, `action` a choice of 19, no field for a token);
  where it is available, what it requires, what it keeps and makes (`cli` and `login` among its kinds); the tokens it
  may be handed (`GH_TOKEN`, `GITLAB_TOKEN`, each with why and an https page); the guide's sentences, one paragraph; a
  call through the roster for each phase; an acting call's `did`, `made`, `expected` and kept route; a delete as
  `removed` and not owed; refusals crossing as their kind.
- **The declaration** (`GitActionsTests`): Granite's `AgentActionCheck` finds nothing in it; the 21 actions are
  `GitAction`'s 19 then `route` and `verify`, each with its effect, reads, requires, makes, gives and may-give read off
  `GitAction`, and the defaults `GitMoment.bare` chooses (status in sourcing and craft, route in strategizing, verify in
  test); `setup` alone knows `clis`, one row per host, each the CLI it installs; the core's keys (`GitAnswerKey`) are
  the answer's own `CodingKeys` and `output` exactly those, read whole (no stop); the fields an action reads are the
  input's own; `secrets` names `GH_TOKEN` and `GITLAB_TOKEN`; the line a host shows its model, word for word; no
  sentence of the summary, the guide or a field's note says a phase's default in prose. Through Granite's door
  (`AnyAgentPackage.perform`, which holds the answer): a bare call in each phase, `show`, a `create` and a `delete`
  keep the answer standard and their declaration; a `create` answer without its `remote` and with a key it does not
  give is refused in so many words; `tag`, `release` and `rename` without what they require are refused as `input`.
- **Login through the roster** (`GitSigninTests`, the stand-in `gh` and the real `ProcessRunner`): a `signin`
  interaction with the page and code that Granite's check passes, answered while the sign-in waits, which runs on
  after the call; the login read back by a later call once the person finished; a token the host holds reaching only
  the CLI's standard input (not its arguments, not the answer); GitLab's token asked for by name, the interaction
  carrying no key but a secret's own; after the page and after a token, `gh auth setup-git` writing `gh`'s helper
  into a git config of the test's own (`GIT_CONFIG_GLOBAL`), read back by the real git.

## The stand-ins

`GitStandTests` runs the real agent, with the real `ProcessRunner`, against stand-in `gh` and `glab`: scripts that
answer as the CLIs do over a state folder, with bare git repositories standing in for the hosts, so a push is a real
push and a run starts because a commit arrived. They live with Craft's parity work, not in this repository;
`GIT_STAND` names their folder. The `gh` stand-in's help is the real `gh`'s (222 pages recorded from `gh` 2.103.3) and
its output formats were read from `gh` against public repositories. The `glab` stand-in is written from `glab`'s
documentation alone. The stand-ins have 23 checks of their own.

The sign-in stand-in is this repository's own: `Tests/Fixtures/signin/gh`, a shell script over a state folder the
test names (`GIT_SIGNIN_STATE`). It answers `--version`, `config get git_protocol` (https), `auth status`,
`auth login --with-token` (reading the token on standard input), `auth login --web`, which prints a one-time code and
a page as `gh` does with no terminal, then waits until the test says the person entered it (at most 30 seconds) and
signs in, and `auth setup-git`, which writes its helper as `gh` does into the file `GIT_CONFIG_GLOBAL` names and
refuses when none is named, so no test touches a person's git config. It writes every command line it was given, so
a test reads that no token was an argument.

What the stand run pins: the stand-ins are the tools found on the PATH; a new project beside two repositories of one
organization is routed to that organization, refused in strategizing, then created private, pushed and read back,
with its route kept; a pushed commit's failing run is watched to its end and its log answered, then fixed and
passing; a tag by the repository's convention, a taken tag refused, a release with a file read back by size; a pull
request opened and updated; visibility refused without the person's words and done with them; and the same flow
through the `glab` stand-in. The three flows that act also check that the agent asked the stand-ins nothing they do not
answer.

## What a person's own sessions asked for

The actions were chosen from the commands found in Claude Code sessions on one Mac. Counts only, since the sessions
are private: 1,953 commands in 176 shapes. 445 of them (27 shapes) are left out as not this agent's (bringing commits
into a folder: fetch, pull, clone). Of the other 1,508, the agent's actions reproduce 1,464 (97%), in 116 shapes; 44
commands in 33 shapes are not reproduced.

## Runs on this Mac

### The suite

*2026-12-06 · declared actions*: `taskpolicy -b swift test` passed: 247 tests, 7 of them gated and skipped
(GitCoreTests 219, GitAgentTests 28). Every answered run in GitCoreTests is now held to its action's declaration
(`HeldRun`); changing one table on purpose (`push` giving `remote`, `release` making no `tag`) failed the seven tests
that showed it, naming the key and the kind, and was put back.

*2026-12-06 · git's credential helper after a login, and `status` beside a folder that is not a repository*:
`swift test` passed: 236 tests, 7 of them gated and skipped (GitCoreTests 214, GitAgentTests 22).

*2026-12-06 · recorded answers and the sign-in stand-in*: `swift test` passed: 231 tests, 7 of them gated and skipped
(GitCoreTests 209, GitAgentTests 22).

*2026-12-05 · recorded answers*: `swift test` passed: 198 tests, 7 of them gated and skipped.

### Gated suites

*2026-12-06 · declared actions*: `GIT_BUILD=1 taskpolicy -b swift test --filter GitBuildTests` passed (331 s at
background priority, beside other release builds): everything below, and the entry now carries the 21 actions, `clis`
and `output`, in which Granite's `AgentActionCheck` finds nothing. Through a package described from that entry, as a
host holds an installed runner, a bare call in sourcing, strategizing and test answered `status`, `route` and
`verify`, each held at the host's door, and `tag` with no tag was refused there as `input`.

*2026-12-06 · declared actions, through the runner on stand-ins*: a runner written as Granite's `AgentInstaller`
writes it (its manifest, `AgentServer.main()`), over a copy of the package, built in release in a scratch folder: no
shelf, no model. Its `--describe` entry carries the 21 actions, `clis`, the 24 keys of `output` and `GH_TOKEN` and
`GITLAB_TOKEN`, with no declaration problem. A host made it a described package from that entry, as Craft's roster
does (`rosterEntry`), and called it over the wire through that package's door, where Granite holds each answer
again. On recorded answers (`Tests/Fixtures/git`): a bare call in each phase did that phase's default; the route gave
its folder, convention and owner; `show` looked while a plan was written; `create` while a plan was written came back
refused as `call`, naming its plan step; `tag` with no tag was refused as `input` with no runner started; `create` in
craft gave its `did` and `remote` and wrote nothing in the project. On the sign-in stand-in `gh`: `setup` answered the
CLI its `clis` row names (`gh`), and `login` signed in with a made-up `GH_TOKEN` the host held, which no answer
carried. The line a host shows its model is 1,301 characters (172 words); the whole declaration said where the agent
is used is 2,497. `Schema/` was written from that described package by Craft's `AgentSchemaFiles`, the code
`craft agents schema` runs: the `action` and `tag` notes changed, nothing else.

*2026-12-06 · declared actions*: `GIT_STAND` passed: 5 tests, 107 s at background priority. Each action now reads
only the fields it declares, and the five flows on the stand-ins answered as before.

*2026-12-06 · git's credential helper*: `GIT_BUILD=1` passed (222 s at background priority): the same flow, with
git's config pointed at a file of the test's own (`GIT_CONFIG_GLOBAL`), so the stand-in's `auth setup-git` after each
login wrote there and nowhere else.

*2026-12-06*: `GIT_BUILD=1` passed (330 s at background priority, the release build cold, while a GPU benchmark ran):
everything below from 2026-12-05, and then `login` over the wire against the sign-in stand-in. A `GH_TOKEN` handed in
the host's offer crossed on the runner's standard input and reached the stand-in's, in no argument and in nothing
that crossed back. With no token, the sign-in page and code were answered while the stand-in still waited, and the
stand-in ran on after the runner had ended. Once the person was said to have entered the code, a third call read the
login back as `created`.

*2026-12-06*: `GIT_STAND` passed: 5 tests, 101 s at background priority. The flows are unchanged: no sign-in is kept
there, so `status` reads none back.

*2026-12-05*: `GIT_BUILD=1` passed (20 s with the build's products already cached): a release build of the runner,
`--describe` answering `git` with its four phases, `internet` and one lane; a call handed `strategizing` answering
the route; a `create` over the wire answering what it did and keeping its route in the folder the host gave it, with
nothing written in the project; a refusal crossing as `call`.

*2026-12-05*: `GIT_STAND` passed: 5 tests, 18 s.

*2026-12-05*: `GIT_LIVE=1` passed once (20 s). It made one PRIVATE repository named `craft-parity-<stamp>` under
the person `gh` is signed in as, pushed one commit, read both back (the remote's head is the local head, the
repository answers private), was refused a second create, and printed the repository's name and the command that
deletes it. It deleted nothing. Seen on GitHub itself in that run: `owners`, `create`, `push` and the read-back.
Everything else is known from `gh`'s help, its formats read from public repositories, and the stand-in built from
them. GitLab has never been run against GitLab.

Setup: macOS 27, Swift 6.4.2, `gh` 2.103.3, no `glab`. Granite `e815472` from 2026-12-06 on, `37777b7` from the
declared actions.
