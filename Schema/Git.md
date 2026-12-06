# craft-agent/1 · git

The repository this project lives in on GitHub or GitLab, in any phase: where the folder stands, the route a plan needs, and the work itself (create, push, tag, release, pull request, workflow, settings, mirror) through the host's own CLI, each thing read back before it is said to be done; it installs that CLI and signs it in too.

git's copy of Craft's agent standard (`craft-agent/1`, Craft's `Schema/Agent.md`), written by
`craft agents schema git` from its record. Everything above **Changes** is written again each time; Changes is
git's own log.

| File | What it holds |
| --- | --- |
| [`git.input.schema.json`](git.input.schema.json) | What it takes, as JSON Schema |
| [`git.answer.schema.json`](git.answer.schema.json) | What it answers: `granite-answer/1` with its own kinds |

## What it takes

| Field | Required | What it is |
| --- | --- | --- |
| `action` | no | what is asked; left out, the phase's default. On this Mac: `setup` (installs `gh` or `glab`) and `login` (signs it in). Only on the person's own words: `visibility`, `rename`, `delete` |
| `host` | no | `github` or `gitlab`, and for `setup` and `login` which CLI; left out, the folder's remote says, and a folder with none goes to GitHub |
| `owner` | no | the person or organization the repository is under; give it when the answer asked which, or to look at a repository that is not the folder's |
| `name` | no | the repository's name, or `owner/name`; for `create`, a name other than the folder's own |
| `description` | no | the repository's one-line description, for `create` and `settings` |
| `public` | no | true makes a new repository public; left out, `create` makes it private |
| `visibility` | no | for `visibility`: `public`, `private` or `internal`; done only when the person's own words say it |
| `to` | no | for `rename`, the new name; for `mirror`, the `owner/name` on the other host |
| `branch` | no | a branch: for `pr`, the branch it comes from; for `workflow`, `runs` and `show` with `path`, the branch read; `push` always sends the branch the folder is on |
| `base` | no | for `pr`, the branch it goes into; left out, the default branch |
| `force` | no | true forces a `push`, always with a lease, and only when the person's own words say force |
| `tag` | no | the tag, as this repository writes its tags (`v1.2.0`): for `tag` and `release`, and for `show` to read a release; `list` with `what: tags` says how they are written and the next |
| `title` | no | a pull request's or a release's title; for `tag`, the tag's message |
| `body` | no | a pull request's body or a release's notes, as text |
| `notes` | no | a file in the project that holds the pull request's body or the release's notes, instead of `body` |
| `files` | no | files a `release` carries, relative to the project's folder |
| `number` | no | a pull request's number: to `show` it, to read its `history`, or for `pr` to update it |
| `workflow` | no | a workflow, by its file (`ci.yml`) or its name: for `workflow`, and to narrow `runs` |
| `run` | no | a run's id, for `runs`: that run, its jobs, and the end of its log when it failed |
| `commit` | no | a commit: for `runs`, its runs and checks; for `show`, the commit itself |
| `path` | no | for `show`, a file or a folder of the repository, read from the host |
| `watch` | no | true follows a run to its end before answering (`runs`, `workflow`), within a time limit; while the work is checked it is on without being asked |
| `what` | no | for `list`: `repositories` (an owner's), `pulls`, `releases`, `tags` or `workflows` (the repository's); left out, repositories |
| `limit` | no | how many items a list answers: 20 when left out, at most 100 |
| `topics` | no | for `settings`: the repository's topics, all of them; ones it has and the list lacks are removed |
| `homepage` | no | the repository's homepage address, for `create` and `settings` (GitHub only) |
| `url` | no | for `history`: a pull request's link on github.com, with any tail or `#…` it carries, or `owner/name#7` |
| `into` | no | for `history`: an absolute folder outside the project's, where the pull request's commits and GitHub's records are written; left out, git's own folder |

`directory` is filled by Craft with the project folder. The person's request and the host's model are offered
beside the call, never in it.

## What it keeps

The routes it has used (which owner each project's repository went under), a sign-in it started while the person finishes it, and the pull requests `history` read when the call named no folder of its own, on this Mac only (`keeps`): in the folder Craft keeps for it,
`~/.rao/apps/craft/agent-support/GitAgent/`, handed over as `host.support` and kept across calls, updates, rebuilds
and removal.

## Where it is available

Craft's model may call it on its own choice in: `sourcing`, `strategizing`, `craft`, `test` (`phases`). The person's `$git`
runs it in a question whatever it lists. Each call is handed the phase it was made in (`host.phase`), and does
what matters there.
A call made in `sourcing` or `strategizing` changes nothing: no file in the project's folder, nothing outside this Mac.

It requires the internet (`internet`) (`requires`): while that does not hold, Craft leaves it out of the turn
and tells a call to it why.

## What it makes

| Kind | What | Into | Never |
| --- | --- | --- | --- |
| `repository` | a repository on GitHub or GitLab for the project: created private unless asked public, renamed or deleted on the person's word |  | public by default; never renamed or deleted without the person's own words |
| `push` | the branch the folder is on, pushed to its remote and read back |  | a new branch or a pull request nobody asked for; never forced without the person's word, and then only with a lease |
| `tag` | a tag on the head commit, written the way the repository's tags are, pushed |  | moves a tag that is out, unless the repository itself moves that name |
| `release` | a release for a tag, with its notes |  | by hand in a repository that has its own release script |
| `asset` | a file a release carries, uploaded and read back by name and size |  |  |
| `pr` | a pull request (GitLab: a merge request) opened from a branch, or the open one updated |  | merges one |
| `run` | a workflow run (GitLab: a pipeline) started by hand |  |  |
| `settings` | a repository's description, homepage, topics, and on the person's word its visibility |  |  |
| `mirror` | the repository's branches and tags copied to the other host |  |  |
| `cli` | the host's CLI (`gh`, `glab`) installed on this Mac with Homebrew, read back by its version |  | installed another way than the line a refusal names |
| `login` | the host's CLI signed in: through its own sign-in page the person finishes, or a token the host holds; read back by the CLI's own status, and on GitHub over https made git's credential helper |  | a token in an argument, an answer, a note or a file |

## What it answers

A `granite-answer/1` answer (Granite's `Schema/GraniteAgent.md` §4.2): `paths`, `made` against `expected` by kind and
name, `problems` for what it could only do in part, `payloads` for files that keep a standard of their own,
`interactions` for what it asks a client to do with its files (`preview`: Canvas, in Craft), and its own keys beside
them. Craft measures each call by what it made of what it expected.

## How it refuses

With an `AgentRefusal`: a kind and reasons, each with its fix. `input` and `call` are the call's to correct; `build`,
`device`, `reach`, `model` and `host` what stood in the way; `answer` and `parse` its own bug.

## Changes

Each change made to make this agent more precise, dated, with the regime run that measured it and what it
made of what it was asked before and after (`TESTING.md`). Newest first.

### 2026-12-06 · `history`: a pull request's whole record from GitHub, in any state, read into a folder of the caller's

A new look, available in every phase. `history` reads a pull request named by its link (`url`: any form of `https://github.com/<owner>/<name>/pull/<number>`, its tail and fragment kept, or `owner/name#7`), whose repository need not be the folder's, or by `number` of the folder's GitHub remote, in any state: open, a draft, closed without merge, merged by any method, its head branch or fork deleted, force-pushed. It fetches `refs/pull/N/head` (never GitHub's trial merge, `refs/pull/N/merge`), the base branch, and every other commit the record names by its sha into a bare repository under `into` (`<into>/<owner>/<name>.git`), and writes GitHub's records beside it as canonical JSON, every page (REST: the pull request, its commits, files, reviews, review comments and issue comments, each commit's checks; GraphQL: the body's revisions, the timeline, the review threads, every edited comment's revisions), replaced whole by each read. It answers a manifest (`history`, `git-history/1`): the pull request, the store and its refs, each record's file with its count, its pages and whether it is whole, what GitHub's git no longer serves (said by sha, and read from REST where GitHub still has it), how it merged (merge, squash, rebase, read from the store), and GitHub's rate limits. It reads with gh's own login first, then a GH_TOKEN the host holds (in the environment of the one `gh` or `git` child that reads with it, never an argument or a file), then with no login for a public repository (through `curl`, without the GraphQL records, which it says). A repository no reader can see is answered with the sign-in `login` gives, never refused: gh's own sign-in page while gh is signed out, or GH_TOKEN asked for by name when gh's login or a held token cannot see it, so the person signs in and the same call reads it. `into` must be absolute and outside the project's folder (read through symlinks); left out, the agent's own folder. No credential is stored in `into`, gh's login and git's config are left as they are, and nothing changes on GitHub. The answer gains `history`; the input gains `url` and `into`.

Measured: not yet in Craft. Against recorded GitHub answers with made-up people and a fixture origin built with real git (every reader of the probe and every sign-in case, every page of every record, the records swapped whole and kept on a refusal part way, the fetches by ref and by sha, a force-pushed head GitHub no longer serves, a closed pull request whose branch is gone, a squash merge, SAML, the rate limit, a page and a fetch that never answer, no token in any line, answer or file), the four merge kinds on real commits, the link table both parsers share, and through the door with the stand-in `gh` signing in and then reading as that login (`TESTING.md`).

### 2026-12-06 · each action declared from the run's own tables

git declares its actions as Granite's `granite-agent/1` lets an agent: the 19 a call names, then `route` and `verify`, which a call with no action does while a plan is written and while the work is checked. Each says whether it looks or acts, the fields it reads and requires, the kinds it makes, the keys its answer always gives and may give, and the phases it is the default in (`status` in sourcing and craft). `setup` knows one table, `clis`: github's CLI is `gh`, gitlab's `glab`. Every value is read off a table the run uses (`GitAction`, `GitMoment.bare`, `GitHost`), and the run now hands each action only the fields it declares it reads. The answer's `action` is the standard's own key, and the runner and its host hold every answer to the declaration. `tag` and `release` require `tag`, and `rename` requires `to`: a call without one is refused as `input` before a runner starts, so the `tag` note now says `list` with `what: tags` reads how tags are written and the next. The `action` note and the guide no longer say in prose which phase does which; the declaration says it.

Measured: not yet in Craft (the spec line that shows a declaration is Craft's to build). Every answered run of the core's suite held to its action's keys and kinds; a look and an act held at Granite's door; the built runner described with no declaration problem and called over the wire through a described package on recorded answers and the sign-in stand-in (`TESTING.md`).

### 2026-12-06 · a login it made is one git pushes with, and `status` says a sign-in whatever the folder is

`login` no longer gives `gh auth login --web` a `--git-protocol`: with no terminal gh asks nothing without it, and given, it wrote over the person's own `git_protocol` (an ssh setting turned to https, so the next `create` wrote an https remote). With no terminal gh's login also leaves git without a credential for https, so after a login read back as `created` (the page or a token), when gh's protocol is https and git's helpers for github.com do not name gh's, it runs `gh auth setup-git --hostname github.com` and reads git's config back; a run that fails or does not read back is a new `credential` problem beside the login. A login already there, ssh and GitLab leave git as it is. `status` forgets an ended sign-in only once the CLI's status was read, sets git's helper as `login` does when the call may change something, and while a turn gathers or plans keeps a login git cannot push with yet for the `login` in the plan. With a sign-in read back, a folder that is not a repository (or none) is a `call` problem beside it, not a refusal that lost the login.

Measured: not yet in Craft. Against recorded answers (a `status` in a folder with no `git init` still saying the login read back, a sign-in kept when the CLI cannot be asked, `gh auth setup-git` read back or said as a problem, ssh left alone, a login kept while a turn gathers and finished by `login`) and the stand-in `gh`, whose `auth setup-git` writes a git config of the test's own.

### 2026-12-06 · `setup` and `login`: it installs its CLI and signs it in

Two actions on this Mac, both acting, so refused as `call` in sourcing and strategizing with the plan step they belong in. `setup` installs the host's CLI with the line the `device` refusal names (`brew install gh`, `brew install glab`) and reads it back by `--version` (`cli`); an installed CLI is `unchanged` and nothing is installed. `login` reads the CLI's own status first (`gh auth status --active --hostname github.com`, `glab auth status --hostname gitlab.com`); a login is `unchanged`. On GitHub with no token, it starts `gh auth login --web --hostname github.com --git-protocol https` detached in its own folder, reads the page and the one-time code it prints, and answers at once with a `signin` interaction; the login stays in `expected` with a `signin` problem until a later `login` or `status` reads it back (`created`). With a token the host holds (`GH_TOKEN`, `GITLAB_TOKEN`, declared in `secrets`), it runs the CLI's token login (`gh auth login --with-token`, `glab auth login --stdin`) with the token on its standard input alone; on GitLab with none, or a token the host refused, it answers a `secret` interaction naming the token, what it is for and where to make one. The `device` and `reach` refusals now say "call `setup`" and "call `login`" beside the terminal line. The answer gains `signin` (where the login stands), `cli` and `interactions`; `made` and `expected` gain the kinds `cli` and `login`.

Measured: not yet in Craft. Against recorded answers and a stand-in `gh` that prints a code and a page and waits (`TESTING.md`), and over the wire through the installed runner: the page answered while the sign-in still waits, the login read back after it ends, a token reaching the CLI's standard input and no argument or answer.

### 2026-12-05 · the first version: one tool for a project's repository, in every phase

git answers `granite-answer/1` with no file (`paths: []`). One tool: an `action` and its fields, every one optional. It lists all four phases (`phases`) and that it needs the internet (`requires`), and reads the phase a call was made in from the host: with no `action`, where the folder stands while a turn gathers and while it works (`folder`, `remote`, `checks`), the `route` a plan needs while one is written (which owner and `why`, whether the name is free, the repository's `conventions`, and `needsWord`), and while the work is checked, the remote's head against the local head with the head commit's runs watched to their end and a failed run's `log`. An action that changes something is refused as `call` in sourcing and strategizing, naming the plan step it belongs in.

Everything goes through the host's own CLI (`gh`, `glab`) found on the PATH, with the CLI's own login and a time limit on every call; there is no field for a token. Everything done is read back before it is said: `did` lists each thing with its `state` (`created`, `updated`, `unchanged`, `deleted`) and `checked`, the read that showed it. `made` lists the same things by kind with no `path`, in the state `unchanged` (or `removed` for a repository deleted): the standard's `written` and `rewritten` each name a file on this Mac, and what git makes is on a host. A state for a thing made outside the machine is asked of Granite; until it has one, `did` carries what happened.

Who can see a repository, its name, its deletion and a forced push are done only when the person's own words (`host.ask`) say so; a forced push is always `--force-with-lease`. A new repository is private unless the call says `public: true`. The owner of a new repository is read in order from the call, the folder's own remote, the routes kept (`keeps`) and the repositories beside the folder; two candidates are refused as `call` with both.

GitLab goes through `glab` with the same actions. It was written from `glab`'s and GitLab's documentation and has never run against GitLab (`TESTING.md`).

Measured: not yet in Craft; the first regime chain on the second set of goldens is the first measure. Against the stand-in `gh` and `glab` (`TESTING.md`), a new folder beside two repositories of one organization is routed to that organization, created private, pushed and read back, and a failing run's log is answered while the work is checked.
