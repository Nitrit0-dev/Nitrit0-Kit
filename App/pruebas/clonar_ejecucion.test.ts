import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { join } from 'node:path'

// El clonado entero con discos de mentira, incluido un USB que se suelta a mitad y vuelve.
test('clonado: de principio a fin y con discos que se sueltan', { skip: process.platform !== 'win32' }, () => {
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(import.meta.dirname, 'clonar_ejecucion.ps1')], { encoding: 'utf8', timeout: 300000 })
  assert.equal(r.status, 0, `${r.stdout}
${r.stderr}`)
})
