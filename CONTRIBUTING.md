# Contributing

Contributions are welcome, and they are greatly appreciated! Every little bit helps, and credit will always be given.

You can contribute in many ways:

## Types of Contributions

### Report Bugs

Report bugs at https://github.com/Code-and-Sorts/cookiecutter-api/issues

If you are reporting a bug, please include:

- Your operating system name and version.
- Any details about your local setup that might be helpful in troubleshooting.
- Detailed steps to reproduce the bug.

### Fix Bugs

Look through the GitHub issues for bugs. Anything tagged with "bug"
and "help wanted" is open to whoever wants to implement a fix for it.

### Implement Features

Look through the GitHub issues for features. Anything tagged with "enhancement" and "help wanted" is open to whoever wants to implement it.

### Write Documentation

Cookiecutter API could always use more documentation, whether as part of the official docs or even on the web in blog posts, articles, etc.

### Submit Feedback

The best way to send feedback is to file an issue at
https://github.com/Code-and-Sorts/cookiecutter-api/issues.

If you are proposing a new feature:

- Explain in detail how it would work.
- Keep the scope as narrow as possible, to make it easier to implement.
- Remember that this is a volunteer-driven project, and that contributions are welcome.

## Pull Request Guidelines

Before you submit a pull request, check that it meets these guidelines:

1. The pull request should include tests.

2. If the pull request adds functionality, the README should be updated. Add the feature to the list in README.md.

3. Each template targets the newest runtime that Azure Functions, Cloud Run functions and AWS Lambda all support, set once in `runtime_versions` in `copier.yml`, and CI tests against it. Check https://github.com/Code-and-Sorts/cookiecutter-api/pulls and make sure that the tests pass for all supported runtime versions.

## CodeQL scans

The [CodeQL workflow](.github/workflows/codeql.yaml) uses GitHub's advanced setup.
Keep default setup disabled so GitHub accepts the workflow's uploads. Expect 13 scans
per run, one for GitHub Actions and one for each language and cloud combination.
CodeQL traces the Go and C# builds and reads the rendered Python and TypeScript
source directly. The Azure Python and TypeScript jobs also cover repository scripts
and tests so they run through CodeQL once per language.

For alerts in generated files, download the matching `codeql-<language>-<cloud>`
artifact within seven days. Artifact names use the Copier language (`dotnet`, `go`,
`python` or `typescript`). To reproduce the source later, render the same commit
with the `edge` fixture and the cloud named in the job.

## Add a New Test

When fixing a bug or adding features, it's good practice to add a test to demonstrate your fix or new feature behaves as expected. These tests should focus on one tiny bit of functionality and prove changes are correct.
