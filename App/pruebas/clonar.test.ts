import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { join } from 'node:path'

// El plan de clonado y la limpieza de restos con discos de mentira: no toca ningún disco real.
test('clonado: plan, solo el sistema, avisos y limpieza de la imagen', { skip: process.platform !== 'win32' }, () => {
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(import.meta.dirname, 'clonar.ps1')], { encoding: 'utf8', timeout: 300000 })
  assert.equal(r.status, 0, `${r.stdout}
${r.stderr}`)
})
