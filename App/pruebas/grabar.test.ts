import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { join } from 'node:path'

// El grabador de pendrives con archivos y discos de mentira: no toca ningún disco real.
for (const guion of ['grabar_dll.ps1', 'grabar.ps1']) {
  test(`grabar pendrives: ${guion}`, { skip: process.platform !== 'win32' }, () => {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(import.meta.dirname, guion)], { encoding: 'utf8', timeout: 600000 })
    assert.equal(r.status, 0, `${r.stdout}\n${r.stderr}`)
  })
}
