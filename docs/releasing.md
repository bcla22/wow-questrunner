# Releasing

How a QuestRunner release is cut, built and published to GitHub and CurseForge.

> [!IMPORTANT]
> A change to the version in `QuestRunner/QuestRunner.toc` **is** a release once it reaches
> `main`. Don't bump the version in a normal change.

## On GitHub (the usual way)

1. **Actions → Release → Run workflow**, and pick `patch`, `minor` or `major`. From a terminal:

   ```sh
   gh workflow run release.yml -f bump=minor
   ```

   This opens a `release: vX.Y.Z` pull request that bumps the version in the `.toc`, with CI
   running on it. Its description previews the [release notes](#release-notes) as they stand
   when it opens; Publish writes them again on merge, so anything merged in between is included.
2. **Merge that pull request.** The Publish workflow
   ([`.github/workflows/publish.yml`](../.github/workflows/publish.yml)) runs when a push to
   `main` changes the `.toc`. If that version has no tag yet, it:
   - runs the checks,
   - builds and verifies `QuestRunner-X.Y.Z.zip` with `tools/package.py --current`,
   - creates the `vX.Y.Z` tag and a GitHub Release with the zip attached and the
     [release notes](#release-notes).

To cancel, close the pull request. If Publish fails, nothing is tagged, so re-running it tries
again.

## Release notes

[`tools/changelog.py`](../tools/changelog.py) writes the notes from the
[Conventional Commits](https://www.conventionalcommits.org/) on `main` since the last `vX.Y.Z`
tag. Only changes players notice are listed, newest first:

| Heading | Commits |
|---|---|
| Breaking changes | Any type marked with `!` (`feat!: ...`), or with a `BREAKING CHANGE: ...` footer, whose text is added to the line |
| Features | `feat` |
| Fixes | `fix` |
| Performance | `perf` |

`docs`, `chore`, `ci`, `refactor`, `test` and `release` commits are left out, and so is anything
that doesn't follow the format. An empty heading is dropped, and a release with nothing to list
says so. A scope is shown in bold (`**tracker:** add an objectives switch`). A squash-merged pull
request links to the pull request, and a commit pushed straight to `main` links to the commit.
The notes end with a "Full Changelog" link to every commit since the previous release (for the
first release, to every commit).

So the summary of a `feat`, `fix` or `perf` commit is what players read: say what changed for
them. Always give those commits a scope for the area they change (`fix(nav): ...`), so every line
is labelled the same way. [AGENTS.md](../AGENTS.md#working-rules) lists the scopes to use. To see
the notes the next release would get:

```sh
make changelog        # or: python3 tools/changelog.py
```

To change the notes of a published release, edit it on its GitHub Release page.

## CurseForge

Upload the same zip from the GitHub Release by hand (for now), choosing the **WoW Forever** game
version. CurseForge requires the zip to hold only addon folders, and the package script builds it
that way:

- `QuestRunner/` is the zip's single top-level entry,
- `LICENSE` and `NOTICE.md` are inside it,
- there are no scripts or executables (`.bat`, `.exe`, `.ps1`).

`QuestRunner/NOTICE.md` must list every bundled third-party file and its license.

## Building locally

To build a zip without releasing:

```sh
make package-dry      # preview what the zip would contain; changes nothing
make package          # bump the patch version, run the checks, write dist/QuestRunner-X.Y.Z.zip
make package-minor    # same, bumping the minor version
make package-major    # same, bumping the major version
```

`make package` **rewrites the `.toc` version** in your working tree. If any check fails, the
version is put back. Only run it when you mean to cut a release locally. More options, such as
`--set 1.4.2` and `--current`, are in [tools/README.md](../tools/README.md#packaging-a-release-to-share).

`docs/` is not in the zip: it's for GitHub readers, not the game.

## See also

- [Development](development.md)
