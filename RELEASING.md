# Releasing

`mermaid_core` and `mermaid_flutter` use the same version. A release tag is
named `mermaid-v<version>`, for example `mermaid-v0.3.0`.

`elk` is versioned independently. Its release tag is named `elk-v<version>`,
for example `elk-v0.4.0`, and the `Publish elk` workflow publishes it.

The workflow validates all three packages and prepares release notes before it asks
for approval. After approval it publishes `mermaid_core`, waits for that
version to appear on pub.dev, publishes `mermaid_flutter`, and creates the
GitHub release. Release notes are generated from conventional commits by
[`changelog_cli`](https://pub.dev/packages/changelog_cli).

## One-time setup

Automated publishing cannot create a package on pub.dev. For the initial
Mermaid release, publish `mermaid_core` and then `mermaid_flutter` from a
trusted local machine:

```console
$ cd packages/mermaid_core
$ dart pub publish --dry-run
$ dart pub publish

$ cd ../mermaid_flutter
$ flutter pub publish --dry-run
$ flutter pub publish
```

Then configure automated publishing in the Admin tab of each package on
pub.dev:

- repository: `orestesgaolin/mermaid`
- tag pattern: `mermaid-v{{version}}` (`elk-v{{version}}` for `elk`)
- required GitHub Actions environment: `pub.dev`

In the GitHub repository, create an environment named `pub.dev` and add the
people who may approve releases as required reviewers. The environment name
must match the value configured on pub.dev and in the workflow.

## Release checklist

1. Update the Mermaid package versions and changelogs together, including the
   `mermaid_flutter` dependency on `mermaid_core`. If ELK changed, update its
   independent version, changelog, and the `mermaid_core` ELK dependency too.
   Update the demo and website constraints to resolve the release versions.
   Commit the release changes, then run `bash tool/check.sh`, which includes
   publication dry runs for all three packages. These dry runs use workspace
   dependencies and do not prove the required ELK version is on pub.dev.
   The release workflow checks its availability explicitly.
2. Merge the release commit to `main` and make sure CI passes.
3. If ELK changed, release it first. Push its tag, approve the `pub.dev`
   deployment of the `Publish elk` workflow, and confirm the version is
   visible on pub.dev:

   ```console
   $ git tag elk-v0.4.0
   $ git push origin elk-v0.4.0
   ```

   The workflow checks that the tag matches `packages/elk/pubspec.yaml` and
   that the changelog has a section for it, runs the ELK analyzer, tests and
   publication dry run, then publishes and creates a GitHub release from that
   changelog section.
4. Create and push the matching Mermaid tag:

   ```console
   $ git tag mermaid-v0.3.0
   $ git push origin mermaid-v0.3.0
   ```

5. Review the validation job and generated release notes in GitHub Actions.
6. Approve the `pub.dev` deployment when it is ready to publish.

Rejecting or leaving the deployment pending does not publish either package.
If a transient error occurs after publishing one package, rerun the same job.
It detects versions that are already on pub.dev and continues with the
remaining steps.
