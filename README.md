# GitAgent

Put a project on GitHub or GitLab from Craft, and keep it there. `git` knows where a project's folder stands against
its remote, works out where a new repository should go, and does the work itself (create, push, tag, release, pull
request, workflow, settings, mirror) through the host's own CLI: `gh` for GitHub, `glab` for GitLab. It can install
that CLI and sign it in too, and read a GitHub pull request's whole history, from any repository, in any state, for
whoever reviews it. Nothing is said to be done until it has been read back from the host. The model can call it on its
own in any phase of a turn.

## What you can ask

```
Is this pushed?
Put this project on GitHub.
Push the fix and tell me if CI passes.
Tag this v0.3.0 and publish a release with dist/tidegauge-0.3.0.tar.gz
Open a pull request for this branch.
Why did the last run fail?
$git make the tidegauge repository public
$git mirror this to GitLab
$git sign in to GitHub
$git read the history of https://github.com/harbor/tidebook/pull/7
```

You do not have to name it. `git` lists all four phases of a turn (sourcing, strategizing, craft, test), so Craft's
model may call it whenever a request is about the project's repository.

## What you get

- **Where the folder stands.** Its branch and head commit, its remote, the repository as the host says it (owner,
  visibility, default branch), how far ahead or behind the branch is, the files not committed, and the head commit's
  checks.
- **The right answer for the moment.** Called with nothing but the folder, `git` answers for the phase of the turn:
  where the folder stands in a question and while the work is under way; the route a plan needs while a plan is
  written; and while the work is checked, the remote's head against the local head, the head commit's runs watched
  to their end, and the end of a failed run's log.
- **A new repository in the right place.** The owner is read from the facts, in order: the owner you named, the
  folder's own remote, the routes kept from earlier pushes, and the owners of the repositories in the folders beside
  this one. A project that sits among an organization's repositories goes to that organization. When two owners are
  left, it asks which, with both.
- **Private unless you say public.** A new repository is private. It is public only when the call says so.
- **Done means read back.** A push is compared with `git ls-remote`. A repository, a release and its files, a pull
  request and a setting are read again from the host. Each thing done comes with the read that showed it, and a change
  whose read-back disagrees is refused, never reported.
- **Your words for what cannot be undone.** Making a repository public or private, renaming it, deleting it and a
  forced push happen only when your own message says so (public, private or internal; rename; delete and the
  repository's name; force). The model cannot supply those words: they are read from what you asked. A forced push is
  always `--force-with-lease`.
- **Tags the way the repository tags.** With or without a `v`, annotated or lightweight, read from the tags it has.
  A tag that is out is not moved, unless the repository itself moves that name with each release; a taken name is
  refused with the next ones.
- **Releases the repository's own way.** A repository with a release script of its own is released by running it:
  `git` says so and tags nothing by hand.
- **Runs, with the log that matters.** Workflow runs listed, one followed to its end within a time limit, and a failed
  run answered with the step that failed and the end of its log.
- **Pull requests, never merged.** One is opened from the branch (which is pushed first) or the open one is updated.
  Merging is yours.
- **Set up and signed in from the chat.** `setup` installs `gh` or `glab` with Homebrew and reads its version back.
  `login` signs it in: on GitHub it starts `gh`'s own sign-in and answers at once with the page to open and the
  one-time code to enter there; once you have, the next call reads the login back. With a token you gave Craft for it
  (`GH_TOKEN`, `GITLAB_TOKEN`) it signs the CLI in with that; on GitLab without one, it asks Craft to ask you for it,
  by name, with the page where you make one. After a GitHub login it made, on a Mac whose remotes are written over
  https, it runs `gh auth setup-git` so git pushes with that login; `gh`'s own protocol setting is left as it is.
- **A pull request's whole history.** `history` reads a GitHub pull request from its link (any form, `/files`,
  `#discussion_r…` and all) or its number: open, closed, merged by any method, its branch deleted, force-pushed, in a
  repository that is not the folder's. Its pushed commits are fetched into a repository of their own and GitHub's
  records (the pull request, commits, files, reviews and their threads, comments and every edit of them, the
  timeline, each commit's checks) written beside it, every page, into a folder outside your project: the agent's own,
  or one the caller names. It answers what it wrote, what is whole, and what GitHub no longer has. It reads with
  `gh`'s login, a token you gave Craft for it, or with no login for a public repository. A private one no login can
  see is answered with the same sign-in `login` gives (the page and code, or the token asked for by name), so you
  sign in and the same call reads it. It changes nothing on GitHub, in your project, in `gh`'s login or in git's
  config, and stores no credential.
- **No files in your project.** Nothing is written in the project. The routes it keeps (which owner each project
  went under), a sign-in it is waiting on, and the pull requests `history` read without a folder of the caller's live
  in the agent's own folder on this Mac.

## How it works

- **The CLI's own login.** `git` finds `gh` and `glab` on the PATH and runs them as they are signed in. It has no
  field for a token. A token you give Craft for it reaches only the CLI's standard input during `login`, or the
  environment of the one `gh` or `git` that reads with it during `history`: never an argument, an answer, a note or a
  file, and never the model. Do not paste one into the chat; Craft keeps it.
- **Nothing waits on a prompt.** Every call is told not to ask and has a time limit. A CLI that does not answer is
  ended, and the call is refused as the host out of reach.
- **Failures are said, with the fix.** A CLI that is not installed (call `setup`, or `brew install gh`,
  `brew install glab`); no login (call `login`, or `gh auth login`, `glab auth login`); a host out of reach; a name
  that is taken; an owner to choose. A push refused at the ssh key says the Mac is locked: unlock it and ask again.
  The remote's address and the credentials are never changed to get around it. Nothing is retried to hide a failure.
- **The branch the folder is on.** A push sends that branch. No branch is made and no pull request is opened that you
  did not ask for.
- **While a plan is written, nothing changes.** In sourcing and strategizing `git` only reads. An action that would
  change something is refused there, naming the plan step it belongs in.
- **Online only.** `git` says it needs the internet. While your Mac is offline Craft leaves it out of the turn, and a
  call to it is told why.

## What it does not do

- It does not fetch, pull or clone into your folder: it reads the remote where it is and leaves the folder's commits
  to you and to git. `history` fetches a pull request's commits only into its own repository, outside the project.
- It does not commit. Files not committed are said beside a push, never added for you.
- It does not merge pull requests, read secret values, or download a release's files.
- `history` reads GitHub only, for now: not GitLab's merge requests, and not GitHub Enterprise.
- **GitLab is built from the documentation and has not run against GitLab.** Every `glab` command it uses is one
  `glab`'s documentation gives, and it is tested against recorded answers and a stand-in. Treat the first real run as
  a test ([TESTING.md](TESTING.md)).

## Get it

It is not in the Agent Store yet. From a copy of this folder, run `craft agents add <the folder>`, then ask about the
project's repository, or say `$git`.

## Requirements

- A Mac on macOS 26 or later.
- `git`, and the CLI of the host you use, signed in: `gh` for GitHub, `glab` for GitLab. `setup` installs either with
  Homebrew (`brew install gh`, `brew install glab`) and `login` signs it in; `gh auth login` and `glab auth login` in a
  terminal do the same. Deleting a repository on GitHub needs the `delete_repo` scope, which you grant yourself:
  `gh auth refresh -h github.com -s delete_repo`.
- A network connection.
- Calling it without `$git` in a question or while a plan is written needs a Craft whose engine reads an agent's
  phases. An older Craft runs it once a build is at work, or when you name it.
- MIT licensed.

## For developers

What a call takes and answers, each action step by step and how to test it are in the
[reference](Docs/Reference.md). The machinery is a library of its own, `GitCore` (no Granite), with every process run
behind one small protocol, so it can be lifted into anything else and tested over recorded answers. Each action is
declared to the host as data, read off the run's own tables: whether it changes anything, the fields it reads and
requires, what it makes, the keys its answer gives, and the phase it is the default in; the host shows that to its
model and holds every answer to it. The agent standard it follows is [Schema/Git.md](Schema/Git.md), and how it is
tested is [TESTING.md](TESTING.md).
