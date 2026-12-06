# GitAgent reference

How the `git` agent is found, what a call takes and answers, each action step by step, the commands it runs on each
host, and how to test it. What it is for is in the [README](../README.md); the agent standard it follows is in
[Schema/Git.md](../Schema/Git.md). The machinery is a library of its own, `GitCore` (no Granite), so it can be lifted
into anything else.

## How an app finds it

GitAgent is a `GraniteAgentPackage`, and it carries a record in its binary:

```swift
@used @section("__DATA_CONST,__granite")
let gitRecord: GraniteRoster.Record = { GraniteRoster.record(GitAgent.self) }
```

In [Craft](https://github.com/riteshpakala/Craft), install it with `craft agents add <this folder>`, then ask about the
project's repository or say `$git`:

```
Put this project on GitHub.
$git why did the last run fail?
```

The model writes `{"action": "create"}` or `{"action": "runs"}`, or nothing at all (`{}`) and lets the phase choose.
The folder, the person's ask, the phase and the tokens the host holds for it ride the host's offer, never the call.

## Where it is available, what it needs, what it keeps

```swift
public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
public static let requires: [AgentRequirement] = [.internet]
public static let keeps: String? = "the routes it has used (which owner each project's repository went under), a sign-in it started while the person finishes it, and the pull requests `history` read when the call named no folder of its own, on this Mac only"
public static let secrets: [AgentSecret] = GitHost.allCases.map(secret)   // GH_TOKEN, GITLAB_TOKEN
public static let lanes: Int? = 1
```

- **Every phase, and it reads which.** The host says which phase the call was made in (`context.host.phase`, never a
  field of the call). A call with no `action` gets what that moment needs:

| Called in | What matters then | The answer (`action` in the answer) |
|---|---|---|
| sourcing | Where the project is | `status`: `folder`, `remote`, `checks` |
| strategizing | What the plan's steps must say | `route`: which owner and `why`, whether it `exists`, whether the name is free, `conventions`, `releaseScript`, `needsWord` |
| craft | Where the work stands | `status`, as in sourcing |
| test | Whether what was pushed is what is here, and whether it passed | `verify`: the remote's head against the local head, the head commit's `runs` watched to their end, `checks`, and a failed run's `log` |
| none (a script, the runner) | | `status` |

- **In sourcing and strategizing it changes nothing.** It lists those phases, which is a promise. An action that
  changes something (`create`, `push`, `tag`, `release`, `pr`, `workflow`, `settings`, `mirror`, `setup`, `login`,
  `visibility`, `rename`, `delete`) is refused there as `call`, before anything runs, and the refusal names the plan
  step it belongs in. Called with no phase, it does as asked.
- **The internet.** A host that reads `requires` leaves it out of a turn while the machine is offline.
- **One call at a time** (`lanes`): two calls in one folder would race for its git.
- **What it keeps.** In the folder the host gives it (`context.host.support`): `routes.json`,
  `{"routes": [{"folder", "host", "owner", "name", "at"}]}`, a route kept after a create or a push that was read back
  and forgotten when its repository is deleted or renamed; and while a sign-in waits on the person,
  `signin/github.json` (`{"host", "pid", "url", "code", "started"}`) beside `signin/github.log`, what the CLI's
  sign-in prints, both forgotten once the login is read back; and a `history` call that named no `into` writes there,
  under `history/` (below). With no folder from the host, nothing is kept: a sign-in still runs, its log in a
  temporary folder, and a later call does not find it, and `history` asks for `into`.
- **The tokens it may be handed** (`secrets`): `GH_TOKEN` (a classic personal access token with `repo`, `read:org`,
  `gist` and `workflow`, made at `https://github.com/settings/tokens/new?scopes=repo,read:org,gist,workflow&description=gh`)
  and `GITLAB_TOKEN` (`api` and `write_repository`, made at
  `https://gitlab.com/-/user_settings/personal_access_tokens?name=glab&scopes=api,write_repository`). The host hands
  a call the ones it holds (`context.host.secret(_:)`); `login` signs the CLI in with one, and `history` reads with a
  held `GH_TOKEN` (below).

## What a call takes

One tool. Every field is optional.

| Field | For | What it is |
|---|---|---|
| `action` | | what is asked; left out, the phase's default |
| `host` | any | `github` or `gitlab`, and for `setup` and `login` which CLI; left out, the folder's remote says, and a folder with none goes to GitHub |
| `owner`, `name` | any | the repository, when it is not the folder's; `name` may be `owner/name`. For `create`: the owner to go under, a name other than the folder's |
| `description`, `homepage`, `topics` | `create`, `settings` | the repository's own words. `topics` is the whole list |
| `public` | `create`, `mirror` | `true` makes the new repository public; left out, private |
| `visibility` | `visibility` | `public`, `private` or `internal` |
| `to` | `rename`, `mirror` | the new name; the `owner/name` on the other host |
| `branch` | `pr`, `workflow`, `runs`, `show`, `list` | the branch a pull request comes from, a workflow runs on, runs are of, a file is read at |
| `base` | `pr` | the branch it goes into; left out, the default branch |
| `force` | `push` | `true` forces, with a lease, on the person's word |
| `tag` | `tag`, `release`, `show` | the tag |
| `title`, `body`, `notes` | `pr`, `release`, `tag` | the title; the body or notes as text, or `notes`, a file in the project that holds them. For `tag`, `title` is the tag's message |
| `files` | `release` | files the release carries, relative to the project's folder |
| `number` | `show`, `pr`, `history` | a pull request's number |
| `workflow` | `workflow`, `runs` | a workflow by its file or its name |
| `run`, `commit`, `watch` | `runs`, `show` | one run by id; a commit's runs and checks; `watch: true` follows a run to its end |
| `path` | `show` | a file or folder of the repository, read from the host |
| `what`, `limit` | `list` | `repositories`, `pulls`, `releases`, `tags`, `workflows`; how many (20, at most 100) |
| `url` | `history` | a pull request's link on github.com, in any of the forms below, its tail and fragment kept; or `owner/name#7` |
| `into` | `history` | an absolute folder outside the project's, where its commits and records are written; left out, the agent's own folder |

Each action is handed only the fields it reads (`GitAction.reads`, below): the run leaves every other field out
before the action runs (`GitRequest.reading`), so what it declares it reads is what it is given. Three actions require a
field: `tag` and `release` a `tag`, `rename` a `to`. A call that names one of them without it is refused as `input` at
Granite's door, before a runner starts; the run refuses the same call itself, with the tags the repository has and the
next one, for a host that calls it some other way. `list` with `what: tags` says how the repository writes its tags.

There is no field for a token, a password or a key, and there never will be: the CLI's own login is the login. A
token reaches the agent only beside the call, from the host, by a name it declares (`secrets`), and goes only to the
CLI's standard input, or for `history` to the environment of the one `gh` or `git` child that reads with it
(`GH_TOKEN`).

## What it declares

Granite's `actions` and `references` (`granite-agent/1`), read off the run's own tables (`GitActions`): the action enum
the run switches on (`GitAction`: whether it acts, the fields it reads and requires, the keys its answer gives, the
kinds it makes), and the moment each is the default in (`GitMoment.bare`), with the two reads only a phase asks for,
`route` and `verify`. A host shows them to its model as data; the runner and the host hold every answer to them, and an
answer that breaks them is refused as `answer`. Every outcome in GitCore's own suite is held to the same tables
(`HeldRun`), so a table that drifts from the run fails there first.

| Action | Effect | Default in | Reads | Requires | Makes | Gives | May give |
|---|---|---|---|---|---|---|---|
| `status` | looks | sourcing, craft | no field | | | | `host`, `repository`, `folder`, `remote`, `checks`, `signin` |
| `owners` | looks | | `host` | | | `owners` | `host` |
| `list` | looks | | `host`, `owner`, `name`, `branch`, `what`, `limit` | | | | `host`, `repository`, `repositories`, `pulls`, `releases`, `tags`, `convention`, `workflows` |
| `show` | looks | | `host`, `owner`, `name`, `branch`, `tag`, `number`, `commit`, `path` | | | `host`, `repository` | `remote`, `checks`, `pull`, `release`, `file`, `commit` |
| `runs` | looks | | `host`, `owner`, `name`, `branch`, `workflow`, `run`, `commit`, `watch`, `limit` | | | `host`, `repository` | `checks`, `runs`, `run`, `log` |
| `secrets` | looks | | `host`, `owner`, `name` | | | `host`, `repository`, `secrets` | |
| `history` | looks | | `host`, `owner`, `name`, `number`, `url`, `into` | | | `host`, `repository`, `history` | `signin` (no reader could see it) |
| `create` | acts | | `host`, `owner`, `name`, `description`, `public`, `visibility`, `homepage` | | repository, push | `host`, `repository`, `remote`, `did` | |
| `push` | acts | | `branch`, `force` | | push | `host`, `repository`, `did` | |
| `tag` | acts | | `tag`, `title` | `tag` | tag | `host`, `repository`, `convention`, `did` | |
| `release` | acts | | `tag`, `title`, `body`, `notes`, `files` | `tag` | tag, release, asset | `host`, `repository`, `release`, `did` | `convention` (a tag made first) |
| `pr` | acts | | `branch`, `base`, `title`, `body`, `notes`, `number` | | push, pr | `host`, `repository`, `pull`, `did` | |
| `workflow` | acts | | `host`, `owner`, `name`, `branch`, `workflow`, `watch` | | run | `host`, `repository` | `run`, `log`, `did` (a run that had not shown up yet) |
| `settings` | acts | | `host`, `owner`, `name`, `description`, `topics`, `homepage` | | settings | `host`, `repository`, `remote`, `did` | |
| `mirror` | acts | | `host`, `owner`, `name`, `description`, `public`, `visibility`, `to` | | repository, mirror | `host`, `repository`, `did` | |
| `setup` | acts | | `host` | | cli | `host`, `cli`, `did` | |
| `login` | acts | | `host` | | login | `host`, `signin` | `did` (a sign-in waiting, or a token asked for, did nothing yet) |
| `visibility` | acts | | `host`, `owner`, `name`, `public`, `visibility` | | settings | `host`, `repository`, `remote`, `did` | |
| `rename` | acts | | `host`, `owner`, `name`, `to` | `to` | repository | `host`, `repository`, `did` | |
| `delete` | acts | | `host`, `owner`, `name` | | repository | `host`, `repository`, `did` | |
| `route` | looks | strategizing, and only then | `host`, `owner`, `name`, `public`, `visibility` | | | `folder`, `convention` | `host`, `repository`, `remote`, `route` |
| `verify` | looks | test, and only then | no field | | | `folder` | `host`, `repository`, `remote`, `checks`, `runs`, `run`, `log` |

`setup` knows one table, `clis`, read from `host`, by host: `github` sets `cli` tool `gh`, `gitlab` sets `cli` tool
`glab`. The rows are `GitHost`, the table every call reaches its host's CLI through.

The line a host shows its model, as `AgentActionStatement.line` renders it (1,360 characters, 179 words):

```
Actions, by `action` (left out, the phase's default): status (looks; default in sourcing, craft; gives host?, repository?, folder?, remote?, checks?, signin?); owners (looks; gives owners, host?); list (looks; gives host?, repository?, repositories?, pulls?, releases?, tags?, convention?, workflows?); show (looks; gives host, repository, remote?, checks?, pull?, release?, file?, commit?); runs (looks; gives host, repository, checks?, runs?, run?, log?); secrets (looks; gives host, repository, secrets); history (looks; gives host, repository, history, signin?); create, settings, visibility (acts; gives host, repository, remote, did); push, mirror, delete (acts; gives host, repository, did); tag(tag) (acts; gives host, repository, convention, did); release(tag) (acts; gives host, repository, release, did, convention?); pr (acts; gives host, repository, pull, did); workflow (acts; gives host, repository, run?, log?, did?); setup (acts; gives host, cli, did); login (acts; gives host, signin, did?); rename(to) (acts; gives host, repository, did); route (looks; only as the default in strategizing; gives folder, convention, host?, repository?, remote?, route?); verify (looks; only as the default in test; gives folder, host?, repository?, remote?, checks?, runs?, run?, log?). Knows clis by host, read from `host`, setting cli tool: github, gitlab.
```

## The actions

### To look

| Action | What it answers |
|---|---|
| `status` | `folder` (branch, head, subject, origin as the folder writes it, `uncommitted`, `remoteHead`, `inStep`, `ahead`, `behind`), `remote` (the repository as the host says it), `checks` (the head commit's, when it is pushed; else the remote head's) |
| `owners` | `owners`: per host, who is signed in and the organizations (GitLab: groups) a repository can go under. A host whose CLI is missing or signed out is a fact with its fix, unless it was the only host asked |
| `list` | `repositories` of an owner; or the repository's `pulls`, `releases`, `workflows`; or `tags` (the folder's and the remote's as one list, with the `convention` read from them) |
| `show` | `remote`; or with `number` a `pull` (body, files, head commit, commits); with `tag` a `release` and its assets; with `commit` a `commit` and its `checks`; with `path` a `file` (text up to 12,000 characters, or a folder's entries) |
| `runs` | `runs`, newest first; with `commit` that commit's, and its `checks`; with `run` that `run` and its jobs. A failed run comes with the steps that failed and `log`, the end of what it printed (6,000 characters, whole lines). `watch: true` looks again until nothing is still going or the time for watching is up; in test it is on without being asked |
| `secrets` | `secrets`: names only. No call reads a value |
| `history` | `history`: a pull request's whole record from GitHub, in any state, read into a folder of the caller's (below) |

### `history`

A pull request as GitHub records it, for an agent or a model that reviews it (prreview asks it through its host): its
pushed commits fetched into a bare repository, and GitHub's own records written beside it, every page, into a folder
outside the project's that the caller names. It looks: nothing changes on GitHub or in the project, gh's login and
git's config are left as they are, and it is available in every phase.

**The pull request.** `url` names it, in any state (open, a draft, closed without merge, merged by any method, its
head branch or fork deleted, force-pushed), from any repository on github.com: the folder's is never read. Or
`number`, with `owner` and `name` for a repository that is not the folder's, else of the folder's GitHub remote. A
link is read by one grammar, the same table prreview holds its own parser to (`Tests/Fixtures/links.json`):

- `http` or `https` in any case, or no scheme; `github.com` or `www.github.com` in any case;
- `/<owner>/<name>/pull/<number>`, then any tail (`/files`, `/commits/<sha>`, `/files/<a>..<b>`, `/checks`), a
  trailing slash, a query, a fragment (`#discussion_r101`, `#issuecomment-202`, `#diff-<sha256 of the path>R14`);
- or `<owner>/<name>#<number>`; whitespace and one pair of angle brackets trimmed; a trailing `.git` dropped; the case
  given kept.

Another host (GitLab, GitHub Enterprise) and GitHub's API address are `call`; anything else that is not a pull
request's link is `input`. A `url` and an `owner`, `name` or `number` that name another pull request are `call`.

**`into`.** Absolute (else `input`), and neither the project's folder nor inside it, each read through symlinks
(else `call`). Left out, `history/` in the agent's own folder. Into it:

```
<into>/<owner>/<name>.git/                             the bare repository: one per GitHub repository, kept across calls
<into>/<owner>/<name>/pull/<N>/records/<record>.json   GitHub's records of this read, replaced whole by each read
```

`owner` and `name` are GitHub's own case. A read writes into `.reading-<8 hex>` beside `records` and swaps it in once
every record is written, so a reader sees one read's records, whole; a read refused part way leaves the previous ones.
Each file is canonical JSON (sorted keys, slashes as they are). The store has no remote and no credential: each fetch
names `https://github.com/<owner>/<name>.git` itself, under an isolated git config (`GIT_CONFIG_GLOBAL=/dev/null`,
`GIT_CONFIG_NOSYSTEM=1`), with `gh` as git's credential helper on that fetch's own command line.

**Who reads**, in order, each asking `GET repos/<o>/<r>/pulls/<n>`; the first that answers 200 reads everything:

1. gh's own login (`gh auth status`, then `gh api --include`);
2. a GH_TOKEN the host holds, through `gh` with `GH_TOKEN` in that child's environment alone (who it reads as:
   `gh api user --jq .login`, in the same environment);
3. no one, through `curl --include` (`-q`, so no `.curlrc`; no header carries a token), for a public repository.
   GitHub's GraphQL API answers no anonymous caller, so `header`, `timeline`, `threads` and `edits` are in `unread`
   and `timeline-rest.json` is read instead; GitHub allows 60 requests an hour to an address with no login, and
   `rate.core` says how many are left.

When every reader that tried answered 404, the best of them asks `GET repos/<o>/<r>`: a repository that answers has no
such pull request, which is the call's (`call`); one that does not is private or missing to every reader:

| No reader could see it, because | `reason` | The answer | `signin.state` | `interactions` |
|---|---|---|---|---|
| gh is missing, and no one else could read it | | refused as `device`, with the sentence that names `setup` | | |
| GitHub refused a held token, or gh's login (401) | `token-refused` | GH_TOKEN asked for by name | `asked` | `secret` |
| gh is signed in, or a token is held, and it sees no such pull request | `private-or-missing` | GH_TOKEN asked for by name: one of an account that can see it. No web sign-in is started, which would replace gh's login | `asked` | `secret` |
| gh is signed out, no token is held, and GitHub shows no one the repository | `signed-out` | gh's own sign-in, as `login` starts it (`gh auth login --web --hostname github.com`, detached), or one still waiting said again | `waiting` | `signin` |

The `signin` facts, the interactions and the problem are `login`'s own; the notes and the problem name `history` as
the call to make again. `history` never signs gh in with a token, never runs `gh auth setup-git`, and expects nothing.

**What it reads**, each REST list `per_page=100&page=k` until a short page and each GraphQL connection `first: 100`
until `hasNextPage` is false, one process a page, nothing stopped short:

| File | From | What it holds |
|---|---|---|
| `pull.json` | REST `pulls/N` | the pull request as GitHub answered it |
| `commits.json`, `files.json` | REST `pulls/N/commits`, `pulls/N/files` | GitHub lists at most 250 commits and 3,000 files: a capped list says `cap`, `complete: false` and a `history` problem |
| `reviews.json`, `review-comments.json`, `issue-comments.json` | REST `pulls/N/reviews`, `pulls/N/comments`, `issues/N/comments` | each list, every page |
| `header.json` | GraphQL `GitHistoryHeader` | the pull request and every revision of its body |
| `timeline.json` | GraphQL `GitHistoryTimeline` | every timeline item, with no type filter: force pushes, renames, review requests, reviews, comments, merges |
| `threads.json` | GraphQL `GitHistoryThreads` | each review thread: resolved, outdated, by whom, its first comment |
| `edits.json` | GraphQL `GitHistoryEdits`, `GitHistoryEditsMore` | every revision of each edited comment and review, by node id |
| `timeline-rest.json` | REST `issues/N/timeline` | read with no login only |
| `checks.json` | REST `commits/<sha>/check-runs`, `commits/<sha>/status` | each commit's checks, and each pushed head's GitHub still has |
| `unserved-commits.json` | REST `commits/<sha>` | each replaced head git could not fetch, and its parents down to the store (404 or 422 when GitHub no longer has it) |

**What it fetches**: `+refs/pull/N/head` (which GitHub keeps for every pull request, in the base repository, whatever
became of its branch or fork) and the base branch by name, the base retried head-only when its branch is gone; then by
sha the base commit, the merge commit, and each force push's before and after, each kept under
`refs/history/N/seen/<sha>`. `refs/pull/N/merge` is in no command: it is GitHub's trial merge, there only while the
pull request is open. A sha git says GitHub does not serve is in `unfetched` with git's words; a force push with no
sha, as `no-sha`.

**How it merged** (`pull.merged.kind`), read from the store alone: two parents, the second the head, `merge`; one
parent carrying the pull request's whole patch (`git patch-id --stable`), `squash`; the pull request's commits replayed
in order, `rebase`; anything else, `unknown`.

### To act

Each acting call answers `did` (what was done, with `checked`, the read that showed it), and the standard's `made`,
`expected` and `problems`.

- **`create`**: the folder's repository, made and pushed. In order: the folder has a commit; the owner is decided
  (below) and is one the login can create under; the name is free (a name that is taken is refused, before anything
  is made); the repository is created, private unless `public: true`; it is read back with the visibility asked; the
  branch is pushed (the agent's own push, not the CLI's) and read back; the route is kept. A repository made whose
  push was refused is said as it is: `did` has the repository, `expected` still has the push, and a problem says why
  the push did not go, with its fix. A folder whose own remote already names a repository the host lacks makes that
  one.
- **`push`**: the branch the folder is on, to `origin`. The remote's head is read first (`git ls-remote`): when it is
  already the local head, nothing is sent. Otherwise `git push origin <branch>` (`-u` when the branch has no
  upstream), and the remote's head is read again and compared with the local head. A call that names another branch
  is refused: no branch is made or chosen. With `force: true` and the person's word, `--force-with-lease`; never a
  bare force. Files not committed are a problem beside the push.
- **`tag`**: a tag on the head commit, by the repository's own convention (below), pushed by its full name and read
  back through the tag object to its commit.
- **`release`**: a release for `tag`. A repository with a release script of its own is refused: it is released by
  running that script, and nothing is tagged. Otherwise the files and the notes file are checked to be there; the tag
  is made and pushed first when the remote lacks it; the release is created from the tag that is there
  (`--verify-tag`), or updated when it exists; it is read back, and each file is read back by name and size. A file
  that is not there, or not whole, is a problem and stays in `expected`.
- **`pr`**: a pull request (GitLab: a merge request) from the branch into the default branch or `base`. The open one
  of that branch is updated in place of opening a second; with nothing to change it is said as it is. Otherwise the
  branch is pushed first and the pull request opened, titled by the head commit when no `title` is given, then read
  back open. With `number`, that one is updated. One that is merged or closed is not changed. It never merges.
- **`workflow`**: starts a workflow on a branch. `gh` does not say which run it started, so the newest run is read
  before the start and the one after it is found, within a time limit; a run that does not show up is a problem, not
  a success. On GitLab it starts a pipeline.
- **`settings`**: `description`, `homepage`, `topics`. Topics the repository has and the list lacks are removed; what
  already reads as asked is left. Read back field by field.
- **`mirror`**: every branch and tag to a repository on the other host, made there (private) when it is not, under
  the same owner name when the login there has it. The mirror is a remote named after its host (`gitlab`, `github`);
  `origin` is left as it is. Pushed with `--all` and `--tags`, never `--mirror` or a force, and each branch head is
  read back.

### On this Mac

Both act: refused in sourcing and strategizing, as every action that changes something is.

- **`setup`**: the host's CLI (`host`, else the folder's remote's, else GitHub). `gh --version` (or `glab --version`)
  is read first: a CLI that answers is `unchanged` and nothing is installed. Otherwise `brew install gh` (the line
  the `device` refusal names), then `--version` again; installed is said only when that answers (`cli`: the tool and
  the first line of its version). Homebrew missing is `device`, naming `https://brew.sh` and where the CLI can be had
  without it; an install that fails is `device` with Homebrew's words, or `reach` when the network failed.
- **`login`**: the CLI's own status is read first (`gh auth status --active --hostname github.com`,
  `glab auth status --hostname gitlab.com`); a login is `unchanged`, nothing started. Then:
  - **A token the host holds** (`GH_TOKEN`, `GITLAB_TOKEN`): `gh auth login --hostname github.com --with-token` or
    `glab auth login --hostname gitlab.com --stdin`, the token on standard input and nowhere else, then the status
    read back (`created`). A sign-in page still waiting is stopped first: the person chose the token. A token the
    host refused is answered with the token asked for again (below), not a refusal.
  - **GitHub, no token**: `gh auth login --web --hostname github.com`, started detached in the
    agent's own folder (`signin/`), its output written to `signin/github.log`. With no terminal `gh` prints the code
    and the page instead of opening a browser ("First copy your one-time code: …", "Open this URL to continue in your
    web browser: …") and waits up to 15 minutes. The call reads both (within 20 seconds; a sign-in that prints no
    page is stopped and refused as `reach`) and answers at once: `signin` with `state: waiting`, `url` and `code`, a
    `signin` interaction, the login in `expected`, and a `signin` problem. A second `login` while it waits says the
    same page again and starts nothing; once it has ended, `login` or `status` reads the status back (`created`) and
    forgets it. One that ended without a login (its code ran out) is said, and the next `login` starts another. A
    record past the code's 15 minutes is never signalled: that process id may be someone else's by then. No
    `--git-protocol` is given: with no terminal `gh` asks nothing without it, and given, it would write over the
    person's own `git_protocol`.
  - **git's credential helper, after a login it made**: with no terminal `gh auth login` leaves git as it was, so a
    push over https would have no credential. After a login read back as `created` (the page or a token), when
    `gh config get git_protocol -h github.com` is not `ssh`, git's helpers for the host are read
    (`git config --global --get-all credential.https://github.com.helper`); when they do not name `gh`'s own
    (`!… auth git-credential`, after the last empty one), `gh auth setup-git --hostname github.com` runs and they are
    read again. Said in a note once read back; a run that fails or does not read back is a `credential` problem
    beside the login, which is still `created`. A login that was already there, a remote written over ssh and GitLab
    leave git as it is.
  - **GitLab, no token**: `glab` has no sign-in page it can run without a terminal, so the answer asks for
    `GITLAB_TOKEN` by name: `signin` with `state: asked`, a `secret` interaction (the name, what it is for, where to
    make one), and a `signin` problem. Nothing is started.

`status` reads a kept sign-in back before the folder: one still waiting is said again with its page and code (and a
host that answers nothing without the login is a `reach` problem then, not a refusal); one that ended is read against
the CLI's status, and forgotten only once read (a CLI that cannot be asked leaves it kept). A login read back sets
git's credential helper as `login` does when the call may change something; while a turn gathers or plans, a login
git cannot push with yet is a `credential` problem that says to put `login` in the plan, and the sign-in is kept for
it. With a sign-in read back, a folder that is not a repository (or none) is a `call` problem beside it, not a
refusal.

A sign-in, as the answer carries it:

```json
{
  "action": "login", "host": "github",
  "signin": {"host": "github", "state": "waiting", "url": "https://github.com/login/device", "code": "WDJB-MJHT",
             "started": "2026-12-06T04:20:00Z"},
  "interactions": [{"kind": "signin", "url": "https://github.com/login/device", "code": "WDJB-MJHT", "title": "Sign gh in to GitHub"}],
  "expected": [{"kind": "login", "name": "github.com"}], "made": [],
  "problems": [{"kind": "signin", "text": "`gh` is not signed in until the person finishes at https://github.com/login/device: call `login` again once they have."}],
  "notes": ["Open https://github.com/login/device and enter WDJB-MJHT to sign `gh` in to GitHub: it waits for the person for 15 minutes from 2026-12-06T04:20:00Z. Then `login` or `status` reads it back."],
  "paths": [], "format": "granite-answer/1", "agent": {"word": "git"}
}
```

On GitLab with no token, `interactions` is
`[{"kind": "secret", "name": "GITLAB_TOKEN", "why": "Signs `glab` in to GitLab: …", "url": "https://gitlab.com/-/user_settings/personal_access_tokens?name=glab&scopes=api,write_repository", "title": "A GitLab token for glab"}]`:
a name, never a value.

### Only on the person's own words

The permission is read from the ask the host hands over (`context.host.ask`), which no model writes. One rule each:

| Action | The ask must say | Then |
|---|---|---|
| `visibility` | the word for the new visibility: public, private or internal | changed, and read back with the CLI's own login (which is said: it is not how a stranger sees it) |
| `rename` | rename | renamed, read back, and the folder's `origin` written to the new address in the spelling it had |
| `delete` | delete or remove, and the repository's name, or a part of it no other repository of that owner shares | deleted, and read back gone. The folder and its commits are untouched |
| `push` with `force` | force | `--force-with-lease` |

With no ask (a script, a test) there is no word, and each is refused as `call`. A repository already seen as asked
needs no word: nothing changes.

## The owner of a new repository

Read from facts, in a fixed order. A rule that leaves exactly one owner decides, and the answer says why. A rule that
leaves two or more is not broken by a guess: the call is refused as `call`, listing them. A rule that leaves none
hands on to the next.

1. The call's `owner`.
2. The folder's own remote.
3. The route kept for this folder.
4. The routes kept for the folders beside it.
5. The repositories beside it: each folder next to this one that is a git repository whose `origin` is on GitHub or
   GitLab, read from its own `.git/config` (nothing runs, no host is asked).
6. With none of those, the login's only owner; a login with organizations is asked which.

## Tags and releases

`TagConvention` reads the tags the folder and the remote have: whether versions carry a `v`; whether tags are
annotated (most are, or there are none yet); which names move (`latest`, `stable`, `nightly`, `edge`, `current`, or a
version with numbered builds beside it); whether a taken name gets a number (`v0.4.0-2`); the highest version; the
next names. A tag already on the head commit is unchanged. A name the repository moves is moved to the head with a
lease on the tag object it named (`--force-with-lease=refs/tags/<tag>:<object>`). Where the repository numbers its
builds, a taken build name gets the next number. Anywhere else a taken name is refused with the next ones.

`ReleaseScript` looks for the repository's own way of releasing: `release.sh`, `release`, `release.py`,
`release.swift`, `release.rb` or `release.js` at the root or under `scripts`, `Scripts`, `script`, `bin` or `tools`; a
GoReleaser file; a `release:` target in a `Makefile`; a `release` script in `package.json`.

## What a call answers

A `GitResult` in `granite-answer/1`, with no file (`paths: []`). `action` is the answer standard's own key: one of the
22 declared actions, the one the call named or its phase's default. Beside the standard's keys an answer carries
exactly the keys its action gives and may give (above), never another. A `create`, while a build is at work:

```json
{
  "action": "create", "host": "github", "repository": "mara/tidegauge",
  "did": [
    {"kind": "repository", "name": "mara/tidegauge", "state": "created",
     "checked": "`gh repo view mara/tidegauge --json visibility` answered it, private"},
    {"kind": "push", "name": "mara/tidegauge@main", "state": "created",
     "checked": "`git ls-remote origin refs/heads/main` answered aaaaaaa, the local head"}
  ],
  "made": [
    {"kind": "repository", "name": "mara/tidegauge", "state": "unchanged"},
    {"kind": "push", "name": "mara/tidegauge@main", "state": "unchanged"}
  ],
  "expected": [{"kind": "repository", "name": "mara/tidegauge"}, {"kind": "push", "name": "mara/tidegauge@main"}],
  "remote": {"repository": "mara/tidegauge", "host": "github", "visibility": "private", "defaultBranch": "main",
             "url": "https://github.com/mara/tidegauge", "empty": true, "archived": false, "fork": false},
  "notes": ["Created mara/tidegauge on GitHub, private, and pushed main: mara is the only owner this GitHub login has.",
            "Pushed main to mara/tidegauge: the remote's head is aaaaaaa, the local head."],
  "problems": [], "paths": [], "interactions": [],
  "format": "granite-answer/1", "agent": {"word": "git"}
}
```

- **`did`** is what happened: each thing with its `kind` (`repository`, `push`, `tag`, `release`, `asset`, `pr`, `run`,
  `settings`, `mirror`, `cli`, `login`), its `name`, its `state` (`created`, `updated`, `unchanged`, `deleted`) and `checked`. It is
  left out of an answer that only looked.
- **`made` and `expected`** are the standard's. Each `did` is in `made` by kind and name, with no `path`. The
  standard's states are about files on this Mac (`written` and `rewritten` each name a file among `paths`), and
  what git makes is on a host, so a thing created or updated is `unchanged` there (nothing on this Mac changed) and a
  thing deleted is `removed`. Read `did` for what happened. The mapping lives in one function, `GitResult.made(_:)`,
  for the day the standard has a state for a thing made outside the machine. A thing asked for and not done stays in
  `expected` without a `made`, which is how a host measures the call; a thing asked to be gone, and gone, is not in
  `expected`.
- **`problems`** kinds: `checks` (a run failed: `log` has the end of what it printed), `watch` (a run was still going
  when the watching stopped), `unpushed` (in test: what is here is not on the remote), `uncommitted` (changed files
  beside a push), `reach`, `call`, `device` (by a refusal's kind: after `create`, the push that did not go; in a status, a remote that could not be read, or beside a sign-in read back, a folder that is not a repository),
  `asset` (a release's file not there or not whole), `run` (a started run that did not show up), `release-script`
  (beside a tag made in a repository that has one), `settings` (GitLab keeps no homepage), `workflow`, `name` (in a
  route: the name is taken), `route` (the route could not be kept), `remote` (the folder's `origin` could not be
  rewritten after a rename), `signin` (a login that waits on the person: a page to finish, or a token to enter),
  `credential` (after a login it made, git's credential helper for the host is not `gh`'s: a push over https may not
  use that login), `history` (a record `history` read is not whole: GitHub caps the list).
- **`interactions`**: what the call asks a client to do, `[]` when nothing: `signin` (open `url`, enter `code`) while
  a sign-in waits, `secret` (let the person enter the token `name` into the host) while one is asked for. A client
  that shows neither loses nothing: `notes` and `signin` say the same.
- **The facts**, each under its own key and only when the call read it: `folder`, `remote`, `checks`, `route`,
  `owners`, `repositories`, `pulls`, `pull`, `releases`, `release`, `tags`, `convention`, `workflows`, `runs`, `run`,
  `log`, `secrets`, `file`, `commit`, `cli` (`setup`: the tool and its version), `signin` (`login`, `status`,
  `history`: the host, `state` (`signedIn`, `waiting`, `ended`, `asked`), `user`, `url`, `code`, `secret`, `started`;
  never a token), `history` (below).

`history` (`git-history/1`), read:

```json
{"format": "git-history/1", "number": 7, "url": "https://github.com/harbor/tidebook/pull/7",
 "link": {"given": "https://github.com/harbor/tidebook/pull/7/files#discussion_r101", "tail": "files", "fragment": "discussion_r101"},
 "into": "/Users/me/support/history",
 "access": {"read": true, "as": "gh", "user": "dev-one", "visibility": "public", "tried": [{"as": "gh", "user": "dev-one", "status": 200}]},
 "pull": {"title": "Read tides in batches", "state": "merged", "author": "dev-one", "created": "2026-03-01T10:20:00Z", "updated": "2026-03-01T11:00:00Z",
          "head": {"ref": "batch-reads", "sha": "b6…"}, "base": {"ref": "main", "sha": "m3…"},
          "merged": {"sha": "s1…", "at": "2026-03-01T11:00:00Z", "by": "dev-two", "kind": "squash"}},
 "store": {"path": "/Users/me/support/history/harbor/tidebook.git", "head": "refs/history/7/head", "base": "refs/history/7/base", "seen": "refs/history/7/seen/"},
 "records": [{"name": "pull", "path": "/Users/me/support/history/harbor/tidebook/pull/7/records/pull.json", "source": "rest", "count": 1, "pages": 1, "complete": true}, "…"],
 "fetched": [{"sha": "b6…", "as": "head", "ref": "refs/history/7/head"}, "…"],
 "unfetched": [{"sha": "1111111111111111111111111111111111111111", "as": "before", "why": "not-served",
                "said": "fatal: remote error: upload-pack: not our ref 1111111111111111111111111111111111111111"}],
 "unread": [], "rate": {"core": {"limit": 5000, "remaining": 4971, "reset": "2026-03-01T11:00:00Z"}}}
```

A sign-in answer (`access.read: false`, with `reason`) carries only `format`, `number`, `url`, `link`, `into` and
`access`, beside `signin` and its interaction.
- **`notes`**: one sentence each, what was done or found first.

## How it refuses

With an `AgentRefusal`: a kind, and reasons that each name the fix. Nothing is retried to hide a failure and nothing
falls back to another way.

| Kind | When | The fix it names |
|---|---|---|
| `device` | `gh` or `glab` is not on the PATH; git is not | call `setup`, or `brew install gh`, `brew install glab` in a terminal, then sign in (call `login`, or `gh auth login`); `xcode-select --install` |
| `device` | `setup` with no Homebrew; an install that fails or does not read back on the PATH | `https://brew.sh`, or the CLI's own page; Homebrew's words; its `bin` folder on the PATH |
| `reach` | The CLI has no login | call `login` (GitHub: a sign-in page, or a GH_TOKEN the host holds; GitLab: a GITLAB_TOKEN the host holds), or `gh auth login`, `glab auth login` in a terminal |
| `reach` | A sign-in that printed no page in 20 seconds (stopped), or ended before the person could finish | try again, or `gh auth login` in a terminal |
| `reach` | A call did not answer in its time and was ended; the host is out of reach; the host's side failed | try again when it answers |
| `reach` | A push refused at the ssh key | the Mac is locked: unlock it and call again. Never switch credentials or change the remote's address |
| `reach` | git has no login the host takes (https) | `gh auth setup-git`, `glab auth setup-git` |
| `reach` | The login is not allowed (403); deleting without the `delete_repo` scope | who can grant it; `gh auth refresh -h github.com -s delete_repo` |
| `reach` | A change exited clean and its read-back disagrees | look at the host, then call again: it is not said to be done |
| `call` | Which owner; a name that is taken; an acting call in a phase that changes nothing; a guarded action without the person's word; a branch that is not the folder's; a rejected push; a tag that is out; a release in a repository with its own script | each says what to give or do |
| `reach` | `history`: SAML single sign-on the login is not authorized for; GitHub's rate limit; a page or a fetch that did not answer in its time; GitHub's side failing | authorize it at the page `X-GitHub-SSO` names; call again after the reset it says (in ISO 8601); try again |
| `call` | `history`: a link to another host or to GitHub's API; GitLab; no pull request named, or two; a repository that answers with no such pull request; `into` in the project's folder, or no `into` and no folder of its own | each says what to give |
| `input` | A file that is not there; a name no host takes; an action it does not have; `tag` or `release` with no `tag`, `rename` with no `to` (at Granite's door, before a runner starts); a `url` that is no pull request's link; an `into` that is not absolute | give one that is |

## The commands it runs

Every process goes through one door, `CommandRunning`. `ProcessRunner` finds the tool by name on the PATH of the
environment it was started with (no path is built in), passes that environment on as it came, adds
`GH_PROMPT_DISABLED=1`, `GH_NO_UPDATE_NOTIFIER=1`, `GH_PAGER=cat`, `NO_PROMPT=1`, `GIT_TERMINAL_PROMPT=0`,
`GIT_PAGER=cat`, `PAGER=cat`, `NO_COLOR=1`, lays a command's own variables over it last (`Command.environment`:
`history`'s isolated git config, and `GH_TOKEN` for the one child that reads with a held token; kept by name alone,
never in a line, a print or a dump), closes standard input (or writes the one thing a command is given, a token, and
closes it: `Command.input`, which no command line, print or dump shows), and ends a child that does not answer in its
time.

A sign-in that waits on the person is started detached (`start`): `posix_spawn` in a session of its own, standard
input `/dev/null`, standard output and error its log, and no other descriptor of the runner handed down, so the
runner's pipe to its host closes when the call answers. A thread waits for its end; `alive` and `stop` look at and
end it by its id.

Time limits (`GitLimits`): 60 seconds for a call, 300 for a push or an upload, 600 for watching runs with 5 between
looks, 20 for a started run or a pushed commit's run to show up, 600 for an install, 20 for a sign-in to print its
page, 600 for one of `history`'s fetches (a page of its reads is a call).

The folder's own git: `rev-parse`, `symbolic-ref`, `log -1`, `config --get remote.<name>.url` (the address as the
folder writes it), `status --porcelain`, `ls-remote <remote> <ref>` (a tag with its `^{}` beside it), `for-each-ref`,
`cat-file -e`, `rev-list --left-right --count`, `push`, `tag`, `remote add`, `remote set-url` (after a rename only). It never
fetches, pulls, commits, checks out or resets in the folder. Of git's own config outside the folder it reads one key, after a login it
made: `config --global --get-all credential.https://github.com.helper`.

`history`'s store, under `into` alone: `init --bare`, `config gc.auto 0`, `-c credential.helper= -c
credential.https://github.com.helper=!<gh> auth git-credential fetch --quiet --no-tags --no-write-fetch-head
--no-recurse-submodules https://github.com/<o>/<r>.git <refspecs>` (no helper at all when it reads with no login),
`rev-parse --verify`, `cat-file -e`, `update-ref`, `rev-list`, `merge-base`, `diff`, `diff-tree -p`, `patch-id
--stable`.

| | GitHub (`gh`) | GitLab (`glab`) |
|---|---|---|
| Who is signed in | `api user --jq .login`, `api user/orgs --paginate --jq .[].login` | `api user`, `api groups?min_access_level=30&per_page=100` |
| A repository | `repo view <o/n> --json …` | `api projects/<o%2Fn>` |
| An owner's repositories | `repo list <owner> --limit N --json …` | `api groups/<g>/projects?…`, `api users/<u>/projects?…` |
| Create | `repo create <o/n> --private [--description] [--homepage] [--source . --remote origin]` | `repo create <o/n> --private --skipGitInit [--description]`, then `git remote add` |
| Checks of a commit | `api repos/<o/n>/commits/<sha>/check-runs`, `…/status` | `api projects/<id>/pipelines?sha=<sha>` |
| Runs | `run list -R <o/n> --limit N --json … [--commit] [--workflow] [--branch]`, `run view <id> -R <o/n> --json …,jobs` | `api projects/<id>/pipelines?…`, `…/pipelines/<id>`, `…/pipelines/<id>/jobs` |
| A failed run's log | `run view <id> -R <o/n> --log-failed` | `ci trace <job id> -R <o/n>`, for each failed job |
| Pull requests | `pr list`, `pr view <n> --json …`, `pr create --base --head --title (--body\|--body-file)`, `pr edit` | `api …/merge_requests…`, `mr create --source-branch --target-branch --title --description --yes`, `mr update` |
| Releases | `release list`, `release view <tag> --json …`, `release create <tag> <files> --title --verify-tag (--notes\|--notes-file)`, `release edit`, `release upload --clobber` | `api …/releases…`, `release create <tag> <files> --name (--notes\|--notes-file)` |
| Workflows | `workflow list --json …`, `workflow run <w> -R <o/n> --ref <branch>` | the one pipeline file; `ci run -b <branch> -R <o/n>` |
| Secret names | `secret list -R <o/n> --json name` | `api graphql -f query=…ciVariables { nodes { key } }…` (the list that answers values is never asked) |
| Settings | `repo edit <o/n> [--description] [--homepage] [--add-topic] [--remove-topic]` | `api -X PUT projects/<id> -f description=… -f topics=a,b` |
| Visibility | `repo edit <o/n> --visibility <v> --accept-visibility-change-consequences` | `api -X PUT projects/<id> -f visibility=<v>` |
| Rename | `repo rename <new> -R <o/n> --yes` | `api -X PUT projects/<id> -f name=<new> -f path=<new>` |
| Delete | `repo delete <o/n> --yes` | `repo delete <o/n> --yes` |
| A commit, a file | `api repos/<o/n>/commits/<ref>`, `api repos/<o/n>/contents/<path>?ref=` | `api …/repository/commits/<ref>`, `…/repository/files/<path>?ref=`, `…/repository/tree?…` |
| How a remote is written | `config get git_protocol -h github.com` | `config get git_protocol` |
| Install (`setup`) | `brew install gh`, read back by `gh --version` | `brew install glab`, read back by `glab --version` |
| The login (`login`, `status`) | `auth status --active --hostname github.com` | `auth status --hostname gitlab.com` |
| Sign in with a page | `auth login --web --hostname github.com`, detached | none without a terminal: the token is asked for |
| Sign in with a token | `auth login --hostname github.com --with-token`, the token on stdin | `auth login --hostname gitlab.com --stdin`, the token on stdin |
| git's credential helper (after a login it made, on https) | `auth setup-git --hostname github.com`, read back by git's config | none |
| A pull request's history (`history`) | `api --include -H Accept: application/vnd.github+json -H X-GitHub-Api-Version: 2022-11-28 <route>`, one page each; `api graphql --include -f query=… -f owner=… -f name=… -F number=… [-f after=…]`; with no login, `curl -q --silent --show-error --include --max-time 60 … https://api.github.com/<route>` | none: GitHub only, for now |

Watching is the agent's own: it reads `run list` or `run view` again until nothing is going or its time is up. It
does not use `gh run watch`, whose time it cannot bound, or `glab ci view`, which needs a terminal.

**GitLab was written from the documentation and has never run against GitLab.** See [TESTING.md](../TESTING.md).

## Lifting GitCore

```swift
import GitCore

let git = GitRun(runner: ProcessRunner(), routes: Routes(support: "/path/to/a/folder/of/its/own"),
                 signins: Signins(support: "/path/to/a/folder/of/its/own"), token: { name in nil })
let outcome = try await git.run(GitRequest(ask: "put this on GitHub", directory: "/path/to/project", moment: .craft, action: .create))
```

`GitRun.run` answers a `GitOutcome` or throws a `GitError` (a kind and reasons). Any `CommandRunning` stands in for
the tools; `RecordedRunner` is one over recorded answers, keyed by command line (the longest key that is the command
or begins it wins; several answers for one key come in order):

```swift
let recorded = RecordedRunner()
    .on("git ls-remote origin refs/heads/main", out: "…\trefs/heads/main\n")
    .on("gh repo view tidewater/tidegauge --json", out: "{…}")
```

`RecordedRunner.onStart` records what a detached start prints into its log, and `end` ends it, so a sign-in is
tested with no CLI. The agent reads recorded answers from a file when `GIT_RECORDED` names one (a JSON list of
`{"command", "directory", "status", "out", "err", "ending"}`), which is how its own tests and a Mac with no CLI call
it.

## Testing it

```
swift test                                                   # every action over recorded answers; the agent's record, schema, guide and calls
GIT_BUILD=1 swift test --filter GitBuildTests                # installed with Granite's AgentInstaller, called over the wire (gated)
GIT_STAND=<the stand folder> swift test --filter GitStandTests   # the real agent against stand-in gh and glab (gated)
GIT_LIVE=1 swift test --filter GitLiveTests                  # GitHub itself: makes one private repository (gated; read TESTING.md first)
```

What each pins, and what was run, is in [TESTING.md](../TESTING.md).
