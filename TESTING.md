# Testing GitAgent

How `git` is tested: its own suite over recorded answers, a gated install of a real runner, a gated run against
stand-in CLIs, and a gated live run that is written and has not been run. The suite never reaches a host: every `gh`,
`glab` and `git` answer in it is recorded, with made-up names (`mara`, `tidewater`, `quill-press`, `tidegauge`).

**GitLab has had no live run.** `glab` is not installed on the Mac this was written on. Every `glab` command the agent
uses is one `glab`'s documentation gives, and every answer it parses is in the shape GitLab's API documentation
gives. It is tested against recorded answers and against a stand-in `glab` written from the same documentation, which
proves the agent and the stand-in agree with each other and with the documentation as read, not that GitLab agrees.
The first run against GitLab is a test: expect to correct flags and formats.

## The suite

```
swift test                                                       # every action over recorded answers, and the agent
GIT_BUILD=1 swift test --filter GitBuildTests                    # installed with Granite's AgentInstaller, called over the wire (gated)
GIT_STAND=<the stand folder> swift test --filter GitStandTests   # the real agent against stand-in gh and glab (gated)
GIT_LIVE=1 swift test --filter GitLiveTests                      # GitHub itself (gated: it makes a repository; see below)
```

What it pins:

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
- **Refusals**: a missing CLI (`brew install gh`, `brew install glab`); no login; a host out of reach; a call that
  does not answer; every call carrying a time limit; git missing; a push failure read for what it is, case by case.
- **GitLab**: status, create with the remote added, a failed pipeline with its job's log, the states in one
  vocabulary, a merge request, a release, variable names asked for by name so no value leaves the server, visibility,
  a person's projects and a group's, a pipeline started, topics, a file and a folder.
- **The process door**: a tool found on the PATH it was given and nowhere else; output gathered; a missing tool; a
  tool that does not answer ended; every child told not to ask, its environment passed as it came; standard input
  closed; recorded answers in order, longest key first.
- **The agent**: its record; the schema a model sees (26 fields, `action` a choice of 17, no field for a token);
  where it is available, what it requires, what it keeps and makes; the guide's sentences, one paragraph; a call
  through the roster for each phase; an acting call's `did`, `made`, `expected` and kept route; a delete as `removed`
  and not owed; refusals crossing as their kind.

## The stand-ins

`GitStandTests` runs the real agent, with the real `ProcessRunner`, against stand-in `gh` and `glab`: scripts that
answer as the CLIs do over a state folder, with bare git repositories standing in for the hosts, so a push is a real
push and a run starts because a commit arrived. They live with Craft's parity work, not in this repository;
`GIT_STAND` names their folder. The `gh` stand-in's help is the real `gh`'s (222 pages recorded from `gh` 2.103.3) and
its output formats were read from `gh` against public repositories. The `glab` stand-in is written from `glab`'s
documentation alone. The stand-ins have 23 checks of their own.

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

*2026-12-05 · recorded answers*: `swift test` passed: 198 tests, 7 of them gated and skipped.

### Gated suites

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

Setup: macOS 27, Swift 6.4.2, `gh` 2.103.3, no `glab`.
