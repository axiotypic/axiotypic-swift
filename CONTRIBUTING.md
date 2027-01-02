# Contribute a change

For a bug, [open an issue](https://github.com/axiotypic/axiotypic-swift/issues/new/choose) or go straight to a pull
request. For a feature or a change to a public API, open an issue first and wait until a maintainer agrees. For a security
problem, follow the [security policy](SECURITY.md) instead.

## Set up

Install Xcode 27 or later on a Mac. Then:

| Command | What it does |
| --- | --- |
| `swift test` | Compiles the libraries and runs the tests |
| `swift format --in-place --recursive Package.swift Sources Tests Samples` | Formats the Swift files |
| `swift format lint --strict --recursive Package.swift Sources Tests Samples` | Checks Swift style, as CI does |
| `pnpm install`, then `pnpm lint` | Checks Markdown and spelling. This needs Node.js 26 and [pnpm](https://pnpm.io/installation). |

CI checks Swift on macOS and Markdown and spelling on Linux. It builds the libraries and Study Designer for Mac and
iOS, then runs the package tests on a Mac and on iPhone and iPad simulators. The package tests cover the sample's
calculations. To run its UI tests, open the [sample project](Samples/StudyDesigner), choose a destination in Xcode
and select **Product > Test**.

On Windows or Linux, you can compile and test in a container. This finds most mistakes, but the Foundation there is not
the one on Apple devices, so wait for CI too:

```shell
docker run --rm -v "${PWD}:/src" -w /src swift:6.4 swift test --scratch-path /tmp/build
```

## Rules

- **Platforms.** The libraries support Apple platforms only. Do not add code for another one.
- **Public API.** Each public declaration needs a documentation comment. Import a module with `public import` only if
  the public API uses its types.
- **Same behavior as .NET.** A library with a counterpart in
  [axiotypic-dotnet](https://github.com/axiotypic/axiotypic-dotnet) gives the same results. Where Swift cannot, the
  library's documentation says so and a test covers it.
- **Compiler settings.** Every target uses the `settings` in `Package.swift`. Warnings are errors here, but not in a
  project that uses the package.
- **Dependencies.** A library has none unless a maintainer agrees.
- **Errors.** A message says where a problem is. It never contains the data, which can be personal.
- **Tests.** A bug fix needs a test that fails without it.
- **Commits and pull requests.** Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/), with the
  library as the scope, such as `fix(data-frames): …`. Mark a breaking change with `!` and explain it in the body. If AI
  wrote any of a pull request, say so in its description.

`docs/agents`, the skills and some files at the root are copies from
[axiotypic/standards](https://github.com/axiotypic/standards), which a check in CI protects. Change them there.

## Test data from .NET

`test-data/axiotypic-dotnet` holds files from axiotypic-dotnet, and `source.json` names them and the commit. Both
repositories test them. To change a case, change it there first. After it merges, copy the files from a clone:

```shell
pnpm test-data ../axiotypic-dotnet origin/main
```

When cases come from different branches, `source.json` lists the extra files under `pinned`. The script reads those
files at their recorded commits. Fetch those branches in the .NET clone first. Once the cases share one revision,
move the paths into `files`, remove the extra pins and run the script again.

## Add a library

1. Add a target, a test target and a product to `Package.swift`. Start the names with `Axiotypic`.
2. Describe the library in `Sources/<name>/<name>.docc/<name>.md` and add it to the table in [README.md](README.md).

## Release

A maintainer runs the [release workflow](https://github.com/axiotypic/axiotypic-swift/actions/workflows/release.yml) on
`main` with the new version. It runs every check, then creates the tag and the GitHub release.

Swift packages have no feed. Swift Package Manager takes a version from its Git tag, and remembers the commit. So never
create, move or delete a version tag by hand. If a release is wrong, fix it in a new one. A rule on GitHub refuses a
version tag for a commit that has not passed the release workflow.

Every library shares the version, which follows [Semantic Versioning](https://semver.org). Before 1.0.0, a breaking change
or a feature raises the second number, and a fix raises the third.
