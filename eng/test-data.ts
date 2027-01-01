// Copies the test data that axiotypic-dotnet shares from a checkout of it:
//
//   pnpm test-data ../axiotypic-dotnet origin/main
//
// Without a commit, it copies the files as they are in the checkout, and records no commit. Use that only to try a
// change that isn't merged there yet.
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { basename, join } from 'node:path'

const target = join(import.meta.dirname, '../test-data/axiotypic-dotnet')
const manifest = join(target, 'source.json')
const source = JSON.parse(readFileSync(manifest, 'utf8')) as {
  commit: string | null
  /** The path of each file in axiotypic-dotnet. The copies share one folder, so no two can have the same name. */
  readonly files: readonly string[]
  /** Files on other branches until the shared cases are available at one revision. */
  readonly pinned?: readonly { commit: string; files: string[] }[]
}

const [checkout, revision] = process.argv.slice(2)
if (checkout === undefined) throw new Error('Give the path of a checkout of axiotypic-dotnet, and a commit or branch.')
const git = (...args: string[]): Buffer => execFileSync('git', ['-C', checkout, ...args])

const commit = revision === undefined ? null : git('rev-parse', '--verify', `${revision}^{commit}`).toString().trim()
// Read every group before replacing any files. A clone might not have all the pinned commits yet.
const copies = new Map<string, Buffer>()
for (const group of [{ commit, files: source.files }, ...(source.pinned ?? [])]) {
  for (const path of group.files) {
    const name = basename(path)
    if (copies.has(name)) throw new Error(`Two test files have the name ${name}.`)
    copies.set(name, group.commit === null ? readFileSync(join(checkout, path)) : git('show', `${group.commit}:${path}`))
  }
}
for (const [name, data] of copies) writeFileSync(join(target, name), data)
source.commit = commit
writeFileSync(manifest, `${JSON.stringify(source, null, 2)}\n`)
console.log(`Copied ${copies.size} files. See source.json for the revisions.`)
